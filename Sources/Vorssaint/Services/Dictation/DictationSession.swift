// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

// MARK: - Trigger interpreter

/// `interrupt`: another key joined the held trigger, so the press was part of
/// a different shortcut and a recording it started is dropped.
enum DictationTriggerEvent: Equatable, Sendable { case keyDown(at: TimeInterval), keyUp(at: TimeInterval), escape, interrupt }
enum DictationTriggerAction: Equatable, Sendable { case none, start(DictationRecordingMode), stop, cancel }

struct DictationTriggerInterpreter: Equatable, Sendable {
    var activationMode: DictationActivationMode
    var minimumHoldDuration: TimeInterval
    private(set) var recording: DictationRecordingMode?
    private(set) var isKeyDown = false
    private var pressedAt: TimeInterval = 0
    private var startedByThisPress = false

    // Ignore accidental key taps independently of how much audio the mic captured.
    init(activationMode: DictationActivationMode, minimumHoldDuration: TimeInterval = 0.3) {
        self.activationMode = activationMode; self.minimumHoldDuration = minimumHoldDuration
    }

    var isRecording: Bool { recording != nil }

    mutating func handle(_ event: DictationTriggerEvent, canStart: Bool = true) -> DictationTriggerAction {
        switch event {
        case .keyDown(let time):
            guard !isKeyDown else { return .none }
            isKeyDown = true
            startedByThisPress = false
            guard recording != nil else {
                guard canStart else { return .none }
                startedByThisPress = true
                pressedAt = time
                let mode: DictationRecordingMode = activationMode == .holdOnly ? .hold : .toggle
                recording = mode
                return .start(mode)
            }
            recording = nil; return .stop
        case .keyUp(let time):
            guard isKeyDown else { return .none }
            isKeyDown = false
            guard recording == .hold else { return .none }
            recording = nil
            return time - pressedAt < minimumHoldDuration ? .cancel : .stop
        case .escape:
            guard recording != nil else { return .none }
            recording = nil; return .cancel
        case .interrupt:
            guard isKeyDown else { return .none }
            isKeyDown = false
            guard startedByThisPress, recording != nil else { return .none }
            recording = nil; return .cancel
        }
    }

    mutating func reset() { recording = nil }
    mutating func releaseKey() { recording = nil; isKeyDown = false }
}

// MARK: - Modifier key held alone

/// A right-hand modifier as dictation's trigger. Held alone it presses the
/// shortcut once `soloDelay` passes, or on release for a quick tap. Any other
/// key, modifier or click while it is down makes it part of that other
/// shortcut instead: nothing is pressed, and a press already sent becomes an
/// `interrupt`. So Right ⌘ held alone dictates while Right ⌘ 9 stays ⌘9.
struct DictationModifierHold: Equatable {
    enum Output: Equatable { case press(at: TimeInterval), release(at: TimeInterval), interrupt }
    static let soloDelay: TimeInterval = 0.2

    let keyCode: Int64
    /// Down alone, waiting for `soloDelay` before pressing.
    private(set) var armedAt: TimeInterval?
    private(set) var isPressed = false
    private var spoiled = false

    init(keyCode: Int64) { self.keyCode = keyCode }

    mutating func flagsChanged(flags: UInt64, at time: TimeInterval) -> [Output] {
        guard ModifierKeyTrigger.isHeld(keyCode, flags: flags) else {
            defer { armedAt = nil; isPressed = false; spoiled = false }
            if let armedAt { return [.press(at: armedAt), .release(at: time)] }
            return isPressed ? [.release(at: time)] : []
        }
        guard ModifierKeyTrigger.isHeldAlone(keyCode, flags: flags) else { return spoil() }
        if armedAt == nil, !isPressed, !spoiled { armedAt = time }
        return []
    }

    /// A key or click while the trigger may be down.
    mutating func otherInput() -> [Output] {
        armedAt != nil || isPressed ? spoil() : []
    }

    mutating func soloDelayElapsed() -> [Output] {
        guard let armedAt else { return [] }
        self.armedAt = nil
        isPressed = true
        return [.press(at: armedAt)]
    }

    private mutating func spoil() -> [Output] {
        let wasPressed = isPressed
        armedAt = nil; isPressed = false; spoiled = true
        return wasPressed ? [.interrupt] : []
    }
}

// MARK: - Session dependencies & state machine

protocol DictationAudioRecording: AnyObject {
    func start(levelHandler: @escaping @Sendable (Float) -> Void,
               endedHandler: @escaping @Sendable () -> Void) async throws
    func stop() async throws -> DictationAudio
    func cancel()
    /// Also hands each 16 kHz mono chunk to `handler` while recording. Set before `start`.
    func setChunkHandler(_ handler: (@Sendable ([Float]) -> Void)?)
}

extension DictationAudioRecording {
    func setChunkHandler(_ handler: (@Sendable ([Float]) -> Void)?) {}
}

enum DictationAuthorization: Equatable, Sendable { case granted, denied, undetermined }
enum DictationSoundCue: Equatable, Sendable { case start, stop, failure }

typealias DictationSchedule = (_ delay: TimeInterval, _ action: @escaping @MainActor () -> Void) -> () -> Void

enum DictationWhisperModelResidency: Equatable {
    case keep, load, release
    static func change(from previous: String?, to next: String?, isLaunch: Bool) -> Self {
        guard next != previous else { return .keep }
        guard next != nil else { return .release }
        return isLaunch ? .keep : .load
    }
}

@MainActor
final class DictationSession {
    /// Bound at the start of recording, before transcription or correction
    /// can give another app time to take focus.
    struct InsertionTarget {
        let name: String?
        let isCurrent: @MainActor () -> Bool
        let insert: @MainActor (String) async throws -> Void
    }

    struct Environment {
        var makeRecorder: @MainActor () -> DictationAudioRecording?
        var makeEngine: @MainActor (DictationEngineKind, DictationPreferences) -> DictationEngine?
        var makeCorrector: @MainActor () -> DictationTextCorrector?
        var captureTarget: @MainActor () -> InsertionTarget?
        var microphoneAuthorization: @MainActor () -> DictationAuthorization
        var requestMicrophone: @MainActor () -> Void
        var isAccessibilityTrusted: @MainActor () -> Bool
        var requestAccessibility: @MainActor () -> Void
        var isSecureInputActive: @MainActor () -> Bool
        var showPhase: @MainActor (DictationPhase) -> Void
        var showInputLevel: @MainActor (Float) -> Void
        var playSound: @MainActor (DictationSoundCue) -> Void
        var schedule: DictationSchedule
        var setEscapeArmed: @MainActor (Bool) -> Void
        /// Live (partial) transcript shown above the HUD; nil hides it.
        var showLiveTranscript: @MainActor (String?) -> Void = { _ in }
        /// The microphone is open and the speech model is loaded: what's said now is heard.
        var showRecordingReady: @MainActor () -> Void = {}
    }

    static let errorDisplayDuration: TimeInterval = 2.5
    static let silenceLevel: Float = 0.000_5
    /// At most about 12 live transcript updates a second.
    static let liveTranscriptInterval: TimeInterval = 1.0 / 12

    private struct CorrectorKey: Equatable {
        let kind: DictationCorrectorKind, modelID: String?, cloudProvider: CloudAIProvider?
        init(_ p: DictationPreferences) {
            kind = p.corrector
            modelID = p.corrector == .local ? p.correctorModelID : (p.corrector == .cloud ? p.cloudCorrectorModel : nil)
            cloudProvider = p.corrector == .cloud ? p.cloudCorrectorProvider : nil
        }
    }

    private struct EngineKey: Equatable {
        let kind: DictationEngineKind, modelID: String?, cloudProvider: CloudAIProvider?
        init(_ p: DictationPreferences) {
            kind = p.engine
            modelID = p.engine == .whisper ? p.whisperModelID : (p.engine == .cloud ? p.cloudSpeechModel : nil)
            cloudProvider = p.engine == .cloud ? p.cloudSpeechProvider : nil
        }
    }

    private let env: Environment
    private(set) var preferences: DictationPreferences
    private var interpreter: DictationTriggerInterpreter
    private(set) var phase: DictationPhase = .idle
    var onPhaseChange: ((DictationPhase) -> Void)?

    private var engine: DictationEngine?, engineKey: EngineKey?
    private var corrector: DictationTextCorrector?, madeCorrector = false
    /// The corrector kind and local model the cached corrector was made for.
    private var correctorKey: CorrectorKey?
    private var generation = 0
    private var recorder: DictationAudioRecording?, activeEngine: DictationEngine?, target: InsertionTarget?
    private var microphoneTask: Task<Bool, Never>?, engineTask: Task<Bool, Never>?, pipelineTask: Task<Void, Never>?
    private var escapeArmed = false
    private var cancelErrorHide: (() -> Void)?, cancelIdleUnload: (() -> Void)?
    private var liveTranscription: DictationLiveTranscription?, pendingLiveText: String?, cancelLiveFlush: (() -> Void)?

    init(preferences: DictationPreferences, environment: Environment) {
        self.preferences = preferences; self.env = environment
        interpreter = DictationTriggerInterpreter(activationMode: preferences.activationMode)
    }

    var isRecording: Bool { if case .recording = phase { return true }; return false }
    var hasEngine: Bool { engine != nil }

    func apply(_ preferences: DictationPreferences) {
        self.preferences = preferences
        interpreter.activationMode = preferences.activationMode
        if !preferences.correctionEnabled || correctorKey.map({ $0 != CorrectorKey(preferences) }) == true, !phase.isBusy {
            corrector = nil; madeCorrector = false; correctorKey = nil
        }
        if let engineKey, engineKey != EngineKey(preferences) {
            if phase.isBusy { cancel() }
            engine?.unload(); engine = nil; self.engineKey = nil
            cancelIdleUnload?(); cancelIdleUnload = nil
        }
    }

    func handle(_ event: DictationTriggerEvent) {
        switch interpreter.handle(event, canStart: !phase.isBusy) {
        case .none: if event == .escape, phase == .transcribing || phase == .correcting { cancel() }
        case .start(let mode): begin(mode)
        case .stop: finishRecording()
        case .cancel: cancel()
        }
    }

    func cancel() {
        guard phase.isBusy else { return }
        endActiveDictation(); setPhase(.idle); scheduleIdleUnload()
    }

    func shortcutWasSuspended() {
        interpreter.releaseKey()
        cancel()
    }

    func shutDown() {
        if phase != .idle { endActiveDictation() }
        cancelErrorHide?(); cancelErrorHide = nil; cancelIdleUnload?(); cancelIdleUnload = nil
        engine?.unload(); engine = nil; engineKey = nil; corrector = nil; madeCorrector = false; correctorKey = nil
        interpreter.releaseKey()
        if phase != .idle { setPhase(.idle) }
    }

    private func begin(_ mode: DictationRecordingMode) {
        cancelErrorHide?(); cancelErrorHide = nil
        if env.isSecureInputActive() { return refuseStart(.secureInputActive) }
        if !env.isAccessibilityTrusted() { env.requestAccessibility(); return refuseStart(.accessibilityPermissionDenied) }
        switch env.microphoneAuthorization() {
        case .granted: break
        case .denied: return refuseStart(.microphonePermissionDenied)
        case .undetermined:
            env.requestMicrophone(); interpreter.reset(); if phase != .idle { setPhase(.idle) }; return
        }
        guard let engine = currentEngine() else { return refuseStart(.engineUnavailable) }
        if let err = Self.startRefusal(for: engine.knownAvailability()) {
            refuseStart(err); Task { _ = await engine.availability() }; return
        }
        guard let destination = env.captureTarget() else { return refuseStart(.insertionFailed) }
        guard let recorder = env.makeRecorder() else { return refuseStart(.noInputDevice) }

        cancelIdleUnload?(); cancelIdleUnload = nil
        generation += 1; let id = generation
        self.recorder = recorder; activeEngine = engine; target = destination
        setPhase(.recording(mode))
        if preferences.soundTheme != .none { env.playSound(.start) }
        armEscape(true)
        startLiveTranscription(engine, recorder: recorder, generation: id)
        let microphone = Task { [weak self] in await self?.openMicrophone(recorder, generation: id) ?? false }
        let prepared = Task { [weak self] in await self?.prepareEngine(engine, generation: id) ?? false }
        microphoneTask = microphone; engineTask = prepared
        Task { [weak self] in
            guard await microphone.value, await prepared.value, let self, self.generation == id, self.isRecording else { return }
            self.env.showRecordingReady()
        }
        if preferences.correctionEnabled, let c = currentCorrector(), c.availability().isAvailable {
            c.prewarm(language: preferences.language, appName: target?.name)
        }
    }

    private func refuseStart(_ error: DictationError) { interpreter.reset(); fail(error) }

    private func openMicrophone(_ recorder: DictationAudioRecording, generation id: Int) async -> Bool {
        let onLevel: @Sendable (Float) -> Void = { [weak self] level in
            if Thread.isMainThread { MainActor.assumeIsolated { self?.inputLevelChanged(level, generation: id) } }
            else { Task { @MainActor in self?.inputLevelChanged(level, generation: id) } }
        }
        let onEnded: @Sendable () -> Void = { [weak self] in Task { @MainActor in self?.recorderEndedOnItsOwn(generation: id) } }
        do { try await recorder.start(levelHandler: onLevel, endedHandler: onEnded) }
        catch { if generation == id { fail(Self.dictationError(from: error)) }; return false }
        guard generation == id else { recorder.cancel(); return false }
        return true
    }

    private func prepareEngine(_ engine: DictationEngine, generation id: Int) async -> Bool {
        if let err = Self.error(for: await engine.availability()) { if generation == id { fail(err) }; return false }
        guard generation == id else { return false }
        do { try await engine.prepare() }
        catch { if generation == id { fail(Self.dictationError(from: error)) }; return false }
        return generation == id
    }

    private func recorderEndedOnItsOwn(generation id: Int) {
        guard generation == id, isRecording else { return }
        interpreter.reset(); finishRecording()
    }

    private func startLiveTranscription(_ engine: DictationEngine, recorder: DictationAudioRecording, generation id: Int) {
        guard preferences.liveTranscriptionEnabled,
              let live = engine.startLiveTranscription(language: preferences.language, onText: { [weak self] text in
                  DispatchQueue.main.async { MainActor.assumeIsolated { self?.liveTextArrived(text, generation: id) } }
              }) else { return }
        liveTranscription = live
        recorder.setChunkHandler(live.append)
    }

    /// Coalesces partials so the HUD gets the latest one at most every `liveTranscriptInterval`.
    private func liveTextArrived(_ text: String, generation id: Int) {
        guard generation == id, isRecording, liveTranscription != nil else { return }
        pendingLiveText = text
        guard cancelLiveFlush == nil else { return }
        cancelLiveFlush = env.schedule(Self.liveTranscriptInterval) { [weak self] in
            guard let self, self.generation == id else { return }
            self.cancelLiveFlush = nil
            guard let text = self.pendingLiveText else { return }
            self.pendingLiveText = nil
            self.env.showLiveTranscript(DictationVocabulary.apply(self.preferences.vocabulary, to: text))
        }
    }

    private func stopLiveTranscription() {
        guard let live = liveTranscription else { return }
        recorder?.setChunkHandler(nil)
        live.stop(); liveTranscription = nil; pendingLiveText = nil
        cancelLiveFlush?(); cancelLiveFlush = nil
        env.showLiveTranscript(nil)
    }

    private func inputLevelChanged(_ level: Float, generation id: Int) {
        guard generation == id, isRecording else { return }
        env.showInputLevel(min(max(level, 0), 1))
    }

    private func finishRecording() {
        guard isRecording, let recorder, let engine = activeEngine else { return }
        stopLiveTranscription()
        if preferences.soundTheme != .none { env.playSound(.stop) }
        setPhase(.transcribing)
        let id = generation, mic = microphoneTask, ready = engineTask
        let langs = preferences.languages, corrects = preferences.correctionEnabled, app = target?.name
        pipelineTask = Task { [weak self] in
            await self?.process(recorder: recorder, engine: engine, mic: mic, ready: ready,
                                languages: langs, corrects: corrects, appName: app, generation: id)
        }
    }

    private func process(recorder: DictationAudioRecording, engine: DictationEngine,
                         mic: Task<Bool, Never>?, ready: Task<Bool, Never>?,
                         languages: [DictationLanguage], corrects: Bool, appName: String?, generation id: Int) async {
        guard await mic?.value ?? false, generation == id else { return }
        do {
            let audio = try await recorder.stop()
            guard generation == id else { return }
            self.recorder = nil
            guard audio.hasAudio else { throw DictationError.cancelled }
            if audio.rootMeanSquare < Self.silenceLevel { throw DictationError.nothingRecognized }
            guard await ready?.value ?? false, generation == id else { return }
            // `language` is the one actually used, which the corrector gets.
            let (raw, language) = try await engine.transcribe(audio, languages: languages)
            var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard generation == id else { return }
            if text.isEmpty { throw DictationError.nothingRecognized }
            // Custom dictionary before correction (the model sees the right spellings) and after it.
            text = DictationVocabulary.apply(preferences.vocabulary, to: text)

            if corrects, let c = currentCorrector(), c.availability().isAvailable {
                setPhase(.correcting)
                if let fixed = try? await c.correct(text, language: language, appName: appName) {
                    guard generation == id else { return }
                    let trimmed = fixed.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { text = DictationVocabulary.apply(preferences.vocabulary, to: trimmed) }
                } else if generation != id { return }
            }

            guard !env.isSecureInputActive() else { throw DictationError.secureInputActive }
            guard env.isAccessibilityTrusted() else { throw DictationError.accessibilityPermissionDenied }
            guard let target, target.isCurrent() else { throw DictationError.insertionFailed }
            setPhase(.inserting); armEscape(false)
            try await target.insert(text)
            guard generation == id else { return }
            endActiveDictation(); setPhase(.idle); scheduleIdleUnload()
        } catch {
            if generation == id { fail(Self.dictationError(from: error)) }
        }
    }

    private func endActiveDictation() {
        generation += 1
        microphoneTask?.cancel(); microphoneTask = nil; engineTask?.cancel(); engineTask = nil
        pipelineTask?.cancel(); pipelineTask = nil; recorder?.cancel(); recorder = nil
        activeEngine = nil; target = nil; stopLiveTranscription()
        armEscape(false); interpreter.reset()
    }

    private func fail(_ error: DictationError) {
        endActiveDictation(); scheduleIdleUnload()
        guard error != .cancelled else { setPhase(.idle); return }
        setPhase(.failed(error))
        if preferences.soundTheme != .none { env.playSound(.failure) }
        cancelErrorHide?()
        cancelErrorHide = env.schedule(Self.errorDisplayDuration) { [weak self] in
            guard let self else { return }
            self.cancelErrorHide = nil
            if self.phase == .failed(error) { self.setPhase(.idle) }
        }
    }

    private func currentEngine() -> DictationEngine? {
        let key = EngineKey(preferences)
        if let engine, engineKey == key { return engine }
        engine?.unload()
        engine = env.makeEngine(preferences.engine, preferences)
        engineKey = engine == nil ? nil : key
        return engine
    }

    /// Made again when the Language model setting names another corrector or local model.
    private func currentCorrector() -> DictationTextCorrector? {
        let key = CorrectorKey(preferences)
        if !madeCorrector || correctorKey != key { corrector = env.makeCorrector(); madeCorrector = true; correctorKey = key }
        return corrector
    }

    private func scheduleIdleUnload() {
        cancelIdleUnload?(); cancelIdleUnload = nil
        guard engine != nil else { return }
        cancelIdleUnload = env.schedule(preferences.speechKeepLoaded.seconds) { [weak self] in
            guard let self else { return }
            self.cancelIdleUnload = nil
            if !self.phase.isBusy { self.engine?.unload() }
        }
    }

    private func setPhase(_ newPhase: DictationPhase) { phase = newPhase; env.showPhase(newPhase); onPhaseChange?(newPhase) }
    private func armEscape(_ armed: Bool) { guard escapeArmed != armed else { return }; escapeArmed = armed; env.setEscapeArmed(armed) }

    static func error(for availability: DictationEngineAvailability) -> DictationError? {
        switch availability {
        case .available: return nil
        case .needsInstall: return .speechModelNotInstalled
        case .installing: return .engineUnavailable
        case .unsupported(.noModelSelected): return .noModelSelected
        case .unsupported(.modelMissing): return .modelMissing
        case .unsupported(.cloudNotConfigured): return .cloudNotConfigured
        case .unsupported: return .engineUnavailable
        }
    }

    static func startRefusal(for known: DictationEngineAvailability?) -> DictationError? {
        switch known {
        case .needsInstall?, .unsupported?: return known.flatMap(error(for:))
        default: return nil
        }
    }

    static func dictationError(from error: Error) -> DictationError {
        if let e = error as? DictationError { return e }
        return error is CancellationError ? .cancelled : .underlying(String(describing: error))
    }
}

// MARK: - HUD content & level history

struct DictationHUDContent: Equatable {
    enum Indicator: Equatable { case level, progress, none }
    enum Tone: Equatable { case recording, working, failure }
    let symbolName: String, title: String, detail: String?, indicator: Indicator, tone: Tone

    static func make(for phase: DictationPhase, strings: DictationControlStrings) -> Self? {
        switch phase {
        case .idle, .failed(.cancelled): return nil
        case .recording(let mode):
            let finish = mode == .hold ? strings.hudReleaseToFinish : strings.hudPressAgainToFinish
            let detail = [finish, strings.hudEscapeToCancel].joined(separator: " · ")
            return Self(symbolName: "mic.fill", title: strings.hudListening, detail: detail, indicator: .level, tone: .recording)
        case .transcribing:
            return Self(symbolName: "waveform", title: strings.hudTranscribing, detail: strings.hudEscapeToCancel, indicator: .progress, tone: .working)
        case .correcting:
            return Self(symbolName: "wand.and.stars", title: strings.hudCorrecting, detail: strings.hudEscapeToCancel, indicator: .progress, tone: .working)
        case .inserting:
            return Self(symbolName: "keyboard", title: strings.hudInserting, detail: nil, indicator: .progress, tone: .working)
        case .failed(let error):
            return Self(symbolName: "exclamationmark.triangle.fill", title: strings.message(for: error), detail: nil, indicator: .none, tone: .failure)
        }
    }
}

extension DictationControlStrings {
    func message(for error: DictationError) -> String {
        switch error {
        case .microphonePermissionDenied: return errorMicrophoneDenied
        case .speechPermissionDenied: return errorSpeechDenied
        case .accessibilityPermissionDenied: return errorAccessibilityDenied
        case .noInputDevice: return errorNoInputDevice
        case .noModelSelected: return errorNoModelSelected
        case .modelMissing: return errorModelMissing
        case .speechModelNotInstalled: return errorSpeechModelNotInstalled
        case .engineUnavailable: return errorEngineUnavailable
        case .nothingRecognized: return errorNothingRecognized
        case .secureInputActive: return errorSecureInput
        case .insertionFailed: return errorInsertionFailed
        case .cloudNotConfigured: return errorCloudNotConfigured
        case .cloudAuthenticationFailed: return errorCloudAuthenticationFailed
        case .cloudRateLimited: return errorCloudRateLimited
        case .cloudRequestFailed: return errorCloudRequestFailed
        case .cancelled, .underlying: return errorGeneric
        }
    }
}

struct DictationLevelHistory: Equatable {
    static let barCount = 9
    private(set) var bars: [Float]
    init(count: Int = DictationLevelHistory.barCount) { bars = Array(repeating: 0, count: max(count, 1)) }
    mutating func append(_ level: Float) { bars.removeFirst(); bars.append(level.isFinite ? min(max(level, 0), 1) : 0) }
    mutating func reset() { bars = Array(repeating: 0, count: bars.count) }
}
