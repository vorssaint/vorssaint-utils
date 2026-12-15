// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import Foundation

// MARK: - Level meter, accumulator & audio conversion

struct DictationInputLevelMeter: Equatable {
    static let floorDecibels: Float = -55
    static let ceilingDecibels: Float = -12
    var attack: Float = 0.6, release: Float = 0.18
    private(set) var level: Float = 0

    static func normalized(rms: Float) -> Float {
        guard rms.isFinite, rms > 0 else { return 0 }
        return min(max((20 * log10(rms) - floorDecibels) / (ceilingDecibels - floorDecibels), 0), 1)
    }

    @discardableResult
    mutating func update(rms: Float) -> Float {
        let target = Self.normalized(rms: rms)
        level += (target - level) * (target > level ? attack : release)
        level = level < 0.001 ? 0 : min(max(level, 0), 1)
        return level
    }

    mutating func reset() { level = 0 }
}

struct DictationSampleAccumulator: Equatable {
    let capacity: Int
    private(set) var samples: [Float] = []

    init(maxDuration: TimeInterval, sampleRate: Double = DictationAudio.targetSampleRate) {
        let frames = (max(maxDuration, 0) * max(sampleRate, 0)).rounded(.up)
        capacity = frames.isFinite ? max(1, Int(min(frames, Double(Int32.max)))) : 1
    }

    var isFull: Bool { samples.count >= capacity }

    @discardableResult
    mutating func append<C: Collection>(contentsOf chunk: C) -> Bool where C.Element == Float {
        guard !isFull, !chunk.isEmpty else { return false }
        let room = max(capacity - samples.count, 0)
        if chunk.count <= room { samples.append(contentsOf: chunk) }
        else { samples.append(contentsOf: chunk.prefix(room)) }
        return isFull
    }
}

enum DictationAudioConversion {
    static let targetFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: DictationAudio.targetSampleRate, channels: 1, interleaved: false)!

    enum ConversionError: Error, Equatable { case unsupportedFormat, bufferAllocationFailed, conversionFailed(String) }

    static func isSameLayout(_ lhs: AVAudioFormat, _ rhs: AVAudioFormat) -> Bool {
        lhs.commonFormat == rhs.commonFormat && lhs.sampleRate == rhs.sampleRate
            && lhs.channelCount == rhs.channelCount && lhs.isInterleaved == rhs.isInterleaved
    }

    static func isUsableInput(_ format: AVAudioFormat) -> Bool {
        format.sampleRate > 0 && format.sampleRate.isFinite && format.channelCount > 0
    }

    static func floatBuffer(of buffer: AVAudioPCMBuffer) -> UnsafeBufferPointer<Float> {
        guard buffer.format.commonFormat == .pcmFormatFloat32, let channel = buffer.floatChannelData?[0] else {
            return UnsafeBufferPointer(start: nil, count: 0)
        }
        return UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))
    }

    static func samples(of buffer: AVAudioPCMBuffer) -> [Float] { Array(floatBuffer(of: buffer)) }

    static func pcmBuffers(for audio: DictationAudio, in format: AVAudioFormat,
                           framesPerBuffer: AVAudioFrameCount = 16_000) throws -> [AVAudioPCMBuffer] {
        guard audio.sampleRate > 0, framesPerBuffer > 0,
              let sourceFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: audio.sampleRate,
                                               channels: 1, interleaved: false) else { throw ConversionError.unsupportedFormat }
        var sourceChunks: [AVAudioPCMBuffer] = []
        var offset = 0
        while offset < audio.samples.count {
            let count = min(Int(framesPerBuffer), audio.samples.count - offset)
            guard let buf = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: AVAudioFrameCount(count)),
                  let channel = buf.floatChannelData?[0] else { throw ConversionError.bufferAllocationFailed }
            audio.samples.withUnsafeBufferPointer { channel.update(from: $0.baseAddress! + offset, count: count) }
            buf.frameLength = AVAudioFrameCount(count)
            sourceChunks.append(buf); offset += count
        }
        if isSameLayout(sourceFormat, format) { return sourceChunks }

        guard let converter = AVAudioConverter(from: sourceFormat, to: format) else { throw ConversionError.unsupportedFormat }
        converter.downmix = true
        let cap = AVAudioFrameCount((Double(framesPerBuffer) * format.sampleRate / sourceFormat.sampleRate).rounded(.up)) + 1_024
        var index = 0, output: [AVAudioPCMBuffer] = []
        while true {
            guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: cap) else { throw ConversionError.bufferAllocationFailed }
            var error: NSError?
            let status = converter.convert(to: buf, error: &error) { _, inputStatus in
                if index < sourceChunks.count { defer { index += 1 }; inputStatus.pointee = .haveData; return sourceChunks[index] }
                inputStatus.pointee = .endOfStream; return nil
            }
            if buf.frameLength > 0 { output.append(buf) }
            switch status {
            case .haveData: continue
            case .error: throw ConversionError.conversionFailed(error?.localizedDescription ?? "unknown")
            default: return output
            }
        }
    }
}

final class DictationStreamConverter {
    let inputFormat: AVAudioFormat
    private let converter: AVAudioConverter?, ratio: Double
    private var scratch: AVAudioPCMBuffer?

    init?(inputFormat: AVAudioFormat) {
        guard DictationAudioConversion.isUsableInput(inputFormat) else { return nil }
        self.inputFormat = inputFormat
        let target = DictationAudioConversion.targetFormat
        if DictationAudioConversion.isSameLayout(inputFormat, target) {
            converter = nil
        } else {
            guard let c = AVAudioConverter(from: inputFormat, to: target) else { return nil }
            c.downmix = true; converter = c
        }
        ratio = target.sampleRate / inputFormat.sampleRate
    }

    func convertBuffer(_ buffer: AVAudioPCMBuffer) -> UnsafeBufferPointer<Float>? {
        guard buffer.frameLength > 0 else { return UnsafeBufferPointer(start: nil, count: 0) }
        guard let converter else { return DictationAudioConversion.floatBuffer(of: buffer) }
        let needed = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 64
        if scratch == nil || scratch!.frameCapacity < needed {
            scratch = AVAudioPCMBuffer(pcmFormat: DictationAudioConversion.targetFormat, frameCapacity: needed)
        }
        guard let out = scratch else { return nil }
        out.frameLength = 0
        var fed = false, error: NSError?
        let status = converter.convert(to: out, error: &error) { _, inputStatus in
            if !fed { fed = true; inputStatus.pointee = .haveData; return buffer }
            inputStatus.pointee = .noDataNow; return nil
        }
        return status == .error ? nil : DictationAudioConversion.floatBuffer(of: out)
    }

    func convert(_ buffer: AVAudioPCMBuffer) -> [Float]? { convertBuffer(buffer).map(Array.init) }
}

// MARK: - Live microphone recorder

final class DictationAudioRecorder: DictationAudioRecording, @unchecked Sendable {
    static let defaultStopTail: TimeInterval = 0.12
    private let requestMicrophone: @Sendable (@escaping @Sendable (Bool) -> Void) -> Void
    private let queue = DispatchQueue(label: "com.vorssaint.dictation.audio", qos: .userInitiated)
    private let lock = NSLock()

    private var accumulator = DictationSampleAccumulator(maxDuration: 0)
    private var latestRMS: Float = 0, acceptsSamples = false, cancelled = false, generation: UInt64 = 0
    private var levelHandler: (@Sendable (Float) -> Void)?, endedHandler: (@Sendable () -> Void)?
    private var engine: AVAudioEngine?, configObserver: NSObjectProtocol?
    private var meter = DictationInputLevelMeter(), meterTimer: Timer?, lastPublishedLevel: Float = -1

    init(requestMicrophone: @escaping @Sendable (@escaping @Sendable (Bool) -> Void) -> Void = {
        AVCaptureDevice.requestAccess(for: .audio, completionHandler: $0)
    }) { self.requestMicrophone = requestMicrophone }

    deinit {
        meterTimer?.invalidate()
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
        if let engine { engine.inputNode.removeTap(onBus: 0); engine.stop() }
    }

    static func hasInputDevice() -> Bool { AVCaptureDevice.default(for: .audio) != nil }

    func start(maxDuration: TimeInterval, levelHandler: @escaping @Sendable (Float) -> Void,
               endedHandler: @escaping @Sendable () -> Void) async throws {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: break
        case .notDetermined:
            let granted = await withCheckedContinuation { cont in requestMicrophone { cont.resume(returning: $0) } }
            if !granted { throw DictationError.microphonePermissionDenied }
        default: throw DictationError.microphonePermissionDenied
        }
        guard let session = lock.withLock({ () -> UInt64? in
            guard !cancelled else { return nil }
            generation &+= 1; accumulator = DictationSampleAccumulator(maxDuration: maxDuration)
            latestRMS = 0; self.levelHandler = levelHandler; self.endedHandler = endedHandler; acceptsSamples = false
            return generation
        }) else { throw DictationError.cancelled }

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            queue.async { [self] in
                haltEngine()
                do { try startEngine(session: session); cont.resume() }
                catch { haltEngine(); cont.resume(throwing: error) }
            }
        }
        await MainActor.run {
            guard lock.withLock({ generation == session && !cancelled }) else { return }
            meterTimer?.invalidate(); meter.reset(); lastPublishedLevel = -1
            let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
                guard let self else { return }
                let (rms, handler) = self.lock.withLock { (self.latestRMS, self.generation == session ? self.levelHandler : nil) }
                guard let handler else { return }
                let level = self.meter.update(rms: rms)
                if level != self.lastPublishedLevel { self.lastPublishedLevel = level; handler(level) }
            }
            RunLoop.main.add(timer, forMode: .common); meterTimer = timer
        }
    }

    func stop() async throws -> DictationAudio {
        guard !lock.withLock({ cancelled }) else { throw DictationError.cancelled }
        if lock.withLock({ acceptsSamples }) { try? await Task.sleep(nanoseconds: UInt64(Self.defaultStopTail * 1_000_000_000)) }
        let samples = await withCheckedContinuation { (cont: CheckedContinuation<[Float], Never>) in
            queue.async { [self] in
                haltEngine()
                let gathered = lock.withLock { () -> [Float] in
                    acceptsSamples = false; levelHandler = nil; endedHandler = nil; generation &+= 1
                    defer { accumulator = DictationSampleAccumulator(maxDuration: 0) }
                    return accumulator.samples
                }
                cont.resume(returning: gathered)
            }
        }
        await MainActor.run { stopMeter() }
        return DictationAudio(samples: samples)
    }

    func cancel() {
        lock.withLock {
            cancelled = true; acceptsSamples = false; levelHandler = nil; endedHandler = nil; generation &+= 1
            accumulator = DictationSampleAccumulator(maxDuration: 0)
        }
        queue.sync { haltEngine() }
        if Thread.isMainThread { stopMeter() } else { DispatchQueue.main.async { [weak self] in self?.stopMeter() } }
    }

    private func startEngine(session: UInt64) throws {
        guard Self.hasInputDevice() else { throw DictationError.noInputDevice }
        let engine = AVAudioEngine(), input = engine.inputNode, format = input.outputFormat(forBus: 0)
        guard let converter = DictationStreamConverter(inputFormat: format) else { throw DictationError.noInputDevice }
        input.installTap(onBus: 0, bufferSize: 1_024, format: format) { [weak self] buffer, _ in
            guard let self, let samples = converter.convertBuffer(buffer), !samples.isEmpty else { return }
            let rms = DictationAudio.rootMeanSquare(samples)
            let filled = self.lock.withLock { () -> Bool in
                guard self.acceptsSamples, self.generation == session else { return false }
                self.latestRMS = rms
                return self.accumulator.append(contentsOf: samples)
            }
            if filled { self.queue.async { [weak self] in self?.endAutomatically(session: session) } }
        }
        engine.prepare()
        do { try engine.start() }
        catch { input.removeTap(onBus: 0); throw DictationError.underlying("audio engine did not start: \(error)") }
        self.engine = engine
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
                self?.queue.async {
                    guard let self, self.lock.withLock({ self.acceptsSamples && self.generation == session }) else { return }
                    self.haltEngine()
                    do { try self.startEngine(session: session) }
                    catch { self.haltEngine(); self.endAutomatically(session: session) }
                }
            }
        guard lock.withLock({ guard generation == session, !cancelled else { return false }; acceptsSamples = !accumulator.isFull; return true }) else {
            throw DictationError.cancelled
        }
    }

    private func haltEngine() {
        if let configObserver { NotificationCenter.default.removeObserver(configObserver); self.configObserver = nil }
        guard let engine else { return }
        engine.inputNode.removeTap(onBus: 0); engine.stop(); self.engine = nil
    }

    private func endAutomatically(session: UInt64) {
        guard let handler = lock.withLock({ () -> (@Sendable () -> Void)? in
            guard generation == session else { return nil }
            acceptsSamples = false; return endedHandler
        }) else { return }
        haltEngine()
        DispatchQueue.main.async { [weak self] in
            guard let self, self.lock.withLock({ self.generation == session }) else { return }
            self.stopMeter(); handler()
        }
    }

    private func stopMeter() { meterTimer?.invalidate(); meterTimer = nil; meter.reset(); lastPublishedLevel = -1 }
}
