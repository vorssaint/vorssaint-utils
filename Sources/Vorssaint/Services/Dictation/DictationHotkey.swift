// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Carbon.HIToolbox
import Foundation

/// The Dictation shortcut as a Carbon hot key that reports both the press and
/// the release, plus Escape while a dictation is under way. Hot keys are
/// matched by the system before any app sees the key, so nothing else needs
/// an event tap and every other key reaches apps untouched.
///
/// Carbon delivers one press per physical press (no auto-repeat), and the
/// timestamps are system uptime, the clock `DictationTriggerInterpreter`
/// measures holds with.
@MainActor
final class DictationHotkey {
    /// Called with the event time.
    var onPress: ((TimeInterval) -> Void)?
    var onRelease: ((TimeInterval) -> Void)?
    var onEscape: (() -> Void)?

    private var eventHandler: EventHandlerRef?
    private var shortcutRef: EventHotKeyRef?
    private var escapeRef: EventHotKeyRef?
    private(set) var registeredShortcut: GlobalShortcut?

    var isRegistered: Bool { shortcutRef != nil }

    /// Registers `shortcut`, replacing any earlier one. Returns false when
    /// macOS refused it (another app holds the combination).
    func register(_ shortcut: GlobalShortcut) -> Bool {
        if shortcutRef != nil, registeredShortcut == shortcut { return true }
        unregister()
        installHandlerIfNeeded()
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(shortcut.carbonKeyCode, shortcut.carbonModifiers,
                                         EventHotKeyID(signature: DictationHotkeyID.signature, id: DictationHotkeyID.shortcut),
                                         GetEventDispatcherTarget(), 0, &ref)
        guard status == noErr, let ref else { return false }
        shortcutRef = ref
        registeredShortcut = shortcut
        SystemShortcutTakeover.claim(DefaultsKey.dictationShortcut, shortcut: shortcut)
        return true
    }

    func unregister() {
        guard let shortcutRef else { return }
        UnregisterEventHotKey(shortcutRef)
        SystemShortcutTakeover.release(DefaultsKey.dictationShortcut)
        self.shortcutRef = nil
        registeredShortcut = nil
    }

    /// Takes Escape (with no modifiers) while armed, so it cancels the
    /// dictation instead of reaching the app in front, and gives it back
    /// after. A refused registration only means Escape cannot cancel.
    func setEscapeArmed(_ armed: Bool) {
        if armed {
            guard escapeRef == nil else { return }
            installHandlerIfNeeded()
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(UInt32(kVK_Escape), 0,
                                             EventHotKeyID(signature: DictationHotkeyID.signature, id: DictationHotkeyID.escape),
                                             GetEventDispatcherTarget(), 0, &ref)
            if status == noErr { escapeRef = ref }
        } else if let escapeRef {
            UnregisterEventHotKey(escapeRef)
            self.escapeRef = nil
        }
    }

    private func deliver(_ which: UInt32, pressed: Bool, time: TimeInterval) {
        // A shortcut field is listening: the key belongs to it.
        guard !ShortcutCapture.isCapturing else { return }
        switch which {
        case DictationHotkeyID.shortcut:
            guard shortcutRef != nil else { return }
            pressed ? onPress?(time) : onRelease?(time)
        case DictationHotkeyID.escape:
            guard escapeRef != nil, pressed else { return }
            onEscape?()
        default:
            break
        }
    }

    private func installHandlerIfNeeded() {
        guard eventHandler == nil else { return }
        var specs = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, userData -> OSStatus in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &id)
            // Every other owner's hot keys travel through the same target.
            guard status == noErr, id.signature == DictationHotkeyID.signature else {
                return OSStatus(eventNotHandledErr)
            }
            let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            let eventTime = GetEventTime(event)
            let time = eventTime > 0 ? eventTime : ProcessInfo.processInfo.systemUptime
            let hotkey = Unmanaged<DictationHotkey>.fromOpaque(userData).takeUnretainedValue()
            let which = id.id
            DispatchQueue.main.async {
                MainActor.assumeIsolated { hotkey.deliver(which, pressed: pressed, time: time) }
            }
            return noErr
        }, specs.count, &specs, Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
    }
}

/// Hot key ids under the Dictation signature, readable from the Carbon
/// callback, which runs outside the main actor.
private enum DictationHotkeyID {
    static let signature: OSType = 0x5655_4443 // 'VUDC'
    static let shortcut: UInt32 = 1
    static let escape: UInt32 = 2
}
