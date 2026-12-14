// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Turns physical key events into what Keyboard Layers sends instead.
///
/// Pure: no clock, no events, no threads. The service feeds it events with
/// their hardware timestamps and carries out the decisions it returns. For key
/// events the first decision is always what happens to that event; any after it
/// are extra events to post.
struct KeyLayerEngine {
    enum Event: Equatable {
        /// A layer key went down. `flags` are the modifiers already held.
        case triggerDown(layerID: UUID, flags: GlobalShortcutModifiers, timestamp: UInt64)
        case triggerUp(layerID: UUID, timestamp: UInt64)
        case keyDown(keyCode: UInt16, flags: GlobalShortcutModifiers, isRepeat: Bool)
        case keyUp(keyCode: UInt16)
        /// A modifier changed while nothing else did.
        case modifiersChanged
    }

    enum Decision: Equatable {
        case pass
        case swallow
        /// Swallow the event and post this key with exactly these modifiers
        /// in its place.
        case replace(keyCode: UInt16, flags: GlobalShortcutModifiers)
        /// Post a new key event (tap actions, and releases on reset).
        case postKey(keyCode: UInt16, flags: GlobalShortcutModifiers, down: Bool)
        case toggleCapsLock
        case activeLayersChanged(Set<UUID>)
    }

    private struct Hold {
        let downTimestamp: UInt64
        let flags: GlobalShortcutModifiers
        var interrupted = false
        /// The press that unlocked a locked layer never turns it back on.
        var unlocking = false
    }

    private let layers: [KeyLayer]
    private let tapTerm: UInt64
    private var held: [UUID: Hold] = [:]
    private var locked: Set<UUID> = []
    private var lastTapEnd: [UUID: UInt64] = [:]
    /// What a key down was resolved to. The output key is fixed at the press;
    /// the modifiers that merge into it follow the keys held at each repeat.
    private struct Pressed {
        let decision: Decision
        /// Added to whatever is held; nil when the press ignores held modifiers.
        let addedModifiers: GlobalShortcutModifiers?
    }

    /// Each physical key down, so its repeats and its release follow it even
    /// after the layer changes.
    private var pressed: [UInt16: Pressed] = [:]

    init(configuration: KeyLayerConfiguration) {
        layers = configuration.layers
        tapTerm = UInt64(configuration.tapTermMilliseconds) * 1_000_000
    }

    var activeLayerIDs: Set<UUID> {
        Set(held.filter { !$0.value.unlocking }.keys).union(locked)
    }

    /// Layers on without their key held: the ones worth showing on screen.
    var lockedLayerIDs: Set<UUID> { locked }

    /// Locks or unlocks a layer from outside the keyboard (the menu bar).
    mutating func toggleLock(_ id: UUID) -> [Decision] {
        guard layer(id) != nil else { return [] }
        if locked.remove(id) == nil { locked.insert(id) }
        // Reported even when the active set is unchanged (the layer key is
        // held as well): the locked set drives the on-screen pill.
        return [.activeLayersChanged(activeLayerIDs)]
    }

    mutating func handle(_ event: Event) -> [Decision] {
        let before = activeLayerIDs
        let lockedBefore = locked
        var decisions: [Decision]
        switch event {
        case .triggerDown(let id, let flags, let timestamp):
            decisions = triggerDown(id, flags: flags, timestamp: timestamp)
        case .triggerUp(let id, let timestamp):
            decisions = triggerUp(id, timestamp: timestamp)
        case .keyDown(let keyCode, let flags, let isRepeat):
            decisions = [keyDown(keyCode, flags: flags, isRepeat: isRepeat)]
        case .keyUp(let keyCode):
            decisions = [keyUp(keyCode)]
        case .modifiersChanged:
            interruptHolds()
            decisions = [.pass]
        }
        let after = activeLayerIDs
        // A double-tap lock turns a held layer into a locked one without it
        // ever going off, so the active set alone would not report it, and
        // the on-screen pill for locked layers would never appear.
        if after != before || locked != lockedBefore { decisions.append(.activeLayersChanged(after)) }
        return decisions
    }

    /// Forgets every layer and releases every key it changed. Used when a key
    /// release may have been lost: sleep, a disabled tap, a stopped feature.
    mutating func reset() -> [Decision] {
        var decisions: [Decision] = pressed.keys.sorted().compactMap { keyCode in
            guard case .replace(let output, let flags)? = pressed[keyCode]?.decision else { return nil }
            return .postKey(keyCode: output, flags: flags, down: false)
        }
        let hadLayers = !activeLayerIDs.isEmpty
        pressed = [:]
        held = [:]
        locked = []
        lastTapEnd = [:]
        if hadLayers { decisions.append(.activeLayersChanged([])) }
        return decisions
    }

    // MARK: - Layer keys

    private func layer(_ id: UUID) -> KeyLayer? { layers.first { $0.id == id } }

    private mutating func triggerDown(_ id: UUID, flags: GlobalShortcutModifiers,
                                      timestamp: UInt64) -> [Decision] {
        // A second down while held is swallowed and its up ends the hold, so a
        // lost release heals on the next press of that key. Nothing polls for
        // one: the layer key is swallowed, so `CGEventSource.keyState` never
        // sees it down (hardware test, 2026-11-28).
        guard let layer = layer(id), held[id] == nil else { return [.swallow] }
        interruptHolds()
        var hold = Hold(downTimestamp: timestamp, flags: flags)
        switch layer.mode {
        case .toggle:
            if locked.remove(id) == nil { locked.insert(id) }
            hold.unlocking = true
        case .holdDoubleTapToLock:
            if locked.remove(id) != nil { hold.unlocking = true }
        case .hold:
            break
        }
        held[id] = hold
        return [.swallow]
    }

    private mutating func triggerUp(_ id: UUID, timestamp: UInt64) -> [Decision] {
        guard let hold = held.removeValue(forKey: id), let layer = layer(id) else { return [.swallow] }
        let quick = !hold.interrupted && timestamp >= hold.downTimestamp
            && timestamp - hold.downTimestamp <= tapTerm
        guard quick, layer.mode != .toggle else { return [.swallow] }
        if layer.trigger?.keyCode == KeyLayerKeys.capsLock, hold.flags.contains(.shift) {
            return [.swallow, .toggleCapsLock]
        }
        if hold.unlocking { return [.swallow] }
        if layer.mode == .holdDoubleTapToLock, let last = lastTapEnd[id],
           timestamp >= last, timestamp - last <= tapTerm * 2 {
            lastTapEnd[id] = nil
            locked.insert(id)
            return [.swallow]
        }
        lastTapEnd[id] = timestamp
        guard case .key(let keyCode, let modifiers, let exact)? = layer.tapAction else { return [.swallow] }
        let flags = exact ? modifiers : modifiers.union(hold.flags)
        return [.swallow,
                .postKey(keyCode: keyCode, flags: flags, down: true),
                .postKey(keyCode: keyCode, flags: flags, down: false)]
    }

    private mutating func interruptHolds() {
        for id in held.keys { held[id]?.interrupted = true }
    }

    // MARK: - Other keys

    private mutating func keyDown(_ keyCode: UInt16, flags: GlobalShortcutModifiers,
                                  isRepeat: Bool) -> Decision {
        if isRepeat, let press = pressed[keyCode] {
            guard case .replace(let output, _) = press.decision, let added = press.addedModifiers else {
                return press.decision
            }
            let decision = Decision.replace(keyCode: output, flags: flags.union(added))
            pressed[keyCode] = Pressed(decision: decision, addedModifiers: added)
            return decision
        }
        interruptHolds()
        let press = resolve(keyCode, flags: flags)
        pressed[keyCode] = press
        return press.decision
    }

    private mutating func keyUp(_ keyCode: UInt16) -> Decision {
        pressed.removeValue(forKey: keyCode)?.decision ?? .pass
    }

    /// The topmost active layer with a mapping for the key decides; a normal
    /// key falls through to the next one down, and finally types itself.
    private func resolve(_ keyCode: UInt16, flags: GlobalShortcutModifiers) -> Pressed {
        let active = activeLayerIDs
        let stack = layers.reversed().filter { active.contains($0.id) }
        for layer in stack {
            guard let mapping = layer.mapping(for: keyCode) else { continue }
            switch mapping.output {
            case .blocked where !layer.unsetKeyModifiers.isEmpty:
                // A blank key has nothing of its own to send, so on a layer
                // that doubles as a Super Key it sends the modifiers too.
                let added = layer.unsetKeyModifiers
                return Pressed(decision: .replace(keyCode: keyCode, flags: flags.union(added)), addedModifiers: added)
            case .blocked:
                return Pressed(decision: .swallow, addedModifiers: nil)
            case .key(let output, let modifiers, let exact):
                return Pressed(decision: .replace(keyCode: output, flags: exact ? modifiers : flags.union(modifiers)),
                               addedModifiers: exact ? nil : modifiers)
            }
        }
        if let extra = stack.first(where: { !$0.unsetKeyModifiers.isEmpty })?.unsetKeyModifiers,
           !KeyLayerKeys.isModifier(keyCode) {
            return Pressed(decision: .replace(keyCode: keyCode, flags: flags.union(extra)), addedModifiers: extra)
        }
        return Pressed(decision: .pass, addedModifiers: nil)
    }
}
