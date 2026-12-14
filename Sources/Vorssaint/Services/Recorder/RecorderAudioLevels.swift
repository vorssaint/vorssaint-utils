// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Accelerate
import AVFoundation

/// Whether linear float audio holds anything but silence.
enum RecorderAudioProbe {
    static func containsSound(_ sampleBuffer: CMSampleBuffer) -> Bool {
        peak(sampleBuffer) > 0
    }

    static func peak(_ sampleBuffer: CMSampleBuffer) -> Float {
        guard let description = CMSampleBufferGetFormatDescription(sampleBuffer),
              let stream = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee,
              stream.mFormatID == kAudioFormatLinearPCM,
              stream.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              stream.mBitsPerChannel == 32
        else { return 0 }
        let heard = try? sampleBuffer.withAudioBufferList(blockBufferMemoryAllocator: nil,
                                                          flags: []) { list, _ in
            list.reduce(Float.zero) { max($0, peak($1)) }
        }
        return heard ?? 0
    }

    /// One vectorised pass and no allocation, so the audio thread can ask.
    static func containsSound(_ buffer: AudioBuffer) -> Bool {
        peak(buffer) > 0
    }

    private static func peak(_ buffer: AudioBuffer) -> Float {
        guard let samples = buffer.mData?.assumingMemoryBound(to: Float.self) else { return 0 }
        let count = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
        guard count > 0 else { return 0 }
        var peak: Float = 0
        vDSP_maxmgv(samples, 1, &peak, vDSP_Length(count))
        return peak.isFinite ? peak : 0
    }
}

/// Only samples accepted by AVAssetWriter reach the meter. Retain peaks
/// between UI ticks, never the buffers or an unbounded queue of updates.
final class RecorderAudioLevels: @unchecked Sendable {
    enum Reading: Equatable {
        case waiting
        case missing
        case silent
        case signal(Float)
    }

    private struct Peak {
        var magnitude: Float = 0
        var lastSample: TimeInterval?
        var lastSound: TimeInterval?
    }

    let sources: [RecorderAudioSource]
    private let lock = NSLock()
    private var peaks: [RecorderAudioSource: Peak] = [:]
    private var started: TimeInterval?

    init(system: Bool, microphone: Bool) {
        sources = (system ? [.system] : []) + (microphone ? [.microphone] : [])
    }

    func accept(_ buffer: CMSampleBuffer, from source: RecorderAudioSource,
                now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        let magnitude = RecorderAudioProbe.peak(buffer)
        lock.withLock {
            var peak = peaks[source] ?? Peak()
            peak.magnitude = max(peak.magnitude, magnitude)
            peak.lastSample = now
            if magnitude > 0 { peak.lastSound = now }
            peaks[source] = peak
        }
    }

    func reset() {
        lock.withLock {
            peaks.removeAll(keepingCapacity: true)
            started = nil
        }
    }

    func readings(now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> [Reading] {
        lock.withLock {
            let start = started ?? now
            started = start
            return sources.map { source in
                let peak = peaks[source] ?? Peak()
                peaks[source]?.magnitude = 0
                if now - (peak.lastSample ?? start) >= 2 { return .missing }
                guard peak.lastSample != nil else { return .waiting }
                if now - (peak.lastSound ?? start) >= 5 { return .silent }
                return .signal(peak.magnitude)
            }
        }
    }
}
