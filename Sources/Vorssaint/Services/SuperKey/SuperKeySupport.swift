// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Carbon.HIToolbox
import Foundation

enum SuperKeySource: String, CaseIterable, Identifiable, Codable {
    case capsLock, rightCommand, rightOption, rightControl, rightShift

    var id: String { rawValue }

    static func sanitized(_ raw: String?) -> SuperKeySource {
        raw.flatMap(SuperKeySource.init(rawValue:)) ?? .capsLock
    }

    var usage: UInt64 {
        switch self {
        case .capsLock: 0x700000039
        case .rightControl: 0x7000000E4
        case .rightShift: 0x7000000E5
        case .rightOption: 0x7000000E6
        case .rightCommand: 0x7000000E7
        }
    }

    var systemImage: String {
        switch self {
        case .capsLock: "capslock"
        case .rightCommand: "command"
        case .rightOption: "option"
        case .rightControl: "control"
        case .rightShift: "shift"
        }
    }

    var keyCode: Int64 {
        switch self {
        case .capsLock: Int64(kVK_CapsLock)
        case .rightCommand: Int64(kVK_RightCommand)
        case .rightOption: Int64(kVK_RightOption)
        case .rightControl: Int64(kVK_RightControl)
        case .rightShift: Int64(kVK_RightShift)
        }
    }

    var symbol: String? {
        switch self {
        case .capsLock: nil
        case .rightCommand: "⌘"
        case .rightOption: "⌥"
        case .rightControl: "⌃"
        case .rightShift: "⇧"
        }
    }
}

/// What a tap of the super key on its own does, when no other key was pressed
/// while it was held.
enum SuperKeySoloAction: String, CaseIterable, Identifiable {
    case none, capsLock, inputSource, escape, fixLayout

    var id: String { rawValue }

    static func sanitized(_ raw: String?) -> SuperKeySoloAction {
        guard let raw, let action = SuperKeySoloAction(rawValue: raw) else { return .none }
        return action
    }
}

/// One entry of the keyboard's key mapping table: a source key that arrives as
/// a destination key, both written as HID usage values.
struct SuperKeyMapping: Equatable, Codable {
    let source: UInt64
    let destination: UInt64
}

/// Why the key mapping could not be applied. Every refusal carries one, so
/// the feature can say what stopped it instead of switching itself back off
/// with nothing on screen.
enum SuperKeyMappingFailure: Equatable, CaseIterable {
    /// Another app's key mapping is in the way.
    case foreignMapping
    /// The system refused the read, the write, or the readback.
    case systemRefused
    /// The keyboard event tap could not be created, so the key cannot add modifiers.
    case keyboardTapRefused
}

/// The pure half of the super key: which keys are involved, how the mapping
/// table is read and written, and the small state machine that decides what to
/// do with each key event while the key is held.
///
/// Caps Lock cannot be held: the keyboard reports it as a lock that flips on
/// one press and off on the next, so no software above the driver ever sees it
/// go down and up. The mapping table below turns it into an ordinary key
/// first, which is what makes holding it possible at all.
enum SuperKeySupport {
    static let defaultModifiers: GlobalShortcutModifiers = .validMask

    static var defaultModifierStorageValue: String {
        storageValue(for: defaultModifiers)
    }

    static func modifiers(from storedValue: String?) -> GlobalShortcutModifiers {
        guard let storedValue else { return defaultModifiers }
        var modifiers: GlobalShortcutModifiers = []
        for token in storedValue.split(separator: "+", omittingEmptySubsequences: false) {
            switch token {
            case "control": modifiers.insert(.control)
            case "option": modifiers.insert(.option)
            case "shift": modifiers.insert(.shift)
            case "command": modifiers.insert(.command)
            default: return defaultModifiers
            }
        }
        return modifiers.hasPrimaryModifier ? modifiers : defaultModifiers
    }

    static func storageValue(for modifiers: GlobalShortcutModifiers) -> String {
        let sanitized = modifiers.intersection(.validMask)
        return (sanitized.hasPrimaryModifier ? sanitized : defaultModifiers)
            .storageTokens.joined(separator: "+")
    }

    /// F18 is the destination: a key defined by the standard, so the system
    /// delivers it like any other, and one no portable keyboard carries.
    static let triggerUsage: UInt64 = 0x70000006D
    static let userMappingProperty = "UserKeyMapping"

    /// Virtual key code of the destination key, as it arrives in key events.
    static let triggerKeyCode: Int64 = 79

    /// What the held-key watchdog does when its deadline fires.
    enum HeldKeyWatchdogOutcome {
        /// The key is still physically down: the hold is real, so watch again.
        case reArm
        /// The key is up (its release was missed) or the hold is already gone:
        /// let the modifiers go.
        case forget
    }

    /// Decides whether a hold that reached its deadline survives, from three
    /// independent facts that must ALL be true to keep it:
    ///   - `physicalKeyDown`: the real hardware key state (ground truth)
    ///   - `stateThinksHeld`: what our state machine currently believes
    ///   - `tapAlive`: whether the tap can still stamp the modifiers
    /// Any disagreement means let go: a stale belief, a lost key-up, or a dead
    /// tap each end the hold. A held F18 never autorepeats, so the deadline
    /// alone cannot tell a steady hold from a lost release — only the physical
    /// key state can.
    static func heldKeyWatchdogOutcome(physicalKeyDown: Bool,
                                       stateThinksHeld: Bool,
                                       tapAlive: Bool) -> HeldKeyWatchdogOutcome {
        (physicalKeyDown && stateThinksHeld && tapAlive) ? .reArm : .forget
    }

    // MARK: - Key mapping table

    /// The table to write for the wanted state. A mapping the user set up
    /// elsewhere stays as it is; only the entries created for this feature are
    /// removed when it is turned off.
    static func mappings(enablingSuperKey enabled: Bool,
                         existing: [SuperKeyMapping],
                         source: SuperKeySource = .capsLock,
                         ownedSource: SuperKeySource? = nil) -> [SuperKeyMapping] {
        guard enabled || ownedSource != nil else { return existing }
        let others = existing.filter { !isOwnedMapping($0, source: ownedSource) }
        guard enabled else { return others }
        guard !hasMappingConflict(in: existing, source: source, ownedSource: ownedSource)
        else { return existing }
        return [SuperKeyMapping(source: source.usage, destination: triggerUsage)] + others
    }

    /// The source can have only one destination. A mapping shaped like ours is
    /// owned only when the persistent marker says a prior confirmed write made
    /// it; otherwise activation is refused instead of claiming external state.
    static func hasMappingConflict(in mappings: [SuperKeyMapping],
                                   source: SuperKeySource = .capsLock,
                                   ownedSource: SuperKeySource? = nil) -> Bool {
        mappings.contains {
            $0.source == source.usage
                && ($0.destination != triggerUsage || source != ownedSource)
        }
    }

    static func mappingsMatch(_ lhs: [SuperKeyMapping], _ rhs: [SuperKeyMapping]) -> Bool {
        lhs.count == rhs.count && lhs.allSatisfy(rhs.contains)
    }

    struct KeyboardMappingPlan: Equatable {
        let existing: [SuperKeyMapping]
        let wanted: [SuperKeyMapping]

        var needsWrite: Bool {
            !SuperKeySupport.mappingsMatch(existing, wanted)
        }
    }

    enum PerKeyboardMappingPlan: Equatable {
        case noKeyboard
        case foreignMapping
        case apply([KeyboardMappingPlan])
    }

    /// On a recheck a newly attached keyboard may already send the trigger.
    /// Leave that table alone. Only an actual write can add it to the journal.
    static func planPerKeyboardMappings(tables: [[SuperKeyMapping]],
                                        source: SuperKeySource = .capsLock,
                                        rechecking: Bool = false) -> PerKeyboardMappingPlan {
        guard !tables.isEmpty else { return .noKeyboard }
        var plans: [KeyboardMappingPlan] = []
        for table in tables {
            if table.contains(where: {
                $0.source == source.usage && (!rechecking || $0.destination != triggerUsage)
            }) { return .foreignMapping }
            plans.append(KeyboardMappingPlan(
                existing: table,
                wanted: mappings(enablingSuperKey: true, existing: table, source: source)
            ))
        }
        return .apply(plans)
    }

    /// What the readback after per-keyboard writes says.
    enum PerKeyboardReadback: Equatable {
        /// Every planned keyboard that is still connected holds its table.
        case confirmed
        /// None of the planned keyboards is connected any more.
        case noKeyboard
        /// A planned keyboard holds something else, or cannot be read.
        case mismatch
    }

    /// Compares the readback with the plan by registry ID, never by position:
    /// the service list can come back in another order, and a keyboard can
    /// leave or arrive between the write and the readback. One that left took
    /// its table with it. One that arrived was never planned, and the next
    /// check picks it up.
    static func perKeyboardReadback(planned: [UInt64: [SuperKeyMapping]],
                                    actual: [UInt64: [SuperKeyMapping]?]) -> PerKeyboardReadback {
        var confirmedAny = false
        for (id, wanted) in planned {
            guard let entry = actual[id] else { continue }
            guard let table = entry, mappingsMatch(table, wanted) else { return .mismatch }
            confirmedAny = true
        }
        return confirmedAny ? .confirmed : .noKeyboard
    }

    static func parseMappings(property: Any?) -> [SuperKeyMapping]? {
        guard let property else { return [] }
        guard let entries = property as? [[String: Any]] else { return nil }
        var result: [SuperKeyMapping] = []
        for entry in entries {
            guard let source = entry["HIDKeyboardModifierMappingSrc"] as? NSNumber,
                  let destination = entry["HIDKeyboardModifierMappingDst"] as? NSNumber
            else { return nil }
            let mapping = SuperKeyMapping(
                source: source.uint64Value,
                destination: destination.uint64Value
            )
            if !result.contains(mapping) { result.append(mapping) }
        }
        return result
    }

    static func mappingProperty(_ mappings: [SuperKeyMapping]) -> [[String: NSNumber]] {
        mappings.map {
            [
                "HIDKeyboardModifierMappingSrc": NSNumber(value: $0.source),
                "HIDKeyboardModifierMappingDst": NSNumber(value: $0.destination),
            ]
        }
    }

    static func mappingRequestIsAuthorized(requestGeneration: UInt,
                                           currentGeneration: UInt,
                                           tapIsCurrent: Bool,
                                           stopping: Bool) -> Bool {
        requestGeneration == currentGeneration && tapIsCurrent && !stopping
    }

    /// A short settling window after system wake, display wake, screen unlock,
    /// or keyboard hotplug. Bluetooth and USB keyboards often finish attaching
    /// to `hidd` slightly after the initial notification. Never an idle timer.
    struct MappingReapplySchedule {
        private var generation: UUID?
        private var delays: ArraySlice<TimeInterval> = []

        mutating func restart(delays: [TimeInterval] = [0, 0.5, 1.5, 3.0]) -> UUID {
            let token = UUID()
            generation = token
            self.delays = ArraySlice(delays)
            return token
        }

        func isCurrent(_ token: UUID) -> Bool {
            generation == token
        }

        mutating func nextDelay(for token: UUID) -> TimeInterval? {
            guard isCurrent(token) else { return nil }
            guard let delay = delays.popFirst() else {
                cancel()
                return nil
            }
            return delay
        }

        mutating func cancel() {
            generation = nil
            delays = []
        }
    }

    private static func isOwnedMapping(_ mapping: SuperKeyMapping,
                                       source: SuperKeySource?) -> Bool {
        guard let source else { return false }
        return mapping.source == source.usage && mapping.destination == triggerUsage
    }

    static func soloEffect(action: SuperKeySoloAction,
                           longHold: Bool,
                           repeated: Bool) -> SuperKeySoloAction {
        switch action {
        case .none:
            return .none
        case .escape:
            return repeated ? .none : .escape
        case .capsLock:
            return repeated ? .none : .capsLock
        case .inputSource:
            return longHold ? .capsLock : .inputSource
        case .fixLayout:
            return longHold || repeated ? .none : .fixLayout
        }
    }

    /// A missing UserKeyMapping is normal on a newly connected keyboard.
    /// Preserve foreign Caps Lock rules and any table whose sources cannot be read.
    static func hasNativeCapsLock(in mapping: Any?) -> Bool {
        guard let mapping else { return true }
        guard let entries = mapping as? [[String: Any]] else { return false }
        return entries.allSatisfy { entry in
            guard let source = entry["HIDKeyboardModifierMappingSrc"] as? NSNumber else { return false }
            return source.uint64Value != SuperKeySource.capsLock.usage
        }
    }

    static func nextInputSourceID(currentID: String?, enabledIDs: [String]) -> String? {
        guard enabledIDs.count > 1 else { return nil }
        guard let currentID, let index = enabledIDs.firstIndex(of: currentID) else {
            return enabledIDs.first
        }
        return enabledIDs[(index + 1) % enabledIDs.count]
    }

    // MARK: - What each event means

    /// A key event, reduced to the only distinctions the decision needs.
    enum Event: Equatable {
        /// The key the super key arrives as, pressed (or repeating while held).
        case triggerDown(isRepeat: Bool, hasPrimaryModifiers: Bool, timestamp: UInt64)
        case triggerUp(timestamp: UInt64)
        /// Any other key going down or up.
        case otherKey
        /// The raw source key, which means that keyboard is not mapped yet.
        case sourceKey
        /// Any other modifier changing state.
        case otherModifier
    }

    enum Decision: Equatable {
        /// The event belongs to the super key and goes no further.
        case swallow
        /// The configured modifiers ride along with this key.
        case addModifiers
        /// The event carries on untouched.
        case pass
        /// The key was tapped with nothing else, so its solo action runs.
        case soloTap(repeated: Bool)
        /// The key was held on its own long enough for its hold action.
        case soloHold(repeated: Bool)
        /// A raw source key is kept out while its keyboard mapping is repaired.
        case interceptAndRemap
    }

    /// Holding the key is the whole feature, so the state tracks whether it is
    /// down, whether anything else has happened and when it went down.
    struct State: Equatable {
        static let soloHoldThresholdNanoseconds: UInt64 = 500_000_000

        private(set) var isHeld = false
        private(set) var isAlone = false
        private var triggerDownTimestamp: UInt64?
        private var didRepeat = false
        private var forwardedTriggerDown = false

        /// When an app receives F18 before the mapping is armed, it also needs
        /// the repeats and release from that press. A fresh down starts a new
        /// press even if the old keyboard disconnected before sending its up.
        mutating func shouldCapture(_ event: Event, enabled: Bool) -> Bool {
            switch event {
            case .triggerDown(let isRepeat, _, _):
                if !enabled || !isRepeat { forwardedTriggerDown = !enabled }
                return enabled && !forwardedTriggerDown
            case .triggerUp:
                let capture = enabled && !forwardedTriggerDown
                forwardedTriggerDown = false
                return capture
            case .otherKey, .sourceKey, .otherModifier:
                return enabled
            }
        }

        mutating func decide(_ event: Event) -> Decision {
            switch event {
            case .triggerDown(let isRepeat, let hasPrimaryModifiers, let timestamp):
                guard isHeld || !isRepeat else { return .swallow }
                if !isHeld {
                    isAlone = !hasPrimaryModifiers
                    triggerDownTimestamp = hasPrimaryModifiers ? nil : timestamp
                    didRepeat = false
                } else if isRepeat {
                    didRepeat = true
                }
                isHeld = true
                return .swallow
            case .triggerUp(let timestamp):
                let wasAlone = isHeld && isAlone
                let wasLong = wasAlone && triggerDownTimestamp.map {
                    timestamp >= $0
                        && timestamp - $0 >= Self.soloHoldThresholdNanoseconds
                } == true
                let repeated = didRepeat
                isHeld = false
                isAlone = false
                triggerDownTimestamp = nil
                didRepeat = false
                if wasLong { return .soloHold(repeated: repeated) }
                return wasAlone ? .soloTap(repeated: repeated) : .swallow
            case .otherKey:
                guard isHeld else { return .pass }
                isAlone = false
                triggerDownTimestamp = nil
                didRepeat = false
                return .addModifiers
            case .otherModifier:
                if isHeld {
                    isAlone = false
                    triggerDownTimestamp = nil
                    didRepeat = false
                }
                return .pass
            case .sourceKey:
                return .interceptAndRemap
            }
        }

        /// Forgets the Super Key hold. A forwarded F18 still belongs to its
        /// recipient until release, even if the tap restarts in the meantime.
        mutating func reset() {
            isHeld = false
            isAlone = false
            triggerDownTimestamp = nil
            didRepeat = false
        }
    }
}
