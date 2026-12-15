// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import Combine
import Foundation

/// Why the recorder ended a capture without being asked to.
enum DictationRecordingStopReason: Equatable, Sendable {
    /// The recording reached the longest duration allowed in Settings. The
    /// audio up to that point is kept.
    case maximumDurationReached
    /// The input device went away (or changed to one that could not be
    /// opened). The audio captured before that is kept.
    case inputDeviceLost
}

/// Records the default microphone for one dictation at a time, converting it
/// on the fly into the 16 kHz mono Float32 samples every engine takes.
///
/// The shape follows the controller's `DictationAudioRecording`: `start`
/// with a level handler, `stop` returning the audio, and `cancel`. A
/// recorder can be reused, but the controller makes one per dictation.
///
/// The microphone is opened only between `start` and `stop`/`cancel`: a fresh
/// `AVAudioEngine` is made for each recording and released afterwards, so an
/// idle Dictation holds no audio device and shows no recording indicator. It
/// reads the system default input without changing it, its sample rate or its
/// volume, and never enables voice processing (which would duck other apps'
/// sound), so it coexists with the screen recorder's own capture session and
/// leaves Mic Mute's controls alone. When Mic Mute is on, the recording is
/// simply silent; the controller may warn about that beforehand.
///
/// `start`, `stop` and `cancel` can be called from any thread; published
/// values and `onAutoStop` are delivered on the main thread.
final class DictationAudioRecorder: ObservableObject, @unchecked Sendable {
    /// The longest recording kept, from `DictationPreferences.maxRecordingDuration`.
    /// Capture ends on its own there and `onAutoStop` reports it.
    let maxDuration: TimeInterval

    /// Smoothed input level in 0...1 for the HUD meter, about 30 times a
    /// second while recording, 0 otherwise.
    @Published private(set) var inputLevel: Float = 0
    @Published private(set) var isRecording = false

    /// Called on the main thread when capture ended on its own. The audio so
    /// far is kept: call `stop()` to collect it (or `cancel()` to drop it).
    var onAutoStop: ((DictationRecordingStopReason) -> Void)?

    /// How long `stop()` keeps listening by default after the key is let go,
    /// so the end of the last word, still in flight from the device, is kept.
    static let defaultStopTail: TimeInterval = 0.12

    private static let levelInterval: TimeInterval = 1.0 / 30
    private static let tapBufferFrames: AVAudioFrameCount = 1_024

    private let queue = DispatchQueue(label: "com.vorssaint.dictation.audio", qos: .userInitiated)

    // Shared with the tap thread, guarded by `lock`.
    private let lock = NSLock()
    private var accumulator = DictationSampleAccumulator(maxDuration: 0)
    private var latestRMS: Float = 0
    private var levelHandler: (@Sendable (Float) -> Void)?
    private var acceptsSamples = false
    private var generation: UInt64 = 0

    // Touched on `queue` only.
    private var engine: AVAudioEngine?
    private var configurationObserver: NSObjectProtocol?

    // Touched on the main thread only.
    private var meter = DictationInputLevelMeter()
    private var meterTimer: Timer?

    /// `maxDuration` defaults to the saved preference.
    init(maxDuration: TimeInterval = DictationPreferences.load().maxRecordingDuration) {
        self.maxDuration = maxDuration
    }

    deinit {
        meterTimer?.invalidate()
        if let configurationObserver { NotificationCenter.default.removeObserver(configurationObserver) }
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
    }

    // MARK: Permission and devices

    enum MicrophoneAuthorization: Equatable, Sendable {
        case authorized, denied, notDetermined
    }

    static func microphoneAuthorization() -> MicrophoneAuthorization {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return .authorized
        case .notDetermined: return .notDetermined
        case .denied, .restricted: return .denied
        @unknown default: return .denied
        }
    }

    /// True when macOS reports any audio input device at all.
    static func hasInputDevice() -> Bool {
        AVCaptureDevice.default(for: .audio) != nil
    }

    /// Asks for microphone access when it was never decided, through the
    /// app's shared `Permissions` so its published state follows. Throws
    /// `DictationError.microphonePermissionDenied` when access is refused.
    static func ensureMicrophoneAccess() async throws {
        switch microphoneAuthorization() {
        case .authorized:
            return
        case .denied:
            throw DictationError.microphonePermissionDenied
        case .notDetermined:
            let granted = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                DispatchQueue.main.async {
                    Permissions.shared.requestMicrophone { continuation.resume(returning: $0) }
                }
            }
            if !granted { throw DictationError.microphonePermissionDenied }
        }
    }

    // MARK: Recording

    /// Seconds of audio gathered by the recording in progress.
    var recordedDuration: TimeInterval {
        lock.withLock { Double(accumulator.samples.count) / DictationAudio.targetSampleRate }
    }

    /// Opens the microphone and starts gathering samples. Asks for microphone
    /// access first when needed. Throws `DictationError.microphonePermissionDenied`,
    /// `.noInputDevice`, `.cancelled` (when `cancel` came first) or
    /// `.underlying` when the audio engine refuses to start. Starting while a
    /// recording runs discards that recording.
    ///
    /// `levelHandler` receives the linear root mean square amplitude (0...1)
    /// of each captured buffer, on the audio thread, a few dozen times a
    /// second; `inputLevel` carries the same signal smoothed for a meter.
    func start(levelHandler: @escaping @Sendable (Float) -> Void = { _ in }) async throws {
        try await Self.ensureMicrophoneAccess()
        let session = lock.withLock { () -> UInt64 in
            generation &+= 1
            accumulator = DictationSampleAccumulator(maxDuration: maxDuration)
            latestRMS = 0
            self.levelHandler = levelHandler
            acceptsSamples = false
            return generation
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async { [self] in
                haltEngine()
                do {
                    try startEngine(session: session)
                    continuation.resume()
                } catch {
                    haltEngine()
                    continuation.resume(throwing: error)
                }
            }
        }
        await MainActor.run {
            guard isCurrent(session) else { return }
            isRecording = true
            startMeter()
        }
    }

    /// Ends the recording and returns its audio, keeping `defaultStopTail`
    /// of listening first. See `stop(tail:)`.
    func stop() async -> DictationAudio {
        await stop(tail: Self.defaultStopTail)
    }

    /// Ends the recording and returns its audio. Keeps listening for `tail`
    /// seconds first so the last syllable is not cut. Safe to call after an
    /// automatic stop, and returns empty audio when nothing was recording.
    func stop(tail: TimeInterval) async -> DictationAudio {
        if tail > 0, lock.withLock({ acceptsSamples }) {
            try? await Task.sleep(nanoseconds: UInt64(tail * 1_000_000_000))
        }
        let samples = await withCheckedContinuation { (continuation: CheckedContinuation<[Float], Never>) in
            queue.async { [self] in
                haltEngine()
                let samples = lock.withLock { () -> [Float] in
                    acceptsSamples = false
                    levelHandler = nil
                    generation &+= 1
                    defer { accumulator = DictationSampleAccumulator(maxDuration: 0) }
                    return accumulator.samples
                }
                continuation.resume(returning: samples)
            }
        }
        await MainActor.run { resetPublishedState() }
        return DictationAudio(samples: samples)
    }

    /// Drops the recording and releases the microphone before returning.
    /// Safe to call at any time, including during `start`.
    func cancel() {
        lock.withLock {
            acceptsSamples = false
            levelHandler = nil
            generation &+= 1
            accumulator = DictationSampleAccumulator(maxDuration: 0)
        }
        queue.sync { haltEngine() }
        if Thread.isMainThread {
            resetPublishedState()
        } else {
            DispatchQueue.main.async { [weak self] in self?.resetPublishedState() }
        }
    }

    // MARK: Engine (on `queue`)

    private func startEngine(session: UInt64) throws {
        guard Self.hasInputDevice() else { throw DictationError.noInputDevice }
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard let converter = DictationStreamConverter(inputFormat: format) else {
            throw DictationError.noInputDevice
        }
        input.installTap(onBus: 0, bufferSize: Self.tapBufferFrames, format: format) { [weak self] buffer, _ in
            self?.receive(buffer, converter: converter, session: session)
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw DictationError.underlying("audio engine did not start: \(error)")
        }
        self.engine = engine
        configurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
                self?.queue.async { self?.handleConfigurationChange(session: session) }
            }
        let current = lock.withLock { () -> Bool in
            guard generation == session else { return false }
            acceptsSamples = !accumulator.isFull
            return true
        }
        guard current else { throw DictationError.cancelled }
    }

    /// Stops the engine and removes the tap, keeping the gathered samples.
    private func haltEngine() {
        if let configurationObserver {
            NotificationCenter.default.removeObserver(configurationObserver)
            self.configurationObserver = nil
        }
        guard let engine else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        self.engine = nil
    }

    /// The input device or its format changed, which stops the engine. A new
    /// engine picks up the new default input and the recording carries on;
    /// when none can be opened, the recording ends with what it has.
    private func handleConfigurationChange(session: UInt64) {
        guard lock.withLock({ acceptsSamples && generation == session }) else { return }
        haltEngine()
        do {
            try startEngine(session: session)
        } catch {
            haltEngine()
            endAutomatically(.inputDeviceLost, session: session)
        }
    }

    // MARK: Tap (audio thread)

    private func receive(_ buffer: AVAudioPCMBuffer, converter: DictationStreamConverter, session: UInt64) {
        guard let samples = converter.convert(buffer), !samples.isEmpty else { return }
        let rms = DictationSampleAccumulator.rootMeanSquare(samples)
        let (accepted, filled, handler) = lock.withLock { () -> (Bool, Bool, (@Sendable (Float) -> Void)?) in
            guard acceptsSamples, generation == session else { return (false, false, nil) }
            latestRMS = rms
            return (true, accumulator.append(contentsOf: samples), levelHandler)
        }
        guard accepted else { return }
        handler?(rms)
        guard filled else { return }
        queue.async { [weak self] in self?.endAutomatically(.maximumDurationReached, session: session) }
    }

    /// On `queue`: stops capture, keeps the samples and tells the controller.
    private func endAutomatically(_ reason: DictationRecordingStopReason, session: UInt64) {
        let current = lock.withLock { () -> Bool in
            guard generation == session else { return false }
            acceptsSamples = false
            return true
        }
        guard current else { return }
        haltEngine()
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isCurrent(session) else { return }
            self.stopMeter()
            self.isRecording = false
            self.onAutoStop?(reason)
        }
    }

    private func isCurrent(_ session: UInt64) -> Bool {
        lock.withLock { generation == session }
    }

    // MARK: Level meter (main thread)

    private func startMeter() {
        meterTimer?.invalidate()
        meter.reset()
        inputLevel = 0
        let timer = Timer(timeInterval: Self.levelInterval, repeats: true) { [weak self] _ in
            self?.tickMeter()
        }
        RunLoop.main.add(timer, forMode: .common)
        meterTimer = timer
    }

    private func tickMeter() {
        let rms = lock.withLock { latestRMS }
        let level = meter.update(rms: rms)
        if inputLevel != level { inputLevel = level }
    }

    private func stopMeter() {
        meterTimer?.invalidate()
        meterTimer = nil
        meter.reset()
        if inputLevel != 0 { inputLevel = 0 }
    }

    private func resetPublishedState() {
        stopMeter()
        if isRecording { isRecording = false }
    }
}
