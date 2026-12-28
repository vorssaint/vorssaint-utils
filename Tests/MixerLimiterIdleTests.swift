// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreAudio
import Foundation

/// The lookahead limiter skips its per-frame envelope while it is at rest and
/// a block fits inside the ceiling. These checks hold that shortcut to the
/// full algorithm and compare the result with the original limiter.
enum MixerLimiterIdleTests {
    /// A per-frame reference over one flat interleaved signal.
    struct Reference {
        var delay: [Float]
        var position = 0
        var filled = 0
        var gain: Float = 1
        var target: Float = 1
        var attackFrames = 0
        var attackGain: Double = 1
        var attackStep: Double = 0
        var hold = 0
        let channels: Int
        let look = BoostLookaheadLimiter.lookaheadFrames
        /// Keep the old Float attack and stalled recovery for comparison.
        var original = false

        init(channels: Int) {
            self.channels = channels
            delay = [Float](repeating: 0, count: BoostLookaheadLimiter.lookaheadFrames * channels)
        }

        mutating func process(_ input: [Float], release: Float) -> [Float] {
            var out = input
            let ceiling = BoostLimiter.ceiling
            for frame in 0..<(input.count / channels) {
                var peak: Float = 0
                for c in 0..<channels { peak = max(peak, abs(input[frame * channels + c])) }
                var required = peak > ceiling ? ceiling / peak : 1
                if !original && peak * required > ceiling { required = required.nextDown }
                let over = required < 1
                if required < target {
                    target = required
                    if attackFrames == 0 { attackGain = Double(gain) }
                    let next = original ? Double((target - gain) / Float(look))
                                        : (Double(target) - attackGain) / Double(look)
                    attackStep = attackFrames > 0 ? min(attackStep, next) : next
                    attackFrames = look
                }
                if over { hold = look }
                if attackFrames > 0 {
                    attackGain += attackStep
                    gain = original ? gain + Float(attackStep) : Float(attackGain)
                    attackFrames -= 1
                    if gain <= target { gain = target; attackFrames = 0 }
                } else if over {
                } else if hold > 0 {
                    hold -= 1
                } else {
                    gain = 1 + (gain - 1) * release
                    if !original && 1 - gain < 5e-4 { gain = 1 }
                    target = gain
                }
                for c in 0..<channels {
                    let delayed = filled >= look ? delay[position * channels + c] : 0
                    delay[position * channels + c] = input[frame * channels + c]
                    out[frame * channels + c] = delayed * gain
                }
                position = (position + 1) % look
                if filled < look { filled += 1 }
            }
            return out
        }
    }

    /// One interleaved or planar run of the production limiter over `signal`
    /// (interleaved, `channels` wide), cut into blocks of `block` frames.
    static func run(_ signal: [Float], channels: Int, planar: Bool, block: Int,
                    limiter: BoostLookaheadBufferListLimiter? = nil,
                    release: Float = BoostLimiter.release(sampleRate: 48_000)) -> [Float] {
        let total = signal.count / channels
        let limiter = limiter ?? BoostLookaheadBufferListLimiter(channelCapacity: channels)
        var output = [Float](repeating: 0, count: signal.count)
        var start = 0
        while start < total {
            let frames = min(block, total - start)
            let buffers = planar ? channels : 1
            let width = planar ? 1 : channels
            let list = AudioBufferList.allocate(maximumBuffers: buffers)
            var storage: [UnsafeMutablePointer<Float>] = []
            for b in 0..<buffers {
                let pointer = UnsafeMutablePointer<Float>.allocate(capacity: frames * width)
                for f in 0..<frames {
                    for c in 0..<width {
                        pointer[f * width + c] = signal[(start + f) * channels + (planar ? b : c)]
                    }
                }
                storage.append(pointer)
                list[b] = AudioBuffer(mNumberChannels: UInt32(width),
                                      mDataByteSize: UInt32(frames * width * 4), mData: pointer)
            }
            _ = limiter.process(list, frames: frames, release: release)
            for b in 0..<buffers {
                for f in 0..<frames {
                    for c in 0..<width {
                        output[(start + f) * channels + (planar ? b : c)] = storage[b][f * width + c]
                    }
                }
                storage[b].deallocate()
            }
            free(list.unsafeMutablePointer)
            start += frames
        }
        return output
    }

    static func tone(_ amplitudes: [(Float, Int)], channels: Int) -> [Float] {
        var out: [Float] = []
        var n = 0
        for (amp, frames) in amplitudes {
            for _ in 0..<frames {
                let v = amp * Float(sin(2 * Double.pi * 440 * Double(n) / 48_000))
                for c in 0..<channels { out.append(c == 0 ? v : v * 0.6) }
                n += 1
            }
        }
        return out
    }

    static func maxDifference(_ a: [Float], _ b: [Float]) -> Float {
        zip(a, b).map { abs($0 - $1) }.max() ?? .infinity
    }

    static func run(_ suite: TestSuite) {
        let release = BoostLimiter.release(sampleRate: 48_000)
        // Quiet, over-ceiling burst, quiet again long enough to recover.
        let shape: [(Float, Int)] = [(0.3, 4_000), (1.6, 1_500), (0.3, 3_000), (0.5, 60_000), (0.9, 2_000)]

        for channels in [1, 2, 3] {
            let signal = tone(shape, channels: channels)
            var reference = Reference(channels: channels)
            let expected = reference.process(signal, release: release)
            for planar in [false, true] where !(planar && channels == 1) {
                for block in [64, 480, 512, 1_000, 4_096] {
                    let actual = run(signal, channels: channels, planar: planar, block: block)
                    // Only the settled gain may differ, by under 1e-6 per sample.
                    suite.expect(maxDifference(actual, expected) < 2e-6,
                                 "limiter matches the full algorithm: \(channels) ch, planar \(planar), block \(block)")
                }
            }
        }

        // Against the algorithm exactly as it was before the shortcut, which
        // left the gain stalled just under unity, the output stays within
        // 0.005 dB.
        let original = tone(shape, channels: 2)
        var untouched = Reference(channels: 2)
        untouched.original = true
        suite.expect(maxDifference(run(original, channels: 2, planar: false, block: 512),
                                   untouched.process(original, release: release)) < 6e-4,
                     "output stays within 0.005 dB of the limiter as it was")

        // Quiet material alone is delayed and otherwise untouched, bit for bit.
        let quiet = tone([(0.4, 9_000)], channels: 2)
        let delayed = [Float](repeating: 0, count: BoostLookaheadLimiter.lookaheadFrames * 2)
            + quiet.dropLast(BoostLookaheadLimiter.lookaheadFrames * 2)
        suite.expect(run(quiet, channels: 2, planar: false, block: 512) == Array(delayed),
                     "audio inside the ceiling passes bit-identical through the idle path")

        // The idle path engages only when it is safe.
        let probe = BoostLookaheadBufferListLimiter(channelCapacity: 2)
        _ = run(tone([(0.4, 2_000)], channels: 2), channels: 2, planar: false, block: 512, limiter: probe)
        suite.expect(probe.isIdle, "a quiet stream leaves the limiter idle")
        _ = run(tone([(1.6, 600)], channels: 2), channels: 2, planar: false, block: 512, limiter: probe)
        suite.expect(!probe.isIdle, "a block over the ceiling takes the full pass")
        _ = run(tone([(0.4, 220_000)], channels: 2), channels: 2, planar: false, block: 512, limiter: probe)
        suite.expect(probe.isIdle, "the limiter returns to idle once the gain has recovered")

        // Switching between the paths must not step the waveform: the same
        // stream through whole and tiny blocks is the same stream.
        // A smooth swell: the input itself has no step, so any step in the
        // output comes from the limiter or from switching paths.
        var switching: [Float] = []
        for n in 0..<60_000 {
            let swell = n < 3_000 ? 0 : max(0, 1 - abs(Float(n - 3_800)) / 800)
            let v = (0.4 + 1.0 * swell) * Float(sin(2 * Double.pi * 440 * Double(n) / 48_000))
            switching += [v, v]
        }
        suite.expect(maxDifference(run(switching, channels: 2, planar: false, block: 40_000),
                                   run(switching, channels: 2, planar: false, block: 37)) < 1e-6,
                     "block size does not change what the idle switch outputs")
        let switched = run(switching, channels: 2, planar: false, block: 480)
        var worstStep: Float = 0
        for frame in 1..<(switched.count / 2) {
            worstStep = max(worstStep, abs(switched[frame * 2] - switched[(frame - 1) * 2]))
        }
        suite.expect(worstStep < 0.06, "no discontinuity across the idle switch (step \(worstStep))")
        suite.expect(switched.allSatisfy { abs($0) <= BoostLimiter.ceiling + 0.0001 },
                     "nothing leaves above the ceiling across the switch")

        // A peak that is not a number never takes the idle path wrongly.
        var nan = tone([(0.3, 1_000)], channels: 1)
        nan[700] = .nan
        var nanReference = Reference(channels: 1)
        let nanExpected = nanReference.process(nan, release: release)
        let nanActual = run(nan, channels: 1, planar: false, block: 256)
        suite.expect(zip(nanActual, nanExpected).allSatisfy { $0.isNaN && $1.isNaN || abs($0 - $1) < 2e-6 },
                     "a NaN sample is handled as the full algorithm handles it")

        // A sample that is not a number must not hide a peak beside it: the
        // vector peak scan answers NaN for the whole buffer, and a block read
        // as quiet for that reason would leave unlimited.
        var hidden = tone([(0.3, 2_000)], channels: 2)
        hidden[2 * 1_100] = .nan
        hidden[2 * 1_150] = 1.6
        var hiddenReference = Reference(channels: 2)
        let hiddenExpected = hiddenReference.process(hidden, release: release)
        for planar in [false, true] {
            let hiddenActual = run(hidden, channels: 2, planar: planar, block: 512)
            suite.expect(zip(hiddenActual, hiddenExpected).allSatisfy { $0.isNaN && $1.isNaN || abs($0 - $1) < 2e-6 },
                         "a peak in a block with a NaN sample is limited as before, planar \(planar)")
            suite.expect(hiddenActual.allSatisfy { $0.isNaN || abs($0) <= BoostLimiter.ceiling + 0.0001 },
                         "a NaN sample does not let a peak out above the ceiling, planar \(planar)")
        }
    }
}
