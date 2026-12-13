// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import Foundation
import VideoToolbox

/// The preset picked when saving a video is also a choice of how long saving
/// takes. These hold that each preset asks the encoder for what it promises,
/// that a value saved by an older version still means what it did, and that
/// every menu says what each preset trades.
enum RecorderExportPresetTests {
    static func run(_ suite: TestSuite) {
        requests(suite)
        fallback(suite)
        storedValues(suite)
        labels(suite)
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            do {
                try await exports(suite)
                try await slowed(suite)
            } catch {
                suite.expect(false, "preset export fixture failed \(error)")
            }
            done.signal()
        }
        suite.expect(done.wait(timeout: .now() + 120) == .success,
                     "preset export checks finish within their deadline")
    }

    private typealias Quality = RecorderSupport.Quality
    private static let speedKey = kVTCompressionPropertyKey_PrioritizeEncodingSpeedOverQuality as String
    private static let retina = CGSize(width: 3024, height: 1964)

    private static func compression(_ settings: [String: Any]) -> [String: Any] {
        settings[AVVideoCompressionPropertiesKey] as? [String: Any] ?? [:]
    }

    private static func number(_ settings: [String: Any], _ key: String) -> Double? {
        (compression(settings)[key] as? NSNumber)?.doubleValue
    }

    private static func hurries(_ settings: [String: Any]) -> Bool {
        compression(settings)[speedKey] as? Bool == true
    }

    private static func reorders(_ settings: [String: Any]) -> Bool {
        compression(settings)[AVVideoAllowFrameReorderingKey] as? Bool == true
    }

    /// What a preset asks for on a machine that takes everything, for a
    /// Retina recording captured at `captured` frames a second.
    private static func request(_ quality: Quality, captured: Int = 60) -> [String: Any] {
        RecorderExporter.resolvedVideoSettings(
            size: RecorderSupport.outputSize(source: retina, quality: quality),
            frameRate: RecorderSupport.exportFrameRate(captured: captured, quality: quality),
            capturedFrameRate: captured, quality: quality,
            hevcEncodes: { _, _, _ in true }, canApply: { _ in true })
    }

    private static func requests(_ suite: TestSuite) {
        suite.expect(Quality.allCases == [.small, .fast, .balanced, .high]
                && Quality.allCases.map(\.rawValue) == ["small", "fast", "balanced", "high"],
                     "the presets run from the smallest file to the best picture")

        let high = request(.high)
        suite.expect(!hurries(high) && compression(high)[speedKey] == nil && reorders(high),
                     "High asks for the encoder's full care and lets it reorder frames")
        suite.expect(high[AVVideoCodecKey] as? AVVideoCodecType == .hevc
                && high[AVVideoWidthKey] as? Int == 3024 && high[AVVideoHeightKey] as? Int == 1964
                && number(high, AVVideoExpectedSourceFrameRateKey) == 60
                && number(high, AVVideoAverageBitRateKey) == 32_071_334
                && number(high, AVVideoMaxKeyFrameIntervalDurationKey) == 2,
                     "High saves every pixel and every frame with the most bits")

        let balanced = request(.balanced)
        suite.expect(hurries(balanced) && reorders(balanced)
                && balanced[AVVideoWidthKey] as? Int == 3024 && balanced[AVVideoHeightKey] as? Int == 1964
                && number(balanced, AVVideoExpectedSourceFrameRateKey) == 60
                && number(balanced, AVVideoAverageBitRateKey) == 21_380_890
                && number(balanced, AVVideoMaxKeyFrameIntervalDurationKey) == 10,
                     "Balanced saves every pixel and every frame with the encoder put on speed")

        let fast = request(.fast)
        suite.expect(hurries(fast) && reorders(fast)
                && fast[AVVideoWidthKey] as? Int == 3024 && fast[AVVideoHeightKey] as? Int == 1964,
                     "Fast saves every pixel with the encoder put on speed")
        suite.expect(number(fast, AVVideoExpectedSourceFrameRateKey) == 30
                && RecorderSupport.exportFrameRate(captured: 60, quality: .fast) == 30,
                     "Fast saves a 60 frames a second recording at 30")
        // Half of the frames with half as many bits again each: three
        // quarters of what Balanced asks for.
        suite.expect(number(fast, AVVideoAverageBitRateKey) == 16_035_667
                && RecorderSupport.exportBitScale(captured: 60, saved: 30) == 1.5
                && RecorderSupport.exportBitScale(captured: 60, saved: 60) == 1
                && RecorderSupport.exportBitScale(captured: 30, saved: 30) == 1,
                     "Fast gives each frame it keeps half as many bits again")
        // Only the export knows both rates, and the settings give the extra
        // bits only when it hands them the one the recording was captured at.
        let exporter = ((try? String(contentsOfFile: "Sources/Vorssaint/Services/Recorder/RecorderExporter.swift",
                                     encoding: .utf8)) ?? "").filter { !$0.isWhitespace }
        suite.expect(exporter.contains("frameRate:outputFrameRate,capturedFrameRate:frameRate,"
                                           + "quality:document.resolvedQuality"),
                     "the export tells the settings the rate the recording was captured at")
        suite.expect(NSDictionary(dictionary: request(.fast, captured: 30))
                .isEqual(to: request(.balanced, captured: 30))
                && RecorderSupport.exportFrameRate(captured: 30, quality: .fast) == 30,
                     "a recording made at 30 frames a second is saved by Fast as it is by Balanced")

        let small = request(.small)
        suite.expect(hurries(small) && reorders(small)
                && small[AVVideoWidthKey] as? Int == 1512 && small[AVVideoHeightKey] as? Int == 982
                && number(small, AVVideoExpectedSourceFrameRateKey) == 60
                && number(small, AVVideoAverageBitRateKey) == 4_454_352,
                     "Small file still halves the picture and keeps every frame")

        for quality in Quality.allCases where quality != .fast {
            suite.expect(RecorderSupport.exportFrameRate(captured: 60, quality: quality) == 60
                    && RecorderSupport.exportFrameRate(captured: 30, quality: quality) == 30,
                         "\(quality.rawValue) keeps every frame of a recording")
        }
        // The video preset is not the GIF's or the sharing copy's business.
        var document = RecorderEditDocument(gifScalePercent: 37)
        for quality in Quality.allCases {
            document.quality = quality.rawValue
            suite.expect(document.outputScale(for: .gif) == 0.37
                    && document.outputScale(for: .video) == Double(quality.outputScale),
                         "the \(quality.rawValue) preset leaves the size of a GIF alone")
        }
        document.quality = Quality.fast.rawValue
        suite.expect(document.outputScale(for: .video) == 1
                && RecorderSupport.outputSize(source: retina, quality: .fast) == retina,
                     "Fast is the size Balanced is, so the copy made for sharing starts from the same picture")
    }

    private static func fallback(_ suite: TestSuite) {
        typealias Effort = RecorderExporter.EncoderEffort
        suite.expect(Effort.preferred(for: .high) == .thorough
                && Quality.allCases.filter { $0 != .high }.allSatisfy { Effort.preferred(for: $0) == .quick },
                     "only High waits for the encoder's full care")
        suite.expect(Effort.thorough.encoderProperties.count == 1
                && Effort.thorough.encoderProperties[kVTCompressionPropertyKey_AllowFrameReordering] as? Bool == true
                && Effort.quick.encoderProperties.count == 2 && Effort.plain.encoderProperties.isEmpty,
                     "the encoder is probed with what each effort asks of it")

        final class Asked { var properties: [[CFString: Any]] = [] }
        func pick(_ quality: Quality, writerTakes: @escaping ([String: Any]) -> Bool = { _ in true },
                  encoderTakes: @escaping ([CFString: Any]) -> Bool) -> (settings: [String: Any], asked: Asked) {
            let asked = Asked()
            let settings = RecorderExporter.resolvedVideoSettings(
                size: retina, frameRate: 60, quality: quality,
                hevcEncodes: { _, _, properties in
                    asked.properties.append(properties)
                    return encoderTakes(properties)
                },
                canApply: writerTakes)
            return (settings, asked)
        }
        func codec(_ settings: [String: Any]) -> AVVideoCodecType? { settings[AVVideoCodecKey] as? AVVideoCodecType }
        func isPlain(_ settings: [String: Any]) -> Bool {
            compression(settings)[speedKey] == nil
                && compression(settings)[AVVideoAllowFrameReorderingKey] as? Bool == false
        }

        let stubborn = pick(.high, encoderTakes: { $0.isEmpty })
        suite.expect(codec(stubborn.settings) == .hevc && isPlain(stubborn.settings)
                && stubborn.asked.properties.map(\.count) == [1, 0],
                     "High falls back to the plain HEVC settings when the encoder will not reorder frames")
        let strict = pick(.high, writerTakes: { !reorders($0) }, encoderTakes: { _ in true })
        suite.expect(codec(strict.settings) == .hevc && isPlain(strict.settings)
                && strict.asked.properties.map(\.count) == [0],
                     "a writer that refuses what High asks is never handed it")
        let none = pick(.high, encoderTakes: { _ in false })
        suite.expect(codec(none.settings) == .h264 && isPlain(none.settings)
                && number(none.settings, AVVideoAverageBitRateKey) == 32_071_334,
                     "High still falls back to H.264 on a machine that writes no HEVC")
        let hurried = [stubborn, strict, none, pick(.high, encoderTakes: { _ in true })].contains { result in
            hurries(result.settings) || result.asked.properties.contains {
                $0[kVTCompressionPropertyKey_PrioritizeEncodingSpeedOverQuality] != nil
            }
        }
        suite.expect(!hurried, "High never asks the encoder to hurry, whatever it falls back to")

        for quality in Quality.allCases where quality != .high {
            let refused = pick(quality, encoderTakes: { $0.isEmpty })
            let nothing = pick(quality, encoderTakes: { _ in false })
            suite.expect(codec(refused.settings) == .hevc && isPlain(refused.settings)
                    && refused.asked.properties.map(\.count) == [2, 0]
                    && codec(nothing.settings) == .h264 && isPlain(nothing.settings),
                         "\(quality.rawValue) falls back to the plain settings and then to H.264")
        }

        // What Fast gives each frame it keeps does not depend on the settings
        // it ends up with.
        func fast(encoderTakes: ([CFString: Any]) -> Bool) -> [String: Any] {
            RecorderExporter.resolvedVideoSettings(
                size: retina, frameRate: 30, capturedFrameRate: 60, quality: .fast,
                hevcEncodes: { _, _, properties in encoderTakes(properties) }, canApply: { _ in true })
        }
        let plainFast = fast { $0.isEmpty }
        let lastFast = fast { _ in false }
        suite.expect(codec(plainFast) == .hevc && isPlain(plainFast)
                && number(plainFast, AVVideoAverageBitRateKey) == 16_035_667
                && codec(lastFast) == .h264 && isPlain(lastFast)
                && number(lastFast, AVVideoAverageBitRateKey) == 16_035_667,
                     "Fast keeps its extra bits a frame on the settings it falls back to")
    }

    private static func storedValues(_ suite: TestSuite) {
        suite.expect(RecorderSupport.sanitizedQuality("small") == .small
                && RecorderSupport.sanitizedQuality("balanced") == .balanced
                && RecorderSupport.sanitizedQuality("high") == .high
                && RecorderSupport.sanitizedQuality("fast") == .fast,
                     "a preset saved by an older version still names the same preset")
        for unknown in ["", "Fast", "FAST", "medium", "best", "0"] {
            suite.expect(RecorderSupport.sanitizedQuality(unknown) == .balanced,
                         "a stored preset this version does not know is treated as Balanced: \(unknown)")
        }
        suite.expect(RecorderSupport.sanitizedQuality(nil) == .balanced
                && Defaults.registeredDefaults[DefaultsKey.recorderQuality] as? String == "balanced",
                     "Balanced is still what a recording starts from")

        func document(_ json: String) -> RecorderEditDocument {
            RecorderEditDocument.decoded(Data(json.utf8)).sanitized(duration: 10)
        }
        suite.expect(document(#"{"quality":"high"}"#).resolvedQuality == .high
                && document(#"{"quality":"small"}"#).resolvedQuality == .small
                && document(#"{"quality":"balanced"}"#).resolvedQuality == .balanced
                && document("{}").resolvedQuality == .balanced,
                     "an edit saved by an older version opens on the preset it was left on")
        let odd = document(#"{"quality":"turbo"}"#)
        suite.expect(odd.resolvedQuality == .balanced && odd.quality == "balanced",
                     "an edit with a preset this version does not know opens on Balanced")
        var edited = RecorderEditDocument()
        edited.quality = Quality.fast.rawValue
        let reopened = RecorderEditDocument.decoded(edited.encoded()).sanitized(duration: 10)
        suite.expect(reopened.resolvedQuality == .fast && reopened.quality == "fast",
                     "an edit left on Fast opens on Fast")
    }

    private static func labels(_ suite: TestSuite) {
        for language in AppLanguage.allCases {
            let strings = FeatureStrings.recorder(language)
            let titles = Quality.allCases.map { strings.qualityTitle($0) }
            let hints = Quality.allCases.map { strings.qualityHint($0) }
            suite.expect(titles.allSatisfy { !$0.isEmpty } && Set(titles).count == titles.count,
                         "every preset has a name of its own in \(language.rawValue)")
            suite.expect(hints.allSatisfy { !$0.isEmpty } && Set(hints).count == hints.count
                    && Set(hints).isDisjoint(with: titles),
                         "every preset says what it trades in \(language.rawValue)")
            suite.expect(strings.qualityFastHintFormat.contains("%d")
                    && strings.qualityHint(.fast).contains(String(RecorderSupport.fastFrameRate))
                    && !strings.qualityHint(.fast).contains("%"),
                         "Fast says the frame rate it saves at in \(language.rawValue)")
            for quality in Quality.allCases {
                let choice = strings.qualityChoice(quality)
                suite.expect(choice.hasPrefix(strings.qualityTitle(quality))
                        && choice.contains(strings.qualityHint(quality))
                        && !choice.contains("\u{2014}") && !choice.contains("\u{2013}"),
                             "a menu lists \(quality.rawValue) by its name and what it trades in \(language.rawValue)")
            }
        }
        // Both places a preset is picked list every one of them that way.
        for path in ["Sources/Vorssaint/UI/Recorder/RecorderExportFormatControl.swift",
                     "Sources/Vorssaint/UI/Settings/ScreenRecorderSettings.swift"] {
            let source = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
            let listed = source.contains("ForEach(RecorderSupport.Quality.allCases, id: \\.rawValue) { quality in\n")
                && source.contains("Text(strings.qualityChoice(quality)).tag(quality.rawValue)")
            suite.expect(listed, "\(path) lists every preset with what it trades")
        }
        // Settings reads the stored value directly, so it is the one place a
        // value this version does not know could show as nothing picked.
        let settings = (try? String(contentsOfFile: "Sources/Vorssaint/UI/Settings/ScreenRecorderSettings.swift",
                                    encoding: .utf8)) ?? ""
        suite.expect(settings.contains("get: { RecorderSupport.sanitizedQuality(qualityRaw).rawValue }")
                && !settings.contains("selection: $qualityRaw"),
                     "Settings shows a stored preset it does not know as Balanced")
    }

    // MARK: - The files

    private static func exports(_ suite: TestSuite) async throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("recorder-preset-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let take = RecorderTakeStore.Take(id: UUID(), folder: folder)
        // Two seconds at 60 frames a second, each frame one grey out of
        // twelve brighter than the one before it.
        try await RecorderExportEncoderTests.writeMaster(to: take.videoURL)
        let recorded = RecorderExportEncoderTests.frames
        let levels = RecorderExportEncoderTests.levels

        var plain = RecorderEditDocument()
        plain.showsPointer = false
        plain.zoomEnabled = false
        // A blur in a corner sends the same frames through the compositor.
        var composed = plain
        composed.backdrop = ""
        composed.blurs = [RecorderBlurRegion(start: 0, end: 2,
                                             rect: CGRect(x: 0.9, y: 0.9, width: 0.1, height: 0.1))]
        for quality in [Quality.high, .fast] {
            // Fast keeps every other frame, so each is two greys brighter.
            let kept = quality == .fast ? 2 : 1
            for (name, base) in [("plain", plain), ("composed", composed)] {
                var document = base
                document.quality = quality.rawValue
                let label = "the \(name) \(quality.rawValue) export"
                let output = folder.appendingPathComponent("\(name)-\(quality.rawValue).mp4")
                let failure = await RecorderExporter().export(take: take, document: document, output: .video,
                                                              to: output, progress: { _ in })
                suite.expect(failure == nil, "\(label) is written: \(String(describing: failure))")
                guard failure == nil else { continue }

                let duration = try await AVURLAsset(url: output).load(.duration).seconds
                let times = try await RecorderExportEncoderTests.storedTimes(output).sorted()
                let spacing = Double(kept) / 60
                let evenlySpaced = zip(times, times.dropFirst()).allSatisfy { abs(($1 - $0) - spacing) < 0.002 }
                suite.expect(abs(duration - 2) < 0.02 && times.count == recorded / kept
                        && abs(times.first ?? 1) < 0.002 && evenlySpaced,
                             "\(label) holds \(recorded / kept) frames over its two seconds: \(times.count), \(duration) s")

                let shown = try await RecorderExportEncoderTests.shownLevels(output)
                let cycle = levels / kept
                let misplaced = shown.indices.dropFirst().first { index in
                    let step = shown[index] - shown[index - 1]
                    let ordered = index % cycle == 0 ? step < -100 : step > 6 * kept && step < 30 * kept
                    return !ordered || (index >= cycle && abs(shown[index] - shown[index - cycle]) > 4)
                }
                suite.expect(shown.count == recorded / kept && misplaced == nil,
                             "\(label) shows the frames it keeps in the order they were recorded: "
                                 + "\(shown.count) frames, first misplaced \(String(describing: misplaced))")
            }
        }
    }

    // MARK: - What is drawn on the frames

    /// The column the drawn pointer is centred on in each frame a player
    /// shows, over a picture that is `grey` everywhere but in the fixture's
    /// bar, which stays out of the rows read here. Minus one where no
    /// pointer is found.
    private static func pointerColumns(_ url: URL, grey: Int) async throws -> [Double] {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw RecorderExportEncoderTests.FixtureFailure.readFailed
        }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ])
        reader.add(output)
        guard reader.startReading() else { throw RecorderExportEncoderTests.FixtureFailure.readFailed }
        var columns: [Double] = []
        while let sample = output.copyNextSampleBuffer() {
            guard let pixel = CMSampleBufferGetImageBuffer(sample) else { continue }
            CVPixelBufferLockBaseAddress(pixel, .readOnly)
            let base = CVPixelBufferGetBaseAddress(pixel)!.assumingMemoryBound(to: UInt8.self)
            let stride = CVPixelBufferGetBytesPerRow(pixel)
            let rows = CVPixelBufferGetHeight(pixel), width = CVPixelBufferGetWidth(pixel)
            var sum = 0, count = 0
            for y in 60..<(rows - 60) {
                for x in 0..<width where abs(Int(base[y * stride + x * 4 + 1]) - grey) > 60 {
                    sum += x
                    count += 1
                }
            }
            CVPixelBufferUnlockBaseAddress(pixel, .readOnly)
            columns.append(count < 20 ? -1 : Double(sum) / Double(count))
        }
        guard reader.status == .completed else { throw RecorderExportEncoderTests.FixtureFailure.readFailed }
        return columns
    }

    /// At half speed Fast writes every frame of a 60 frames a second
    /// recording once, so each frame it writes is a different moment and the
    /// pointer drawn on it has to be where it was at that moment. Solved at
    /// the 30 frames a second of the file, the pointer stood still on every
    /// other frame while the picture under it moved on.
    private static func slowed(_ suite: TestSuite) async throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("recorder-preset-pointer-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let take = RecorderTakeStore.Take(id: UUID(), folder: folder)
        // The same two seconds at 60 frames a second, one grey throughout,
        // under a pointer that crosses the picture at one steady speed.
        let grey = 128
        try await RecorderExportEncoderTests.writeMaster(to: take.videoURL, grey: { _ in grey })
        let seconds = 2.0, from = 0.1, to = 0.9, width = 640.0
        let samples = (0...240).map { index -> RecorderMotion.Sample in
            let time = Double(index) / 120
            return RecorderMotion.Sample(time: time,
                                         point: CGPoint(x: from + (to - from) * time / seconds, y: 0.6))
        }
        try RecorderPointerTrack(samples: samples, displayScale: 1).encoded().write(to: take.pointerURL)

        var document = RecorderEditDocument()
        document.zoomEnabled = false
        document.showsClickRing = false
        document.pointerSmoothing = RecorderMotion.Smoothing.off.rawValue
        document.exportSpeed = 0.5
        document.quality = Quality.fast.rawValue
        let output = folder.appendingPathComponent("slowed-fast.mp4")
        let failure = await RecorderExporter().export(take: take, document: document, output: .video,
                                                      to: output, progress: { _ in })
        suite.expect(failure == nil, "a Fast export at half speed is written: \(String(describing: failure))")
        guard failure == nil else { return }

        // Four seconds at 30 frames a second, each a sixtieth of the
        // recording after the one before it.
        let columns = try await pointerColumns(output, grey: grey)
        let written = Int(seconds / document.exportSpeed) * RecorderSupport.fastFrameRate
        let step = (to - from) * width / Double(written)
        // The first and last frames are left out: the pointer is held at the
        // ends of its path there.
        let steps = zip(columns, columns.dropFirst()).map { $1 - $0 }.dropFirst(4).dropLast(4)
        let uneven = steps.filter { abs($0 - step) > step / 2 }.count
        suite.expect(columns.count == written && !columns.contains(-1) && uneven == 0,
                     "Fast at half speed moves the pointer in every frame it writes: "
                         + "\(columns.count) frames, \(uneven) of \(steps.count) steps off \(step) px")
    }
}
