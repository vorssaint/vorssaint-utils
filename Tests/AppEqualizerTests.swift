// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreAudio
import Foundation

/// The equalizer's real filters over synthetic audio. No device or tap.
enum AppEqualizerTests {
    static func run(_ suite: TestSuite) {
        storage(suite)
        flatIsUntouched(suite)
        frequencyResponse(suite)
        layoutsAndBlocks(suite)
        glides(suite)
        recovers(suite)
    }

    private static func curve(_ band: Int? = nil, _ gain: Double = 0, preamp: Double = 0) -> EqualizerSettings {
        var settings = EqualizerSettings(isEnabled: true, preamp: preamp)
        if let band { settings.gains[band] = gain }
        return settings
    }

    /// Runs interleaved audio through `processor` in blocks.
    private static func render(_ processor: EqualizerProcessor, _ input: [Float], channels: Int = 1,
                               block: Int = 512, beforeBlock: (Int) -> Void = { _ in }) -> [Float] {
        var output = input
        let frames = input.count / channels
        output.withUnsafeMutableBufferPointer { samples in
            var start = 0
            while start < frames {
                let count = min(block, frames - start)
                beforeBlock(start)
                var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(
                    mNumberChannels: UInt32(channels), mDataByteSize: UInt32(count * channels * 4),
                    mData: samples.baseAddress! + start * channels))
                processor.process(UnsafeMutableAudioBufferListPointer(&list), frames: count)
                start += count
            }
        }
        return output
    }

    private static func tone(_ frequency: Double, rate: Double = 48000, frames: Int = 48000,
                             level: Float = 0.1) -> [Float] {
        (0..<frames).map { level * Float(sin(2 * Double.pi * frequency * Double($0) / rate)) }
    }

    /// Level change of a tone over its last half, once the filters settled.
    private static func change(_ frequency: Double, _ settings: EqualizerSettings, rate: Double = 48000) -> Double {
        let input = tone(frequency, rate: rate, frames: Int(rate))
        let output = render(EqualizerProcessor(box: EqualizerBox(settings), sampleRate: rate,
                                               channelCapacity: 2), input)
        func energy(_ samples: [Float]) -> Double {
            samples[(samples.count / 2)...].reduce(0) { $0 + Double($1) * Double($1) }
        }
        return 10 * log10(energy(output) / energy(input))
    }

    private static func storage(_ suite: TestSuite) {
        var settings = curve(3, -4.5, preamp: -2)
        suite.expect(EqualizerSettings(stored: settings.stored) == settings, "a curve survives being stored")
        settings.gains[0] = 40
        suite.expect(EqualizerSettings(stored: settings.stored)?.gains[0] == 12, "a stored gain is held to the range")
        let short: [String: Any] = ["enabled": true, "preamp": 0.0, "bands": [1.0]]
        let broken: [String: Any] = ["enabled": true, "preamp": Double.nan, "bands": settings.gains]
        suite.expect(EqualizerSettings(stored: short) == nil && EqualizerSettings(stored: broken) == nil
                     && EqualizerSettings(stored: "x") == nil, "a damaged curve is dropped")
        suite.expect(EqualizerSettings.saved(["good": curve(1, 3).stored, "bad": 4]).keys.sorted() == ["good"],
                     "one damaged entry does not take the others with it")
        var off = curve(2, 6)
        off.isEnabled = false
        suite.expect(!off.isActive && !curve().isActive && curve(2, 6).isActive && curve(preamp: -3).isActive,
                     "only a curve that is on and not flat needs a tap")
        for preset in EqualizerPreset.allCases {
            suite.expect(preset.gains.count == EqualizerSettings.bandCount
                         && preset.gains.allSatisfy(EqualizerSettings.range.contains)
                         && EqualizerPreset.matching(.init(isEnabled: true, preamp: preset.preamp,
                                                           gains: preset.gains)) == preset,
                         "\(preset.rawValue) is a complete curve recognized as itself")
        }
        let key = DefaultsKey.appEqualizers
        suite.expect(SettingsBackupSupport.exportKeys().contains(key), "curves are part of a settings backup")
        let valid = ["app": curve(1, 3).stored]
        suite.expect(SettingsBackupSupport.configOverrides(from: [key: valid])[key] != nil
                     && SettingsBackupSupport.configOverrides(from: [key: ["app": short]])[key] == nil,
                     "a damaged settings file leaves the local curves alone")
        let general = DefaultsKey.generalEqualizer
        suite.expect(SettingsBackupSupport.exportKeys().contains(general)
                     && SettingsBackupSupport.configOverrides(from: [general: curve(1, 3).stored])[general] != nil
                     && SettingsBackupSupport.configOverrides(from: [general: short])[general] == nil,
                     "the general curve is backed up and checked the same way")
    }

    private static func flatIsUntouched(_ suite: TestSuite) {
        let input = tone(440)
        let flat = EqualizerProcessor(box: EqualizerBox(curve()), sampleRate: 48000, channelCapacity: 2)
        suite.expect(render(flat, input) == input, "a flat curve returns the very same samples")

        let box = EqualizerBox(curve(5, 9, preamp: -3))
        let processor = EqualizerProcessor(box: box, sampleRate: 48000, channelCapacity: 2)
        let output = render(processor, input) { if $0 >= 9000 { box.update(.flat) } }
        suite.expect(Array(output[..<8000]) != Array(input[..<8000])
                     && Array(output[36000...]) == Array(input[36000...]),
                     "switching the curve off settles back on the very same samples")
    }

    private static func frequencyResponse(_ suite: TestSuite) {
        for (band, frequency) in EqualizerSettings.frequencies.enumerated() {
            for gain in [-12.0, 6.0] {
                let measured = change(frequency, curve(band, gain))
                suite.expect(abs(measured - gain) < 0.15, "\(frequency) Hz moves by \(gain) dB, measured \(measured)")
            }
        }
        suite.expect(abs(change(8000, curve(2, 12))) < 0.1, "a bass band leaves the treble alone")
        suite.expect(abs(change(1000, curve(preamp: -6)) + 6) < 0.05, "the preamp moves every frequency")
        suite.expect(abs(change(1000, curve(5, 6), rate: 44100) - 6) < 0.15, "bands follow the device's rate")
        suite.expect(abs(change(1000, curve(9, 12), rate: 16000)) < 0.01,
                     "a band above what a call headset carries does nothing")
    }

    private static func layoutsAndBlocks(_ suite: TestSuite) {
        let settings = curve(4, 8, preamp: -2)
        func processor() -> EqualizerProcessor {
            EqualizerProcessor(box: EqualizerBox(settings), sampleRate: 48000, channelCapacity: 2)
        }
        let left = tone(500, frames: 4096)
        let right = tone(900, frames: 4096, level: 0.3)
        let whole = render(processor(), left)
        suite.expect(render(processor(), left, block: 77) == whole && render(processor(), left, block: 1) == whole,
                     "the size of the device's blocks does not change the sound")
        let stereo = render(processor(), zip(left, right).flatMap { [$0, $1] }, channels: 2)
        let expected = render(processor(), right)
        suite.expect(stride(from: 0, to: stereo.count, by: 2).map { stereo[$0] } == whole
                     && stride(from: 1, to: stereo.count, by: 2).map { stereo[$0] } == expected,
                     "each side is filtered on its own")

        var split = (left, right)
        split.0.withUnsafeMutableBufferPointer { first in
            split.1.withUnsafeMutableBufferPointer { second in
                let list = AudioBufferList.allocate(maximumBuffers: 2)
                defer { free(list.unsafeMutablePointer) }
                list[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 4096 * 4, mData: first.baseAddress)
                list[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 4096 * 4, mData: second.baseAddress)
                processor().process(list, frames: 4096)
            }
        }
        suite.expect(split.0 == whole && split.1 == expected, "separate buffers sound like interleaved ones")
        suite.expect(render(processor(), [Float](repeating: 0.1, count: 512 * 3), channels: 3)
                     == [Float](repeating: 0.1, count: 512 * 3), "more channels than were prepared pass through")
    }

    private static func glides(_ suite: TestSuite) {
        let input = tone(60, frames: 24000)
        func largestBend(_ samples: [Float]) -> Float {
            (2..<samples.count).reduce(0) { max($0, abs(samples[$1] - 2 * samples[$1 - 1] + samples[$1 - 2])) }
        }
        let box = EqualizerBox(curve(1, -12, preamp: -12))
        let moved = render(EqualizerProcessor(box: box, sampleRate: 48000, channelCapacity: 1), input) {
            if $0 >= 11776 { box.update(curve(1, 12, preamp: 0)) }
        }
        let steady = render(EqualizerProcessor(box: EqualizerBox(curve(1, 12)), sampleRate: 48000,
                                               channelCapacity: 1), input)
        // A coefficient or level jump shows as a corner in a smooth tone. The
        // steady tone is measured after its own start, which has one too.
        let corner = largestBend(moved), smooth = largestBend(Array(steady[12000...]))
        suite.expect(corner < smooth * 12, "a full sweep of a band has no click: \(corner) against \(smooth)")
    }

    private static func recovers(_ suite: TestSuite) {
        var input = tone(1000, frames: 48000)
        input[5000] = .nan
        let processor = EqualizerProcessor(box: EqualizerBox(curve(5, 6)), sampleRate: 48000, channelCapacity: 1)
        let output = render(processor, input)
        suite.expect(output[6000...].allSatisfy(\.isFinite) && (output[40000...].max() ?? 0) > 0.19,
                     "one broken sample does not silence the app for good")
        processor.reset()
        suite.expect(render(processor, [Float](repeating: 0, count: 512)).allSatisfy { $0 == 0 },
                     "a reset leaves nothing ringing")
    }
}
