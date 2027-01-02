// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import CoreVideo
import Foundation

/// A recording holds a frame only when the screen changes, so its file's rate
/// is an average. These hold that a take is drawn and saved at the rate it was
/// captured at, whatever the screen did, and that no frame it holds is lost.
enum RecorderCaptureRateTests {
    static func run(_ suite: TestSuite) {
        names(suite)
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            do {
                try await takes(suite)
            } catch {
                suite.expect(false, "capture rate fixture failed \(error)")
            }
            done.signal()
        }
        suite.expect(done.wait(timeout: .now() + 120) == .success,
                     "capture rate checks finish within their deadline")
    }

    private static func name(_ rate: Int) -> String {
        (RecorderCaptureRate.trackMetadata(frameRate: rate).first?.value as? String) ?? ""
    }

    private static func names(_ suite: TestSuite) {
        for rate in RecorderSupport.frameRates {
            let items = RecorderCaptureRate.trackMetadata(frameRate: rate)
            suite.expect(items.count == 1 && items.first?.identifier == .quickTimeMetadataContentIdentifier
                    && RecorderCaptureRate.frameRate(named: name(rate)) == rate,
                         "a rate of \(rate) is written and read back as itself")
        }
        let prefix = String(name(30).dropLast(2))
        for unknown in [name(24), name(0), name(-30), name(120), prefix, prefix + "30x", prefix + "thirty",
                        "30", "", "com.vorssaint.recorder.audio.system"] {
            suite.expect(RecorderCaptureRate.frameRate(named: unknown) == nil,
                         "a value that names no rate a recording is made at is not a rate: \(unknown)")
        }
        // The file's average says 14 for a 30 frames a second recording that
        // rested, and 30 for a 60 one that rested half of the time.
        suite.expect(RecorderCaptureRate.resolved(stored: 30, nominal: 14.18) == 30
                && RecorderCaptureRate.resolved(stored: 60, nominal: 30) == 60
                && RecorderCaptureRate.resolved(stored: 30, nominal: 60) == 30,
                     "a recording's own word on its rate outweighs the average of its file")
        let averages: [(Float, Int)] = [(30, 30), (29.97, 30), (60, 60), (59.94, 60), (14.18, 60), (24, 60),
                                        (25, 60), (50, 60), (120, 60), (0, 60), (.nan, 60), (.infinity, 60)]
        for (nominal, expected) in averages {
            suite.expect(RecorderCaptureRate.resolved(stored: nil, nominal: nominal) == expected,
                         "a file that does not say its rate is read by its average as before: \(nominal)")
        }
    }

    // MARK: - Takes

    enum FixtureFailure: Error { case writerFailed, dropped, readFailed }
    static let width = 320
    static let height = 180

    static func frame(index: Int, at time: CMTime) throws -> CMSampleBuffer {
        var maybe: CVPixelBuffer?
        guard CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA,
                                  [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary,
                                  &maybe) == kCVReturnSuccess, let pixels = maybe
        else { throw FixtureFailure.writerFailed }
        CVPixelBufferLockBaseAddress(pixels, [])
        let base = CVPixelBufferGetBaseAddress(pixels)!.assumingMemoryBound(to: UInt8.self)
        let stride = CVPixelBufferGetBytesPerRow(pixels)
        let grey = UInt8(RecorderExportEncoderTests.level(index))
        for y in 0..<height {
            for x in 0..<width {
                let offset = y * stride + x * 4
                base[offset] = grey; base[offset + 1] = grey; base[offset + 2] = grey; base[offset + 3] = 255
            }
        }
        CVPixelBufferUnlockBaseAddress(pixels, [])
        var format: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pixels,
                                                           formatDescriptionOut: &format) == noErr,
              let format else { throw FixtureFailure.writerFailed }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: time,
                                        decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pixels,
                                                       formatDescription: format, sampleTiming: &timing,
                                                       sampleBufferOut: &sample) == noErr,
              let sample else { throw FixtureFailure.writerFailed }
        return sample
    }

    /// A take recorded by the recorder's own writer: one frame in each of
    /// `slots`, counted in frames of `frameRate`, and nothing while the screen
    /// rests in between, as a capture delivers them.
    private static func record(frameRate: Int, slots: [Int], seconds: Double,
                               in folder: URL) async throws -> RecorderTakeStore.Take {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let take = RecorderTakeStore.Take(id: UUID(), folder: folder)
        guard let writer = RecorderWriter(url: take.videoURL,
                                          pixelSize: CGSize(width: width, height: height),
                                          frameRate: frameRate, capturesSystemAudio: false,
                                          capturesMicrophone: false, pauseClock: RecorderPauseClock()),
              writer.start() else { throw FixtureFailure.writerFailed }
        let origin = CMTime(value: 100, timescale: 1)
        writer.beginSession(at: origin)
        for (index, slot) in slots.enumerated() {
            let time = origin + CMTime(value: Int64(slot), timescale: CMTimeScale(frameRate))
            let sample = try frame(index: index, at: time)
            var appended = false
            for _ in 0..<4_000 where !appended {
                switch writer.append(sample, kind: .video) {
                case .appended: appended = true
                case .dropped: throw FixtureFailure.dropped
                case .notReady: try await Task.sleep(nanoseconds: 1_000_000)
                }
            }
            guard appended else { throw FixtureFailure.dropped }
        }
        guard await writer.finish(at: origin + CMTime(seconds: seconds, preferredTimescale: 600))
        else { throw FixtureFailure.writerFailed }
        return take
    }

    /// How many different frames the levels show, one after the other, and
    /// whether each is the one recorded right after the one before it. A held
    /// frame repeats its grey; a frame left out shows as a step of two.
    private static func frames(shownIn levels: [Int]) -> (count: Int, inOrder: Bool) {
        guard var previous = levels.first else { return (0, false) }
        var count = 1
        var inOrder = true
        for value in levels.dropFirst() {
            let step = value - previous
            if abs(step) <= 6 { continue }
            if (10...30).contains(step) || step <= -150 { count += 1 } else { inOrder = false }
            previous = value
        }
        return (count, inOrder)
    }

    private static func takes(_ suite: TestSuite) async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("recorder-rate-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        // Half a second of movement, a rest, half a second more, a longer rest.
        let rested30 = Array(0..<15) + Array(36..<51)
        // Half of the time still, so the 59 frames and the one that closes
        // the file average 30 a second.
        let rested60 = Array(0..<30) + Array(91..<120)
        let scenarios: [(label: String, rate: Int, slots: [Int], seconds: Double)] = [
            ("recording made at 30 that rested", 30, rested30, 2.4),
            ("recording made at 60 that rested half of the time", 60, rested60, 2.0),
        ]
        for scenario in scenarios {
            let label = scenario.label
            let take = try await record(frameRate: scenario.rate, slots: scenario.slots,
                                        seconds: scenario.seconds,
                                        in: root.appendingPathComponent(String(scenario.rate)))
            let master = AVURLAsset(url: take.videoURL)
            guard let track = try await master.loadTracks(withMediaType: .video).first else {
                throw FixtureFailure.readFailed
            }
            let average = try await track.load(.nominalFrameRate)
            let byAverage = RecorderCaptureRate.resolved(stored: nil, nominal: average)
            suite.expect(byAverage != scenario.rate,
                         "the average of a \(label) reads as another rate: \(average)")
            let rate = await RecorderCaptureRate.frameRate(of: track)
            suite.expect(rate == scenario.rate,
                         "a \(label) says the rate it was captured at: \(rate)")

            var plain = RecorderEditDocument()
            plain.showsPointer = false
            plain.zoomEnabled = false
            // A blur in a corner sends the same frames through the compositor.
            var composed = plain
            composed.backdrop = ""
            composed.blurs = [RecorderBlurRegion(start: 0, end: scenario.seconds,
                                                 rect: CGRect(x: 0.9, y: 0.9, width: 0.1, height: 0.1))]
            for (name, document) in [("plain", plain), ("composed", composed)] {
                let output = take.folder.appendingPathComponent("\(name).mp4")
                let failure = await RecorderExporter().export(take: take, document: document, output: .video,
                                                              to: output, progress: { _ in })
                suite.expect(failure == nil, "the \(name) \(label) exports: \(String(describing: failure))")
                guard failure == nil else { continue }

                // Drawn frames fill every slot of the rate. A recording with
                // nothing drawn on it is saved with the frames it holds, and
                // with its last one again in the slots that close a file
                // which rested to its end.
                let times = try await RecorderExportEncoderTests.storedTimes(output).sorted()
                let spacing = 1.0 / Double(scenario.rate)
                let gaps = zip(times, times.dropFirst()).map { $1 - $0 }
                if name == "composed" {
                    let expected = Int((scenario.seconds * Double(scenario.rate)).rounded())
                    suite.expect(times.count == expected && gaps.allSatisfy { abs($0 - spacing) < 0.002 },
                                 "the \(name) \(label) is saved at \(scenario.rate) frames a second: "
                                     + "\(times.count) frames for \(expected)")
                } else {
                    let slots = Int64((scenario.seconds * Double(scenario.rate)).rounded())
                    let held = scenario.slots.count + RecorderExporter.repeatedFrames(
                        after: Int64(scenario.slots.last ?? 0), before: slots, of: slots).count
                    suite.expect((held...held + 1).contains(times.count) && gaps.allSatisfy { $0 > spacing - 0.002 },
                                 "the \(name) \(label) is saved with the frames it holds, none closer than "
                                     + "its rate allows: \(times.count) frames for \(held)")
                }

                let shown = frames(shownIn: try await RecorderExportEncoderTests.shownLevels(output))
                suite.expect(shown.count == scenario.slots.count && shown.inOrder,
                             "the \(name) \(label) keeps every frame it holds, in order: "
                                 + "\(shown.count) of \(scenario.slots.count), in order \(shown.inOrder)")
            }
        }

        // A file that carries no rate, as an imported video does, keeps the
        // rate its average gives.
        for (frameRate, expected) in [(30, 30), (60, 60), (24, 60)] {
            let url = root.appendingPathComponent("import-\(frameRate).mov")
            let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            ])
            writer.add(input)
            guard writer.startWriting() else { throw FixtureFailure.writerFailed }
            writer.startSession(atSourceTime: .zero)
            for index in 0..<frameRate {
                while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 1_000_000) }
                let time = CMTime(value: Int64(index), timescale: CMTimeScale(frameRate))
                guard input.append(try frame(index: index, at: time)) else { throw FixtureFailure.writerFailed }
            }
            input.markAsFinished()
            await writer.finishWriting()
            guard writer.status == .completed,
                  let track = try await AVURLAsset(url: url).loadTracks(withMediaType: .video).first
            else { throw FixtureFailure.readFailed }
            let rate = await RecorderCaptureRate.frameRate(of: track)
            suite.expect(rate == expected,
                         "a \(frameRate) frames a second video that carries no rate is read as \(expected): \(rate)")
        }
    }
}
