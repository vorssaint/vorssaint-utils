// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Carbon.HIToolbox
import Combine
import Foundation

/// Global Keep Awake shortcut via Carbon (no Accessibility permission required).
final class HotkeyManager: ObservableObject {
    static let shared = HotkeyManager()

    @Published private(set) var registrationFailed = false
    var onActivate: (() -> Void)?

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?
    private var registeredShortcut: GlobalShortcut?
    private let sleepNowHotkey = QuickToolHotkey(id: 64) // 62 is Quit apps except front

    private init() {
        sleepNowHotkey.onPress = { Self.afterModifiersReleased { KeepAwakeManager.shared.sleepNow() } }
    }

    /// Fires on key down: a key let go once the sleep has started is HID
    /// activity and wakes the Mac a moment later, so wait for the release.
    private static func afterModifiersReleased(attempt: Int = 0, _ action: @escaping () -> Void) {
        let held = CGEventSource.flagsState(.combinedSessionState)
            .intersection([.maskCommand, .maskAlternate, .maskShift, .maskControl])
        guard held.isEmpty || attempt >= 60 else { // 3 s cap
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { afterModifiersReleased(attempt: attempt + 1, action) }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: action)
    }

    func syncWithPreferences() {
        setEnabled(AppFeature.keepAwake.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.hotkeyEnabled))
        sleepNowHotkey.sync(enabled: AppFeature.keepAwake.isAvailable
                                && UserDefaults.standard.bool(forKey: DefaultsKey.sleepNowShortcutEnabled),
                            shortcut: GlobalShortcutRole.sleepNow.savedShortcut,
                            storageKey: DefaultsKey.sleepNowShortcut)
    }

    func setEnabled(_ enabled: Bool) {
        enabled ? register() : unregister()
    }

    private func register() {
        guard let shortcut = GlobalShortcutRole.keepAwake.assignedShortcut() else {
            unregister()
            return
        }
        if hotKeyRef != nil, registeredShortcut == shortcut { return }
        unregister()
        if eventHandler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                     eventKind: UInt32(kEventHotKeyPressed))
            // The dispatcher delivers every registered hotkey to every handler,
            // so filter by id — other features (e.g. the shelf) register their own.
            InstallEventHandler(GetEventDispatcherTarget(), { _, event, userData -> OSStatus in
                guard let userData else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                if let event {
                    GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                      EventParamType(typeEventHotKeyID), nil,
                                      MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
                }
                // Not our hotkey: hand it back so the dispatcher keeps walking the
                // handler chain (the shelf installs its own handler on the same
                // target). Returning noErr here would swallow the shelf's key.
                // The signature must be checked too — ids alone repeat across
                // the app's registrars and would hijack another feature's key.
                guard hotKeyID.signature == 0x5655_544C, hotKeyID.id == 1
                else { return OSStatus(eventNotHandledErr) }
                let manager = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()
                DispatchQueue.main.async { manager.onActivate?() }
                return noErr
            }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
        }
        let hotKeyID = EventHotKeyID(signature: 0x5655_544C, id: 1) // 'VUTL'
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(shortcut.carbonKeyCode,
                                         shortcut.carbonModifiers,
                                         hotKeyID,
                                         GetEventDispatcherTarget(),
                                         0,
                                         &ref)
        if status == noErr, let ref {
            hotKeyRef = ref
            registeredShortcut = shortcut
            registrationFailed = false
            SystemShortcutTakeover.claim(DefaultsKey.keepAwakeShortcut, shortcut: shortcut)
        } else {
            hotKeyRef = nil
            registeredShortcut = nil
            registrationFailed = true
        }
    }

    private func unregister() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
            SystemShortcutTakeover.release(DefaultsKey.keepAwakeShortcut)
        }
        registeredShortcut = nil
        registrationFailed = false
    }
}
