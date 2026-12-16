// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import Combine
import Foundation

enum DictationTranscriptionTestPhase: Equatable, Sendable {
    case idle
    case starting
    case recording
    case transcribing
    case result(String)
    case failed(DictationError)
}

/// Records a sentence and transcribes it with the currently selected speech recognition engine.
/// Language model cleanup is intentionally skipped so the user sees raw recognition output
/// (plus custom dictionary terms). Never triggers the global Dictation HUD or pastes text.
@MainActor
final class DictationTranscriptionTester: ObservableObject {
    static let recordingTickInterval: TimeInterval = 0.1

    struct Environment {
        var loadPreferences: @MainActor () -> DictationPreferences
        var makeRecorder: @MainActor () -> DictationAudioRecording?
        var makeEngine: @MainActor (DictationEngineKind) -> DictationEngine?
        var now: @MainActor () -> TimeInterval
        var scheduleRepeating: @MainActor (_ interval: TimeInterval, _ action: @escaping @MainActor () -> Void) -> () -> Void
        var onMicrophonePermissionDenied: @MainActor () -> Void = {}
        var onSpeechPermissionDenied: @MainActor () -> Void = {}

        static func live(
            makeEngine: @escaping @MainActor (DictationEngineKind) -> DictationEngine?,
            requestMicrophone: @escaping @Sendable (@escaping @Sendable (Bool) -> Void) -> Void = {
                AVCaptureDevice.requestAccess(for: .audio, completionHandler: $0)
            },
            onMicrophonePermissionDenied: @escaping @MainActor () -> Void = {},
            onSpeechPermissionDenied: @escaping @MainActor () -> Void = {}
        ) -> Self {
            Environment(
                loadPreferences: { DictationPreferences.load() },
                makeRecorder: {
                    guard DictationAudioRecorder.hasInputDevice() else { return nil }
                    return DictationAudioRecorder(requestMicrophone: requestMicrophone)
                },
                makeEngine: makeEngine,
                now: { ProcessInfo.processInfo.systemUptime },
                scheduleRepeating: { interval, action in
                    let timer = Timer(timeInterval: interval, repeats: true) { _ in
                        MainActor.assumeIsolated { action() }
                    }
                    RunLoop.main.add(timer, forMode: .common)
                    return { timer.invalidate() }
                },
                onMicrophonePermissionDenied: onMicrophonePermissionDenied,
                onSpeechPermissionDenied: onSpeechPermissionDenied
            )
        }
    }

    @Published private(set) var phase: DictationTranscriptionTestPhase = .idle
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var inputLevel: Float = 0
    @Published private(set) var waveform = DictationTestWaveformHistory()
    @Published private(set) var liveTranscript: String?

    private let env: Environment
    private var generation = 0
    private var activeRecorder: DictationAudioRecording?
    private var activeEngine: DictationEngine?
    private var activePreferences: DictationPreferences?
    private var liveTranscription: DictationLiveTranscription?
    private var startTask: Task<Void, Never>?
    private var prepareTask: Task<Bool, Never>?
    private var transcribeTask: Task<Void, Never>?
    private var recordingStartedAt: TimeInterval = 0
    private var cancelRecordingTimer: (() -> Void)?

    init(environment: Environment) {
        self.env = environment
    }

    func start() {
        reset()
        let prefs = env.loadPreferences()
        guard let engine = env.makeEngine(prefs.engine) else {
            phase = .failed(.engineUnavailable)
            return
        }
        if let err = DictationSession.startRefusal(for: engine.knownAvailability()) {
            phase = .failed(err)
            Task { _ = await engine.availability() }
            return
        }
        guard let recorder = env.makeRecorder() else {
            phase = .failed(.noInputDevice)
            return
        }

        generation += 1
        let id = generation
        activeRecorder = recorder
        activeEngine = engine
        activePreferences = prefs
        phase = .starting

        startTask = Task { [weak self] in
            await self?.beginCapture(recorder: recorder, engine: engine, preferences: prefs, generation: id)
        }
    }

    func stop() {
        guard phase == .recording,
              let recorder = activeRecorder,
              let engine = activeEngine,
              let prefs = activePreferences else { return }
        cancelRecordingTimer?()
        cancelRecordingTimer = nil
        stopLiveTranscription()
        inputLevel = 0
        phase = .transcribing

        let id = generation
        let prep = prepareTask
        transcribeTask = Task { [weak self] in
            await self?.transcribe(recorder: recorder, engine: engine, prepareTask: prep, preferences: prefs, generation: id)
        }
    }

    func cancel() {
        reset()
    }

    func reset() {
        generation += 1
        tearDownResources()
        phase = .idle
    }

    // MARK: - Private

    private func beginCapture(
        recorder: DictationAudioRecording,
        engine: DictationEngine,
        preferences: DictationPreferences,
        generation id: Int
    ) async {
        let availability = await engine.availability()
        guard generation == id else { return }
        if let err = DictationSession.error(for: availability) {
            fail(err)
            return
        }

        prepareTask = Task { [weak self] in
            do {
                try await engine.prepare()
                return true
            } catch {
                await MainActor.run {
                    guard let self, self.generation == id else { return }
                    let err = DictationSession.dictationError(from: error)
                    if err == .speechPermissionDenied { self.env.onSpeechPermissionDenied() }
                    if err == .cancelled { self.reset() } else { self.fail(err) }
                }
                return false
            }
        }

        let onLevel: @Sendable (Float) -> Void = { [weak self] level in
            if Thread.isMainThread {
                MainActor.assumeIsolated { self?.levelChanged(level, generation: id) }
            } else {
                Task { @MainActor in self?.levelChanged(level, generation: id) }
            }
        }
        let onEnded: @Sendable () -> Void = { [weak self] in
            Task { @MainActor in
                guard let self, self.generation == id, self.phase == .recording else { return }
                self.stop()
            }
        }

        if preferences.liveTranscriptionEnabled,
           let live = engine.startLiveTranscription(language: preferences.language, onText: { [weak self] text in
               DispatchQueue.main.async {
                   MainActor.assumeIsolated { self?.liveTextArrived(text, generation: id) }
               }
           }) {
            liveTranscription = live
            recorder.setChunkHandler(live.append)
        }

        do {
            try await recorder.start(levelHandler: onLevel, endedHandler: onEnded)
        } catch {
            guard generation == id else { return }
            let err = DictationSession.dictationError(from: error)
            if err == .microphonePermissionDenied { env.onMicrophonePermissionDenied() }
            if err == .cancelled { reset() } else { fail(err) }
            return
        }
        guard generation == id else {
            recorder.cancel()
            return
        }

        recordingStartedAt = env.now()
        elapsed = 0
        waveform.reset()
        liveTranscript = nil
        phase = .recording
        cancelRecordingTimer?()
        cancelRecordingTimer = env.scheduleRepeating(Self.recordingTickInterval) { [weak self] in
            guard let self, self.generation == id, self.phase == .recording else { return }
            self.elapsed = max(0, self.env.now() - self.recordingStartedAt)
        }
    }

    private func levelChanged(_ level: Float, generation id: Int) {
        guard generation == id, phase == .recording else { return }
        let clamped = level.isFinite ? min(max(level, 0), 1) : 0
        inputLevel = clamped
        waveform.append(clamped)
    }

    private func liveTextArrived(_ text: String, generation id: Int) {
        guard generation == id, phase == .recording, liveTranscription != nil else { return }
        let vocab = activePreferences?.vocabulary ?? []
        let applied = DictationVocabulary.apply(vocab, to: text).trimmingCharacters(in: .whitespacesAndNewlines)
        liveTranscript = applied.isEmpty ? nil : applied
    }

    private func stopLiveTranscription() {
        guard let live = liveTranscription else { return }
        activeRecorder?.setChunkHandler(nil)
        live.stop()
        liveTranscription = nil
    }

    private func transcribe(
        recorder: DictationAudioRecording,
        engine: DictationEngine,
        prepareTask: Task<Bool, Never>?,
        preferences: DictationPreferences,
        generation id: Int
    ) async {
        do {
            let audio = try await recorder.stop()
            guard generation == id else { return }
            activeRecorder = nil
            if audio.isTooShort { throw DictationError.audioTooShort }
            if audio.rootMeanSquare < DictationSession.silenceLevel {
                finish(withResult: "")
                return
            }
            if let prepareTask {
                let prepared = await prepareTask.value
                guard prepared, generation == id else { return }
            }
            let (raw, _) = try await engine.transcribe(audio, languages: preferences.languages)
            guard generation == id else { return }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                finish(withResult: "")
                return
            }
            let applied = DictationVocabulary.apply(preferences.vocabulary, to: trimmed)
            finish(withResult: applied)
        } catch {
            guard generation == id else { return }
            let err = DictationSession.dictationError(from: error)
            switch err {
            case .cancelled:
                reset()
            case .nothingRecognized:
                finish(withResult: "")
            case .speechPermissionDenied:
                env.onSpeechPermissionDenied()
                fail(err)
            default:
                fail(err)
            }
        }
    }

    private func finish(withResult text: String) {
        generation += 1
        tearDownResources()
        phase = .result(text)
    }

    private func fail(_ error: DictationError) {
        generation += 1
        tearDownResources()
        phase = .failed(error)
    }

    private func tearDownResources() {
        startTask?.cancel()
        startTask = nil
        prepareTask?.cancel()
        prepareTask = nil
        transcribeTask?.cancel()
        transcribeTask = nil
        cancelRecordingTimer?()
        cancelRecordingTimer = nil
        stopLiveTranscription()
        activeRecorder?.cancel()
        activeRecorder = nil
        activeEngine = nil
        activePreferences = nil
        elapsed = 0
        inputLevel = 0
        waveform.reset()
        liveTranscript = nil
    }
}
