// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import CoreVideo
import Foundation
import VideoToolbox

/// A saved video spent nearly all of its time waiting for the encoder, so what
/// the export asks of it decides how long saving takes. These hold the
/// request, the order it falls back in, and that the file is still whole.
enum RecorderExportEncoderTests {
    static func run(_ suite: TestSuite) {
        settings(suite)
        choice(suite)
        refusal(suite)
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            do {
                try await exports(suite)
            } catch {
                suite.expect(false, "encoder export fixture failed \(error)")
            }
            done.signal()
        }
        suite.expect(done.wait(timeout: .now() + 120) == .success,
                     "encoder export checks finish within their deadline")
    }

    private static let speedKey = kVTCompressionPropertyKey_PrioritizeEncodingSpeedOverQuality as String
    private static let retina = CGSize(width: 3024, height: 1964)

    private static func compression(_ settings: [String: Any]) -> [String: Any] {
        settings[AVVideoCompressionPropertiesKey] as? [String: Any] ?? [:]
    }

    private static func isFast(_ settings: [String: Any]) -> Bool {
        compression(settings)[speedKey] as? Bool == true
            && compression(settings)[AVVideoAllowFrameReorderingKey] as? Bool == true
    }

    private static func isCareful(_ settings: [String: Any]) -> Bool {
        compression(settings)[speedKey] == nil
            && compression(settings)[AVVideoAllowFrameReorderingKey] as? Bool == false
    }

    private static func codec(_ settings: [String: Any]) -> AVVideoCodecType? {
        settings[AVVideoCodecKey] as? AVVideoCodecType
    }

    private static func settings(_ suite: TestSuite) {
        for quality in RecorderSupport.Quality.allCases {
            let fast = RecorderExporter.videoSettings(size: retina, frameRate: 60, quality: quality,
                                                      codec: .hevc, effort: .quick)
            let careful = RecorderExporter.videoSettings(size: retina, frameRate: 60, quality: quality,
                                                         codec: .hevc, effort: .plain)
            suite.expect(isFast(fast),
                         "a saved video asks the encoder to put speed first and lets it reorder frames")
            suite.expect(isCareful(careful),
                         "the settings an export falls back to are the ones it had before")
            // Speed is paid for with nothing the person chose: same bit rate
            // asked for, and the same keyframes and frame size.
            let same = [AVVideoAverageBitRateKey, AVVideoExpectedSourceFrameRateKey,
                        AVVideoMaxKeyFrameIntervalDurationKey].allSatisfy {
                guard let left = compression(fast)[$0] as? NSNumber,
                      let right = compression(careful)[$0] as? NSNumber else { return false }
                return left == right
            }
            suite.expect(same && fast[AVVideoWidthKey] as? Int == 3024 && fast[AVVideoHeightKey] as? Int == 1964
                    && careful[AVVideoWidthKey] as? Int == 3024 && careful[AVVideoHeightKey] as? Int == 1964,
                         "the fast settings keep the \(quality.rawValue) bit rate, keyframes and frame size")
        }
        // The probe has to try what the writer will be given, or it vouches
        // for an encoder the file then fails on.
        let fast = RecorderExporter.videoSettings(size: retina, frameRate: 60, quality: .balanced,
                                                  codec: .hevc, effort: .quick)
        let probed = RecorderExporter.EncoderEffort.quick.encoderProperties
        suite.expect(probed.count == 2 && probed.allSatisfy { key, value in
            value as? Bool == true && compression(fast)[key as String] as? Bool == true
        }, "the encoder is probed with the same two requests the fast settings make")
        let h264 = RecorderExporter.videoSettings(size: retina, frameRate: 60, quality: .balanced,
                                                  codec: .h264, effort: .plain)
        suite.expect(codec(h264) == .h264 && isCareful(h264)
                && compression(h264)[AVVideoProfileLevelKey] as? String == AVVideoProfileLevelH264HighAutoLevel,
                     "the H.264 fallback is written as before")
    }

    private static func choice(_ suite: TestSuite) {
        final class Asked { var properties: [[CFString: Any]] = []; var sizes: [[Int]] = [] }
        func pick(writerTakes: @escaping ([String: Any]) -> Bool,
                  encoderTakes: @escaping ([CFString: Any]) -> Bool) -> (settings: [String: Any], asked: Asked) {
            let asked = Asked()
            let settings = RecorderExporter.resolvedVideoSettings(
                size: retina, frameRate: 60, quality: .balanced,
                hevcEncodes: { width, height, properties in
                    asked.sizes.append([width, height])
                    asked.properties.append(properties)
                    return encoderTakes(properties)
                },
                canApply: writerTakes)
            return (settings, asked)
        }
        let everything = pick(writerTakes: { _ in true }, encoderTakes: { _ in true })
        suite.expect(codec(everything.settings) == .hevc && isFast(everything.settings),
                     "a saved video takes the fast encoder settings when the writer and the encoder accept them")
        suite.expect(everything.asked.sizes == [[3024, 1964]] && everything.asked.properties.first?.count == 2,
                     "the encoder is tried once, at the size of the file, with what the fast settings ask")

        let slowEncoder = pick(writerTakes: { _ in true }, encoderTakes: { $0.isEmpty })
        suite.expect(codec(slowEncoder.settings) == .hevc && isCareful(slowEncoder.settings),
                     "an encoder that refuses the fast requests still writes HEVC, as it did before")
        suite.expect(slowEncoder.asked.properties.map(\.count) == [2, 0],
                     "the encoder is tried plain only after it refused the fast requests")

        let strictWriter = pick(writerTakes: { !isFast($0) }, encoderTakes: { _ in true })
        suite.expect(codec(strictWriter.settings) == .hevc && isCareful(strictWriter.settings)
                && strictWriter.asked.properties.map(\.count) == [0],
                     "a writer that refuses the fast settings is never handed them")

        let noEncoder = pick(writerTakes: { _ in true }, encoderTakes: { _ in false })
        suite.expect(codec(noEncoder.settings) == .h264 && isCareful(noEncoder.settings),
                     "a machine whose encoder writes no HEVC frame still falls back to H.264")
        let noWriter = pick(writerTakes: { codec($0) != .hevc }, encoderTakes: { _ in true })
        suite.expect(codec(noWriter.settings) == .h264 && noWriter.asked.properties.isEmpty,
                     "a writer that refuses HEVC falls back to H.264 without trying the encoder")
    }

    private static func refusal(_ suite: TestSuite) {
        // True of a machine with an HEVC encoder and of one without.
        let unknown: [CFString: Any] = ["VorssaintNoSuchEncoderProperty" as CFString: true]
        suite.expect(!RecorderWriter.hevcEncodes(width: 1280, height: 720, properties: unknown),
                     "an encoder that does not take a request is a refusal, not a file that fails on its first frame")
        suite.expect(!RecorderWriter.hevcEncodes(width: 1280, height: 720,
                                                 properties: RecorderExporter.EncoderEffort.quick.encoderProperties)
                || RecorderWriter.hevcEncodes(width: 1280, height: 720),
                     "an encoder that takes the fast requests also encodes without them")
    }

    // MARK: - The file itself

    enum FixtureFailure: Error { case writeFailed, readFailed }
    private static let width = 640
    private static let height = 360
    static let frames = 120
    static let levels = 12

    /// Frame `index` is one flat grey out of twelve, so a frame that came out
    /// early, late, twice or not at all shows in the sequence, and a bar walks
    /// across it so the encoder has motion to predict.
    static func level(_ index: Int) -> Int { 20 + (index % levels) * 19 }

    /// `grey` picks the grey of each frame, for a check that needs the
    /// picture to hold still under what is drawn on it.
    static func writeMaster(to url: URL,
                            grey level: (Int) -> Int = RecorderExportEncoderTests.level) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 8_000_000],
        ])
        let adapter = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            ])
        writer.add(input)
        guard writer.startWriting() else { throw FixtureFailure.writeFailed }
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<frames {
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 1_000_000) }
            var maybe: CVPixelBuffer?
            guard let pool = adapter.pixelBufferPool,
                  CVPixelBufferPoolCreatePixelBuffer(nil, pool, &maybe) == kCVReturnSuccess,
                  let pixel = maybe else { throw FixtureFailure.writeFailed }
            CVPixelBufferLockBaseAddress(pixel, [])
            let base = CVPixelBufferGetBaseAddress(pixel)!.assumingMemoryBound(to: UInt8.self)
            let stride = CVPixelBufferGetBytesPerRow(pixel)
            let grey = UInt8(level(frame))
            let bar = (frame * 5) % (width - 16)
            for y in 0..<height {
                for x in 0..<width {
                    let inBar = y < 40 && x >= bar && x < bar + 16
                    let value: UInt8 = inBar ? 255 : grey
                    let offset = y * stride + x * 4
                    base[offset] = value; base[offset + 1] = value; base[offset + 2] = value; base[offset + 3] = 255
                }
            }
            CVPixelBufferUnlockBaseAddress(pixel, [])
            guard adapter.append(pixel, withPresentationTime: CMTime(value: Int64(frame), timescale: 60))
            else { throw FixtureFailure.writeFailed }
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw FixtureFailure.writeFailed }
    }

    /// Presentation times of the file's frames, in the order they are stored.
    static func storedTimes(_ url: URL) async throws -> [Double] {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw FixtureFailure.readFailed
        }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        reader.add(output)
        guard reader.startReading() else { throw FixtureFailure.readFailed }
        var times: [Double] = []
        while let sample = output.copyNextSampleBuffer() {
            guard CMSampleBufferGetNumSamples(sample) > 0 else { continue }
            times.append(CMSampleBufferGetPresentationTimeStamp(sample).seconds)
        }
        guard reader.status == .completed else { throw FixtureFailure.readFailed }
        return times
    }

    /// The grey each decoded frame shows away from the bar, in the order a
    /// player shows them.
    static func shownLevels(_ url: URL) async throws -> [Int] {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw FixtureFailure.readFailed
        }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ])
        reader.add(output)
        guard reader.startReading() else { throw FixtureFailure.readFailed }
        var shown: [Int] = []
        while let sample = output.copyNextSampleBuffer() {
            guard let pixel = CMSampleBufferGetImageBuffer(sample) else { continue }
            CVPixelBufferLockBaseAddress(pixel, .readOnly)
            let base = CVPixelBufferGetBaseAddress(pixel)!.assumingMemoryBound(to: UInt8.self)
            let stride = CVPixelBufferGetBytesPerRow(pixel)
            let rows = CVPixelBufferGetHeight(pixel), columns = CVPixelBufferGetWidth(pixel)
            var sum = 0, count = 0
            for y in Swift.stride(from: rows / 2, to: rows * 3 / 4, by: 4) {
                for x in Swift.stride(from: columns / 4, to: columns * 3 / 4, by: 4) {
                    sum += Int(base[y * stride + x * 4 + 1])
                    count += 1
                }
            }
            CVPixelBufferUnlockBaseAddress(pixel, .readOnly)
            shown.append(count == 0 ? -1 : sum / count)
        }
        guard reader.status == .completed else { throw FixtureFailure.readFailed }
        return shown
    }

    private static func exports(_ suite: TestSuite) async throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("recorder-encoder-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let take = RecorderTakeStore.Take(id: UUID(), folder: folder)
        try await writeMaster(to: take.videoURL)

        var plain = RecorderEditDocument()
        plain.showsPointer = false
        plain.zoomEnabled = false
        // A blur in a corner sends the same frames through the compositor.
        var composed = plain
        composed.backdrop = ""
        composed.blurs = [RecorderBlurRegion(start: 0, end: 2,
                                             rect: CGRect(x: 0.9, y: 0.9, width: 0.1, height: 0.1))]
        for (name, document) in [("plain", plain), ("composed", composed)] {
            let output = folder.appendingPathComponent("\(name).mp4")
            let failure = await RecorderExporter().export(take: take, document: document, output: .video,
                                                          to: output, progress: { _ in })
            suite.expect(failure == nil, "the \(name) recording exports: \(String(describing: failure))")
            guard failure == nil else { continue }

            let asset = AVURLAsset(url: output)
            let duration = try await asset.load(.duration).seconds
            suite.expect(abs(duration - 2) < 0.02, "the \(name) export keeps its two seconds: \(duration)")

            // Reordered frames are stored out of the order they are shown in,
            // so the times are compared sorted: none missing, none doubled.
            let times = try await storedTimes(output).sorted()
            let evenlySpaced = zip(times, times.dropFirst()).allSatisfy { abs(($1 - $0) - 1.0 / 60) < 0.002 }
            suite.expect(times.count == frames && abs(times.first ?? 1) < 0.002 && evenlySpaced,
                         "the \(name) export holds every frame once, a sixtieth apart from zero: \(times.count)")

            // Colour handling may lift or lower a grey a little, so the order
            // is read from the steps: each frame brighter than the one before
            // it, back to the darkest every twelfth, and the same grey a
            // cycle later. A frame out of place breaks one of the three.
            let shown = try await shownLevels(output)
            let misplaced = shown.indices.dropFirst().first { index in
                let step = shown[index] - shown[index - 1]
                let ordered = index % levels == 0 ? step < -100 : step > 6
                return !ordered || (index >= levels && abs(shown[index] - shown[index - levels]) > 4)
            }
            suite.expect(shown.count == frames && misplaced == nil,
                         "the \(name) export shows its frames in the order they were recorded: "
                             + "\(shown.count) frames, first misplaced \(String(describing: misplaced))")
        }
    }
}
