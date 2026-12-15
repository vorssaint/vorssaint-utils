// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import Foundation

// The decisions behind `DictationAudioRecorder` that need no microphone: how
// loud the HUD meter reads, when a recording is full, and how audio moves
// between the 16 kHz mono form Dictation keeps and whatever format a device
// or a recognizer works in. Kept apart so the tests can drive them directly.

/// Turns raw input loudness into the 0...1 level the HUD draws, moving
/// quickly towards a louder sound and settling slowly afterwards so the meter
/// follows speech without flickering between words.
struct DictationInputLevelMeter: Equatable {
    /// Quieter than this reads as silence (a quiet room sits around -60 dB).
    static let floorDecibels: Float = -55
    /// Louder than this reads as a full meter (close, normal speech).
    static let ceilingDecibels: Float = -12

    /// Share of the distance to a louder target covered by one update.
    var attack: Float = 0.6
    /// Share of the distance to a quieter target covered by one update.
    var release: Float = 0.18

    private(set) var level: Float = 0

    /// Maps a root mean square amplitude (0...1) onto the meter's scale.
    static func normalized(rms: Float) -> Float {
        guard rms.isFinite, rms > 0 else { return 0 }
        let decibels = 20 * log10(rms)
        let span = ceilingDecibels - floorDecibels
        return min(max((decibels - floorDecibels) / span, 0), 1)
    }

    /// Moves the meter one step towards `rms` and returns the new level.
    @discardableResult
    mutating func update(rms: Float) -> Float {
        let target = Self.normalized(rms: rms)
        let rate = target > level ? attack : release
        level += (target - level) * rate
        if level < 0.001 { level = 0 }
        level = min(max(level, 0), 1)
        return level
    }

    mutating func reset() { level = 0 }
}

/// Collects converted samples up to the longest recording allowed. Anything
/// past the limit is dropped, and `append` reports the moment the limit is
/// reached exactly once, so the recorder can end the recording there.
struct DictationSampleAccumulator: Equatable {
    let capacity: Int
    private(set) var samples: [Float] = []

    init(maxDuration: TimeInterval, sampleRate: Double = DictationAudio.targetSampleRate) {
        let frames = (max(maxDuration, 0) * max(sampleRate, 0)).rounded(.up)
        capacity = frames.isFinite ? max(1, Int(min(frames, Double(Int32.max)))) : 1
    }

    var isFull: Bool { samples.count >= capacity }
    var remaining: Int { max(capacity - samples.count, 0) }

    /// Appends as much of `chunk` as still fits. Returns true only when this
    /// call filled the accumulator.
    @discardableResult
    mutating func append<C: Collection>(contentsOf chunk: C) -> Bool where C.Element == Float {
        guard !isFull, !chunk.isEmpty else { return false }
        let room = remaining
        if chunk.count <= room {
            samples.append(contentsOf: chunk)
        } else {
            samples.append(contentsOf: chunk.prefix(room))
        }
        return isFull
    }

    /// Root mean square of a chunk, for the level meter.
    static func rootMeanSquare<C: Collection>(_ chunk: C) -> Float where C.Element == Float {
        guard !chunk.isEmpty else { return 0 }
        var sum: Float = 0
        for sample in chunk where sample.isFinite { sum += sample * sample }
        return (sum / Float(chunk.count)).squareRoot()
    }
}

/// Moves audio between Dictation's 16 kHz mono Float32 samples and the
/// formats devices and recognizers use.
enum DictationAudioConversion {
    /// 16 kHz mono non-interleaved Float32: what `DictationAudio` holds.
    static let targetFormat: AVAudioFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: DictationAudio.targetSampleRate,
        channels: 1, interleaved: false)!

    enum ConversionError: Error, Equatable {
        case unsupportedFormat
        case bufferAllocationFailed
        case conversionFailed(String)
    }

    /// True when two formats describe the same sample layout, so no
    /// converter is needed between them.
    static func isSameLayout(_ lhs: AVAudioFormat, _ rhs: AVAudioFormat) -> Bool {
        lhs.commonFormat == rhs.commonFormat && lhs.sampleRate == rhs.sampleRate
            && lhs.channelCount == rhs.channelCount && lhs.isInterleaved == rhs.isInterleaved
    }

    /// A usable live input reports a positive rate and at least one channel.
    /// A missing or disconnected device reports zeros instead.
    static func isUsableInput(_ format: AVAudioFormat) -> Bool {
        format.sampleRate > 0 && format.sampleRate.isFinite && format.channelCount > 0
    }

    /// Copies the samples of a mono Float32 buffer.
    static func samples(of buffer: AVAudioPCMBuffer) -> [Float] {
        guard buffer.format.commonFormat == .pcmFormatFloat32,
              let channel = buffer.floatChannelData?[0] else { return [] }
        return Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
    }

    /// Splits a recording into buffers in `format`, converting rate, channel
    /// count and sample type when they differ from 16 kHz mono Float32.
    static func pcmBuffers(for audio: DictationAudio, in format: AVAudioFormat,
                           framesPerBuffer: AVAudioFrameCount = 16_000) throws -> [AVAudioPCMBuffer] {
        guard audio.sampleRate > 0, framesPerBuffer > 0,
              let sourceFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: audio.sampleRate,
                                               channels: 1, interleaved: false)
        else { throw ConversionError.unsupportedFormat }
        let sourceChunks = try chunks(of: audio.samples, format: sourceFormat, framesPerBuffer: framesPerBuffer)
        if isSameLayout(sourceFormat, format) { return sourceChunks }

        guard let converter = AVAudioConverter(from: sourceFormat, to: format) else {
            throw ConversionError.unsupportedFormat
        }
        converter.downmix = true
        let feeder = ChunkFeeder(chunks: sourceChunks)
        let ratio = format.sampleRate / sourceFormat.sampleRate
        let outputCapacity = AVAudioFrameCount((Double(framesPerBuffer) * ratio).rounded(.up)) + 1_024
        var output: [AVAudioPCMBuffer] = []
        while true {
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: outputCapacity) else {
                throw ConversionError.bufferAllocationFailed
            }
            var error: NSError?
            let status = converter.convert(to: buffer, error: &error) { _, inputStatus in
                if let next = feeder.next() {
                    inputStatus.pointee = .haveData
                    return next
                }
                inputStatus.pointee = .endOfStream
                return nil
            }
            if buffer.frameLength > 0 { output.append(buffer) }
            switch status {
            case .haveData:
                continue
            case .endOfStream, .inputRanDry:
                return output
            case .error:
                throw ConversionError.conversionFailed(error?.localizedDescription ?? "unknown")
            @unknown default:
                return output
            }
        }
    }

    private static func chunks(of samples: [Float], format: AVAudioFormat,
                               framesPerBuffer: AVAudioFrameCount) throws -> [AVAudioPCMBuffer] {
        var buffers: [AVAudioPCMBuffer] = []
        var start = 0
        let step = Int(framesPerBuffer)
        while start < samples.count {
            let count = min(step, samples.count - start)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
                  let channel = buffer.floatChannelData?[0]
            else { throw ConversionError.bufferAllocationFailed }
            samples.withUnsafeBufferPointer { source in
                channel.update(from: source.baseAddress! + start, count: count)
            }
            buffer.frameLength = AVAudioFrameCount(count)
            buffers.append(buffer)
            start += count
        }
        return buffers
    }

    /// Hands a converter one prepared buffer after another.
    private final class ChunkFeeder {
        private var chunks: [AVAudioPCMBuffer]
        private var index = 0
        init(chunks: [AVAudioPCMBuffer]) { self.chunks = chunks }
        func next() -> AVAudioPCMBuffer? {
            guard index < chunks.count else { return nil }
            defer { index += 1 }
            return chunks[index]
        }
    }
}

/// Converts a live input stream, buffer by buffer, into 16 kHz mono Float32.
/// The converter keeps its resampling state between buffers, so the joins
/// stay clean; a new one is made whenever the input format changes.
final class DictationStreamConverter {
    let inputFormat: AVAudioFormat
    private let converter: AVAudioConverter?
    private let ratio: Double

    init?(inputFormat: AVAudioFormat) {
        guard DictationAudioConversion.isUsableInput(inputFormat) else { return nil }
        self.inputFormat = inputFormat
        let target = DictationAudioConversion.targetFormat
        if DictationAudioConversion.isSameLayout(inputFormat, target) {
            converter = nil
        } else {
            guard let converter = AVAudioConverter(from: inputFormat, to: target) else { return nil }
            converter.downmix = true
            self.converter = converter
        }
        ratio = target.sampleRate / inputFormat.sampleRate
    }

    /// The buffer's audio as 16 kHz mono samples, or nil when it cannot be
    /// converted. May return fewer samples than the rate alone suggests while
    /// the resampler fills its window.
    func convert(_ buffer: AVAudioPCMBuffer) -> [Float]? {
        guard buffer.frameLength > 0 else { return [] }
        guard let converter else { return DictationAudioConversion.samples(of: buffer) }
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 64
        guard let output = AVAudioPCMBuffer(pcmFormat: DictationAudioConversion.targetFormat,
                                            frameCapacity: capacity) else { return nil }
        let feeder = SingleBufferFeeder(buffer: buffer)
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, inputStatus in
            if let next = feeder.take() {
                inputStatus.pointee = .haveData
                return next
            }
            // Not the end of the stream: more input follows in the next call,
            // and the resampler keeps its state for it.
            inputStatus.pointee = .noDataNow
            return nil
        }
        guard status != .error else { return nil }
        return DictationAudioConversion.samples(of: output)
    }

    private final class SingleBufferFeeder {
        private var buffer: AVAudioPCMBuffer?
        init(buffer: AVAudioPCMBuffer) { self.buffer = buffer }
        func take() -> AVAudioPCMBuffer? {
            defer { buffer = nil }
            return buffer
        }
    }
}
