// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Accelerate
import CoreAudio
import Foundation

/// One app's equalizer: ten octave bands and a preamp, all in decibels.
struct EqualizerSettings: Equatable {
    static let frequencies: [Double] = [31.25, 62.5, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    static let bandCount = 10
    static let range: ClosedRange<Double> = -12...12
    static let flat = EqualizerSettings()

    var isEnabled = false
    var preamp: Double = 0
    var gains = [Double](repeating: 0, count: bandCount)

    /// Whether the audio would come out different. Only then is a tap worth
    /// its latency: a flat curve leaves the app on its own untouched output.
    var isActive: Bool { isEnabled && (preamp != 0 || gains.contains { $0 != 0 }) }

    /// What a row that was never touched has, so nothing is written for it.
    var isDefault: Bool { self == .flat }

    static func clamped(_ gain: Double) -> Double {
        guard gain.isFinite else { return 0 }
        return min(max(gain, range.lowerBound), range.upperBound)
    }

    // MARK: Storage

    var stored: [String: Any] { ["enabled": isEnabled, "preamp": preamp, "bands": gains] }

    /// Nil for anything this version did not write in this shape.
    init?(stored: Any?) {
        guard let values = stored as? [String: Any],
              let enabled = values["enabled"] as? Bool,
              let preamp = values["preamp"] as? Double, preamp.isFinite,
              let bands = values["bands"] as? [Double], bands.count == Self.bandCount,
              bands.allSatisfy(\.isFinite) else { return nil }
        self.init(isEnabled: enabled, preamp: Self.clamped(preamp), gains: bands.map(Self.clamped))
    }

    init(isEnabled: Bool = false, preamp: Double = 0,
         gains: [Double] = [Double](repeating: 0, count: bandCount)) {
        self.isEnabled = isEnabled
        self.preamp = preamp
        self.gains = gains
    }

    static func saved(_ raw: [String: Any]) -> [String: EqualizerSettings] {
        raw.compactMapValues { EqualizerSettings(stored: $0) }
    }
}

/// Starting points. A curve that matches none of them is a custom one.
enum EqualizerPreset: String, CaseIterable, Identifiable {
    case flat, bassBoost, trebleBoost, vocal, loudness

    var id: String { rawValue }

    var gains: [Double] {
        switch self {
        case .flat: return [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        case .bassBoost: return [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]
        case .trebleBoost: return [0, 0, 0, 0, 0, 0, 2, 4, 5, 6]
        case .vocal: return [-4, -3, -2, 0, 2, 4, 4, 3, 1, 0]
        case .loudness: return [5, 4, 2, 0, -1, -1, 0, 2, 4, 5]
        }
    }

    /// Makes some room for the boost, so the limiter has less to hold back.
    var preamp: Double { -(gains.max() ?? 0) / 2 }

    static func matching(_ settings: EqualizerSettings) -> EqualizerPreset? {
        allCases.first { $0.gains == settings.gains && $0.preamp == settings.preamp }
    }
}

/// The curve the main thread sets and the audio thread reads, one whole value
/// at a time and without a lock. A row keeps the same box across engine
/// rebuilds, so a replacement starts on the current curve.
final class EqualizerBox {
    private let bands: ContiguousArray<AtomicFloatBox>
    private let preampLevel: AtomicFloatBox

    init(_ settings: EqualizerSettings) {
        bands = ContiguousArray((0..<EqualizerSettings.bandCount).map { _ in AtomicFloatBox(0) })
        preampLevel = AtomicFloatBox(0)
        update(settings)
    }

    /// A curve that is switched off reads as flat.
    func update(_ settings: EqualizerSettings) {
        let isActive = settings.isActive
        for index in 0..<EqualizerSettings.bandCount {
            bands[index].value = isActive ? Float(settings.gains[index]) : 0
        }
        preampLevel.value = isActive ? Float(settings.preamp) : 0
    }

    func gain(_ band: Int) -> Double { Double(bands[band].value) }
    var preamp: Double { Double(preampLevel.value) }
}

/// Ten peaking filters in series over an engine's rendered output.
///
/// `process` runs on the realtime audio thread: it allocates nothing, takes no
/// lock and touches only memory made in `init`. A moved band glides to its new
/// gain in short steps, because swapping a filter's coefficients in one go is
/// heard as a click. While the curve is flat and has settled, the samples are
/// not touched at all.
///
/// The filters are direct form I in double precision. That form keeps plain
/// input and output samples as its state, so the state stays valid while the
/// coefficients move, and a 31 Hz band needs the precision.
final class EqualizerProcessor {
    static let chunkFrames = 64
    /// About one octave per band.
    static let quality = 1.414
    /// Largest change of a band in one chunk, in decibels.
    private static let largestStep = 0.25
    private static let laneFrames = chunkFrames + 2
    private static let lanes = EqualizerSettings.bandCount + 1

    private let box: EqualizerBox
    private let sampleRate: Double
    private let channelCapacity: Int
    /// The input, then each band's output, each behind its last two samples.
    private let scratch: UnsafeMutablePointer<Double>
    /// Those two samples per lane, for every channel.
    private let history: UnsafeMutablePointer<Double>
    private let historyCount: Int
    /// b0, b1, b2, a1, a2 per band, the order vDSP_deq22D reads.
    private let coefficients: UnsafeMutablePointer<Double>
    private let current: UnsafeMutablePointer<Double>
    private var preamp: Double = 0
    private var isPrimed = false
    /// Frames still filtered after the curve became flat, while what the
    /// filters hold fades out.
    private var settlingFrames = 0

    init(box: EqualizerBox, sampleRate: Double, channelCapacity: Int) {
        self.box = box
        self.sampleRate = sampleRate
        self.channelCapacity = max(1, channelCapacity)
        historyCount = self.channelCapacity * Self.lanes * 2
        scratch = .allocate(capacity: Self.lanes * Self.laneFrames)
        scratch.initialize(repeating: 0, count: Self.lanes * Self.laneFrames)
        history = .allocate(capacity: historyCount)
        history.initialize(repeating: 0, count: historyCount)
        coefficients = .allocate(capacity: EqualizerSettings.bandCount * 5)
        coefficients.initialize(repeating: 0, count: EqualizerSettings.bandCount * 5)
        current = .allocate(capacity: EqualizerSettings.bandCount)
        current.initialize(repeating: 0, count: EqualizerSettings.bandCount)
        for band in 0..<EqualizerSettings.bandCount { updateCoefficients(band) }
    }

    deinit {
        scratch.deallocate()
        history.deallocate()
        coefficients.deallocate()
        current.deallocate()
    }

    /// A silent callback breaks continuity with the last rendered block, so
    /// the next one starts from clean filters already on the current curve.
    func reset() {
        history.update(repeating: 0, count: historyCount)
        isPrimed = false
        settlingFrames = 0
    }

    func process(_ buffers: UnsafeMutableAudioBufferListPointer, frames: Int) {
        guard frames > 0 else { return }
        if !isPrimed {
            isPrimed = true
            for band in 0..<EqualizerSettings.bandCount where current[band] != box.gain(band) {
                current[band] = box.gain(band)
                updateCoefficients(band)
            }
            preamp = box.preamp
        }
        guard !isFlat || settlingFrames > 0 else { return }

        var channels = 0
        for index in 0..<buffers.count where buffers[index].mData != nil {
            channels += Int(buffers[index].mNumberChannels)
        }
        guard channels > 0, channels <= channelCapacity else { return }

        var start = 0
        while start < frames {
            let count = min(Self.chunkFrames, frames - start)
            for band in 0..<EqualizerSettings.bandCount {
                let next = Self.glide(from: current[band], to: box.gain(band))
                guard next != current[band] else { continue }
                current[band] = next
                updateCoefficients(band)
            }
            let previousPreamp = preamp
            preamp = Self.glide(from: preamp, to: box.preamp)
            let level = pow(10, previousPreamp / 20)
            let step = (pow(10, preamp / 20) - level) / Double(count)

            var channelIndex = 0
            for index in 0..<buffers.count {
                let stride = Int(buffers[index].mNumberChannels)
                guard let data = buffers[index].mData, stride > 0 else { continue }
                let samples = data.assumingMemoryBound(to: Float.self) + start * stride
                for channel in 0..<stride {
                    filter(samples + channel, stride: stride, frames: count,
                           channel: channelIndex, level: level, step: step)
                    channelIndex += 1
                }
            }

            start += count
            if isFlat {
                settlingFrames -= count
                if settlingFrames <= 0 {
                    settlingFrames = 0
                    history.update(repeating: 0, count: historyCount)
                    return
                }
            } else {
                settlingFrames = Int(sampleRate / 4)
            }
        }
    }

    /// At rest on a flat curve, with none on its way.
    private var isFlat: Bool {
        guard preamp == 0, box.preamp == 0 else { return false }
        for band in 0..<EqualizerSettings.bandCount where current[band] != 0 || box.gain(band) != 0 {
            return false
        }
        return true
    }

    private static func glide(from value: Double, to target: Double) -> Double {
        abs(target - value) <= largestStep ? target : value + (target > value ? largestStep : -largestStep)
    }

    private func filter(_ samples: UnsafeMutablePointer<Float>, stride: Int, frames: Int,
                        channel: Int, level: Double, step: Double) {
        let state = history + channel * Self.lanes * 2
        for lane in 0..<Self.lanes {
            scratch[lane * Self.laneFrames] = state[lane * 2]
            scratch[lane * Self.laneFrames + 1] = state[lane * 2 + 1]
        }
        vDSP_vspdp(samples, vDSP_Stride(stride), scratch + 2, 1, vDSP_Length(frames))
        for band in 0..<EqualizerSettings.bandCount {
            vDSP_deq22D(scratch + band * Self.laneFrames, 1, coefficients + band * 5,
                        scratch + (band + 1) * Self.laneFrames, 1, vDSP_Length(frames))
        }
        let output = scratch + (Self.lanes - 1) * Self.laneFrames
        // One sample that is not a number would stay in the filters for good
        // and mute the app. Leave the chunk as it came and start clean.
        guard output[frames + 1].isFinite else {
            state.update(repeating: 0, count: Self.lanes * 2)
            return
        }
        for lane in 0..<Self.lanes {
            state[lane * 2] = scratch[lane * Self.laneFrames + frames]
            state[lane * 2 + 1] = scratch[lane * Self.laneFrames + frames + 1]
        }
        if level != 1 || step != 0 {
            var level = level
            var step = step
            vDSP_vrampmulD(output + 2, 1, &level, &step, output + 2, 1, vDSP_Length(frames))
        }
        vDSP_vdpsp(output + 2, 1, samples, vDSP_Stride(stride), vDSP_Length(frames))
    }

    private func updateCoefficients(_ band: Int) {
        let target = coefficients + band * 5
        let frequency = EqualizerSettings.frequencies[band]
        // A headset in a call can run at 16 kHz. A band it cannot carry stays
        // out of the way instead of folding back into the audible range.
        // One at 0 dB still runs: skipping it would cut off what it holds, a
        // click every time a fader passes the middle.
        guard frequency < sampleRate * 0.45 else {
            target[0] = 1
            for index in 1..<5 { target[index] = 0 }
            return
        }
        let amplitude = pow(10, current[band] / 40)
        let angle = 2 * Double.pi * frequency / sampleRate
        let alpha = sin(angle) / (2 * Self.quality)
        let scale = 1 / (1 + alpha / amplitude)
        target[0] = (1 + alpha * amplitude) * scale
        target[1] = -2 * cos(angle) * scale
        target[2] = (1 - alpha * amplitude) * scale
        target[3] = target[1]
        target[4] = (1 - alpha / amplitude) * scale
    }
}
