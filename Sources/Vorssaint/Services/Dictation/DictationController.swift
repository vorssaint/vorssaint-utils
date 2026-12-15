// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import AVFoundation
import Carbon.HIToolbox
import Combine

@MainActor
final class DictationController: ObservableObject {
    static let shared = DictationController()

    @Published private(set) var phase: DictationPhase = .idle
    @Published private(set) var shortcutRegistrationFailed = false

    private let hotkey = DictationHotkey()
    private let hud = DictationHUD()
    private var session: DictationSession?
    private var preparedWhisperModelID: String?
    private var hasSynced = false
    private var promptedForAccessibility = false

    private static let whisperEngine = WhisperEngine(installedFileURL: { WhisperModelFiles.installedURL(forModelID: $0) })

    private init() {
        hotkey.onPress = { [weak self] time in self?.shortcutPressed(at: time) }
        hotkey.onRelease = { [weak self] time in self?.session?.handle(.keyUp(at: time)) }
        hotkey.onEscape = { [weak self] in self?.session?.handle(.escape) }
    }

    func syncWithPreferences() {
        let preferences = DictationPreferences.load()
        let isLaunch = !hasSynced; hasSynced = true
        guard AppFeature.dictation.isAvailable, preferences.isEnabled else { tearDown(); return }
        let session = self.session ?? makeSession(preferences)
        self.session = session
        session.apply(preferences)
        let modelID = preferences.engine == .whisper ? preferences.whisperModelID : nil
        switch DictationWhisperModelResidency.change(from: preparedWhisperModelID, to: modelID, isLaunch: isLaunch) {
        case .keep: break
        case .load:
            if WhisperModelFiles.installedURL(forModelID: modelID) != nil {
                Task.detached(priority: .utility) { try? await Self.whisperEngine.prepare() }
            }
        case .release: Self.whisperEngine.unload()
        }
        preparedWhisperModelID = modelID
        guard !ShortcutCapture.isCapturing else { return }
        if let shortcut = GlobalShortcutRole.dictation.assignedShortcut() {
            shortcutRegistrationFailed = !hotkey.register(shortcut)
        } else {
            hotkey.unregister(); shortcutRegistrationFailed = false
        }
    }

    func suspendShortcut() {
        hotkey.unregister(); shortcutRegistrationFailed = false
        session?.shortcutWasSuspended()
    }

    func tearDown() {
        suspendShortcut()
        hotkey.setEscapeArmed(false)
        if let session {
            session.shutDown(); self.session = nil
            TransientPaste.shared.restorePendingClipboardNow()
            WhisperModelStore.shared.cancelAllDownloads()
            AppleSpeechEngine.shared.cancelInstall()
            Self.whisperEngine.unload()
            AppleSpeechEngine.shared.unload()
        }
        preparedWhisperModelID = nil
        hud.hide()
        if phase != .idle { phase = .idle }
    }

    private func shortcutPressed(at time: TimeInterval) {
        guard AppFeature.dictation.isAvailable, DictationPreferences.load().isEnabled else { tearDown(); return }
        session?.handle(.keyDown(at: time))
    }

    private func makeSession(_ preferences: DictationPreferences) -> DictationSession {
        let session = DictationSession(preferences: preferences, environment: .init(
            makeRecorder: {
                guard DictationAudioRecorder.hasInputDevice() else { return nil }
                return DictationAudioRecorder { completion in
                    DispatchQueue.main.async { Permissions.shared.requestMicrophone(completion: completion) }
                }
            },
            makeEngine: { kind, _ -> DictationEngine in
                kind == .apple ? AppleSpeechEngine.shared : Self.whisperEngine
            },
            makeCorrector: { FoundationModelsCorrector.shared },
            insertText: { try await Self.insertText($0) },
            microphoneAuthorization: {
                switch AVCaptureDevice.authorizationStatus(for: .audio) {
                case .authorized: return .granted; case .notDetermined: return .undetermined; default: return .denied
                }
            },
            requestMicrophone: { Permissions.shared.requestMicrophone() },
            isAccessibilityTrusted: { AXIsProcessTrusted() },
            requestAccessibility: { [weak self] in
                guard let self, !self.promptedForAccessibility else { return }
                self.promptedForAccessibility = true
                Permissions.shared.requestAccessibility()
            },
            isSecureInputActive: { IsSecureEventInputEnabled() },
            showPhase: { [weak self] in self?.hud.show($0) },
            showInputLevel: { [weak self] in self?.hud.showInputLevel($0) },
            playSound: { cue in
                let name = switch cue { case .start: "Tink"; case .stop: "Pop"; case .failure: "Funk" }
                NSSound(named: NSSound.Name(name))?.play()
            },
            now: { ProcessInfo.processInfo.systemUptime },
            schedule: { delay, action in
                let item = DispatchWorkItem { MainActor.assumeIsolated { action() } }
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
                return { item.cancel() }
            },
            setEscapeArmed: { [weak self] in self?.hotkey.setEscapeArmed($0) },
            frontmostAppName: {
                guard let app = NSWorkspace.shared.frontmostApplication,
                      app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
                return app.localizedName
            }))
        session.onPhaseChange = { [weak self] phase in
            if let self, self.phase != phase { self.phase = phase }
            if case .failed(.speechPermissionDenied) = phase {
                Permissions.shared.refresh(.speechRecognition)
            }
        }
        return session
    }

    private static func insertText(_ text: String) async throws {
        guard !text.isEmpty else { return }
        guard AXIsProcessTrusted() else { throw DictationError.accessibilityPermissionDenied }
        guard !IsSecureEventInputEnabled() else { throw DictationError.secureInputActive }
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            var resumed = false
            let resume: (DictationError?) -> Void = { err in
                guard !resumed else { return }; resumed = true
                if let err { cont.resume(throwing: err) } else { cont.resume() }
            }
            if !TransientPaste.shared.paste(
                text, marksTransient: true,
                didPostShortcut: { resume(nil) },
                didFail: { resume(IsSecureEventInputEnabled() ? .secureInputActive : .insertionFailed) }
            ) { resume(.insertionFailed) }
        }
    }
}

extension WhisperModelStore {
    static let shared = WhisperModelStore(
        directory: WhisperModelFiles.defaultDirectory(),
        onSelectionChange: { DictationController.shared.syncWithPreferences() })
}

// MARK: - Carbon global hotkey & Escape monitor

private enum DictationHotkeyID { static let signature: OSType = 0x5655_4443; static let shortcut: UInt32 = 1; static let escape: UInt32 = 2 }

@MainActor
private final class DictationHotkey {
    var onPress: ((TimeInterval) -> Void)?
    var onRelease: ((TimeInterval) -> Void)?
    var onEscape: (() -> Void)?

    private var eventHandler: EventHandlerRef?, shortcutRef: EventHotKeyRef?, escapeRef: EventHotKeyRef?
    private var registeredShortcut: GlobalShortcut?

    func register(_ shortcut: GlobalShortcut) -> Bool {
        if shortcutRef != nil, registeredShortcut == shortcut { return true }
        unregister(); installHandlerIfNeeded()
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(shortcut.carbonKeyCode, shortcut.carbonModifiers,
                                         EventHotKeyID(signature: DictationHotkeyID.signature, id: DictationHotkeyID.shortcut),
                                         GetEventDispatcherTarget(), 0, &ref)
        guard status == noErr, let ref else { return false }
        shortcutRef = ref; registeredShortcut = shortcut
        SystemShortcutTakeover.claim(DefaultsKey.dictationShortcut, shortcut: shortcut)
        return true
    }

    func unregister() {
        guard let shortcutRef else { return }
        UnregisterEventHotKey(shortcutRef)
        SystemShortcutTakeover.release(DefaultsKey.dictationShortcut)
        self.shortcutRef = nil; registeredShortcut = nil
    }

    func setEscapeArmed(_ armed: Bool) {
        if armed {
            guard escapeRef == nil else { return }
            installHandlerIfNeeded()
            var ref: EventHotKeyRef?
            if RegisterEventHotKey(UInt32(kVK_Escape), 0,
                                   EventHotKeyID(signature: DictationHotkeyID.signature, id: DictationHotkeyID.escape),
                                   GetEventDispatcherTarget(), 0, &ref) == noErr { escapeRef = ref }
        } else if let escapeRef {
            UnregisterEventHotKey(escapeRef); self.escapeRef = nil
        }
    }

    private func deliver(_ which: UInt32, pressed: Bool, time: TimeInterval) {
        guard !ShortcutCapture.isCapturing else { return }
        if which == DictationHotkeyID.shortcut, shortcutRef != nil { pressed ? onPress?(time) : onRelease?(time) }
        else if which == DictationHotkeyID.escape, escapeRef != nil, pressed { onEscape?() }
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
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                  id.signature == DictationHotkeyID.signature else { return OSStatus(eventNotHandledErr) }
            let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            let t = GetEventTime(event)
            let time = t > 0 ? t : ProcessInfo.processInfo.systemUptime
            let hotkey = Unmanaged<DictationHotkey>.fromOpaque(userData).takeUnretainedValue()
            let which = id.id
            DispatchQueue.main.async { MainActor.assumeIsolated { hotkey.deliver(which, pressed: pressed, time: time) } }
            return noErr
        }, specs.count, &specs, Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
    }
}
