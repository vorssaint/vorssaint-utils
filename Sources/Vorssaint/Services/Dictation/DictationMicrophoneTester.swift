// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import Combine
import Foundation

// MARK: - Shared test helpers

enum DictationTestFormatting {
    static func formatDuration(_ seconds: TimeInterval) -> String {
        let clamped = seconds.isFinite && seconds > 0 ? seconds : 0
        let total = Int(clamped.rounded(.down))
        let minutes = total / 60
        let remainder = total % 60
        return "\(minutes):\(remainder < 10 ? "0" : "")\(remainder)"
    }
}

struct DictationTestWaveformHistory: Equatable, Sendable {
    static let defaultBarCount = 24
    private(set) var bars: [Float]

    init(count: Int = DictationTestWaveformHistory.defaultBarCount) {
        bars = Array(repeating: 0, count: max(count, 1))
    }

    mutating func append(_ level: Float) {
        bars.removeFirst()
        bars.append(level.isFinite ? min(max(level, 0), 1) : 0)
    }

    mutating func reset() {
        bars = Array(repeating: 0, count: bars.count)
    }
}

enum DictationWAVEncoder {
    /// Encodes mono floating-point PCM (`-1...1`) into a canonical 16-bit PCM WAV container.
    static func encode(samples: [Float], sampleRate: Double) -> Data {
        let rate = UInt32(max(1, sampleRate.isFinite ? sampleRate.rounded() : DictationAudio.targetSampleRate))
        let numChannels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let blockAlign = numChannels * (bitsPerSample / 8)
        let byteRate = rate * UInt32(blockAlign)
        let dataSize = UInt32(min(samples.count * Int(blockAlign), Int(UInt32.max - 36)))
        let riffSize = UInt32(36) + dataSize

        var data = Data()
        data.reserveCapacity(44 + Int(dataSize))

        func appendASCII(_ string: String) { data.append(contentsOf: string.utf8) }
        func appendLE<T: FixedWidthInteger>(_ value: T) {
            var le = value.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }

        appendASCII("RIFF")
        appendLE(riffSize)
        appendASCII("WAVE")
        appendASCII("fmt ")
        appendLE(UInt32(16))
        appendLE(UInt16(1)) // Linear PCM
        appendLE(numChannels)
        appendLE(rate)
        appendLE(byteRate)
        appendLE(blockAlign)
        appendLE(bitsPerSample)
        appendASCII("data")
        appendLE(dataSize)

        let maxSamples = Int(dataSize) / Int(blockAlign)
        let scale = Float(Int16.max)
        for sample in samples.prefix(maxSamples) {
            let clamped: Float = sample.isFinite ? min(max(sample, -1), 1) : 0
            let intSample = Int16((clamped * scale).rounded())
            appendLE(intSample)
        }
        return data
    }
}

// MARK: - Playback abstraction

@MainActor
protocol DictationAudioPlayback: AnyObject {
    var duration: TimeInterval { get }
    var currentTime: TimeInterval { get set }
    var isPlaying: Bool { get }
    var onFinish: (@MainActor () -> Void)? { get set }
    func play() -> Bool
    func pause()
    func stop()
}

@MainActor
final class DictationAVAudioPlayback: NSObject, DictationAudioPlayback, AVAudioPlayerDelegate {
    private let player: AVAudioPlayer
    var onFinish: (@MainActor () -> Void)?

    init(data: Data) throws {
        let player = try AVAudioPlayer(data: data)
        self.player = player
        super.init()
        player.delegate = self
        player.prepareToPlay()
    }

    deinit {
        player.delegate = nil
        player.stop()
    }

    var duration: TimeInterval { player.duration }
    var currentTime: TimeInterval {
        get { player.currentTime }
        set { player.currentTime = newValue }
    }
    var isPlaying: Bool { player.isPlaying }

    func play() -> Bool { player.play() }
    func pause() { player.pause() }
    func stop() { player.stop() }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            self?.onFinish?()
        }
    }
}

// MARK: - Microphone loopback tester

enum DictationMicrophoneTestError: Equatable, Sendable {
    case microphonePermissionDenied
    case noInputDevice
    case microphoneDisconnected
    case noAudioRecorded
    case recordingFailed
    case playbackFailed
}

enum DictationMicrophoneTestPhase: Equatable, Sendable {
    case idle
    case starting
    case recording
    case ready(duration: TimeInterval)
    case failed(DictationMicrophoneTestError)
}

/// Records up to 10 seconds from the selected Dictation microphone and plays it back locally.
/// Audio stays on this device and never triggers the global Dictation HUD or paste pipeline.
@MainActor
final class DictationMicrophoneTester: ObservableObject {
    static let maxDuration: TimeInterval = 10
    static let minimumAudioDuration: TimeInterval = 0.05
    static let recordingTickInterval: TimeInterval = 0.1
    static let playbackTickInterval: TimeInterval = 1.0 / 30

    struct Environment {
        var makeRecorder: @MainActor () -> DictationAudioRecording?
        var makePlayback: @MainActor (Data) throws -> DictationAudioPlayback
        var now: @MainActor () -> TimeInterval
        var scheduleRepeating: @MainActor (_ interval: TimeInterval, _ action: @escaping @MainActor () -> Void) -> () -> Void
        var onMicrophoneAccess: @MainActor () -> Void = {}
        var onMicrophonePermissionDenied: @MainActor () -> Void = {}

        static func live(
            requestMicrophone: @escaping @Sendable (@escaping @Sendable (Bool) -> Void) -> Void = {
                AVCaptureDevice.requestAccess(for: .audio, completionHandler: $0)
            },
            onMicrophoneAccess: @escaping @MainActor () -> Void = {},
            onMicrophonePermissionDenied: @escaping @MainActor () -> Void = {}
        ) -> Self {
            Environment(
                makeRecorder: {
                    guard DictationAudioRecorder.hasInputDevice() else { return nil }
                    return DictationAudioRecorder(requestMicrophone: requestMicrophone)
                },
                makePlayback: { try DictationAVAudioPlayback(data: $0) },
                now: { ProcessInfo.processInfo.systemUptime },
                scheduleRepeating: { interval, action in
                    let timer = Timer(timeInterval: interval, repeats: true) { _ in
                        MainActor.assumeIsolated { action() }
                    }
                    RunLoop.main.add(timer, forMode: .common)
                    return { timer.invalidate() }
                },
                onMicrophoneAccess: onMicrophoneAccess,
                onMicrophonePermissionDenied: onMicrophonePermissionDenied
            )
        }
    }

    @Published private(set) var phase: DictationMicrophoneTestPhase = .idle
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var inputLevel: Float = 0
    @Published private(set) var waveform = DictationTestWaveformHistory()
    @Published private(set) var isPlaying = false
    @Published private(set) var playbackPosition: TimeInterval = 0
    @Published private(set) var playbackFailed = false

    private let env: Environment
    private var generation = 0
    private var recorder: DictationAudioRecording?
    private var startTask: Task<Void, Never>?
    private var stopTask: Task<Void, Never>?
    private var isStopping = false
    private var recordingStartedAt: TimeInterval = 0
    private var cancelRecordingTimer: (() -> Void)?
    private var cancelPlaybackTimer: (() -> Void)?
    private var playback: DictationAudioPlayback?

    init(environment: Environment = .live()) {
        self.env = environment
    }

    func start() {
        reset()
        guard let recorder = env.makeRecorder() else {
            phase = .failed(.noInputDevice)
            return
        }
        generation += 1
        let id = generation
        self.recorder = recorder
        phase = .starting

        startTask = Task { [weak self] in
            await self?.openMicrophone(recorder, generation: id)
        }
    }

    func stopRecording() {
        guard phase == .recording, !isStopping, let recorder else { return }
        isStopping = true
        cancelRecordingTimer?()
        cancelRecordingTimer = nil
        let id = generation
        stopTask = Task { [weak self] in
            await self?.finishRecording(recorder, generation: id)
        }
    }

    func handleSelectedDeviceDisconnected() {
        guard phase == .starting || phase == .recording else { return }
        fail(.microphoneDisconnected)
    }

    func togglePlayback() {
        guard case .ready(let duration) = phase, let playback else { return }
        if isPlaying {
            playback.pause()
            isPlaying = false
            cancelPlaybackTimer?()
            cancelPlaybackTimer = nil
            return
        }
        playbackFailed = false
        if playbackPosition >= max(0, duration - 0.02) || playback.currentTime >= max(0, duration - 0.02) {
            playback.currentTime = 0
            playbackPosition = 0
        }
        guard playback.play() else {
            isPlaying = false
            playbackFailed = true
            return
        }
        isPlaying = true
        let id = generation
        cancelPlaybackTimer?()
        cancelPlaybackTimer = env.scheduleRepeating(Self.playbackTickInterval) { [weak self] in
            guard let self, self.generation == id, self.isPlaying, let playback = self.playback else { return }
            let pos = playback.currentTime
            self.playbackPosition = pos.isFinite ? min(max(pos, 0), duration) : 0
        }
    }

    func seek(to position: TimeInterval) {
        guard case .ready(let duration) = phase, let playback else { return }
        let clamped = position.isFinite ? min(max(position, 0), duration) : 0
        playback.currentTime = clamped
        playbackPosition = clamped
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

    private func openMicrophone(_ recorder: DictationAudioRecording, generation id: Int) async {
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
                self.fail(.microphoneDisconnected)
            }
        }
        do {
            try await recorder.start(levelHandler: onLevel, endedHandler: onEnded)
        } catch {
            guard generation == id else { return }
            let mapped = DictationSession.dictationError(from: error)
            switch mapped {
            case .cancelled:
                reset()
            case .microphonePermissionDenied:
                env.onMicrophonePermissionDenied()
                fail(.microphonePermissionDenied)
            case .noInputDevice:
                fail(.noInputDevice)
            default:
                fail(.recordingFailed)
            }
            return
        }
        guard generation == id else {
            recorder.cancel()
            return
        }
        env.onMicrophoneAccess()
        recordingStartedAt = env.now()
        elapsed = 0
        waveform.reset()
        phase = .recording
        cancelRecordingTimer?()
        cancelRecordingTimer = env.scheduleRepeating(Self.recordingTickInterval) { [weak self] in
            guard let self, self.generation == id, self.phase == .recording else { return }
            let current = max(0, self.env.now() - self.recordingStartedAt)
            self.elapsed = min(Self.maxDuration, current)
            if current >= Self.maxDuration {
                self.stopRecording()
            }
        }
    }

    private func levelChanged(_ level: Float, generation id: Int) {
        guard generation == id, phase == .recording else { return }
        let clamped = level.isFinite ? min(max(level, 0), 1) : 0
        inputLevel = clamped
        waveform.append(clamped)
    }

    private func finishRecording(_ recorder: DictationAudioRecording, generation id: Int) async {
        do {
            let audio = try await recorder.stop()
            guard generation == id else { return }
            self.recorder = nil
            isStopping = false
            inputLevel = 0
            guard !audio.samples.isEmpty, audio.duration >= Self.minimumAudioDuration else {
                fail(.noAudioRecorded)
                return
            }
            let wav = DictationWAVEncoder.encode(samples: audio.samples, sampleRate: audio.sampleRate)
            let player: DictationAudioPlayback
            do {
                player = try env.makePlayback(wav)
            } catch {
                fail(.playbackFailed)
                return
            }
            let duration = max(player.duration, audio.duration)
            player.onFinish = { [weak self] in
                guard let self, self.generation == id else { return }
                self.isPlaying = false
                self.cancelPlaybackTimer?()
                self.cancelPlaybackTimer = nil
                self.playbackPosition = duration
            }
            self.playback = player
            self.playbackPosition = 0
            self.isPlaying = false
            self.playbackFailed = false
            self.phase = .ready(duration: duration)
        } catch {
            guard generation == id else { return }
            let mapped = DictationSession.dictationError(from: error)
            if mapped == .cancelled { reset() } else { fail(.recordingFailed) }
        }
    }

    private func fail(_ error: DictationMicrophoneTestError) {
        generation += 1
        tearDownResources()
        phase = .failed(error)
    }

    private func tearDownResources() {
        startTask?.cancel()
        startTask = nil
        stopTask?.cancel()
        stopTask = nil
        isStopping = false
        cancelRecordingTimer?()
        cancelRecordingTimer = nil
        cancelPlaybackTimer?()
        cancelPlaybackTimer = nil
        recorder?.cancel()
        recorder = nil
        playback?.onFinish = nil
        playback?.stop()
        playback = nil
        elapsed = 0
        inputLevel = 0
        waveform.reset()
        isPlaying = false
        playbackPosition = 0
        playbackFailed = false
    }
}
