// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Combine
import InstantSpaces

/// Switches Spaces through the vendored InstantSpaceSwitcher core: a synthetic
/// Dock swipe whose velocity sets how long the slide lasts, down to none.
///
/// The person keeps the shortcuts they already use. While the feature runs,
/// Mission Control's "Move left/right a space" and "Switch to Desktop N" rows
/// that are switched on are taken from the WindowServer through
/// `SystemShortcutTakeover`, which hands them back on every exit path,
/// including a crash at the next launch, and the same combinations are
/// registered as Carbon hotkeys that call the core. Trackpad swipes are only
/// replaced when their own switch is on.
///
/// Main thread only, like the core's event tap, which the main run loop serves.
final class InstantSpacesService: ObservableObject {
    static let shared = InstantSpacesService()

    /// The name the takeover records these ids under.
    static let takeoverSource = "instantSpaces"
    private static let signature: OSType = 0x5655_4953 // 'VUIS'

    /// Move ids answered here right now. Space travel elsewhere in the app
    /// (the switcher's hop, the mouse Spaces drag) presses these shortcuts and
    /// asks first, without instantiating the service.
    private(set) static var answeredIDs: Set<Int32> = []

    @Published private(set) var isRunning = false
    /// How many macOS shortcuts are answered, for the settings hint.
    @Published private(set) var answeredShortcutCount = 0

    private var bindings: [InstantSpacesSupport.Binding] = []
    /// Rows whose combination another app already registered. They stay with
    /// macOS until the feature restarts instead of being retried on every sync.
    private var refusedIDs: Set<Int32> = []
    private var hotKeyRefs: [EventHotKeyRef] = []
    private var actions: [UInt32: InstantSpacesSupport.Action] = [:]
    private var eventHandler: EventHandlerRef?
    private var spaceObserver: NSObjectProtocol?

    private init() {
        // The core's tap is an active filter: one owned by a switched-away
        // login session stalls input in the session on screen.
        SessionActivity.shared.onChange { [weak self] _ in
            self?.syncWithPreferences()
        }
    }

    func syncWithPreferences() {
        let defaults = UserDefaults.standard
        let wanted = AppFeature.instantSpaces.isAvailable
            && defaults.bool(forKey: DefaultsKey.instantSpacesEnabled)
        guard SessionActivitySupport.tapShouldRun(
            featureWanted: wanted,
            accessibilityGranted: AXIsProcessTrusted(),
            sessionIsActive: SessionActivity.shared.isActive
        ) else {
            stop()
            return
        }
        if !isRunning {
            guard iss_init() else { return }
            isRunning = true
            iss_set_overlay_detection_enabled(true)
            spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
            ) { _ in
                // The core ignores this while its own swipes are in flight.
                iss_reset_predictions()
            }
        }
        iss_set_gesture_speed(InstantSpacesSpeed.sanitized(
            defaults.string(forKey: DefaultsKey.instantSpacesSpeed)).velocity)
        iss_set_swipe_override(defaults.bool(forKey: DefaultsKey.instantSpacesTrackpad))
        // Read again on every sync, so a row switched on in System Settings
        // is picked up the next time this feature's settings change.
        refreshShortcuts()
    }

    func suspend() { stop() }

    /// Moves one Space, for app features that travel between Spaces.
    func move(_ action: InstantSpacesSupport.Action) {
        guard isRunning else { return }
        perform(action)
    }

    private func stop() {
        guard isRunning else { return }
        unregisterHotKeys()
        bindings = []
        refusedIDs = []
        Self.answeredIDs = []
        answeredShortcutCount = 0
        SystemShortcutTakeover.setWanted([], for: Self.takeoverSource)
        if let spaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver)
            self.spaceObserver = nil
        }
        iss_set_swipe_override(false)
        iss_destroy()
        isRunning = false
    }

    // MARK: - The macOS shortcuts

    private func refreshShortcuts() {
        // Missing private calls mean nothing can be taken over; the trackpad
        // still works.
        guard let entries = SymbolicHotKeys.entries(for: InstantSpacesSupport.shortcutIDs) else { return }
        let resolved = InstantSpacesSupport.bindings(from: entries, held: Set(bindings.map(\.id)))
            .filter { !refusedIDs.contains($0.id) }
        guard resolved != bindings else { return }
        unregisterHotKeys()
        bindings = resolved
        // The WindowServer answers a combination it still owns before any
        // Carbon hotkey sees it, so the keys are taken before registering.
        SystemShortcutTakeover.setWanted(Set(resolved.map(\.id)), for: Self.takeoverSource)
        installHandlerIfNeeded()
        var answered = Set<Int32>()
        for (offset, binding) in resolved.enumerated() {
            let identifier = UInt32(offset + 1)
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(binding.shortcut.carbonKeyCode,
                                             binding.shortcut.carbonModifiers,
                                             EventHotKeyID(signature: Self.signature, id: identifier),
                                             GetEventDispatcherTarget(), 0, &ref)
            guard status == noErr, let ref else { continue }
            hotKeyRefs.append(ref)
            actions[identifier] = binding.action
            answered.insert(binding.id)
        }
        // A row whose hotkey could not register goes back to macOS rather
        // than staying switched off with nothing answering it.
        if answered.count != resolved.count {
            refusedIDs.formUnion(resolved.map(\.id).filter { !answered.contains($0) })
            bindings = resolved.filter { answered.contains($0.id) }
            SystemShortcutTakeover.setWanted(answered, for: Self.takeoverSource)
        }
        Self.answeredIDs = answered
        answeredShortcutCount = answered.count
    }

    private func unregisterHotKeys() {
        hotKeyRefs.forEach { UnregisterEventHotKey($0) }
        hotKeyRefs = []
        actions = [:]
    }

    private func installHandlerIfNeeded() {
        guard eventHandler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        // Every registered hotkey reaches every handler on the dispatcher, so
        // anything without this signature is handed back down the chain.
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, userData -> OSStatus in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            guard status == noErr, hotKeyID.signature == InstantSpacesService.signature
            else { return OSStatus(eventNotHandledErr) }
            let service = Unmanaged<InstantSpacesService>.fromOpaque(userData).takeUnretainedValue()
            let identifier = hotKeyID.id
            DispatchQueue.main.async {
                guard service.isRunning, let action = service.actions[identifier] else { return }
                service.perform(action)
            }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
    }

    private func perform(_ action: InstantSpacesSupport.Action) {
        // A move past the first or last Space does nothing, as with macOS.
        switch action {
        case .left: _ = iss_switch(ISSDirectionLeft)
        case .right: _ = iss_switch(ISSDirectionRight)
        case .desktop(let index): _ = iss_switch_to_index(index)
        }
    }
}
