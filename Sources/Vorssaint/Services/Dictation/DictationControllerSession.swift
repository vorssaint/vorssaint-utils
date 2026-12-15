// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

// The Dictation pipeline without AppKit: shortcut events in, phases and one
// inserted text out. `DictationController` gives it the real microphone,
// engines, paste, HUD and sounds; tests give it doubles. Nothing here reads
// preferences or touches a system service directly.

// MARK: - Parts the session drives

/// Captures the microphone for one dictation. A new recorder is made for
/// each dictation and dropped after it.
protocol DictationAudioRecording: AnyObject {
    /// Opens the microphone and starts capturing, keeping at most
    /// `maxDuration` seconds. While recording, `levelHandler` receives the
    /// meter level to draw (0...1, already scaled and smoothed for display)
    /// from any thread, a few dozen times a second at most. `endedHandler` is
    /// called, from any thread, when capture stopped on its own (the time
    /// limit was reached or the input device went away); the audio so far is
    /// kept for `stop`. Throws `DictationError.noInputDevice`,
    /// `.microphonePermissionDenied` or `.cancelled`.
    func start(maxDuration: TimeInterval,
               levelHandler: @escaping @Sendable (Float) -> Void,
               endedHandler: @escaping @Sendable () -> Void) async throws
    /// Closes the microphone and returns everything captured as 16 kHz mono.
    /// Safe after capture ended on its own.
    func stop() async throws -> DictationAudio
    /// Closes the microphone and throws the audio away. Safe at any time,
    /// including before `start` has returned and after `stop`.
    func cancel()
}

enum DictationAuthorization: Equatable, Sendable {
    case granted
    case denied
    case undetermined
}

/// Permission and secure input checks made when a dictation starts.
@MainActor
protocol DictationPermissionChecking: AnyObject {
    func microphoneAuthorization() -> DictationAuthorization
    /// Shows the system prompt; the user presses the shortcut again after.
    func requestMicrophone()
    func isAccessibilityTrusted() -> Bool
    func requestAccessibility()
    /// A password field (or another secure input session) is focused.
    func isSecureInputActive() -> Bool
}

/// Types the finished text into the frontmost app.
@MainActor
protocol DictationTextInserting: AnyObject {
    /// Throws `DictationError.secureInputActive`,
    /// `.accessibilityPermissionDenied` or `.insertionFailed`.
    func insert(_ text: String) async throws
}

enum DictationSoundCue: Equatable, Sendable {
    case start
    case stop
    case failure
}

/// The HUD and the sounds.
@MainActor
protocol DictationFeedback: AnyObject {
    func show(_ phase: DictationPhase)
    /// The recorder's meter level in 0...1, only while recording.
    func showInputLevel(_ level: Float)
    func play(_ cue: DictationSoundCue)
}

/// Runs `action` on the main actor after `delay`; calling the returned
/// closure cancels it.
typealias DictationSchedule = (_ delay: TimeInterval,
                               _ action: @escaping @MainActor () -> Void) -> () -> Void

// MARK: - Session

/// The dictation state machine: owns one recording at a time, the engine and
/// corrector chosen by preferences, and the walk through `DictationPhase`.
@MainActor
final class DictationSession {
    struct Environment {
        var components: DictationControllerComponents
        var inserter: DictationTextInserting
        var permissions: DictationPermissionChecking
        var feedback: DictationFeedback
        /// The clock trigger events are stamped with (system uptime).
        var now: @MainActor () -> TimeInterval
        var schedule: DictationSchedule
        /// Escape should cancel (true) or reach apps normally (false).
        var setEscapeArmed: @MainActor (Bool) -> Void
    }

    /// How long an error stays in the HUD.
    static let errorDisplayDuration: TimeInterval = 2.5
    /// How long a loaded model may sit unused before its memory is freed.
    static let engineIdleUnloadDelay: TimeInterval = 5 * 60
    /// Below this level the recording is treated as silence (a muted or
    /// disconnected microphone), so Whisper cannot invent a sentence for it.
    static let silenceLevel: Float = 0.000_5

    private struct EngineKey: Equatable {
        let kind: DictationEngineKind
        let whisperModelID: String?

        init(_ preferences: DictationPreferences) {
            kind = preferences.engine
            whisperModelID = preferences.engine == .whisper ? preferences.whisperModelID : nil
        }
    }

    private let environment: Environment
    private(set) var preferences: DictationPreferences
    private var interpreter: DictationTriggerInterpreter
    private(set) var phase: DictationPhase = .idle
    /// Called after every phase change, after the feedback was updated.
    var onPhaseChange: ((DictationPhase) -> Void)?

    private var engine: DictationEngine?
    private var engineKey: EngineKey?
    private var corrector: DictationTextCorrector?
    private var madeCorrector = false

    /// Everything below belongs to the dictation numbered `generation`. Any
    /// ending bumps the number, so late results of an older one are dropped.
    private var generation = 0
    private var recorder: DictationAudioRecording?
    private var activeEngine: DictationEngine?
    /// Opens the microphone, then checks and loads the engine while the user
    /// speaks. Its value is whether all of that succeeded.
    private var startTask: Task<Bool, Never>?
    private var pipelineTask: Task<Void, Never>?
    private var escapeArmed = false

    private var cancelHoldTick: (() -> Void)?
    private var cancelTimeLimit: (() -> Void)?
    private var cancelErrorHide: (() -> Void)?
    private var cancelIdleUnload: (() -> Void)?

    init(preferences: DictationPreferences, environment: Environment) {
        self.preferences = preferences
        self.environment = environment
        interpreter = DictationTriggerInterpreter(activationMode: preferences.activationMode)
    }

    var isRecording: Bool {
        if case .recording = phase { return true }
        return false
    }

    /// Whether a loaded engine is kept (for tests and diagnostics).
    var hasEngine: Bool { engine != nil }

    // MARK: Inputs

    /// Takes new preferences. Switching engine or Whisper model drops the old
    /// one, cancelling a dictation that was using it.
    func apply(_ preferences: DictationPreferences) {
        self.preferences = preferences
        interpreter.activationMode = preferences.activationMode
        if !preferences.correctionEnabled, !phase.isBusy {
            corrector = nil
            madeCorrector = false
        }
        if let engineKey, engineKey != EngineKey(preferences) {
            if phase.isBusy { cancel() }
            engine?.unload()
            engine = nil
            self.engineKey = nil
            cancelIdleUnload?()
            cancelIdleUnload = nil
        }
    }

    func handle(_ event: DictationTriggerEvent) {
        let action = interpreter.handle(event, canStart: !phase.isBusy)
        switch action {
        case .none:
            // Escape also stops the processing of a finished recording.
            if event == .escape, phase == .transcribing || phase == .correcting { cancel() }
        case .start(let mode):
            begin(mode)
        case .resolve(let mode):
            guard isRecording else { return }
            if mode != .pending {
                cancelHoldTick?()
                cancelHoldTick = nil
            }
            setPhase(.recording(mode))
        case .stop:
            finishRecording()
        case .cancel:
            cancel()
        }
    }

    /// Throws the dictation in progress away, whatever it is doing. Text
    /// already handed to the paste is not taken back.
    func cancel() {
        guard phase.isBusy else { return }
        endActiveDictation()
        setPhase(.idle)
        scheduleIdleUnload()
    }

    /// The shortcut was let go of by the app (a shortcut field is recording,
    /// or the feature is going away): its release will never arrive, so a
    /// recording that waits for it is cancelled.
    func shortcutWasSuspended() {
        interpreter.releaseKey()
        if isRecording { cancel() }
    }

    /// Stops everything and frees the engine and corrector.
    func shutDown() {
        if phase != .idle { endActiveDictation() }
        cancelErrorHide?()
        cancelErrorHide = nil
        cancelIdleUnload?()
        cancelIdleUnload = nil
        engine?.unload()
        engine = nil
        engineKey = nil
        corrector = nil
        madeCorrector = false
        interpreter.releaseKey()
        if phase != .idle { setPhase(.idle) }
    }

    // MARK: Recording

    private enum Admission {
        case allowed
        case refused(DictationError)
        /// A system prompt is up; nothing to report.
        case deferred
    }

    private func admission() -> Admission {
        let permissions = environment.permissions
        if permissions.isSecureInputActive() { return .refused(.secureInputActive) }
        // Checked before listening: speaking only to learn the text cannot
        // be typed would waste the whole dictation.
        if !permissions.isAccessibilityTrusted() {
            permissions.requestAccessibility()
            return .refused(.accessibilityPermissionDenied)
        }
        switch permissions.microphoneAuthorization() {
        case .granted: return .allowed
        case .denied: return .refused(.microphonePermissionDenied)
        case .undetermined:
            permissions.requestMicrophone()
            return .deferred
        }
    }

    private func begin(_ mode: DictationRecordingMode) {
        cancelErrorHide?()
        cancelErrorHide = nil
        switch admission() {
        case .allowed: break
        case .refused(let error):
            refuseStart(error)
            return
        case .deferred:
            interpreter.reset()
            if phase != .idle { setPhase(.idle) }
            return
        }
        guard let engine = currentEngine() else {
            refuseStart(.engineUnavailable)
            return
        }
        guard let recorder = environment.components.makeRecorder() else {
            refuseStart(.noInputDevice)
            return
        }
        cancelIdleUnload?()
        cancelIdleUnload = nil
        generation += 1
        let id = generation
        self.recorder = recorder
        activeEngine = engine
        setPhase(.recording(mode))
        play(.start)
        armEscape(true)
        cancelTimeLimit = environment.schedule(preferences.maxRecordingDuration) { [weak self] in
            self?.recordingTimeLimitReached(generation: id)
        }
        if mode == .pending {
            cancelHoldTick = environment.schedule(interpreter.holdThreshold) { [weak self] in
                self?.holdThresholdPassed(generation: id)
            }
        }
        startTask = Task { [weak self] in
            guard let self else { return false }
            return await self.startRecording(recorder, engine: engine, generation: id)
        }
    }

    private func refuseStart(_ error: DictationError) {
        interpreter.reset()
        fail(error)
    }

    private func startRecording(_ recorder: DictationAudioRecording, engine: DictationEngine,
                                generation id: Int) async -> Bool {
        let levelHandler: @Sendable (Float) -> Void = { [weak self] level in
            Task { @MainActor in self?.inputLevelChanged(level, generation: id) }
        }
        let endedHandler: @Sendable () -> Void = { [weak self] in
            Task { @MainActor in self?.recorderEndedOnItsOwn(generation: id) }
        }
        do {
            try await recorder.start(maxDuration: preferences.maxRecordingDuration,
                                     levelHandler: levelHandler, endedHandler: endedHandler)
        } catch {
            if isCurrent(id) { fail(Self.dictationError(from: error)) }
            return false
        }
        // Cancelled while the microphone was opening: close it again.
        guard isCurrent(id) else {
            recorder.cancel()
            return false
        }
        if let error = Self.error(for: await engine.availability()) {
            if isCurrent(id) { fail(error) }
            return false
        }
        guard isCurrent(id) else { return false }
        do {
            try await engine.prepare()
        } catch {
            if isCurrent(id) { fail(Self.dictationError(from: error)) }
            return false
        }
        return isCurrent(id)
    }

    private func holdThresholdPassed(generation id: Int) {
        guard isCurrent(id) else { return }
        cancelHoldTick = nil
        handle(.tick(at: environment.now()))
    }

    private func recordingTimeLimitReached(generation id: Int) {
        guard isCurrent(id) else { return }
        cancelTimeLimit = nil
        recorderEndedOnItsOwn(generation: id)
    }

    /// The time limit, or the recorder stopping by itself: what was said so
    /// far is transcribed, and the key's release no longer matters.
    private func recorderEndedOnItsOwn(generation id: Int) {
        guard isCurrent(id), isRecording else { return }
        interpreter.reset()
        finishRecording()
    }

    private func inputLevelChanged(_ level: Float, generation id: Int) {
        guard isCurrent(id), isRecording else { return }
        environment.feedback.showInputLevel(min(max(level, 0), 1))
    }

    // MARK: Processing

    private func finishRecording() {
        guard isRecording, let recorder, let engine = activeEngine else { return }
        cancelHoldTick?()
        cancelHoldTick = nil
        cancelTimeLimit?()
        cancelTimeLimit = nil
        play(.stop)
        setPhase(.transcribing)
        let id = generation
        let started = startTask
        let language = preferences.language
        let corrects = preferences.correctionEnabled
        pipelineTask = Task { [weak self] in
            await self?.process(recorder: recorder, engine: engine, started: started,
                                language: language, corrects: corrects, generation: id)
        }
    }

    private func process(recorder: DictationAudioRecording, engine: DictationEngine,
                         started: Task<Bool, Never>?, language: DictationLanguage,
                         corrects: Bool, generation id: Int) async {
        // A failed start has already reported its error.
        guard await started?.value ?? false, isCurrent(id) else { return }
        do {
            let audio = try await recorder.stop()
            guard isCurrent(id) else { return }
            self.recorder = nil
            if audio.isTooShort { throw DictationError.audioTooShort }
            if audio.rootMeanSquare < Self.silenceLevel { throw DictationError.nothingRecognized }

            let transcript = try await engine.transcribe(audio, language: language)
            guard isCurrent(id) else { return }
            var text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { throw DictationError.nothingRecognized }

            if corrects, let corrector = currentCorrector(), corrector.availability().isAvailable {
                setPhase(.correcting)
                do {
                    let corrected = try await corrector.correct(text, language: language)
                    guard isCurrent(id) else { return }
                    let trimmed = corrected.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { text = trimmed }
                } catch {
                    // The correction is a refinement: when it fails, the
                    // transcript is still what the user said.
                    guard isCurrent(id) else { return }
                }
            }

            setPhase(.inserting)
            armEscape(false)
            try await environment.inserter.insert(text)
            guard isCurrent(id) else { return }
            endActiveDictation()
            setPhase(.idle)
            scheduleIdleUnload()
        } catch {
            guard isCurrent(id) else { return }
            fail(Self.dictationError(from: error))
        }
    }

    // MARK: Endings

    private func isCurrent(_ id: Int) -> Bool { id == generation }

    /// Releases everything the current dictation holds and orphans its tasks.
    private func endActiveDictation() {
        generation += 1
        startTask?.cancel()
        startTask = nil
        pipelineTask?.cancel()
        pipelineTask = nil
        recorder?.cancel()
        recorder = nil
        activeEngine = nil
        cancelHoldTick?()
        cancelHoldTick = nil
        cancelTimeLimit?()
        cancelTimeLimit = nil
        armEscape(false)
        interpreter.reset()
    }

    private func fail(_ error: DictationError) {
        endActiveDictation()
        scheduleIdleUnload()
        guard error != .cancelled else {
            setPhase(.idle)
            return
        }
        setPhase(.failed(error))
        play(.failure)
        cancelErrorHide?()
        cancelErrorHide = environment.schedule(Self.errorDisplayDuration) { [weak self] in
            guard let self else { return }
            self.cancelErrorHide = nil
            if self.phase == .failed(error) { self.setPhase(.idle) }
        }
    }

    // MARK: Engines

    private func currentEngine() -> DictationEngine? {
        let key = EngineKey(preferences)
        if let engine, engineKey == key { return engine }
        engine?.unload()
        engine = environment.components.makeEngine(preferences.engine, preferences)
        engineKey = engine == nil ? nil : key
        return engine
    }

    private func currentCorrector() -> DictationTextCorrector? {
        if !madeCorrector {
            corrector = environment.components.makeCorrector()
            madeCorrector = true
        }
        return corrector
    }

    private func scheduleIdleUnload() {
        cancelIdleUnload?()
        cancelIdleUnload = nil
        guard engine != nil else { return }
        cancelIdleUnload = environment.schedule(Self.engineIdleUnloadDelay) { [weak self] in
            guard let self else { return }
            self.cancelIdleUnload = nil
            guard !self.phase.isBusy else { return }
            // The engine object stays; it loads its model again on the next
            // `prepare`.
            self.engine?.unload()
        }
    }

    // MARK: Output

    private func setPhase(_ newPhase: DictationPhase) {
        phase = newPhase
        environment.feedback.show(newPhase)
        onPhaseChange?(newPhase)
    }

    private func play(_ cue: DictationSoundCue) {
        guard preferences.playsSounds else { return }
        environment.feedback.play(cue)
    }

    private func armEscape(_ armed: Bool) {
        guard escapeArmed != armed else { return }
        escapeArmed = armed
        environment.setEscapeArmed(armed)
    }

    // MARK: Mapping

    /// The error an engine's availability means for a dictation, or nil when
    /// it can run.
    static func error(for availability: DictationEngineAvailability) -> DictationError? {
        switch availability {
        case .available: return nil
        case .needsInstall, .installing: return .engineUnavailable
        case .unsupported(.noModelSelected): return .noModelSelected
        case .unsupported(.modelMissing): return .modelMissing
        case .unsupported: return .engineUnavailable
        }
    }

    static func dictationError(from error: Error) -> DictationError {
        if let error = error as? DictationError { return error }
        if error is CancellationError { return .cancelled }
        return .underlying(String(describing: error))
    }
}
