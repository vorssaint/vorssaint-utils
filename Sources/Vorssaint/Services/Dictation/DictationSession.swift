// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

// MARK: - Trigger interpreter

enum DictationTriggerEvent: Equatable, Sendable { case keyDown(at: TimeInterval), keyUp(at: TimeInterval), escape, tick(at: TimeInterval) }
enum DictationTriggerAction: Equatable, Sendable { case none, start(DictationRecordingMode), resolve(DictationRecordingMode), stop, cancel }

struct DictationTriggerInterpreter: Equatable, Sendable {
    var activationMode: DictationActivationMode
    var holdThreshold: TimeInterval
    var minimumHoldDuration: TimeInterval
    private(set) var recording: DictationRecordingMode?
    private(set) var isKeyDown = false
    private var pressedAt: TimeInterval = 0

    init(activationMode: DictationActivationMode, holdThreshold: TimeInterval = DictationActivationMode.holdThreshold,
         minimumHoldDuration: TimeInterval = DictationAudio.minimumDuration) {
        self.activationMode = activationMode; self.holdThreshold = holdThreshold; self.minimumHoldDuration = minimumHoldDuration
    }

    var isRecording: Bool { recording != nil }

    mutating func handle(_ event: DictationTriggerEvent, canStart: Bool = true) -> DictationTriggerAction {
        switch event {
        case .keyDown(let time):
            guard !isKeyDown else { return .none }
            isKeyDown = true
            guard recording != nil else {
                guard canStart else { return .none }
                pressedAt = time
                let mode: DictationRecordingMode = switch activationMode { case .holdOrTap: .pending; case .holdOnly: .hold; case .tapOnly: .toggle }
                recording = mode
                return .start(mode)
            }
            recording = nil; return .stop
        case .keyUp(let time):
            guard isKeyDown else { return .none }
            isKeyDown = false
            guard let current = recording else { return .none }
            let held = time - pressedAt
            switch current {
            case .pending:
                if held >= holdThreshold { recording = nil; return .stop }
                recording = .toggle; return .resolve(.toggle)
            case .hold:
                recording = nil
                return activationMode == .holdOnly && held < minimumHoldDuration ? .cancel : .stop
            case .toggle: return .none
            }
        case .tick(let time):
            guard recording == .pending, isKeyDown, time - pressedAt >= holdThreshold else { return .none }
            recording = .hold; return .resolve(.hold)
        case .escape:
            guard recording != nil else { return .none }
            recording = nil; return .cancel
        }
    }

    mutating func reset() { recording = nil }
    mutating func releaseKey() { recording = nil; isKeyDown = false }
}

// MARK: - Session dependencies & state machine

protocol DictationAudioRecording: AnyObject {
    func start(maxDuration: TimeInterval, levelHandler: @escaping @Sendable (Float) -> Void,
               endedHandler: @escaping @Sendable () -> Void) async throws
    func stop() async throws -> DictationAudio
    func cancel()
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
    struct Environment {
        var makeRecorder: @MainActor () -> DictationAudioRecording?
        var makeEngine: @MainActor (DictationEngineKind, DictationPreferences) -> DictationEngine?
        var makeCorrector: @MainActor () -> DictationTextCorrector?
        var insertText: @MainActor (String) async throws -> Void
        var microphoneAuthorization: @MainActor () -> DictationAuthorization
        var requestMicrophone: @MainActor () -> Void
        var isAccessibilityTrusted: @MainActor () -> Bool
        var requestAccessibility: @MainActor () -> Void
        var isSecureInputActive: @MainActor () -> Bool
        var showPhase: @MainActor (DictationPhase) -> Void
        var showInputLevel: @MainActor (Float) -> Void
        var playSound: @MainActor (DictationSoundCue) -> Void
        var now: @MainActor () -> TimeInterval
        var schedule: DictationSchedule
        var setEscapeArmed: @MainActor (Bool) -> Void
        var frontmostAppName: @MainActor () -> String? = { nil }
    }

    static let errorDisplayDuration: TimeInterval = 2.5
    static let engineIdleUnloadDelay: TimeInterval = 5 * 60
    static let silenceLevel: Float = 0.000_5

    private struct EngineKey: Equatable {
        let kind: DictationEngineKind, modelID: String?
        init(_ p: DictationPreferences) { kind = p.engine; modelID = p.engine == .whisper ? p.whisperModelID : nil }
    }

    private let env: Environment
    private(set) var preferences: DictationPreferences
    private var interpreter: DictationTriggerInterpreter
    private(set) var phase: DictationPhase = .idle
    var onPhaseChange: ((DictationPhase) -> Void)?

    private var engine: DictationEngine?, engineKey: EngineKey?
    private var corrector: DictationTextCorrector?, madeCorrector = false
    private var generation = 0
    private var recorder: DictationAudioRecording?, activeEngine: DictationEngine?, targetAppName: String?
    private var microphoneTask: Task<Bool, Never>?, engineTask: Task<Bool, Never>?, pipelineTask: Task<Void, Never>?
    private var escapeArmed = false
    private var cancelHoldTick: (() -> Void)?, cancelTimeLimit: (() -> Void)?
    private var cancelErrorHide: (() -> Void)?, cancelIdleUnload: (() -> Void)?

    init(preferences: DictationPreferences, environment: Environment) {
        self.preferences = preferences; self.env = environment
        interpreter = DictationTriggerInterpreter(activationMode: preferences.activationMode)
    }

    var isRecording: Bool { if case .recording = phase { return true }; return false }
    var hasEngine: Bool { engine != nil }

    func apply(_ preferences: DictationPreferences) {
        self.preferences = preferences
        interpreter.activationMode = preferences.activationMode
        if !preferences.correctionEnabled, !phase.isBusy { corrector = nil; madeCorrector = false }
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
        case .resolve(let mode):
            guard isRecording else { return }
            if mode != .pending { cancelHoldTick?(); cancelHoldTick = nil }
            setPhase(.recording(mode))
        case .stop: finishRecording()
        case .cancel: cancel()
        }
    }

    func cancel() {
        guard phase.isBusy else { return }
        endActiveDictation(); setPhase(.idle); scheduleIdleUnload()
    }

    func shortcutWasSuspended() { interpreter.releaseKey(); if isRecording { cancel() } }

    func shutDown() {
        if phase != .idle { endActiveDictation() }
        cancelErrorHide?(); cancelErrorHide = nil; cancelIdleUnload?(); cancelIdleUnload = nil
        engine?.unload(); engine = nil; engineKey = nil; corrector = nil; madeCorrector = false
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
        guard let recorder = env.makeRecorder() else { return refuseStart(.noInputDevice) }

        cancelIdleUnload?(); cancelIdleUnload = nil
        generation += 1; let id = generation
        self.recorder = recorder; activeEngine = engine; targetAppName = env.frontmostAppName()
        setPhase(.recording(mode))
        if preferences.playsSounds { env.playSound(.start) }
        armEscape(true)
        cancelTimeLimit = env.schedule(preferences.maxRecordingDuration) { [weak self] in
            guard let self, self.generation == id else { return }
            self.cancelTimeLimit = nil; self.recorderEndedOnItsOwn(generation: id)
        }
        if mode == .pending {
            cancelHoldTick = env.schedule(interpreter.holdThreshold) { [weak self] in
                guard let self, self.generation == id else { return }
                self.cancelHoldTick = nil; self.handle(.tick(at: self.env.now()))
            }
        }
        microphoneTask = Task { [weak self] in await self?.openMicrophone(recorder, generation: id) ?? false }
        engineTask = Task { [weak self] in await self?.prepareEngine(engine, generation: id) ?? false }
        if preferences.correctionEnabled, let c = currentCorrector(), c.availability().isAvailable {
            c.prewarm(language: preferences.language, appName: targetAppName)
        }
    }

    private func refuseStart(_ error: DictationError) { interpreter.reset(); fail(error) }

    private func openMicrophone(_ recorder: DictationAudioRecording, generation id: Int) async -> Bool {
        let onLevel: @Sendable (Float) -> Void = { [weak self] level in
            if Thread.isMainThread { MainActor.assumeIsolated { self?.inputLevelChanged(level, generation: id) } }
            else { Task { @MainActor in self?.inputLevelChanged(level, generation: id) } }
        }
        let onEnded: @Sendable () -> Void = { [weak self] in Task { @MainActor in self?.recorderEndedOnItsOwn(generation: id) } }
        do { try await recorder.start(maxDuration: preferences.maxRecordingDuration, levelHandler: onLevel, endedHandler: onEnded) }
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

    private func inputLevelChanged(_ level: Float, generation id: Int) {
        guard generation == id, isRecording else { return }
        env.showInputLevel(min(max(level, 0), 1))
    }

    private func finishRecording() {
        guard isRecording, let recorder, let engine = activeEngine else { return }
        cancelHoldTick?(); cancelHoldTick = nil; cancelTimeLimit?(); cancelTimeLimit = nil
        if preferences.playsSounds { env.playSound(.stop) }
        setPhase(.transcribing)
        let id = generation, mic = microphoneTask, ready = engineTask
        let lang = preferences.language, corrects = preferences.correctionEnabled, app = targetAppName
        pipelineTask = Task { [weak self] in
            await self?.process(recorder: recorder, engine: engine, mic: mic, ready: ready,
                                language: lang, corrects: corrects, appName: app, generation: id)
        }
    }

    private func process(recorder: DictationAudioRecording, engine: DictationEngine,
                         mic: Task<Bool, Never>?, ready: Task<Bool, Never>?,
                         language: DictationLanguage, corrects: Bool, appName: String?, generation id: Int) async {
        guard await mic?.value ?? false, generation == id else { return }
        do {
            let audio = try await recorder.stop()
            guard generation == id else { return }
            self.recorder = nil
            if audio.isTooShort { throw DictationError.audioTooShort }
            if audio.rootMeanSquare < Self.silenceLevel { throw DictationError.nothingRecognized }
            guard await ready?.value ?? false, generation == id else { return }
            var text = try await engine.transcribe(audio, language: language).trimmingCharacters(in: .whitespacesAndNewlines)
            guard generation == id else { return }
            if text.isEmpty { throw DictationError.nothingRecognized }

            if corrects, let c = currentCorrector(), c.availability().isAvailable {
                setPhase(.correcting)
                if let fixed = try? await c.correct(text, language: language, appName: appName) {
                    guard generation == id else { return }
                    let trimmed = fixed.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { text = trimmed }
                } else if generation != id { return }
            }

            setPhase(.inserting); armEscape(false)
            try await env.insertText(text)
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
        activeEngine = nil; targetAppName = nil
        cancelHoldTick?(); cancelHoldTick = nil; cancelTimeLimit?(); cancelTimeLimit = nil
        armEscape(false); interpreter.reset()
    }

    private func fail(_ error: DictationError) {
        endActiveDictation(); scheduleIdleUnload()
        guard error != .cancelled else { setPhase(.idle); return }
        setPhase(.failed(error))
        if preferences.playsSounds { env.playSound(.failure) }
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

    private func currentCorrector() -> DictationTextCorrector? {
        if !madeCorrector { corrector = env.makeCorrector(); madeCorrector = true }
        return corrector
    }

    private func scheduleIdleUnload() {
        cancelIdleUnload?(); cancelIdleUnload = nil
        guard engine != nil else { return }
        cancelIdleUnload = env.schedule(Self.engineIdleUnloadDelay) { [weak self] in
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
            let finish: String? = switch mode {
            case .pending: nil; case .hold: strings.hudReleaseToFinish; case .toggle: strings.hudPressAgainToFinish
            }
            let detail = [finish, strings.hudEscapeToCancel].compactMap { $0 }.joined(separator: " · ")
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
        case .audioTooShort: return errorAudioTooShort
        case .nothingRecognized: return errorNothingRecognized
        case .secureInputActive: return errorSecureInput
        case .insertionFailed: return errorInsertionFailed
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
