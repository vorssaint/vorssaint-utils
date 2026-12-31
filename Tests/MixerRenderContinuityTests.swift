// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreAudio
import Foundation

/// Runs the production IO callback without touching an audio device. The tap
/// can supply fewer frames than the output clock consumes, or no buffer at all.
enum MixerRenderContinuityTests {
    final class FloatBox {
        var value: Float
        init(_ value: Float) { self.value = value }
    }

    final class Counter {
        var value = 0
        func increment() { value += 1 }
    }

    final class Configuration {
        var canRender = true
    }

    final class Renderer {
        let box: MixerGainBox
        let compensation = FloatBox(1)
        let release = FloatBox(BoostLimiter.release(sampleRate: 48_000))
        let ramp = TapLevelRamp()
        let appliedGain = MixerRender.AppliedGain()
        let cycles = Counter()
        let signal = FloatBox(0)
        let configuration = Configuration()
        let tapChannels: Int
        let limiterBox: LimiterBox

        init(tapChannels: Int = 2, channelCapacity: Int? = nil, gainBox: MixerGainBox = MixerGainBox(1)) {
            box = gainBox
            self.tapChannels = tapChannels
            limiterBox = LimiterBox(channelCapacity: channelCapacity ?? tapChannels)
        }

        func render(_ source: [Float]?, frames: Int, layout: [UInt32],
                    microphone: [Float]? = nil) -> [Float] {
            let input = AudioBufferList.allocate(maximumBuffers: microphone == nil ? 1 : 2)
            let samples = UnsafeMutablePointer<Float>.allocate(capacity: max(1, source?.count ?? 0))
            if let source { samples.update(from: source, count: source.count) }
            let microphoneSamples = microphone.map { values -> UnsafeMutablePointer<Float> in
                let pointer = UnsafeMutablePointer<Float>.allocate(capacity: max(1, values.count))
                pointer.update(from: values, count: values.count)
                return pointer
            }
            if let microphone {
                input[0] = AudioBuffer(mNumberChannels: UInt32(tapChannels),
                                       mDataByteSize: UInt32(microphone.count * MemoryLayout<Float>.size),
                                       mData: microphoneSamples.map { UnsafeMutableRawPointer($0) })
            }
            input[input.count - 1] = AudioBuffer(
                mNumberChannels: UInt32(tapChannels),
                mDataByteSize: UInt32((source?.count ?? 0) * MemoryLayout<Float>.size),
                mData: source == nil ? nil : samples)
            let output = AudioBufferList.allocate(maximumBuffers: layout.count)
            let storage = layout.map { channels -> UnsafeMutablePointer<Float> in
                let pointer = UnsafeMutablePointer<Float>.allocate(capacity: frames * Int(channels))
                pointer.initialize(repeating: -99, count: frames * Int(channels))
                return pointer
            }
            defer {
                storage.forEach { $0.deallocate() }
                samples.deallocate()
                microphoneSamples?.deallocate()
                free(input.unsafeMutablePointer)
                free(output.unsafeMutablePointer)
            }
            for index in layout.indices {
                output[index] = AudioBuffer(mNumberChannels: layout[index],
                                            mDataByteSize: UInt32(frames * Int(layout[index]) * MemoryLayout<Float>.size),
                                            mData: storage[index])
            }
            var now = AudioTimeStamp()
            process(now: &now, input: input.unsafePointer, output: output.unsafeMutablePointer)
            return (0..<frames).flatMap { frame in
                layout.indices.flatMap { index in
                    (0..<Int(layout[index])).map { storage[index][frame * Int(layout[index]) + $0] }
                }
            }
        }
    }

    private static func transparentUnity(_ suite: TestSuite) {
        let frames = 1024
        for gain: Float in [0.25, 1] {
            let source = (0..<frames).flatMap { frame -> [Float] in
                let sample = Float(1.2 * sin(2 * Double.pi * 997 * Double(frame) / 48_000))
                return [sample, sample * 0.8]
            }
            let renderer = Renderer()
            renderer.box.value = gain
            let result = renderer.render(source, frames: frames, layout: [2])
            let expected = Array(repeating: Float.zero, count: 256 * 2)
                + source.prefix((frames - 256) * 2).map { $0 * gain }
            suite.expect(result == expected,
                         "unboosted gain \(gain) preserves PCM exactly after the existing delay, including native overrange samples")
        }
        let renderer = Renderer()
        var rendered: [Float] = [], expected: [Float] = [], protected: [Bool] = []
        var previousGain: Float = 1
        for (frames, gain) in [(300, Float(1)), (127, Float(1.15)), (300, Float(1)),
                               (111, Float(0.5)), (129, Float(1.5)), (300, Float(1)),
                               (300, Float(1))] {
            renderer.box.value = gain
            let source = Array(repeating: [Float(0.99), Float(0.7)], count: frames).flatMap { $0 }
            rendered += renderer.render(source, frames: frames, layout: [2])
            for frame in 0..<frames {
                let fraction = Float(frame) / Float(frames)
                let applied = previousGain + fraction * (gain - previousGain)
                expected += [source[frame * 2] * applied, source[frame * 2 + 1] * applied]
                protected += [applied > 1, applied > 1]
            }
            previousGain = gain
        }
        renderer.box.value = 1
        rendered += renderer.render(Array(repeating: 0, count: 256 * 2), frames: 256, layout: [2])
        let aligned = Array(rendered.dropFirst(256 * 2))
        suite.expect(aligned.count == expected.count && zip(aligned.indices, aligned).allSatisfy { index, value in
            protected[index] ? abs(value) <= BoostLimiter.ceiling + 0.0001 : abs(value - expected[index]) < 0.00001
        }, "boost protection follows ramped and delayed frames across 100% without attenuating unboosted samples")
        suite.expect(aligned.allSatisfy { $0 > 0 },
                     "switching limiter protection across100% keeps the same filled delay and introduces no silent gap")
        let compensated = Renderer()
        compensated.compensation.value = 2
        let native = compensated.render(Array(repeating: 0.6, count: 512 * 2), frames: 512, layout: [2])
        suite.expect(native == Array(repeating: Float.zero, count: 256 * 2)
                     + Array(repeating: Float(1.2), count: 256 * 2),
                     "restoring tap attenuation at requested unity is not a user boost and must not enable limiting")
        let fallback = Renderer(channelCapacity: 1)
        let direct = Array(repeating: Float(1.2), count: 128 * 2)
        suite.expect(fallback.render(direct, frames: 128, layout: [2]) == direct,
                     "the unexpected-layout fallback also leaves unboosted native PCM unchanged")
    }

    static func run(_ suite: TestSuite) {
        transparentUnity(suite)
        silentStartupGainChange(suite)
        boostedOutput(suite)
        browserPlayback(suite)
        muteDuringSilentCallbacks(suite)
        for channels in [2, 8, 16, 32] {
            let frames = 768
            var source: [Float] = []
            source.reserveCapacity(frames * channels)
            for frame in 0..<frames {
                for channel in 0..<channels {
                    let amplitude: Float = 0.3 * Float(channel + 1) / Float(channels)
                    let frequency = Double(220 + channel * 11)
                    let angularFrequency = 2.0 * Double.pi * frequency
                    let phase = angularFrequency * Double(frame) / 48_000.0
                    source.append(amplitude * Float(sin(phase)))
                }
            }
            // The physical device records before the tap in the aggregate.
            // Give it the same shape so only its position distinguishes it.
            let microphone = Array(repeating: Float(0.75), count: frames * channels)
            for layout in [[UInt32(channels)], Array(repeating: UInt32(1), count: channels)] {
                for gain: Float in [0.9801, 1.5] {
                    let renderer = Renderer(tapChannels: channels)
                    renderer.box.value = gain
                    let rendered = renderer.render(source, frames: frames, layout: layout,
                                                   microphone: microphone)
                    let expected = Array(repeating: Float.zero, count: 256 * channels)
                        + source.prefix((frames - 256) * channels).map { $0 * gain }
                    let error = zip(rendered, expected).map { abs($0 - $1) }.max() ?? .infinity
                    suite.expect(rendered.count == expected.count && error < 0.00001,
                                 "a \(channels)-channel tap preserves every channel at gain \(gain), excluding the microphone (layout \(layout), maximum error \(error))")
                    suite.expect(renderer.cycles.value == 1,
                                 "a valid multichannel tap advances render progress")

                    // A changed format invalidates the engine while delayed
                    // samples still exist. None may escape under the new format.
                    renderer.configuration.canRender = false
                    let invalid = renderer.render(source, frames: frames, layout: layout,
                                                  microphone: microphone)
                    suite.expect(invalid == Array(repeating: Float.zero, count: frames * channels)
                                    && renderer.cycles.value == 1,
                                 "an invalidated \(channels)-channel format silences the output without draining the old lookahead or advancing progress")
                    renderer.configuration.canRender = true
                    let resumed = renderer.render(Array(repeating: 0.1, count: source.count),
                                                   frames: frames, layout: layout)
                    let resumedExpected = Array(repeating: Float.zero, count: 256 * channels)
                        + Array(repeating: Float(0.1) * gain, count: (frames - 256) * channels)
                    suite.expect(zip(resumed, resumedExpected).allSatisfy { abs($0 - $1) < 0.00001 },
                                 "resuming an unchanged format discards all samples queued before suspension")
                }
            }
        }

        let emptyTap = Renderer(tapChannels: 32)
        let missing = emptyTap.render(nil, frames: 512, layout: [32],
                                      microphone: Array(repeating: 0.75, count: 512 * 32))
        suite.expect(missing.allSatisfy { $0 == 0 } && emptyTap.cycles.value == 0,
                     "a wide tap with no data never selects the microphone before it")

        let unformatted = AudioBufferList.allocate(maximumBuffers: 1)
        let raw = UnsafeMutableRawPointer.allocate(byteCount: 7, alignment: 1)
        raw.initializeMemory(as: UInt8.self, repeating: 0x7f, count: 7)
        unformatted[0] = AudioBuffer(mNumberChannels: 2, mDataByteSize: 5, mData: raw)
        MixerRender.silence(unformatted)
        let bytes = Array(UnsafeBufferPointer(start: raw.assumingMemoryBound(to: UInt8.self), count: 7))
        suite.expect(bytes == [0, 0, 0, 0, 0, 0x7f, 0x7f],
                     "suspension zeros every output byte without assuming Float32 or overrunning the buffer")
        raw.deallocate()
        free(unformatted.unsafeMutablePointer)

        // Each gap follows live audio, so the lookahead still owns samples
        // that must be emitted before the silence reaches the output.
        let blocks: [(input: Int?, output: Int)] = [
            (1_024, 1_024), (128, 512), (512, 512), (nil, 512),
            (512, 512), (0, 512), (512, 512), (1_024, 1_024),
        ]
        for layout: [UInt32] in [[2], [1, 1], [1]] {
            for amplitude: Float in [0.4, 1.2] {
                let renderer = Renderer()
                renderer.box.value = 1.5
                var timeline: [Float] = []
                var rendered: [Float] = []
                var offset = 0
                for block in blocks {
                    let source = block.input.map { count in
                        (0..<count).flatMap { frame -> [Float] in
                            let sample = amplitude * Float(sin(2 * Double.pi * 440 * Double(offset + frame) / 48_000))
                            return [sample, sample * 0.5]
                        }
                    }
                    timeline += source ?? []
                    timeline += Array(repeating: 0, count: (block.output - (block.input ?? 0)) * 2)
                    rendered += renderer.render(source, frames: block.output, layout: layout)
                    offset += block.output
                }
                let reference = Renderer()
                reference.box.value = renderer.box.value
                let expected = reference.render(timeline, frames: offset, layout: layout)
                let error = zip(rendered, expected).map { abs($0 - $1) }.max() ?? .infinity
                suite.expect(rendered.count == expected.count && error < 0.00001,
                             "short, missing and empty tap blocks preserve the output timeline (layout \(layout), amplitude \(amplitude), maximum error \(error))")
                suite.expect(renderer.cycles.value == 6,
                             "only callbacks with source frames advance the engine's progress")
                suite.expect(rendered.allSatisfy { $0.isFinite && abs($0) <= BoostLimiter.ceiling + 0.0001 },
                             "gaps and resumption keep amplified output inside the ceiling")
            }
        }

        let tail = Renderer()
        _ = tail.render(Array(repeating: 0.4, count: 512 * 2), frames: 512, layout: [2])
        let drained = tail.render(nil, frames: 512, layout: [2])
        suite.expect(drained == Array(repeating: 0.4, count: 256 * 2) + Array(repeating: 0, count: 256 * 2),
                     "a missing tap drains the valid lookahead tail before emitting silence")
        let resumed = tail.render(Array(repeating: 0.2, count: 512 * 2), frames: 512, layout: [2])
        suite.expect(resumed == Array(repeating: 0, count: 256 * 2) + Array(repeating: 0.2, count: 256 * 2),
                     "resuming after a gap never replays audio from before the gap")

        let limiter = Renderer.LimiterBox(channelCapacity: 2)
        let output = AudioBufferList.allocate(maximumBuffers: 2)
        let left = UnsafeMutablePointer<Float>.allocate(capacity: 65)
        let right = UnsafeMutablePointer<Float>.allocate(capacity: 65)
        left.initialize(repeating: 0.4, count: 65)
        right.initialize(repeating: 0.2, count: 65)
        defer {
            left.deallocate()
            right.deallocate()
            free(output.unsafeMutablePointer)
        }
        for index in 0..<2 {
            output[index] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 0, mData: nil)
        }
        limiter.process(output, release: BoostLimiter.release(sampleRate: 48_000), requestedGain: 1.5, renderedFrames: 0)
        output[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 64 * 4, mData: left)
        output[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 32 * 4, mData: right)
        limiter.process(output, release: BoostLimiter.release(sampleRate: 48_000), requestedGain: 1.5, renderedFrames: 32)
        suite.expect(Array(UnsafeBufferPointer(start: left, count: 65))
                        == Array(repeating: 0, count: 32) + Array(repeating: 0.4, count: 33)
                     && Array(UnsafeBufferPointer(start: right, count: 65))
                        == Array(repeating: 0, count: 32) + Array(repeating: 0.2, count: 33),
                     "inactive outputs leave the delay untouched and unequal buffers stop at their common writable bound")
    }

    private static func silentStartupGainChange(_ suite: TestSuite) {
        let frames = 512
        let delay = BoostLookaheadLimiter.lookaheadFrames
        for (before, after): (Float, Float) in [(0.25, 4), (4, 1)] {
            let renderer = Renderer()
            renderer.box.value = before
            renderer.compensation.value = 2
            _ = renderer.render(Array(repeating: 0, count: frames * 2), frames: frames, layout: [2])
            renderer.box.value = after
            let source = Array(repeating: Float(0.6), count: frames * 2)
            let first = renderer.render(source, frames: frames, layout: [2])
            let next = renderer.render(source, frames: frames, layout: [2])
            let audible = Array((first + next).dropFirst(delay * 2))
            if after > 1 {
                suite.expect(audible.allSatisfy { $0.isFinite && $0 > 0 && $0 <= BoostLimiter.ceiling },
                             "silent startup resets boost classification before the first fully boosted block")
            } else {
                suite.expect(audible.allSatisfy { $0 == 1.2 },
                             "silent startup resets boost classification before compensated native unity playback")
            }
        }
    }

    /// Exercise the device callback and the AirPlay feed, including the first
    /// frame after lookahead. Neither path opens a device or starts a renderer.
    private static func boostedOutput(_ suite: TestSuite) {
        let frames = 512
        let delay = BoostLookaheadLimiter.lookaheadFrames
        for amplitude: Float in [0.1, 0.95] {
            let samples = Array(repeating: amplitude, count: frames * 2)
            for airPlay in [false, true] {
                let renderer = Renderer()
                let ring = AudioRingBuffer(capacityFrames: frames)
                let mix = MixingAudioSource()
                mix.setBuffer(ring, forKey: "fixture")
                func output(_ volume: Double) -> [Float] {
                    let gain = MixerRoutingSupport.gain(forVolume: volume)
                    if airPlay {
                        ring.write(frames: samples, frameCount: frames, gain: gain)
                        var pcm = [Int16](repeating: 0, count: samples.count)
                        mix.readFrames(into: &pcm, frameCount: frames)
                        return pcm.map { Float($0) / 32_767 }
                    }
                    renderer.box.value = gain
                    return renderer.render(samples, frames: frames, layout: [2])
                }
                let path = airPlay ? "AirPlay" : "device"
                let first = output(2)
                let expected = min(amplitude * 4, BoostLimiter.ceiling)
                suite.expect(first.prefix(delay * 2).allSatisfy { $0 == 0 }
                             && first.dropFirst(delay * 2).allSatisfy { abs($0 - expected) < 0.00004 },
                             "\(path) first boost of \(amplitude) gives \(first[delay * 2]), expected \(expected)")
                suite.expect(first.allSatisfy { $0.isFinite && abs($0) <= BoostLimiter.ceiling },
                             "\(path) first peak stays within the ceiling")
                var previous = expected
                for level in [0.99, 1, 1.01, 1.5, 2, 1] {
                    let transition = output(level)
                    let settled = output(level)
                    let block = transition + settled
                    let ceiling = airPlay ? BoostLimiter.ceiling : max(amplitude, BoostLimiter.ceiling)
                    suite.expect(block.allSatisfy { $0.isFinite && $0 > 0 && $0 <= ceiling },
                                 "\(path) stays audible through \(level), preserving native unboosted peaks")
                    if level > 1 {
                        suite.expect(settled.suffix(delay * 2).allSatisfy { $0 <= BoostLimiter.ceiling },
                                     "\(path) settled boosted samples stay limited at \(level)")
                    }
                    if amplitude == 0.1 {
                        let target = amplitude * Float(level * level)
                        let step = abs(target - previous) / Float(frames)
                        suite.expect(abs(block[delay * 2] - previous) < 0.00004
                                     && zip(block, block.dropFirst(2)).allSatisfy { abs($0 - $1) <= step + 0.00004 },
                                     "\(path) slides from \(previous) to \(target) without a block-edge jump")
                        suite.expectClose(Double(settled.last!), Double(target), "\(path) settles at \(level)")
                        previous = target
                    }
                }
            }
        }
    }

    private static func browserPlayback(_ suite: TestSuite) {
        let frames = 512
        let quiet = Array(repeating: Float.zero, count: frames * 2)
        let tone = Array(repeating: Float(0.25), count: frames * 2)
        let bounded = Renderer()
        _ = bounded.render(quiet + [0, -0.01], frames: frames, layout: [2])
        _ = bounded.render(quiet + [-0.01], frames: frames + 1, layout: [2])
        suite.expect(bounded.signal.value == 0,
                     "unwritten frames and an incomplete stereo pair cannot prove capture")
        _ = bounded.render(quiet + [0, -0.00001], frames: frames + 1, layout: [2])
        suite.expect(bounded.signal.value == 1, "a quiet last sample on the right channel proves capture")
        for volume in [0.7, 1.25, 0] {
            let renderer = Renderer()
            renderer.box.value = MixerRoutingSupport.gain(forVolume: volume)
            let first = renderer.render(quiet, frames: frames, layout: [2], microphone: tone)
            suite.expect(first == quiet && renderer.cycles.value == 1 && renderer.signal.value == 0,
                         "silent tap frames advance the clock without borrowing a device input's signal")
            let second = renderer.render(tone, frames: frames, layout: [2], microphone: quiet)
            let expected = Float(0.25) * renderer.box.value
            suite.expect(second.suffix(frames).allSatisfy { abs($0 - expected) < 0.00001 }
                         && renderer.signal.value == 1 && renderer.cycles.value == 2,
                         "the first valid tap block at \(volume) proves capture even when intentionally muted")
            for level in [0.99, 1, 1.01, 1] {
                renderer.box.value = MixerRoutingSupport.gain(forVolume: level)
                _ = renderer.render(tone, frames: frames, layout: [2])
                let steady = renderer.render(tone, frames: frames, layout: [2])
                let target = Float(0.25) * renderer.box.value
                suite.expect(steady.allSatisfy { $0 > 0 } && abs(steady.last! - target) < 0.00001,
                             "the playing tap stays audible across \(level) after starting at \(volume)")
            }
            _ = renderer.render(quiet, frames: frames, layout: [2])
            suite.expect(renderer.signal.value == 1, "a natural pause does not erase proof of a working tap")
        }
    }

    /// A mute can arrive long before the next tap buffer. The production
    /// callback must forget the audible gain across a gap, while a later
    /// unmute during continuous rendering must still fade in normally.
    private static func muteDuringSilentCallbacks(_ suite: TestSuite) {
        let frames = 512
        let source = Array(repeating: Float(0.4), count: frames * 2)
        let gaps: [(name: String, source: [Float]?, suspended: Bool)] = [
            ("missing tap", nil, false),
            ("empty tap", [], false),
            ("suspended callback", source, true),
        ]
        for layout: [UInt32] in [[2], [1, 1], [1]] {
            let channels = Int(layout.reduce(0, +))
            for gap in gaps {
                let renderer = Renderer()
                renderer.box.value = 0.5
                _ = renderer.render(source, frames: frames, layout: layout)
                renderer.configuration.canRender = !gap.suspended
                _ = renderer.render(gap.source, frames: frames, layout: layout)
                renderer.box.value = 0
                let silent = renderer.render(gap.source, frames: frames, layout: layout)
                let progressDuringGap = renderer.cycles.value
                renderer.configuration.canRender = true
                let resumed = renderer.render(source, frames: frames, layout: layout)
                let held = renderer.render(source, frames: frames, layout: layout)
                suite.expect(silent.allSatisfy { $0 == 0 }
                                && resumed.allSatisfy { $0 == 0 }
                                && held.allSatisfy { $0 == 0 },
                             "muting during a \(gap.name) keeps resumed audio silent (layout \(layout))")
                suite.expect(progressDuringGap == 1 && renderer.cycles.value == 3,
                             "a \(gap.name) does not advance capture progress while a resumed muted tap does")

                renderer.box.value = 0.5
                let faded = renderer.render(source, frames: frames, layout: layout)
                let settled = renderer.render(source, frames: frames, layout: layout)
                let expected = (0..<(2 * frames)).flatMap { frame -> [Float] in
                    let sourceFrame = frame - BoostLookaheadLimiter.lookaheadFrames
                    let gain: Float = sourceFrame < 0
                        ? 0 : min(Float(sourceFrame) / Float(frames), 1) * 0.5
                    return Array(repeating: Float(0.4) * gain, count: channels)
                }
                let actual = faded + settled
                let error = zip(actual, expected).map { abs($0 - $1) }.max() ?? .infinity
                suite.expect(actual.count == expected.count && error < 0.000001,
                             "unmuting after a \(gap.name) still slides across the next continuous block (layout \(layout), maximum error \(error))")
            }
        }
    }
}
