// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Accelerate
import CoreAudio
import Foundation

/// Keeps boosted audio inside the output's range without chopping the tops
/// off the waveform.
///
/// A boost above 100% pushes loud material past full scale, and clamping the
/// overshoot sample by sample flattens every peak into a burst of harsh
/// crackle for as long as the sound stays loud (issue #326). What a booster
/// needs instead is a peak limiter: quiet passages get the full boost, and
/// when a peak would not fit, the whole signal is momentarily turned down by
/// just enough, which the ear reads as loudness rather than distortion.
///
/// The envelope rises instantly, so no sample ever lands above the ceiling,
/// and it falls back exponentially, so the gain does not chatter between two
/// nearby peaks. All channels of a frame share one gain: reducing them
/// together keeps the stereo image where it was.
///
/// One instance belongs to one audio stream. `process` runs on the realtime
/// audio thread; it allocates nothing and touches only this value.
struct BoostLimiter {
    /// Loudest sample the limiter lets out, about half a decibel below full
    /// scale so the device never receives a sample at the very edge.
    static let ceiling: Float = 0.944

    /// Round the linked gain down if multiplying it back would put the
    /// loudest channel one representable sample above the ceiling.
    static func limitingGain(forPeak peak: Float) -> Float {
        guard peak > ceiling else { return 1 }
        let gain = ceiling / peak
        return gain * peak > ceiling ? gain.nextDown : gain
    }

    /// How long the gain takes to recover after a peak, chosen so speech and
    /// music breathe naturally instead of pumping.
    static let releaseMilliseconds: Double = 160

    /// How much of the previous level survives one sample, so that the
    /// recovery lasts the same fraction of a second whatever the rate.
    ///
    /// This lives outside the limiter on purpose. A device can change its
    /// rate while the audio path stays up, which is exactly what a headset
    /// does when a call takes the microphone, and the engine has to be able
    /// to hand the limiter a new figure without reaching into the state the
    /// audio thread is using. An unreadable rate falls back to the common one.
    static func release(sampleRate: Double) -> Float {
        let rate = sampleRate.isFinite && sampleRate >= 8000 ? sampleRate : 48000
        return Float(exp(-1000.0 / (rate * releaseMilliseconds)))
    }

    private var envelope: Float = 0

    /// Limits `frames` frames of `channels` interleaved channels in place.
    /// Samples already inside the ceiling pass through bit-identical.
    mutating func process(_ samples: UnsafeMutablePointer<Float>, frames: Int, channels: Int,
                          release: Float) {
        guard frames > 0, channels > 0 else { return }
        var envelope = self.envelope
        let ceiling = Self.ceiling
        var base = 0
        for _ in 0..<frames {
            var peak: Float = 0
            for channel in 0..<channels {
                let magnitude = abs(samples[base + channel])
                if magnitude > peak { peak = magnitude }
            }
            // Instant attack, exponential decay toward the current level.
            envelope = peak > envelope ? peak : peak + (envelope - peak) * release
            if envelope > ceiling {
                let gain = Self.limitingGain(forPeak: envelope)
                for channel in 0..<channels {
                    samples[base + channel] *= gain
                }
            }
            base += channels
        }
        self.envelope = envelope
    }
}

/// Lookahead limiter for realtime output. It delays a very small block so a
/// peak is known before that sample is emitted, then moves one linked gain
/// toward the required level across that window. The delay storage is owned
/// by the engine and allocated before the audio callback starts.
final class BoostLookaheadLimiter {
    static let lookaheadFrames = 256

    private let channelCapacity: Int
    private var delay: ContiguousArray<Float>
    private var position = 0
    private var filledFrames = 0
    private var activeChannels = 0
    private var gain: Float = 1
    private var targetGain: Float = 1
    private var attackFrames = 0
    // A small step may round to zero in Float for the entire attack.
    private var attackGain: Double = 1
    private var attackStep: Double = 0
    private var holdFrames = 0

    init(channels: Int) {
        channelCapacity = max(channels, 1)
        delay = ContiguousArray(
            repeating: 0,
            count: Self.lookaheadFrames * channelCapacity)
    }

    @discardableResult
    func process(_ samples: UnsafeMutablePointer<Float>, frames: Int, channels: Int,
                 release: Float) -> Bool {
        guard frames > 0, channels > 0, channels <= channelCapacity else { return false }
        if channels != activeChannels {
            delay.withUnsafeMutableBufferPointer { buffer in
                buffer.initialize(repeating: 0)
            }
            position = 0
            filledFrames = 0
            gain = 1
            targetGain = 1
            attackFrames = 0
            attackStep = 0
            holdFrames = 0
            activeChannels = channels
        }
        var inputBase = 0
        for _ in 0..<frames {
            var peak: Float = 0
            for channel in 0..<channels {
                let magnitude = abs(samples[inputBase + channel])
                if magnitude > peak { peak = magnitude }
            }
            let requiredGain = BoostLimiter.limitingGain(forPeak: peak)
            let isOverCeiling = requiredGain < 1
            if requiredGain < targetGain {
                targetGain = requiredGain
                if attackFrames == 0 { attackGain = Double(gain) }
                let nextStep = (Double(targetGain) - attackGain) / Double(Self.lookaheadFrames)
                attackStep = attackFrames > 0 ? min(attackStep, nextStep) : nextStep
                // Restarting the deadline cannot violate an earlier one: the
                // existing, faster ramp is retained whenever that is needed.
                attackFrames = Self.lookaheadFrames
            }
            if isOverCeiling { holdFrames = Self.lookaheadFrames }

            if attackFrames > 0 {
                attackGain += attackStep
                gain = Float(attackGain)
                attackFrames -= 1
                if attackFrames == 0 || gain <= targetGain {
                    gain = targetGain
                    attackFrames = 0
                }
            } else if isOverCeiling {
                // Keep the full hold window; this frame is emitted only after
                // that window has elapsed.
            } else if holdFrames > 0 {
                holdFrames -= 1
            } else {
                gain = 1 + (gain - 1) * release
                targetGain = gain
            }

            let delayedBase = position * channelCapacity
            for channel in 0..<channels {
                let delayed = filledFrames >= Self.lookaheadFrames
                    ? delay[delayedBase + channel]
                    : 0
                delay[delayedBase + channel] = samples[inputBase + channel]
                samples[inputBase + channel] = delayed * gain
            }
            position += 1
            if position == Self.lookaheadFrames { position = 0 }
            if filledFrames < Self.lookaheadFrames { filledFrames += 1 }
            inputBase += channels
        }
        return true
    }
}

/// The same lookahead envelope across every buffer in an AudioBufferList.
/// Non-interleaved stereo and wider devices must receive one linked gain;
/// limiting each buffer independently moves the stereo image. Storage is
/// allocated with the engine, never in the realtime callback.
///
/// The callback touches only raw pointers: the delay line and the per-call
/// list of buffers live in memory made in `init`, so no Array access, no
/// generic iterator and no allocation reaches the audio thread.
///
/// While the envelope is at rest and every sample of a block is inside the
/// ceiling, the full pass would only delay that block, so that is all this
/// does: one peak scan and one copy instead of the per-frame envelope.
final class BoostLookaheadBufferListLimiter {
    private let channelCapacity: Int
    private let delay: UnsafeMutablePointer<Float>
    /// Whether a delayed frame was boosted when it entered the limiter.
    private let limitedFrames: UnsafeMutablePointer<Bool>
    /// Per call: the data pointer and channel count of each usable buffer.
    private let bufferData: UnsafeMutablePointer<UnsafeMutablePointer<Float>>
    private let bufferChannels: UnsafeMutablePointer<Int>
    private var position = 0
    private var filledFrames = 0
    private var activeChannels = 0
    private var gain: Float = 1
    private var targetGain: Float = 1
    private var attackFrames = 0
    // A small step may round to zero in Float for the entire attack.
    private var attackGain: Double = 1
    private var attackStep: Double = 0
    private var holdFrames = 0

    /// How close to unity the recovering gain may come before it is taken as
    /// unity. Repeated multiplication cannot reach 1 from below: once the
    /// remaining step is under half an ulp it rounds back to where it
    /// started, so the gain used to stall about 2e-4 short of 1 for good
    /// (0.002 dB) and the idle path could never engage.
    private static let unityTolerance: Float = 5e-4

    init(channelCapacity: Int) {
        self.channelCapacity = max(1, channelCapacity)
        let count = BoostLookaheadLimiter.lookaheadFrames * self.channelCapacity
        limitedFrames = .allocate(capacity: BoostLookaheadLimiter.lookaheadFrames)
        limitedFrames.initialize(repeating: false, count: BoostLookaheadLimiter.lookaheadFrames)
        delay = .allocate(capacity: count)
        delay.initialize(repeating: 0, count: count)
        bufferData = .allocate(capacity: self.channelCapacity)
        bufferChannels = .allocate(capacity: self.channelCapacity)
    }

    deinit {
        delay.deallocate()
        limitedFrames.deallocate()
        bufferData.deallocate()
        bufferChannels.deallocate()
    }

    /// Called only by the IO callback. The next valid buffer clears the
    /// delay and envelope before rendering, without allocating new storage.
    func reset() {
        activeChannels = 0
    }

    /// Whether the envelope is at rest: no gain reduction applied, pending or
    /// held. Only then can a block that stays inside the ceiling be delayed
    /// without running the per-frame state.
    var isIdle: Bool {
        gain == 1 && targetGain == 1 && attackFrames == 0 && holdFrames == 0
    }

    @discardableResult
    func process(_ buffers: UnsafeMutableAudioBufferListPointer,
                 frames: Int,
                 release: Float, limitingFrames: Range<Int>? = nil) -> Bool {
        guard frames > 0 else { return false }
        var channels = 0
        for index in 0..<buffers.count where buffers[index].mData != nil {
            channels += Int(buffers[index].mNumberChannels)
        }
        guard channels > 0, channels <= channelCapacity else { return false }
        var used = 0
        for index in 0..<buffers.count {
            let count = Int(buffers[index].mNumberChannels)
            guard let data = buffers[index].mData, count > 0 else { continue }
            bufferData[used] = data.assumingMemoryBound(to: Float.self)
            bufferChannels[used] = count
            used += 1
        }
        let lookahead = BoostLookaheadLimiter.lookaheadFrames
        if channels != activeChannels {
            delay.update(repeating: 0, count: lookahead * channelCapacity)
            limitedFrames.update(repeating: false, count: lookahead)
            position = 0
            filledFrames = 0
            gain = 1
            targetGain = 1
            attackFrames = 0
            attackStep = 0
            holdFrames = 0
            activeChannels = channels
        }

        let ceiling = BoostLimiter.ceiling
        // Nothing to limit: delay the block and leave the envelope alone. The
        // peak scan answers "not a number" for a buffer that holds one, even
        // next to a sample over the ceiling. That answer fails the comparison,
        // so the block takes the full pass, which skips that one sample as it
        // always did and still limits the rest.
        var restsInsideCeiling = filledFrames >= lookahead && isIdle
        if restsInsideCeiling {
            for index in 0..<used {
                var bufferPeak: Float = 0
                vDSP_maxmgv(bufferData[index], 1, &bufferPeak,
                            vDSP_Length(frames * bufferChannels[index]))
                guard bufferPeak <= ceiling else {
                    restsInsideCeiling = false
                    break
                }
            }
        }

        for frame in 0..<frames {
            let limiting = limitingFrames?.contains(frame) ?? true
            let delayedBase = position * channelCapacity
            let limitDelayedFrame = limitedFrames[position]
            limitedFrames[position] = limiting
            if restsInsideCeiling {
                var channelIndex = delayedBase
                for index in 0..<used {
                    let count = bufferChannels[index]
                    let samples = bufferData[index] + frame * count
                    for channel in 0..<count {
                        let delayed = delay[channelIndex]
                        delay[channelIndex] = samples[channel]
                        samples[channel] = delayed
                        channelIndex += 1
                    }
                }
                position += 1
                if position == lookahead { position = 0 }
                continue
            }

            var peak: Float = 0
            for index in 0..<used {
                let count = bufferChannels[index]
                let samples = bufferData[index] + frame * count
                for channel in 0..<count {
                    peak = max(peak, abs(samples[channel]))
                }
            }

            let requiredGain = limiting ? BoostLimiter.limitingGain(forPeak: peak) : 1
            let isOverCeiling = requiredGain < 1
            if requiredGain < targetGain {
                targetGain = requiredGain
                if attackFrames == 0 { attackGain = Double(gain) }
                let nextStep = (Double(targetGain) - attackGain) / Double(lookahead)
                attackStep = attackFrames > 0 ? min(attackStep, nextStep) : nextStep
                // Restarting the deadline cannot violate an earlier one: the
                // existing, faster ramp is retained whenever that is needed.
                attackFrames = lookahead
            }
            if isOverCeiling { holdFrames = lookahead }

            if attackFrames > 0 {
                attackGain += attackStep
                gain = Float(attackGain)
                attackFrames -= 1
                if attackFrames == 0 || gain <= targetGain {
                    gain = targetGain
                    attackFrames = 0
                }
            } else if isOverCeiling {
                // Keep the full hold window; this frame is emitted only after
                // that window has elapsed.
            } else if holdFrames > 0 {
                holdFrames -= 1
            } else {
                gain = 1 + (gain - 1) * release
                if 1 - gain < Self.unityTolerance { gain = 1 }
                targetGain = gain
            }

            let isFilled = filledFrames >= lookahead
            var channelIndex = delayedBase
            for index in 0..<used {
                let count = bufferChannels[index]
                let samples = bufferData[index] + frame * count
                for channel in 0..<count {
                    let delayed = isFilled ? delay[channelIndex] : 0
                    delay[channelIndex] = samples[channel]
                    samples[channel] = limitDelayedFrame ? delayed * gain : delayed
                    channelIndex += 1
                }
            }
            position += 1
            if position == lookahead { position = 0 }
            if filledFrames < lookahead { filledFrames += 1 }
        }
        return true
    }
}

/// Zero-lookahead fallback for an unexpected output shape. It still links all
/// buffers, so the whole callback has one latency and one gain.
struct BoostBufferListLimiter {
    private var envelope: Float = 0

    mutating func process(_ buffers: UnsafeMutableAudioBufferListPointer,
                          frames: Int,
                          release: Float, limitingFrames: Range<Int>? = nil) {
        guard frames > 0 else { return }
        for frame in 0..<frames {
            guard limitingFrames?.contains(frame) ?? true else {
                envelope = 0
                continue
            }
            var peak: Float = 0
            for buffer in buffers {
                let channels = Int(buffer.mNumberChannels)
                guard channels > 0,
                      let samples = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                let base = frame * channels
                for channel in 0..<channels { peak = max(peak, abs(samples[base + channel])) }
            }
            envelope = peak > envelope ? peak : peak + (envelope - peak) * release
            guard envelope > BoostLimiter.ceiling else { continue }
            let gain = BoostLimiter.limitingGain(forPeak: envelope)
            for buffer in buffers {
                let channels = Int(buffer.mNumberChannels)
                guard channels > 0,
                      let samples = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                let base = frame * channels
                for channel in 0..<channels { samples[base + channel] *= gain }
            }
        }
    }
}
