// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import AVFoundation
import Carbon.HIToolbox
import Combine

/// The live side of Dictation: owns the shortcut, the HUD and the session
/// that walks `phase` from a press to the inserted text.
///
/// The app calls the three lifecycle entry points below from the places
/// every feature uses (the feature runtime binding, the shortcut recorder
/// and app termination). The state machine itself is `DictationSession`;
/// this class gives it the real microphone, engines, paste, permissions,
/// HUD and sounds. Main thread only.
@MainActor
final class DictationController: ObservableObject {
    static let shared = DictationController()

    @Published private(set) var phase: DictationPhase = .idle
    /// True when macOS refused the shortcut (another app holds it).
    @Published private(set) var shortcutRegistrationFailed = false

    private let hotkey = DictationHotkey()
    private let hud = DictationHUD()
    private let inserter = DictationTextInserter()
    /// Made on the first sync that finds the feature on, so a Mac that never
    /// uses Dictation never builds any of it.
    private var session: DictationSession?
    /// The Whisper model the last sync loaded ahead of use, so a sync that
    /// changes something else does not load it again.
    private var preparedWhisperModelID: String?
    /// False until the first sync, which runs at launch: loading a model
    /// then would hold its memory for a Mac that may not dictate soon.
    private var hasSynced = false

    private init() {
        hotkey.onPress = { [weak self] time in self?.shortcutPressed(at: time) }
        hotkey.onRelease = { [weak self] time in self?.session?.handle(.keyUp(at: time)) }
        hotkey.onEscape = { [weak self] in self?.session?.handle(.escape) }
    }

    /// Applies availability, the master switch and every preference. Called
    /// by `FeatureRuntime` when the feature is installed or uninstalled, at
    /// launch, after a shortcut recording ends, and by Settings after a
    /// change. Stops all work and releases the shortcut, microphone and
    /// models when the feature is unavailable or switched off.
    func syncWithPreferences() {
        let preferences = DictationPreferences.load()
        let isLaunch = !hasSynced
        hasSynced = true
        guard AppFeature.dictation.isAvailable, preferences.isEnabled else {
            tearDown()
            return
        }
        let session = self.session ?? makeSession(preferences)
        self.session = session
        session.apply(preferences)
        prepareWhisperModelIfNeeded(preferences, isLaunch: isLaunch)
        // A shortcut field is listening: the key stays released until it ends,
        // and the end of the capture syncs again.
        guard !ShortcutCapture.isCapturing else { return }
        if let shortcut = GlobalShortcutRole.dictation.assignedShortcut() {
            shortcutRegistrationFailed = !hotkey.register(shortcut)
        } else {
            hotkey.unregister()
            shortcutRegistrationFailed = false
        }
    }

    /// Lets go of the global shortcut while a shortcut field is recording, so
    /// the combination being typed lands in the field. The next
    /// `syncWithPreferences` takes it back. A recording that waits for the
    /// key's release is cancelled, since that release can no longer arrive.
    func suspendShortcut() {
        hotkey.unregister()
        shortcutRegistrationFailed = false
        session?.shortcutWasSuspended()
    }

    /// Cancels any dictation in progress and releases every resource: the
    /// shortcut, Escape, the microphone, the loaded model, the HUD, and the
    /// user's clipboard if a paste is still borrowing it.
    func tearDown() {
        suspendShortcut()
        hotkey.setEscapeArmed(false)
        if let session {
            session.shutDown()
            self.session = nil
            inserter.finishPendingRestore()
            // Downloads and installs start only from Settings while the
            // feature is on, so there was a session; a Mac that never turned
            // Dictation on never builds these services.
            DictationLiveEngines.releaseAll()
        }
        preparedWhisperModelID = nil
        hud.hide()
        if phase != .idle { phase = .idle }
    }

    /// Loads the selected Whisper model when Dictation is turned on or the
    /// engine or model changes, so the first dictation does not wait for it,
    /// and frees it at once when no Whisper model is wanted any more (none
    /// selected, the model deleted, or Apple's engine chosen).
    private func prepareWhisperModelIfNeeded(_ preferences: DictationPreferences, isLaunch: Bool) {
        let modelID = preferences.engine == .whisper ? preferences.whisperModelID : nil
        let change = DictationWhisperModelResidency.change(from: preparedWhisperModelID, to: modelID,
                                                           isLaunch: isLaunch)
        preparedWhisperModelID = modelID
        switch change {
        case .keep: break
        case .load: DictationLiveEngines.prepare(for: preferences)
        case .release: DictationLiveEngines.whisper.unload()
        }
    }

    /// The press is checked again before anything starts: the feature may
    /// have been switched off or made unavailable since the last sync.
    private func shortcutPressed(at time: TimeInterval) {
        guard AppFeature.dictation.isAvailable, DictationPreferences.load().isEnabled else {
            tearDown()
            return
        }
        session?.handle(.keyDown(at: time))
    }

    private func makeSession(_ preferences: DictationPreferences) -> DictationSession {
        let feedback = DictationAppFeedback(hud: hud)
        let environment = DictationSession.Environment(
            components: .live,
            inserter: inserter,
            permissions: DictationSystemPermissions(),
            feedback: feedback,
            now: { ProcessInfo.processInfo.systemUptime },
            schedule: { delay, action in
                let item = DispatchWorkItem { MainActor.assumeIsolated { action() } }
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
                return { item.cancel() }
            },
            setEscapeArmed: { [weak self] armed in self?.hotkey.setEscapeArmed(armed) },
            frontmostAppName: {
                guard let app = NSWorkspace.shared.frontmostApplication,
                      app.processIdentifier != ProcessInfo.processInfo.processIdentifier
                else { return nil }
                return app.localizedName
            })
        let session = DictationSession(preferences: preferences, environment: environment)
        session.onPhaseChange = { [weak self] phase in
            guard let self, self.phase != phase else { return }
            self.phase = phase
        }
        return session
    }
}

/// The HUD plus the optional start, stop and failure sounds.
@MainActor
private final class DictationAppFeedback: DictationFeedback {
    private let hud: DictationHUD

    init(hud: DictationHUD) {
        self.hud = hud
    }

    func show(_ phase: DictationPhase) {
        hud.show(phase)
    }

    func showInputLevel(_ level: Float) {
        hud.showInputLevel(level)
    }

    func play(_ cue: DictationSoundCue) {
        let name: String
        switch cue {
        case .start: name = "Tink"
        case .stop: name = "Pop"
        case .failure: name = "Funk"
        }
        NSSound(named: NSSound.Name(name))?.play()
    }
}

/// The real permission checks. The Accessibility prompt shows at most once
/// per launch; after that the HUD explains instead of opening it again.
@MainActor
private final class DictationSystemPermissions: DictationPermissionChecking {
    private var promptedForAccessibility = false

    func microphoneAuthorization() -> DictationAuthorization {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return .granted
        case .notDetermined: return .undetermined
        case .denied, .restricted: return .denied
        @unknown default: return .denied
        }
    }

    func requestMicrophone() {
        Permissions.shared.requestMicrophone()
    }

    func isAccessibilityTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    func requestAccessibility() {
        guard !promptedForAccessibility else { return }
        promptedForAccessibility = true
        Permissions.shared.requestAccessibility()
    }

    func isSecureInputActive() -> Bool {
        IsSecureEventInputEnabled()
    }
}
