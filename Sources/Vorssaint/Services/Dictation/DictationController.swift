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

    static func engine(for kind: DictationEngineKind) -> DictationEngine {
        kind == .apple ? AppleSpeechEngine.shared : whisperEngine
    }

    private init() {
        hotkey.onPress = { [weak self] time in self?.shortcutPressed(at: time) }
        hotkey.onRelease = { [weak self] time in self?.session?.handle(.keyUp(at: time)) }
        hotkey.onEscape = { [weak self] in self?.session?.handle(.escape) }
        hotkey.onInterrupt = { [weak self] in self?.session?.handle(.interrupt) }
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
        if !preferences.correctionEnabled || preferences.corrector != .local {
            LocalLanguageModelRunner.shared.shutDown()
        }
        guard !ShortcutCapture.isCapturing else { return }
        if let shortcut = GlobalShortcutRole.dictation.assignedShortcut() {
            // Shared with another shortcut or macOS: listen beside it
            // rather than take it, so both keep working.
            let shared = GlobalShortcutRole.conflict(for: shortcut, excluding: .dictation) != nil
                || shortcut.conflictsWithSystemShortcut(for: .dictation)
            shortcutRegistrationFailed = !hotkey.register(shortcut, claim: !shared)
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
            LocalLanguageModelStore.shared.cancelAllDownloads()
            AppleSpeechEngine.shared.cancelInstall()
            Self.whisperEngine.unload()
            AppleSpeechEngine.shared.unload()
            LocalLanguageModelRunner.shared.shutDown()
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
            makeCorrector: { [weak self] in
                DictationCorrectorChoice.corrector(for: self?.session?.preferences.corrector ?? DictationPreferences.load().corrector)
            },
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
            playSound: { [weak self] cue in
                Self.playSound(cue, theme: self?.session?.preferences.soundTheme ?? DictationSoundTheme.none)
            },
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
            },
            showLiveTranscript: { [weak self] in self?.hud.showLiveTranscript($0) },
            showRecordingReady: { [weak self] in self?.hud.showRecordingReady() }))
        session.onPhaseChange = { [weak self] phase in
            if let self, self.phase != phase { self.phase = phase }
            if case .failed(.speechPermissionDenied) = phase {
                Permissions.shared.refresh(.speechRecognition)
            }
        }
        return session
    }

    private static var playingSound: NSSound?

    /// Plays a theme's cue; Settings calls it to preview the theme just picked.
    /// A copy keeps the gentler volume off the shared named sound, and holding
    /// it lets a quick second cue cut the first instead of being dropped.
    static func playSound(_ cue: DictationSoundCue, theme: DictationSoundTheme) {
        guard let name = theme.soundName(for: cue),
              let sound = NSSound(named: NSSound.Name(name))?.copy() as? NSSound else { return }
        playingSound?.stop()
        sound.volume = DictationSoundTheme.volume
        sound.play(); playingSound = sound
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

extension LocalLanguageModelStore {
    static let shared = LocalLanguageModelStore(
        directory: LocalLanguageModelFiles.defaultDirectory(),
        onSelectionChange: { DictationController.shared.syncWithPreferences() })
}

// MARK: - Carbon global hotkey, listener & Escape monitor

private enum DictationHotkeyID { static let signature: OSType = 0x5655_4443; static let shortcut: UInt32 = 1; static let escape: UInt32 = 2 }

@MainActor
private final class DictationHotkey {
    var onPress: ((TimeInterval) -> Void)?
    var onRelease: ((TimeInterval) -> Void)?
    var onEscape: (() -> Void)?
    var onInterrupt: (() -> Void)?

    private var eventHandler: EventHandlerRef?, shortcutRef: EventHotKeyRef?, escapeRef: EventHotKeyRef?
    private var registeredShortcut: GlobalShortcut?
    private var registeredClaim = false
    /// Hears the shortcut without claiming it: a lone modifier, or a
    /// combination something else (this app or another one) already holds.
    private var listener: EventTap?
    private var modifierHold: DictationModifierHold?
    private var soloDelayGeneration = 0
    private var listenedComboIsDown = false

    func register(_ shortcut: GlobalShortcut, claim: Bool) -> Bool {
        if registeredShortcut == shortcut, registeredClaim == claim, shortcutRef != nil || listener != nil { return true }
        unregister()
        if claim, !shortcut.isModifierKeyTrigger {
            installHandlerIfNeeded()
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(shortcut.carbonKeyCode, shortcut.carbonModifiers,
                                             EventHotKeyID(signature: DictationHotkeyID.signature, id: DictationHotkeyID.shortcut),
                                             GetEventDispatcherTarget(), 0, &ref)
            if status == noErr, let ref {
                shortcutRef = ref; registeredShortcut = shortcut; registeredClaim = claim
                SystemShortcutTakeover.claim(DefaultsKey.dictationShortcut, shortcut: shortcut)
                return true
            }
        }
        return listen(for: shortcut, claim: claim)
    }

    func unregister() {
        if let listener {
            listener.stop(); self.listener = nil
            modifierHold = nil; listenedComboIsDown = false; soloDelayGeneration += 1
        }
        if let shortcutRef {
            UnregisterEventHotKey(shortcutRef)
            SystemShortcutTakeover.release(DefaultsKey.dictationShortcut)
            self.shortcutRef = nil
        }
        registeredShortcut = nil; registeredClaim = false
    }

    /// Listen-only: the keys still reach whatever else answers to them.
    private func listen(for shortcut: GlobalShortcut, claim: Bool) -> Bool {
        let types: [CGEventType] = shortcut.isModifierKeyTrigger
            ? [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
            : [.keyDown, .keyUp]
        let tap = EventTap(options: .listenOnly,
                           mask: types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) },
                           handler: { [weak self] type, event in
                               MainActor.assumeIsolated { self?.heard(type, event) }
                               return Unmanaged.passUnretained(event)
                           },
                           rearm: { true })
        guard tap.install() else { return false }
        listener = tap; registeredShortcut = shortcut; registeredClaim = claim
        modifierHold = shortcut.isModifierKeyTrigger ? DictationModifierHold(keyCode: shortcut.keyCode) : nil
        return true
    }

    private func heard(_ type: CGEventType, _ event: CGEvent) {
        guard listener != nil, !ShortcutCapture.isCapturing, !OwnKeyEvent.isPosted(event),
              let shortcut = registeredShortcut else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard var hold = modifierHold else {
            if type == .keyDown, event.getIntegerValueField(.keyboardEventAutorepeat) == 0,
               shortcut.matches(event: event) {
                if listenedComboIsDown { onRelease?(now) }
                listenedComboIsDown = true; onPress?(now)
            } else if type == .keyUp, listenedComboIsDown,
                      event.getIntegerValueField(.keyboardEventKeycode) == shortcut.keyCode {
                listenedComboIsDown = false; onRelease?(now)
            }
            return
        }
        let wasArmed = hold.armedAt != nil
        let outputs = type == .flagsChanged ? hold.flagsChanged(flags: event.flags.rawValue, at: now) : hold.otherInput()
        modifierHold = hold
        if hold.armedAt != nil, !wasArmed { scheduleSoloDelay() }
        deliver(outputs)
    }

    private func scheduleSoloDelay() {
        soloDelayGeneration += 1
        let generation = soloDelayGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + DictationModifierHold.soloDelay) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.soloDelayGeneration == generation, var hold = self.modifierHold else { return }
                let outputs = hold.soloDelayElapsed()
                self.modifierHold = hold
                self.deliver(outputs)
            }
        }
    }

    private func deliver(_ outputs: [DictationModifierHold.Output]) {
        for output in outputs {
            switch output {
            case .press(let time): onPress?(time)
            case .release(let time): onRelease?(time)
            case .interrupt: onInterrupt?()
            }
        }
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
