// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Carbon.HIToolbox
import Combine
import Foundation

/// Cycles the system output through the devices selected in the mixer panel.
final class SoundOutputSwitcher: ObservableObject {
    static let shared = SoundOutputSwitcher()

    enum Failure {
        case unavailable, rejected, unconfirmed

        func message(_ l10n: L10n) -> String {
            switch self {
            case .unavailable: return l10n.s.soundOutputSwitcherNoAvailableSelection
            case .rejected: return SoundOutputFeedbackStrings.localized(l10n.language).rejected
            case .unconfirmed: return SoundOutputFeedbackStrings.localized(l10n.language).unconfirmed
            }
        }
    }

    @Published private(set) var registrationFailed = false
    @Published private(set) var lastSwitchFailed = false

    private var outputConfirmation: AnyCancellable?
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?
    private var registeredShortcut: GlobalShortcut?

    private init() {}

    func syncWithPreferences() {
        AppFeature.soundOutputSwitcher.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.soundOutputSwitcherEnabled)
            ? registerHotkey()
            : unregisterHotkey()
    }

    func stop() {
        unregisterHotkey()
    }

    func selectedDeviceUIDs() -> [String] {
        Defaults.sanitizedSoundOutputSwitcherDeviceUIDs(
            UserDefaults.standard.array(forKey: DefaultsKey.soundOutputSwitcherDeviceUIDs) ?? []
        )
    }

    func setSelectedDeviceUIDs(_ uids: [String]) {
        let sanitized = Defaults.sanitizedSoundOutputSwitcherDeviceUIDs(uids)
        if sanitized.isEmpty {
            UserDefaults.standard.removeObject(forKey: DefaultsKey.soundOutputSwitcherDeviceUIDs)
        } else {
            UserDefaults.standard.set(sanitized, forKey: DefaultsKey.soundOutputSwitcherDeviceUIDs)
        }
        outputConfirmation = nil
        lastSwitchFailed = false
    }

    @discardableResult
    func switchToNextOutput() -> Bool {
        outputConfirmation = nil
        let mixer = AppVolumeMixer.shared
        let selectedUIDs = selectedDeviceUIDs()
        let previousUID = mixer.currentOutputDeviceUID
        let switched = mixer.switchToNextSoundOutput(in: selectedUIDs)
        lastSwitchFailed = !switched
        guard NotchSupport.routes(.soundOutput) else { return switched }

        let outputNames = mixer.outputDevices.filter {
            $0.canBeDefaultOutput && selectedUIDs.contains($0.uid)
        }.map(\.name)
        guard switched else {
            NotchService.shared.showSoundOutputFailure(outputNames.isEmpty ? .unavailable : .rejected)
            return false
        }
        if let uid = mixer.currentOutputDeviceUID {
            outputConfirmation = mixer.confirmSoundOutput(uid).sink { device in
                guard let device else {
                    NotchService.shared.showSoundOutputFailure(.unconfirmed)
                    return
                }
                NotchService.shared.showSoundOutput(device, alreadySelected: previousUID == uid, outputNames: outputNames)
            }
        }
        return true
    }

    private func registerHotkey() {
        let shortcut = GlobalShortcut.saved(for: DefaultsKey.soundOutputSwitcherShortcut,
                                            fallback: .soundOutputSwitcherDefault)
        if hotKeyRef != nil, registeredShortcut == shortcut { return }
        unregisterHotkey()
        if eventHandler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                     eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetEventDispatcherTarget(), { _, event, userData -> OSStatus in
                guard let userData else { return OSStatus(eventNotHandledErr) }
                var id = EventHotKeyID()
                if let event {
                    GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                      EventParamType(typeEventHotKeyID), nil,
                                      MemoryLayout<EventHotKeyID>.size, nil, &id)
                }
                guard id.signature == 0x5655_534F, id.id == 4
                else { return OSStatus(eventNotHandledErr) }
                let service = Unmanaged<SoundOutputSwitcher>.fromOpaque(userData).takeUnretainedValue()
                DispatchQueue.main.async { service.switchToNextOutput() }
                return noErr
            }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
        }
        let id = EventHotKeyID(signature: 0x5655_534F, id: 4) // 'VUSO'
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(shortcut.carbonKeyCode,
                                         shortcut.carbonModifiers,
                                         id,
                                         GetEventDispatcherTarget(),
                                         0,
                                         &ref)
        if status == noErr, let ref {
            hotKeyRef = ref
            registeredShortcut = shortcut
            registrationFailed = false
            SystemShortcutTakeover.claim(DefaultsKey.soundOutputSwitcherShortcut, shortcut: shortcut)
        } else {
            hotKeyRef = nil
            registeredShortcut = nil
            registrationFailed = true
        }
    }

    /// Lets go of the global key while a shortcut field is listening, so the
    /// user can record the very combination this feature uses. The next
    /// `syncWithPreferences` takes it back.
    func suspendShortcut() { unregisterHotkey() }

    private func unregisterHotkey() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            SystemShortcutTakeover.release(DefaultsKey.soundOutputSwitcherShortcut)
        }
        hotKeyRef = nil
        registeredShortcut = nil
        registrationFailed = false
        outputConfirmation = nil
        lastSwitchFailed = false
    }
}
