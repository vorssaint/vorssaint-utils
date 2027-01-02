// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import CoreVideo
import Foundation

/// A recording holds a frame only when the screen changes, so one that came
/// to rest before it was stopped has its last frames far apart, or none at
/// all for its last seconds. These hold that a video saved from it still
/// lasts as long as its edit and its sound, whatever is drawn on it and
/// whichever preset saves it, and that no frame it holds is lost or moved.
enum RecorderExportEndingTests {
    static func run(_ suite: TestSuite) {
        places(suite)
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            do {
                try await endings(suite)
            } catch {
                suite.expect(false, "export ending fixture failed \(error)")
            }
            done.signal()
        }
        suite.expect(done.wait(timeout: .now() + 180) == .success,
                     "export ending checks finish within their deadline")
    }

    private typealias Quality = RecorderSupport.Quality

    private static func places(_ suite: TestSuite) {
        func places(after last: Int64, before next: Int64, of frames: Int64) -> [Int64] {
            Array(RecorderExporter.repeatedFrames(after: last, before: next, of: frames))
        }
        // Three seconds at 60 frames a second have 180 places for a frame.
        // The recording moved for two of them and has no frame after 119.
        suite.expect(RecorderExporter.steadyEndFrames == 8
                && places(after: 119, before: 180, of: 180) == Array(172..<180),
                     "a recording that rested to its end has its last frame written again in each of the "
                         + "last eight places")
        suite.expect(places(after: 29, before: 91, of: 180).isEmpty
                && places(after: 119, before: 172, of: 180).isEmpty,
                     "a rest that ends before the last places of a file is saved as it was recorded")
        suite.expect(places(after: 150, before: 179, of: 180) == Array(172..<179)
                && places(after: 174, before: 177, of: 180) == [175, 176]
                && places(after: 177, before: 180, of: 180) == [178, 179],
                     "a rest among the last places of a file is filled up to the frame that ends it")
        suite.expect((0..<180).allSatisfy { places(after: $0, before: $0 + 1, of: 180).isEmpty },
                     "a file with every frame drawn is given no frame it did not have")
        suite.expect(places(after: 0, before: 5, of: 5) == [1, 2, 3, 4]
                && places(after: 100, before: 400, of: 180) == Array(172..<180)
                && places(after: 200, before: 180, of: 180).isEmpty
                && places(after: 0, before: 0, of: 0).isEmpty,
                     "no frame is written again before the first one or after the end of the file")
    }

    // MARK: - Takes

    private static let width = RecorderCaptureRateTests.width
    private static let height = RecorderCaptureRateTests.height

    private static func feed(_ sample: CMSampleBuffer, kind: RecorderCaptureEngine.Kind,
                             to writer: RecorderWriter) async throws {
        for _ in 0..<4_000 {
            switch writer.append(sample, kind: kind) {
            case .appended: return
            case .dropped: throw RecorderCaptureRateTests.FixtureFailure.dropped
            case .notReady: try await Task.sleep(nanoseconds: 1_000_000)
            }
        }
        throw RecorderCaptureRateTests.FixtureFailure.dropped
    }

    /// A take recorded by the recorder's own writer at 60 frames a second:
    /// one frame in each of `slots` and nothing while the screen rests, as a
    /// capture delivers them, with sound all the way through when asked.
    private static func record(slots: [Int], seconds: Double, sound: Bool,
                               in folder: URL) async throws -> RecorderTakeStore.Take {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let take = RecorderTakeStore.Take(id: UUID(), folder: folder)
        guard let writer = RecorderWriter(url: take.videoURL,
                                          pixelSize: CGSize(width: width, height: height),
                                          frameRate: 60, capturesSystemAudio: sound,
                                          capturesMicrophone: false, pauseClock: RecorderPauseClock()),
              writer.start() else { throw RecorderCaptureRateTests.FixtureFailure.writerFailed }
        let origin = CMTime(value: 100, timescale: 1)
        writer.beginSession(at: origin)
        var waiting = Array(slots.enumerated())
        // Sound arrives a hundredth of a second at a time, and each frame
        // goes in before the sound of its own moment.
        for chunk in 0..<Int((seconds * 100).rounded()) {
            let time = CMTime(value: Int64(chunk) * 480, timescale: 48_000)
            while let frame = waiting.first, CMTime(value: Int64(frame.element), timescale: 60) <= time {
                waiting.removeFirst()
                try await feed(try RecorderCaptureRateTests.frame(
                    index: frame.offset, at: origin + CMTime(value: Int64(frame.element), timescale: 60)),
                               kind: .video, to: writer)
            }
            if sound {
                try await feed(RecorderSampleTimingTests.audio(count: 480, time: origin + time),
                               kind: .systemAudio, to: writer)
            }
        }
        for frame in waiting {
            try await feed(try RecorderCaptureRateTests.frame(
                index: frame.offset, at: origin + CMTime(value: Int64(frame.element), timescale: 60)),
                           kind: .video, to: writer)
        }
        guard await writer.finish(at: origin + CMTime(seconds: seconds, preferredTimescale: 600))
        else { throw RecorderCaptureRateTests.FixtureFailure.writerFailed }
        return take
    }

    // MARK: - Files

    private struct Saved {
        /// Where the picture and the sound of the file end.
        var picture = 0.0
        var sound: Double?
        /// The times of the frames the file stores, in the order shown.
        var times: [Double] = []
    }

    private static func saved(_ url: URL) async throws -> Saved {
        let asset = AVURLAsset(url: url)
        guard let video = try await asset.loadTracks(withMediaType: .video).first else {
            throw RecorderCaptureRateTests.FixtureFailure.readFailed
        }
        var result = Saved()
        result.picture = try await video.load(.timeRange).end.seconds
        if let audio = try await asset.loadTracks(withMediaType: .audio).first {
            result.sound = try await audio.load(.timeRange).end.seconds
        }
        result.times = try await RecorderExportEncoderTests.storedTimes(url).sorted()
        return result
    }

    /// How many different frames the levels show, one after the other, and
    /// whether each was recorded after the one before it. A held frame
    /// repeats its grey. `kept` is two for a file that keeps every other
    /// frame, where a step is up to two greys.
    private static func frames(shownIn levels: [Int], kept: Int) -> (count: Int, inOrder: Bool) {
        guard var previous = levels.first else { return (0, false) }
        var count = 1
        var inOrder = true
        for value in levels.dropFirst() {
            let step = value - previous
            if abs(step) <= 6 { continue }
            if (10...30 * kept).contains(step) || step <= -150 { count += 1 } else { inOrder = false }
            previous = value
        }
        return (count, inOrder)
    }

    private static func export(_ take: RecorderTakeStore.Take, _ document: RecorderEditDocument,
                               as name: String, _ suite: TestSuite) async throws -> (url: URL, file: Saved)? {
        let output = take.folder.appendingPathComponent(name + ".mp4")
        let failure = await RecorderExporter().export(take: take, document: document, output: .video,
                                                      to: output, progress: { _ in })
        suite.expect(failure == nil, "\(name) is written: \(String(describing: failure))")
        guard failure == nil else { return nil }
        return (output, try await saved(output))
    }

    /// Whether a picture ends with an edit of `seconds`: not before it, and
    /// no later than the frame that is on screen when it ends.
    private static func ends(_ picture: Double, with seconds: Double, rate: Int) -> Bool {
        picture > seconds - 0.002 && picture < seconds + 1 / Double(rate) + 0.002
    }

    private static func endings(_ suite: TestSuite) async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("recorder-ending-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let closing = Int(RecorderExporter.steadyEndFrames)

        var plain = RecorderEditDocument()
        plain.showsPointer = false
        plain.zoomEnabled = false
        // A blur in a corner sends the same frames through the compositor.
        var composed = plain
        composed.backdrop = ""
        composed.blurs = [RecorderBlurRegion(start: 0, end: 3,
                                             rect: CGRect(x: 0.9, y: 0.9, width: 0.1, height: 0.1))]

        // Two seconds of movement, then a second on a still screen.
        let recorded = 120
        let seconds = 3.0
        let rested = try await record(slots: Array(0..<recorded), seconds: seconds, sound: true,
                                      in: root.appendingPathComponent("rested"))
        let lastGrey = RecorderExportEncoderTests.level(recorded - 1)
        for quality in Quality.allCases {
            let rate = RecorderSupport.exportFrameRate(captured: 60, quality: quality)
            let kept = 60 / rate
            // Every other frame of the movement, and the frame it stopped on.
            let pictures = recorded / kept + (kept > 1 ? 1 : 0)
            let places = Int((seconds * Double(rate)).rounded())
            for (name, base) in [("plain", plain), ("composed", composed)] {
                var document = base
                document.quality = quality.rawValue
                let label = "the \(name) \(quality.rawValue) recording that ended on a still screen"
                guard let (url, file) = try await export(rested, document, as: "\(name)-\(quality.rawValue)", suite)
                else { continue }

                suite.expect(ends(file.picture, with: seconds, rate: rate),
                             "\(label) lasts as long as it did: \(file.picture) s of \(seconds)")
                suite.expect(abs((file.sound ?? 0) - seconds) < 0.03
                        && abs(file.picture - (file.sound ?? 0)) < 1 / Double(rate) + 0.03,
                             "\(label) ends its picture with its sound: \(file.picture) s and "
                                 + "\(String(describing: file.sound)) s")

                // A file with frames drawn, or one made smaller, holds every
                // place. The others hold the frames recorded and the ones
                // that close the file, and the recorder's own closing frame
                // when the reader hands it on.
                let drawn = name == "composed" || quality == .small
                let stored = drawn ? places...places : (pictures + closing)...(pictures + closing + 1)
                let ending = file.times.suffix(closing)
                let steady = zip(ending, ending.dropFirst()).allSatisfy { abs(($1 - $0) - 1 / Double(rate)) < 0.002 }
                suite.expect(stored.contains(file.times.count) && ending.count == closing && steady
                        && abs((ending.last ?? 0) + 1 / Double(rate) - file.picture) < 0.002,
                             "\(label) ends on \(closing) frames a frame apart: \(file.times.count) frames "
                                 + "for \(stored), the last at \(ending.last ?? -1) s")

                let levels = try await RecorderExportEncoderTests.shownLevels(url)
                let shown = frames(shownIn: levels, kept: kept)
                suite.expect(shown.count == pictures && shown.inOrder && abs((levels.last ?? 0) - lastGrey) <= 8,
                             "\(label) keeps every frame it holds in order and stays on the last one: "
                                 + "\(shown.count) of \(pictures), in order \(shown.inOrder), "
                                 + "last grey \(levels.last ?? -1) for \(lastGrey)")
            }
        }

        // The edit decides where the file ends: a trim inside the rest, one
        // that falls between two frames, and a speed other than the one it
        // was recorded at.
        let edits: [(name: String, seconds: Double, edit: (inout RecorderEditDocument) -> Void)] = [
            ("trimmed inside its rest", 2.6, { $0.trimEnd = 2.6 }),
            ("trimmed between two frames", 2.61, { $0.trimEnd = 2.61 }),
            ("trimmed while it still moved", 1.5, { $0.trimEnd = 1.5 }),
            ("played twice as fast", 1.5, { $0.exportSpeed = 2 }),
            ("played half as fast", 6, { $0.exportSpeed = 0.5 }),
        ]
        for (index, edit) in edits.enumerated() {
            var moments: [Double] = []
            for (name, base, quality) in [("plain", plain, Quality.balanced), ("composed", composed, .balanced),
                                          ("plain", plain, .fast)] {
                var document = base
                document.quality = quality.rawValue
                edit.edit(&document)
                let rate = RecorderSupport.exportFrameRate(captured: 60, quality: quality)
                guard let (_, file) = try await export(rested, document,
                                                       as: "\(name)-\(quality.rawValue)-edit-\(index)", suite)
                else { continue }
                suite.expect(ends(file.picture, with: edit.seconds, rate: rate),
                             "the \(name) \(quality.rawValue) recording \(edit.name) ends with its edit: "
                                 + "\(file.picture) s of \(edit.seconds)")
                if quality == .balanced { moments.append(file.picture) }
            }
            suite.expect(moments.count == 2 && abs(moments[0] - moments[1]) < 0.002,
                         "a recording \(edit.name) ends at the same moment with and without frames drawn: "
                             + "\(moments)")
        }

        // Without sound there is nothing else to give the file its length.
        let silent = try await record(slots: Array(0..<60), seconds: 2, sound: false,
                                      in: root.appendingPathComponent("silent"))
        if let (url, file) = try await export(silent, plain, as: "silent", suite) {
            let whole = try await AVURLAsset(url: url).load(.duration).seconds
            suite.expect(ends(file.picture, with: 2, rate: 60) && ends(whole, with: 2, rate: 60),
                         "a recording without sound that ended on a still screen is saved as long as it was: "
                             + "\(whole) s of 2")
        }

        // A second of movement, then three changes far apart, the last of
        // them in the last place of the file.
        let sparse = try await record(slots: Array(0..<60) + [90, 150, 179], seconds: seconds, sound: true,
                                      in: root.appendingPathComponent("sparse"))
        for quality in Quality.allCases where quality != .small {
            var document = plain
            document.quality = quality.rawValue
            let rate = RecorderSupport.exportFrameRate(captured: 60, quality: quality)
            guard let (_, file) = try await export(sparse, document, as: "sparse-\(quality.rawValue)", suite)
            else { continue }
            suite.expect(ends(file.picture, with: seconds, rate: rate)
                    && abs(file.picture - (file.sound ?? 0)) < 1 / Double(rate) + 0.03,
                         "the \(quality.rawValue) recording whose last changes were far apart ends with its "
                             + "sound: \(file.picture) s and \(String(describing: file.sound)) s")
        }
    }
}
