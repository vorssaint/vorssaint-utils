// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import AppKit
import CoreImage
import Foundation
import ImageIO

enum RecorderExportRenderingTests {
    static func run(_ suite: TestSuite) {
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            do {
                try await probe(suite)
            } catch {
                suite.expect(false, "export fixture failed \(error)")
            }
            done.signal()
        }
        suite.expect(done.wait(timeout: .now() + 300) == .success,
                     "export regression finishes within its deadline")
    }

    private enum FixtureFailure: Error { case writeFailed }

    private static func probe(_ suite: TestSuite) async throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("recorder-export-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try opaqueScaledGIFs(suite, folder: folder)
        let take = RecorderTakeStore.Take(id: UUID(), folder: folder)
        let writer = try AVAssetWriter(outputURL: take.videoURL, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 128, AVVideoHeightKey: 128,
        ])
        let adapter = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: 128, kCVPixelBufferHeightKey as String: 128,
            ])
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<120 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 1_000_000) }
            var maybe: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, adapter.pixelBufferPool!, &maybe)
            let pixel = maybe!
            CVPixelBufferLockBaseAddress(pixel, [])
            let ptr = CVPixelBufferGetBaseAddress(pixel)!.assumingMemoryBound(to: UInt8.self)
            let stride = CVPixelBufferGetBytesPerRow(pixel)
            for y in 0..<128 { for x in 0..<128 {
                let value: UInt8 = ((x / 4 + y / 4) % 2 == 0) ? 0 : 255
                let offset = y * stride + x * 4
                ptr[offset] = value; ptr[offset+1] = value; ptr[offset+2] = value; ptr[offset+3] = 255
            } }
            CVPixelBufferUnlockBaseAddress(pixel, [])
            guard adapter.append(pixel, withPresentationTime: CMTime(value: Int64(frame), timescale: 60))
            else { throw FixtureFailure.writeFailed }
        }
        input.markAsFinished()
        await writer.finishWriting()
        suite.expect(writer.status == .completed, "the synthetic 60 fps master is written")
        // AVFoundation's Core Image handler kept compiling GPU programs for
        // frame after frame of an export with a moving pointer (#3578), so an
        // edited recording is drawn by a compositor of its own.
        var edited = RecorderEditDocument()
        edited.blurs = [RecorderBlurRegion(start: 0, end: 1, rect: CGRect(x: 0, y: 0, width: 0.5, height: 0.5))]
        let master = AVURLAsset(url: take.videoURL)
        if let masterTrack = try await master.loadTracks(withMediaType: .video).first,
           let plan = RecorderComposer.makePlan(document: edited, track: RecorderPointerTrack(),
                                                sourceSize: CGSize(width: 128, height: 128),
                                                frameRate: 60, duration: 2) {
            let composer = RecorderComposer(plan: plan)
            let composition = await RecorderComposer.videoComposition(
                track: masterTrack, asset: master, duration: CMTime(value: 2, timescale: 1), frameRate: 60,
                composer: composer, sourceSize: CGSize(width: 128, height: 128), outputSize: composer.canvasSize)
            let masterDuration = try await master.load(.duration)
            // The handler's compositions name a compositor too, AVFoundation's own.
            let compositor = composition?.customVideoCompositorClass.map { NSStringFromClass($0) } ?? "none"
            suite.expect(compositor != "none" && !compositor.hasPrefix("AV")
                    && composition?.instructions.count == 1
                    && composition?.instructions.first?.timeRange.duration == masterDuration,
                   "an edited recording is drawn by its own compositor over the whole timeline: \(compositor)")
        } else {
            suite.expect(false, "the edited fixture builds a plan")
        }
        // 120 frames, each appended far sooner than the editor should redraw.
        var plainDocument = RecorderEditDocument()
        plainDocument.showsPointer = false
        plainDocument.zoomEnabled = false
        let videoProgress = ProgressLog()
        let plainFailure = await RecorderExporter().export(take: take, document: plainDocument,
            output: .video, to: folder.appendingPathComponent("progress.mp4"),
            progress: videoProgress.record)
        suite.expect(plainFailure == nil, "the progress fixture exports")
        expectThrottledProgress(suite, videoProgress.entries, frameReportsUpTo: 0.9, "video export")
        // At the splice the first frame of the following segment already needs
        // its privacy blur. The preceding frame still shows the raw checkerboard.
        let spliceEdit = RecorderEditDocument(cuts: [.init(start: 0.5, end: 1)],
            blurs: [.init(start: 1, end: 1.5, rect: CGRect(x: 0, y: 0, width: 1, height: 1))])
        guard let joined = await RecorderComposition.build(from: master,
                  ranges: spliceEdit.keptRanges(duration: 2), includesAudio: false),
              let video = try await joined.asset.loadTracks(withMediaType: .video).first,
              let plan = RecorderComposer.makePlan(document: spliceEdit, track: RecorderPointerTrack(),
                  sourceSize: CGSize(width: 128, height: 128), frameRate: 60, duration: 2, timeline: joined.timeline)
        else { throw FixtureFailure.writeFailed }
        let generator = AVAssetImageGenerator(asset: joined.asset)
        generator.videoComposition = await RecorderComposer.videoComposition(track: video, asset: joined.asset,
            duration: joined.duration, frameRate: 60, composer: RecorderComposer(plan: plan),
            sourceSize: plan.sourceSize, outputSize: plan.canvasSize)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let before = try await generator.image(at: CMTime(value: 29, timescale: 60)).image
        let after = try await generator.image(at: CMTime(value: 30, timescale: 60)).image
        suite.expect(contrast(of: before) > 100 && contrast(of: after) < 40,
                     "the composed preview begins the blur on the first retained frame after the cut")
        try await scrubbedCutFrames(suite, folder: folder)
        try await gifRetainsExportSpeed(suite, take: take, folder: folder)
        try await audioAndGIF(suite, take: take)
        try await gifQuality(suite, folder: folder)
        try await gifCaptionScale(suite, folder: folder)
        try await composedEdges(suite, take: take)
        try await orientedImports(suite, take: take)
        try await gifOrientation(suite, folder: folder)
        // The last case ends protection in the removed interval. The frame
        // held immediately before the splice must retain the pre-cut blur.
        let cases: [(cuts: Bool, blurStart: Double, blurEnd: Double, protectedTime: Double, clearTime: Double)] = [
            (false, 0.2, 0.999, 0.99899, 1.2),
            (true, 0.2, 0.999, 0.69899, 0.9),
            (true, 0, 0.499, 0.19999, 0.3),
        ]
        for scenario in cases {
            let hasCuts = scenario.cuts
            var doc = RecorderEditDocument()
            doc.backdrop = ""
            doc.showsPointer = false
            doc.zoomEnabled = false
            doc.quality = RecorderSupport.Quality.high.rawValue
            doc.blurs = [RecorderBlurRegion(start: scenario.blurStart, end: scenario.blurEnd,
                                             rect: CGRect(x: 0, y: 0, width: 1, height: 1))]
            if hasCuts {
                doc.trimStart = 0.05
                doc.cuts = [.init(start: 0.25, end: 0.5)]
            }
            for speed in [0.25, 0.5, 1.0, 1.37, 4.0] {
                doc.exportSpeed = speed
                let output = folder.appendingPathComponent("export-\(hasCuts)-\(scenario.blurEnd)-\(speed).mp4")
                let failure = await RecorderExporter().export(take: take, document: doc,
                    output: .video, to: output, progress: { _ in })
                suite.expect(failure == nil, "production export succeeds at \(speed)x with cuts \(hasCuts)")
                guard failure == nil else { continue }
                let asset = AVURLAsset(url: output)
                let duration = try await asset.load(.duration).seconds
                suite.expectClose(duration, doc.exportDuration(duration: 2),
                                  "retimed export duration", tol: 1.0 / 60 + 0.001)
                let generator = AVAssetImageGenerator(asset: asset)
                generator.requestedTimeToleranceBefore = .zero
                generator.requestedTimeToleranceAfter = .zero
                // The final output frame inside the blur must remain obscured,
                // even when it holds the preceding source frame. Later content
                // must still be visible; extending the blur forever cannot pass.
                for (editedTime, protected) in [(scenario.protectedTime, true), (scenario.clearTime, false)] {
                    let time = floor(editedTime / speed * 60) / 60
                    let frame = try await generator.image(at: CMTime(seconds: time, preferredTimescale: 60000))
                    let contrast = contrast(of: frame.image)
                    suite.expect(protected ? contrast < 40 : contrast > 100,
                        "privacy coverage \(protected) at \(speed)x with cuts \(hasCuts), contrast \(contrast)")
                }
                if let gifRate = [0.5: 8, 1.0: 12, 1.37: 15][speed] {
                    doc.gifFrameRate = gifRate
                    let gifURL = output.deletingPathExtension().appendingPathExtension("gif")
                    let gifFailure = await RecorderExporter().export(take: take, document: doc,
                        output: .gif, to: gifURL, progress: { _ in })
                    let gif = CGImageSourceCreateWithURL(gifURL as CFURL, nil)
                    suite.expect(gifFailure == nil && gif != nil,
                                 "edited GIF exports at \(speed)x and \(gifRate) fps")
                    guard let gif else { continue }
                    suite.expect(CGImageSourceGetCount(gif)
                                    == RecorderSupport.gifFrameCount(duration: doc.exportDuration(duration: 2),
                                                                     fps: gifRate),
                                 "edited GIF retains its retimed frame count")
                    for (editedTime, protected) in [(scenario.protectedTime, true), (scenario.clearTime, false)] {
                        let index = Int(floor(editedTime / speed * Double(gifRate)))
                        guard let image = CGImageSourceCreateImageAtIndex(gif, index, nil) else {
                            suite.expect(false, "edited GIF frame decodes")
                            continue
                        }
                        let contrast = contrast(of: image)
                        suite.expect(protected ? contrast < 40 : contrast > 100,
                            "GIF privacy coverage \(protected) at \(speed)x with cuts \(hasCuts), contrast \(contrast)")
                    }
                }
            }
        }
    }

    private static func scrubbedCutFrames(_ suite: TestSuite, folder: URL) async throws {
        let url = folder.appendingPathComponent("scrub-frames.mov")
        try await writePhaseVideo(to: url, movingSquare: true)
        let asset = AVURLAsset(url: url)
        let trim = RecorderSupport.Trim(start: 0, end: 2)
        let manyCuts = (0..<15).map { index in
            let start = Double(index) * 0.12455 + 0.02155
            return RecorderTimeline.Cut(start: start, end: start + 0.103)
        }
        let scenarios = [
            [RecorderTimeline.Cut(start: 0.5, end: 1.5)],
            [RecorderTimeline.Cut(start: 0.509, end: 1.203)],
            // One millisecond of frame 90 survives the second splice.
            [.init(start: 0.509, end: 1.008), .init(start: 1.501, end: 1.72)],
            manyCuts,
        ]
        for cuts in scenarios {
            let ranges = RecorderTimeline.keptRanges(trim: trim, cuts: cuts)
            guard let result = await RecorderComposition.build(from: asset, ranges: ranges, includesAudio: false),
                  let video = try await result.asset.loadTracks(withMediaType: .video).first
            else { throw FixtureFailure.writeFailed }
            let segments = try await video.load(.segments).filter { !$0.isEmpty }
            guard segments.count == cuts.count + 1, let cut = cuts.last else { throw FixtureFailure.writeFailed }
            let previous = segments[cuts.count - 1].timeMapping
            let following = segments[cuts.count].timeMapping
            let physicalDuration = try await result.asset.load(.duration)
            suite.expect(result.timeline.duration == physicalDuration, "the editor clock ends with the installed video")
            suite.expect(result.timeline.sourceTime(forOutput: physicalDuration) == trim.end,
                         "the end of the installed item reaches the end of the recording")
            suite.expect(result.timeline.sourceTime(forOutput: following.target.start) == cut.end,
                         "playback at the splice has entered the following source segment")
            let generator = AVAssetImageGenerator(asset: result.asset)
            generator.requestedTimeToleranceBefore = .zero
            generator.requestedTimeToleranceAfter = .zero
            for left in [true, false] {
                let release = left ? cut.start + 0.02 : cut.end - 0.02
                let edge = RecorderTimeline.nearestKeptTime(to: release, in: ranges)
                suite.expect(edge == (left ? cut.start : cut.end), "release snaps to the closer source edge")
                guard let edge, let target = result.timeline.outputTime(forSource: edge, preview: true)
                else { throw FixtureFailure.writeFailed }
                suite.expect(left ? previous.target.containsTime(target) : target == following.target.start,
                             "the preview seek lands on the selected side of the installed splice")
                // The white square starts at x == frame number in this 60 fps fixture.
                let sourceFrame = left ? Int(ceil(cut.start * 60)) - 1 : Int(floor(cut.end * 60))
                let image = try await generator.image(at: target).image
                let bitmap = NSBitmapImageRep(cgImage: image)
                let firstWhite = (0..<image.width).first { x in
                    (bitmap.colorAt(x: x, y: 46)?.usingColorSpace(.sRGB)?.redComponent ?? 0) > 0.75
                }
                suite.expect(firstWhite == sourceFrame,
                             "scrub release after \(cuts.count) cuts displays frame \(sourceFrame), got \(String(describing: firstWhite))")
            }
        }
    }

    private static func gifOrientation(_ suite: TestSuite, folder: URL) async throws {
        let take = RecorderTakeStore.Take(id: UUID(), folder: folder.appendingPathComponent("rotated"))
        try FileManager.default.createDirectory(at: take.folder, withIntermediateDirectories: true)
        for transform in [CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 128, ty: 0),
                          CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 128, ty: 0)] {
            try await writePhaseVideo(to: take.videoURL, seconds: 1, movingSquare: true,
                                      transform: transform)
            for edited in [false, true] {
                var document = RecorderEditDocument()
                document.showsPointer = false
                document.zoomEnabled = false
                document.gifScalePercent = 100
                if edited {
                    document.blurs = [RecorderBlurRegion(start: 0.5, end: 0.9,
                        rect: CGRect(x: 0, y: 0, width: 1, height: 1))]
                }
                let destination = take.folder.appendingPathComponent("oriented.gif")
                let failure = await RecorderExporter().export(take: take, document: document,
                    output: .gif, to: destination, progress: { _ in })
                let generator = AVAssetImageGenerator(asset: AVURLAsset(url: take.videoURL))
                generator.appliesPreferredTrackTransform = true
                generator.requestedTimeToleranceBefore = .zero
                generator.requestedTimeToleranceAfter = .zero
                let reference = try await generator.image(at: .zero).image
                guard failure == nil,
                      let gif = CGImageSourceCreateWithURL(destination as CFURL, nil),
                      let image = CGImageSourceCreateImageAtIndex(gif, 0, nil) else {
                    suite.expect(false, "oriented GIF exports and decodes")
                    continue
                }
                let context = CIContext()
                func pixels(_ image: CGImage) -> [UInt8] {
                    var bytes = [UInt8](repeating: 0, count: 128 * 128 * 4)
                    context.render(CIImage(cgImage: image), toBitmap: &bytes, rowBytes: 128 * 4,
                        bounds: CGRect(x: 0, y: 0, width: 128, height: 128),
                        format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
                    return bytes
                }
                let difference = zip(pixels(image), pixels(reference))
                    .reduce(0.0) { $0 + Double(abs(Int($1.0) - Int($1.1))) } / Double(128 * 128 * 4)
                suite.expect(difference < 6,
                             "GIF rotation and mirroring match the displayed source, difference \(difference)")
            }
        }
    }

    private static func opaqueScaledGIFs(_ suite: TestSuite, folder: URL) throws {
        let sourceSize = CGSize(width: 192, height: 130)
        let sourceBounds = CGRect(origin: .zero, size: sourceSize)
        let opaque = CIImage(color: CIColor(red: 1, green: 0, blue: 0)).cropped(to: sourceBounds)
        let context = CIContext()
        for scale in [100, 75, 50, 1] {
            var document = RecorderEditDocument(gifScalePercent: scale)
            document.backdrop = ""
            document.showsPointer = false
            document.zoomEnabled = false
            let plain = RecorderComposer.makePlan(document: document, track: RecorderPointerTrack(),
                sourceSize: sourceSize, frameRate: 60, duration: 1,
                outputScale: CGFloat(document.outputScale(for: .gif)), outputFormat: .gif)
            suite.expect(scale == 100 ? plain == nil : plain?.isScaleOnly == true,
                         "an unedited GIF only needs composition when resized")
            // Force the compositor just as a pointer, overlay or cut does in a real recording.
            document.cuts = [.init(start: 0.4, end: 0.5)]
            guard let plan = RecorderComposer.makePlan(document: document,
                track: RecorderPointerTrack(), sourceSize: sourceSize,
                frameRate: 60, duration: 1, outputScale: CGFloat(document.outputScale(for: .gif)), outputFormat: .gif) else {
                suite.expect(false, "opaque scaling fixture creates a compositor")
                continue
            }
            suite.expect(!plan.isScaleOnly, "scaling a cut recording preserves its edited decoding path")
            let bounds = CGRect(origin: .zero, size: plan.canvasSize)
            let composer = RecorderComposer(plan: plan)
            let rendered = composer.render(opaque, at: 0)
            let width = Int(bounds.width), height = Int(bounds.height)
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            context.render(rendered, toBitmap: &pixels, rowBytes: width * 4,
                           bounds: bounds, format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
            suite.expect(stride(from: 3, to: pixels.count, by: 4).allSatisfy { pixels[$0] == 255 },
                "\(scale) percent scaling cannot introduce transparent edges into an opaque recording")
            guard let image = context.createCGImage(rendered, from: bounds) else { throw FixtureFailure.writeFailed }
            let url = folder.appendingPathComponent("opaque-\(scale).gif")
            let writer = try RecorderGIFWriter(url: url, fps: 12)
            for _ in 0..<24 { try writer.append(image) }
            try writer.finish()
            let chunk = try RecorderGIFWriter.chunk(from: Data(contentsOf: url))
            suite.expect(chunk.frames.count == 24,
                "scaled opaque GIF keeps all playback frames")
            if scale > 1 {
                suite.expect(chunk.frames.dropFirst().allSatisfy { $0.width * $0.height < width * height / 4 },
                    "\(scale) percent unchanged screen frames use small deltas instead of clearing the canvas")
            }
            let transparent = CIImage(color: CIColor(red: 1, green: 0, blue: 0, alpha: 0)).cropped(to: sourceBounds)
            context.render(composer.render(transparent, at: 0), toBitmap: &pixels,
                rowBytes: width * 4, bounds: bounds, format: .RGBA8,
                colorSpace: CGColorSpaceCreateDeviceRGB())
            suite.expect(stride(from: 3, to: pixels.count, by: 4).allSatisfy { pixels[$0] == 0 },
                "intentional source transparency survives \(scale) percent scaling")
        }
    }

    private static func gifQuality(_ suite: TestSuite, folder: URL) async throws {
        let folder = folder.appendingPathComponent("gif-quality")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let take = RecorderTakeStore.Take(id: UUID(), folder: folder)
        try await writePhaseVideo(to: take.videoURL, seconds: 1, width: 768, height: 128)
        var videoDocument = RecorderEditDocument(quality: "balanced", gifScalePercent: 37)
        videoDocument.showsPointer = false
        videoDocument.zoomEnabled = false
        let videoURL = folder.appendingPathComponent("balanced.mp4")
        let videoFailure = await RecorderExporter().export(take: take, document: videoDocument,
            output: .video, to: videoURL, progress: { _ in })
        suite.expect(videoFailure == nil, "Balanced video exports independently of GIF scale")
        if videoFailure == nil {
            let tracks = try await AVURLAsset(url: videoURL).loadTracks(withMediaType: .video)
            let size = try await tracks.first?.load(.naturalSize)
            suite.expect(size == CGSize(width: 768, height: 128),
                "Balanced video bytes retain full source resolution")
        }
        let cases: [(RecorderSupport.Quality, Int, String, Int, Int, Int)] = [
            (.high, 50, "original", 384, 64, 8),
            (.small, 75, "original", 576, 96, 12),
            (.balanced, 100, "original", 768, 128, 15),
            (.high, 37, "original", 284, 46, 24),
            (.small, 1, "original", 192, 32, 8),
            (.balanced, 75, "square", 96, 96, 8),
        ]
        for (quality, scale, aspect, width, height, fps) in cases {
            var document = RecorderEditDocument(quality: quality.rawValue,
                gifScalePercent: scale, gifFrameRate: fps)
            document.backdrop = ""
            document.aspect = aspect
            document.showsPointer = false
            document.zoomEnabled = false
            let url = folder.appendingPathComponent("\(quality.rawValue)-\(scale)-\(aspect).gif")
            let failure = await RecorderExporter().export(take: take, document: document,
                output: .gif, to: url, progress: { _ in })
            suite.expect(failure == nil, "GIF exports at \(scale) percent, \(fps) FPS and \(aspect) shape")
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                suite.expect(false, "independently scaled GIF decodes")
                continue
            }
            suite.expect(image.width == width && image.height == height,
                "\(quality.rawValue) \(aspect) GIF uses the editor's \(width)×\(height) dimensions, got \(image.width)×\(image.height)")
            suite.expect(CGImageSourceGetCount(source) == fps,
                "GIF bytes preserve the independently selected frame rate")
        }
    }

    private static func gifCaptionScale(_ suite: TestSuite, folder: URL) async throws {
        let folder = folder.appendingPathComponent("gif-caption-scale")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let take = RecorderTakeStore.Take(id: UUID(), folder: folder)
        try await writePhaseVideo(to: take.videoURL, seconds: 1, width: 768, height: 432)
        let sourceSize = CGSize(width: 768, height: 432)
        var document = RecorderEditDocument(showsPointer: false, zoomEnabled: false,
            texts: [.init(text: "this caption fits the preview at the selected size", start: 0, end: 1)])
        let asset = AVURLAsset(url: take.videoURL)
        let duration = try await asset.load(.duration)
        guard let track = try await asset.loadTracks(withMediaType: .video).first,
              let plan = RecorderComposer.makePlan(document: document, track: RecorderPointerTrack(),
                  sourceSize: sourceSize, frameRate: 60, duration: duration.seconds),
              let composition = await RecorderComposer.videoComposition(track: track, asset: asset,
                  duration: duration, frameRate: 60, composer: RecorderComposer(plan: plan),
                  sourceSize: sourceSize, outputSize: sourceSize)
        else { throw FixtureFailure.writeFailed }
        let preview = AVAssetImageGenerator(asset: asset)
        defer { preview.cancelAllCGImageGeneration() }
        preview.videoComposition = composition
        preview.requestedTimeToleranceBefore = .zero
        preview.requestedTimeToleranceAfter = .zero
        let reference = try await preview.image(at: CMTime(value: 1, timescale: 2)).image
        let context = CIContext()
        func captionBounds(in image: CGImage) -> CGRect? {
            let width = image.width, height = image.height
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            context.render(CIImage(cgImage: image), toBitmap: &pixels, rowBytes: width * 4,
                bounds: CGRect(x: 0, y: 0, width: width, height: height),
                format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
            var minX = width, minY = height, maxX = -1, maxY = -1
            for y in 0..<height { for x in 0..<width {
                let offset = (y * width + x) * 4
                // At 0.5 s the fixture is blue and black; only the caption
                // has all three channels lit. Include its antialiased edges.
                if pixels[offset] > 64 && pixels[offset + 1] > 64 && pixels[offset + 2] > 64 {
                    minX = min(minX, x); minY = min(minY, y)
                    maxX = max(maxX, x); maxY = max(maxY, y)
                }
            } }
            guard maxX >= minX, maxY >= minY else { return nil }
            return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
        }
        guard let expected = captionBounds(in: reference) else { throw FixtureFailure.writeFailed }
        suite.expect(expected.minX > 0 && expected.maxX < sourceSize.width,
            "the caption fits completely in the production preview")
        let cases: [(Int, Int, Int)] = [
            (100, 768, 432), (75, 576, 324), (50, 384, 216), (25, 192, 108), (1, 56, 32),
        ]
        for (scale, width, height) in cases {
            document.gifScalePercent = scale
            let url = folder.appendingPathComponent("caption-\(scale).gif")
            let failure = await RecorderExporter().export(take: take, document: document,
                output: .gif, to: url, progress: { _ in })
            suite.expect(failure == nil, "captioned GIF exports at \(scale) percent")
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let frame = CGImageSourceCreateImageAtIndex(source, 6, nil),
                  let actual = captionBounds(in: frame) else {
                suite.expect(false, "\(scale) percent GIF contains the caption at 0.5 seconds")
                continue
            }
            suite.expect(frame.width == width && frame.height == height
                && CGImageSourceGetCount(source) == 12,
                "caption scaling preserves GIF dimensions and frame rate at \(scale) percent")
            // Compare decoded GIF pixels with the full-sized preview, not
            // font-size calculations. A fresh 8 px font at 25% clips this
            // caption; resizing the preview's layout keeps it inside the frame.
            let scaled = expected.applying(CGAffineTransform(
                scaleX: CGFloat(width) / sourceSize.width, y: CGFloat(height) / sourceSize.height))
            suite.expect(abs(actual.minX - scaled.minX) <= 3
                && abs(actual.maxX - scaled.maxX) <= 3
                && abs(actual.minY - scaled.minY) <= 3
                && abs(actual.maxY - scaled.maxY) <= 3,
                "\(scale) percent GIF keeps the preview caption's proportional size and anchor, got \(actual), expected \(scaled)")
        }
    }

    private static func gifRetainsExportSpeed(_ suite: TestSuite, take: RecorderTakeStore.Take,
                                            folder: URL) async throws {
        var document = RecorderEditDocument(trimStart: 0.25, trimEnd: 1.75,
            gifFrameRate: 20, showsPointer: false, zoomEnabled: false,
            cuts: [.init(start: 0.8, end: 1)],
            blurs: [.init(start: 0.4, end: 0.75, rect: CGRect(x: 0, y: 0, width: 1, height: 1))])
        var referenceFrames: [Data] = []
        for speed in [1.0, 2.0] {
            document.exportSpeed = speed
            let snapshot = document
            let gifURL = folder.appendingPathComponent("retimed-\(speed).gif")
            let failure = await RecorderExporter().export(take: take, document: document,
                output: .gif, to: gifURL, progress: { _ in })
            suite.expect(failure == nil, "GIF exports at selected speed \(speed)x")
            suite.expect(document == snapshot, "GIF export preserves the document and stored video speed")
            guard let source = CGImageSourceCreateWithURL(gifURL as CFURL, nil) else {
                suite.expect(false, "retimed GIF decodes")
                continue
            }
            let count = CGImageSourceGetCount(source)
            suite.expect(count == Int(26 / speed), "GIF FPS samples the speed-scaled trim and cuts")
            var frames: [Data] = []
            var delays: [Double] = []
            for index in 0..<count {
                if let image = CGImageSourceCreateImageAtIndex(source, index, nil) {
                    var pixels = Data(count: image.width * image.height * 4)
                    let rendered = pixels.withUnsafeMutableBytes { buffer -> Bool in
                        guard let context = CGContext(data: buffer.baseAddress,
                            width: image.width, height: image.height, bitsPerComponent: 8,
                            bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
                        return true
                    }
                    if rendered { frames.append(pixels) }
                }
                let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as NSDictionary?
                let gif = properties?[kCGImagePropertyGIFDictionary] as? NSDictionary
                delays.append((gif?[kCGImagePropertyGIFUnclampedDelayTime] as? NSNumber)?.doubleValue ?? -1)
            }
            suite.expect(frames.count == count, "every retimed GIF frame decodes")
            suite.expectClose(delays.reduce(0, +), 1.3 / speed, "GIF bytes retain selected speed", tol: 0.001)
            if speed == 1 {
                referenceFrames = frames
            } else {
                let sampledReference = referenceFrames.enumerated().compactMap { index, frame in
                    index.isMultiple(of: 2) ? frame : nil
                }
                suite.expect(frames == sampledReference,
                    "2x GIF samples every second 1x frame, retaining trim, cuts and timed blur clock")
            }
            let videoURL = folder.appendingPathComponent("independent-speed-\(speed).mp4")
            let videoFailure = await RecorderExporter().export(take: take, document: document,
                output: .video, to: videoURL, progress: { _ in })
            suite.expect(videoFailure == nil, "video retains its independent speed \(speed)x")
            if videoFailure == nil {
                let duration = try await AVURLAsset(url: videoURL).load(.duration).seconds
                suite.expectClose(duration, 1.3 / speed, "video bytes retain saved speed", tol: 1.0 / 60 + 0.001)
            }
        }
    }

    /// What the recorder's own compositor has to get right that AVFoundation's
    /// Core Image handler did for it: audio that outlasts the video, and
    /// frames that leave nothing of an earlier one behind.
    private static func composedEdges(_ suite: TestSuite, take: RecorderTakeStore.Take) async throws {
        let folder = take.folder.appendingPathComponent("edges")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let edgeTake = RecorderTakeStore.Take(id: UUID(), folder: folder)
        let raw = folder.appendingPathComponent("raw.mov")
        let (width, height) = (640, 360)
        let writer = try AVAssetWriter(outputURL: raw, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        ])
        let adapter = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
        ])
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        let rows = [0, 1].map { phase in
            (0..<width).flatMap { x -> [UInt8] in
                let value: UInt8 = (x / 4 + phase) % 2 == 0 ? 30 : 220
                return [value, value, value, 255]
            }
        }
        for frame in 0..<120 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 1_000_000) }
            var maybe: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, adapter.pixelBufferPool!, &maybe)
            let pixel = maybe!
            CVPixelBufferLockBaseAddress(pixel, [])
            let base = CVPixelBufferGetBaseAddress(pixel)!
            let stride = CVPixelBufferGetBytesPerRow(pixel)
            for y in 0..<height {
                rows[(y / 4) % 2].withUnsafeBytes { base.advanced(by: y * stride).copyMemory(from: $0.baseAddress!, byteCount: width * 4) }
            }
            CVPixelBufferUnlockBaseAddress(pixel, [])
            guard adapter.append(pixel, withPresentationTime: CMTime(value: Int64(frame), timescale: 60))
            else { throw FixtureFailure.writeFailed }
        }
        input.markAsFinished()
        await writer.finishWriting()
        // Audio half a second longer than the video, as a recording can end.
        let composition = AVMutableComposition()
        let master = AVURLAsset(url: raw)
        let video = try await master.loadTracks(withMediaType: .video)[0]
        let videoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)!
        try videoTrack.insertTimeRange(try await video.load(.timeRange), of: video, at: .zero)
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
        let count = AVAudioFrameCount(2.5 * 48_000)
        let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count)!
        silence.frameLength = count
        let wav = folder.appendingPathComponent("system.wav")
        do {
            let file = try AVAudioFile(forWriting: wav, settings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000,
                AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false, AVLinearPCMIsNonInterleaved: false,
            ])
            try file.write(from: silence)
        }
        let audio = AVURLAsset(url: wav)
        let audioTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)!
        try audioTrack.insertTimeRange(CMTimeRange(start: .zero, duration: try await audio.load(.duration)),
                                       of: try await audio.loadTracks(withMediaType: .audio)[0], at: .zero)
        let mux = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough)!
        mux.outputURL = edgeTake.videoURL
        mux.outputFileType = .mov
        await mux.export()
        guard mux.status == .completed else {
            suite.expect(false, "the fixture whose audio outlasts its video is written")
            return
        }
        // The right half kept unreadable: one sharp half and one blurred half.
        var document = RecorderEditDocument()
        document.showsPointer = false
        document.zoomEnabled = false
        document.gifSize = RecorderSupport.GIFSize.small.rawValue
        document.blurs = [RecorderBlurRegion(start: 0, end: 2.5, rect: CGRect(x: 0.5, y: 0, width: 0.5, height: 1))]
        let movie = folder.appendingPathComponent("edges.mp4")
        let failure = await RecorderExporter().export(take: edgeTake, document: document, output: .video,
                                                      to: movie, progress: { _ in })
        suite.expect(failure == nil, "an edited recording whose audio outlasts its video still exports")
        if failure == nil {
            let duration = try await AVURLAsset(url: movie).load(.duration).seconds
            suite.expect(duration > 2.4, "that export keeps the audio's length, \(duration)")
        }
        var gifs: [Data] = []
        for run in 0..<2 {
            let url = folder.appendingPathComponent("edges-\(run).gif")
            let gifFailure = await RecorderExporter().export(take: edgeTake, document: document, output: .gif,
                                                             to: url, progress: { _ in })
            if gifFailure == nil, let data = try? Data(contentsOf: url) { gifs.append(data) }
        }
        suite.expect(gifs.count == 2 && gifs[0] == gifs[1],
                     "an edited GIF comes out the same every time, with nothing left from earlier frames")
        if let data = gifs.first, let source = CGImageSourceCreateWithData(data as CFData, nil),
           let frame = CGImageSourceCreateImageAtIndex(source, CGImageSourceGetCount(source) / 2, nil) {
            let sharp = spread(of: frame, x: 0.15...0.35)
            let blurred = spread(of: frame, x: 0.65...0.85)
            suite.expect(frame.width < width && sharp > 50 && blurred < 25,
                         "the edited GIF shows the recording and its blur, \(frame.width) wide, sharp \(sharp), blurred \(blurred)")
        } else {
            suite.expect(false, "the edited GIF decodes")
        }
    }

    /// The spread of brightness across a vertical band of an image.
    private static func spread(of image: CGImage, x band: ClosedRange<Double>) -> Double {
        let width = image.width, height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 0 }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let samples = (Int(Double(height) * 0.3)..<Int(Double(height) * 0.7)).flatMap { y in
            (Int(Double(width) * band.lowerBound)..<Int(Double(width) * band.upperBound)).map { x in
                Double(bytes[(y * width + x) * 4])
            }
        }
        let mean = samples.reduce(0, +) / Double(max(1, samples.count))
        return (samples.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(max(1, samples.count))).squareRoot()
    }

    /// Imported phone movies can store their orientation in the track rather
    /// than in the encoded pixels. A blur is picked on the displayed picture,
    /// so orientation must be applied before the composer reads that area.
    private static func orientedImports(_ suite: TestSuite, take: RecorderTakeStore.Take) async throws {
        let orientations: [(String, CGAffineTransform)] = [
            ("identity", .identity),
            ("clockwise", CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 192, ty: 0)),
            ("half-turn", CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 256, ty: 192)),
            ("counter-clockwise", CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 256)),
            ("mirrored", CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 256, ty: 0)),
        ]
        let time = CMTime(value: 12, timescale: 60)
        for (name, transform) in orientations {
            let folder = take.folder.appendingPathComponent("orientation-\(name)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let imported = RecorderTakeStore.Take(id: UUID(), folder: folder)
            try await writeOrientationVideo(to: imported.videoURL, transform: transform)
            let asset = AVURLAsset(url: imported.videoURL)
            let duration = try await asset.load(.duration)
            guard let sourceTrack = try await asset.loadTracks(withMediaType: .video).first
            else { throw FixtureFailure.writeFailed }
            let storedTransform = try await sourceTrack.load(.preferredTransform)
            suite.expect(storedTransform == transform, "\(name) fixture stores its track orientation")
            // The oracle is AVFoundation's ordinary display transform, not
            // the transform being tested in the custom compositor.
            let reference = AVAssetImageGenerator(asset: asset)
            reference.appliesPreferredTrackTransform = true
            let expected = try await reference.image(at: time).image
            let size = CGSize(width: expected.width, height: expected.height)
            var document = RecorderEditDocument()
            document.backdrop = ""
            document.showsPointer = false
            document.zoomEnabled = false
            document.quality = RecorderSupport.Quality.high.rawValue
            // Compare orientation at native size; GIF scaling has separate coverage.
            document.gifScalePercent = 100
            guard let timeline = await RecorderComposition.build(from: asset,
                ranges: document.keptRanges(duration: duration.seconds), includesAudio: false),
                let track = try await timeline.asset.loadTracks(withMediaType: .video).first
            else {
                suite.expect(false, "\(name) builds the edited preview timeline")
                continue
            }
            var previews: [CGImage] = [], movies: [CGImage] = [], gifs: [CGImage] = []
            // Even the old Core Image handler changes this coloured
            // checkerboard's contrast, and encoding changes it again. Compare
            // active/inactive blur through the same compositor AND format.
            // A future blur keeps the control on the edited path at 0.2 s.
            for (mode, start) in [("control", 0.25), ("blurred", 0.0)] {
                document.blurs = [RecorderBlurRegion(start: start, end: duration.seconds,
                    rect: CGRect(x: 0, y: 0, width: 0.5, height: 1))]
                guard let plan = RecorderComposer.makePlan(document: document, track: RecorderPointerTrack(),
                    sourceSize: size, frameRate: 60, duration: duration.seconds)
                else {
                    suite.expect(false, "\(name) \(mode) builds an edited plan")
                    continue
                }
                let composer = RecorderComposer(plan: plan)
                guard let composition = await RecorderComposer.videoComposition(
                    track: track, asset: timeline.asset, duration: timeline.duration, frameRate: 60,
                    composer: composer, sourceSize: size, outputSize: composer.canvasSize)
                else {
                    suite.expect(false, "\(name) \(mode) builds the edited preview composition")
                    continue
                }
                // Exercise the preview's production composition offscreen.
                // AVPlayer playback and window teardown remain runtime checks.
                let preview = AVAssetImageGenerator(asset: timeline.asset)
                preview.videoComposition = composition
                preview.requestedTimeToleranceBefore = .zero
                preview.requestedTimeToleranceAfter = .zero
                previews.append(try await preview.image(at: time).image)

                let movie = folder.appendingPathComponent("\(mode).mp4")
                let movieFailure = await RecorderExporter().export(take: imported, document: document,
                    output: .video, to: movie, progress: { _ in })
                suite.expect(movieFailure == nil, "\(name) \(mode) exports an edited video")
                if movieFailure == nil {
                    let exported = AVAssetImageGenerator(asset: AVURLAsset(url: movie))
                    exported.appliesPreferredTrackTransform = true
                    exported.requestedTimeToleranceBefore = .zero
                    exported.requestedTimeToleranceAfter = .zero
                    movies.append(try await exported.image(at: time).image)
                }
                let gif = folder.appendingPathComponent("\(mode).gif")
                let gifFailure = await RecorderExporter().export(take: imported, document: document,
                    output: .gif, to: gif, progress: { _ in })
                suite.expect(gifFailure == nil, "\(name) \(mode) exports an edited GIF")
                if gifFailure == nil,
                   let source = CGImageSourceCreateWithURL(gif as CFURL, nil),
                   let frame = CGImageSourceCreateImageAtIndex(source, 0, nil) {
                    gifs.append(frame)
                } else {
                    suite.expect(false, "\(name) \(mode) edited GIF decodes")
                }
            }
            for (route, frames) in [("preview composition", previews), ("video export", movies), ("GIF export", gifs)] {
                suite.expect(frames.count == 2, "\(name) \(route) produces both contrast controls")
                guard frames.count == 2 else { continue }
                expectOrientedFrame(suite, frames[1], control: frames[0], reference: expected, "\(name) \(route)")
            }
        }
    }

    private static func writeOrientationVideo(to url: URL, transform: CGAffineTransform) async throws {
        let (width, height) = (256, 192)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        ])
        input.transform = transform
        let adapter = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            ])
        writer.add(input)
        guard writer.startWriting() else { throw FixtureFailure.writeFailed }
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<30 {
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing else { throw FixtureFailure.writeFailed }
                try await Task.sleep(nanoseconds: 1_000_000)
            }
            var maybe: CVPixelBuffer?
            guard let pool = adapter.pixelBufferPool,
                  CVPixelBufferPoolCreatePixelBuffer(nil, pool, &maybe) == kCVReturnSuccess,
                  let pixel = maybe else { throw FixtureFailure.writeFailed }
            CVPixelBufferLockBaseAddress(pixel, [])
            let bytes = CVPixelBufferGetBaseAddress(pixel)!.assumingMemoryBound(to: UInt8.self)
            let stride = CVPixelBufferGetBytesPerRow(pixel)
            for y in 0..<height { for x in 0..<width {
                let value: UInt8 = (x / 4 + y / 4) % 2 == 0 ? 30 : 180
                let offset = y * stride + x * 4
                // Four corner colours distinguish rotations and reflections.
                // Every channel carries the checkerboard's luminance detail
                // through H.264 chroma subsampling. Fixed offsets keep the
                // corner colours distinct without relying on saturated red.
                bytes[offset] = value + (y < height / 2 ? 0 : 60)
                bytes[offset + 1] = value + (x < width / 2 ? 0 : 60)
                bytes[offset + 2] = value
                bytes[offset + 3] = 255
            } }
            CVPixelBufferUnlockBaseAddress(pixel, [])
            guard adapter.append(pixel, withPresentationTime: CMTime(value: Int64(frame), timescale: 60))
            else { throw FixtureFailure.writeFailed }
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw FixtureFailure.writeFailed }
    }

    private static func expectOrientedFrame(_ suite: TestSuite, _ image: CGImage,
                                            control: CGImage, reference: CGImage, _ label: String) {
        suite.expect(image.width == reference.width && image.height == reference.height
                && control.width == reference.width && control.height == reference.height,
                     "\(label) keeps the displayed dimensions")
        let actual = orientationSamples(image)
        let unprotected = orientationSamples(control)
        let expected = orientationSamples(reference)
        guard actual.count == 4, unprotected.count == 4, expected.count == 4 else {
            suite.expect(false, "\(label) has four readable corners")
            return
        }
        for index in 0..<4 {
            let sharp = index % 2 == 1
            suite.expect(expected[index].spread > 60,
                         "\(label) source corner \(index) has detail to protect, spread \(expected[index].spread)")
            // The control must have detail beyond the accepted blur ceiling,
            // so a flat frame cannot satisfy a relative contrast comparison.
            let baseline = unprotected[index].spread
            suite.expect(baseline > 25,
                         "\(label) control corner \(index) remains outside the blurred range, spread \(baseline)")
            let controlError = zip(unprotected[index].rgb, expected[index].rgb).map { abs($0 - $1) }.max() ?? .infinity
            suite.expect(controlError < 30,
                         "\(label) control keeps source corner \(index) in place, colour error \(controlError)")
            if sharp {
                // Compare like-for-like encoded output rather than imposing
                // the decoded source's contrast on MP4/GIF or CI rendering.
                suite.expectClose(actual[index].spread, baseline,
                    "\(label) leaves unprotected corner \(index) unchanged", tol: max(2, baseline * 0.1))
                let error = zip(actual[index].rgb, expected[index].rgb).map { abs($0 - $1) }.max() ?? .infinity
                suite.expect(error < 30,
                             "\(label) keeps source corner \(index) in place, colour error \(error)")
            } else {
                suite.expect(actual[index].spread < 25 && actual[index].spread < baseline * 0.25,
                    "\(label) protects corner \(index), spread \(actual[index].spread), control \(baseline)")
            }
        }
    }

    /// Sample well inside each quadrant, in row order. Comparing with the
    /// normally displayed source catches a reversed turn as well as a missing
    /// transform, while allowing the compositor's small colour differences.
    private static func orientationSamples(_ image: CGImage) -> [(rgb: [Double], spread: Double)] {
        let width = image.width, height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return (0..<4).map { corner in
            let column = corner % 2, row = corner / 2
            let xs = ((column * 8 + 3) * width / 16)..<((column * 8 + 5) * width / 16)
            let ys = ((row * 8 + 3) * height / 16)..<((row * 8 + 5) * height / 16)
            var totals = [Double](repeating: 0, count: 3)
            var squaredRed = 0.0
            for y in ys { for x in xs {
                let offset = (y * width + x) * 4
                for channel in 0..<3 { totals[channel] += Double(bytes[offset + channel]) }
                squaredRed += pow(Double(bytes[offset]), 2)
            } }
            let count = Double(max(1, xs.count * ys.count))
            let means = totals.map { $0 / count }
            return (means, max(0, squaredRed / count - means[0] * means[0]).squareRoot())
        }
    }

    private static func audioAndGIF(_ suite: TestSuite, take: RecorderTakeStore.Take) async throws {
        let folder = take.folder.appendingPathComponent("audio")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let audioTake = RecorderTakeStore.Take(id: UUID(), folder: folder)
        let composition = AVMutableComposition()
        let videoAsset = AVURLAsset(url: take.videoURL)
        let video = try await videoAsset.loadTracks(withMediaType: .video)[0]
        let videoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)!
        try videoTrack.insertTimeRange(CMTimeRange(start: .zero, duration: CMTime(seconds: 2, preferredTimescale: 600)), of: video, at: .zero)
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
        for (source, frequency, offset) in [(RecorderAudioSource.system, 440.0, 0.0), (.microphone, 880.0, 0.3)] {
            let url = folder.appendingPathComponent("\(source.rawValue).wav")
            let count = AVAudioFrameCount((2 - offset) * 48_000)
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count)!
            buffer.frameLength = count
            for index in 0..<Int(count) {
                let time = Double(index) / 48_000 + offset
                let silent = source == .microphone && time >= 0.7 && time < 1.0
                buffer.floatChannelData![0][index] = silent ? 0 : Float(0.4 * sin(2 * .pi * frequency * time))
            }
            do {
                let file = try AVAudioFile(forWriting: url, settings: [
                    AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000,
                    AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
                    AVLinearPCMIsFloatKey: false, AVLinearPCMIsNonInterleaved: false,
                ])
                try file.write(from: buffer)
            }
            let asset = AVURLAsset(url: url)
            let track = try await asset.loadTracks(withMediaType: .audio)[0]
            let target = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)!
            try target.insertTimeRange(CMTimeRange(start: .zero, duration: try await asset.load(.duration)),
                                       of: track, at: CMTime(seconds: offset, preferredTimescale: 600))
        }
        let mux = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough)!
        mux.outputURL = audioTake.videoURL
        mux.outputFileType = .mov
        await mux.export()
        suite.expect(mux.status == .completed, "two-track fixture retains delayed microphone and its silent gap")
        guard mux.status == .completed else { return }
        for speed in [0.25, 0.5, 1.0, 1.37, 4.0] {
            var doc = RecorderEditDocument(exportSpeed: speed, keepsSystemAudio: false, microphoneGain: 0.5)
            doc.showsPointer = false
            doc.zoomEnabled = false
            doc.trimStart = 0.05
            doc.cuts = [.init(start: 0.2, end: 0.25)]
            let output = folder.appendingPathComponent("audio-\(speed).mp4")
            let failure = await RecorderExporter().export(take: audioTake, document: doc, output: .video, to: output, progress: { _ in })
            suite.expect(failure == nil, "audio export succeeds at \(speed)x")
            guard failure == nil else { continue }
            let samples = try await readAudio(output)
            func window(_ start: Double, _ end: Double) -> [Float] {
                // This fixture removes 50 ms at the start and another 50 ms
                // before the microphone begins at source time 300 ms.
                let editedStart = start - (start < 0.2 ? 0.05 : 0.1)
                let editedEnd = end - (end < 0.2 ? 0.05 : 0.1)
                let lower = min(samples.count, Int(editedStart / speed * 48_000))
                let upper = min(samples.count, Int(editedEnd / speed * 48_000))
                return Array(samples[lower..<upper])
            }
            func rms(_ samples: [Float]) -> Double {
                sqrt(samples.reduce(0) { $0 + Double($1 * $1) } / Double(max(1, samples.count)))
            }
            suite.expect(rms(window(0.08, 0.18)) < 0.01, "muted system audio and microphone offset survive retiming")
            suite.expect(rms(window(0.8, 0.9)) < 0.01, "microphone silence stays aligned at \(speed)x")
            let tone = window(0.42, 0.58)
            let amplitude = rms(tone)
            suite.expect(amplitude > 0.09 && amplitude < 0.18, "microphone half-gain is retained at \(speed)x")
            let crossings = zip(tone, tone.dropFirst()).filter { $0 < 0 && $1 >= 0 }.count
            let pitch = Double(crossings) * 48_000 / Double(max(1, tone.count))
            suite.expectClose(pitch, 880, "speech pitch is preserved at \(speed)x", tol: 70)
        }
        let gifFolder = folder.appendingPathComponent("gif-phase-source")
        try FileManager.default.createDirectory(at: gifFolder, withIntermediateDirectories: true)
        let gifTake = RecorderTakeStore.Take(id: UUID(), folder: gifFolder)
        try await writePhaseVideo(to: gifTake.videoURL)
        let gifURL = folder.appendingPathComponent("speed.gif")
        let gifDocument = RecorderEditDocument(trimStart: 0.5, trimEnd: 1.5, exportSpeed: 2)
        let gifFailure = await RecorderExporter().export(take: gifTake,
            document: gifDocument, output: .gif, to: gifURL, progress: { _ in })
        suite.expect(gifFailure == nil, "GIF uses the current trim and selected export speed")
        let ordinaryURL = folder.appendingPathComponent("ordinary-file")
        try Data([0]).write(to: ordinaryURL)
        func mode(_ url: URL) -> Int? {
            (try? FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue
        }
        suite.expect(mode(gifURL) != nil && mode(gifURL) == mode(ordinaryURL),
                     "a saved GIF gets the same permissions as any other saved file")
        if let source = CGImageSourceCreateWithURL(gifURL as CFURL, nil) {
            suite.expect(CGImageSourceGetCount(source) == 6,
                         "one trimmed source second at 2x produces six GIF frames")
            let colours = (0..<CGImageSourceGetCount(source)).compactMap {
                CGImageSourceCreateImageAtIndex(source, $0, nil).map(meanRGB)
            }
            suite.expect(colours.count == 6,
                         "every encoded animation frame decodes")
            suite.expect(colours.first.map { $0.green > $0.red * 2 && $0.green > $0.blue * 2 }
                    == true,
                         "the current trim begins in the green source phase")
            suite.expect(colours.last.map { $0.blue > $0.red * 2 && $0.blue > $0.green * 2 }
                    == true,
                         "the current trim ends in the blue source phase")
            suite.expect(colours.allSatisfy {
                ($0.green > $0.red * 2 && $0.green > $0.blue * 2)
                    || ($0.blue > $0.red * 2 && $0.blue > $0.green * 2)
            }, "trimmed GIF excludes the red opening and white closing phases")
        } else { suite.expect(false, "exported GIF decodes") }
        // A GIF follows the editor's GIF scale: a recording wider than the
        // old 800-pixel cap keeps every pixel at 100% and shrinks only by the
        // chosen percentage.
        let wideFolder = folder.appendingPathComponent("gif-full-size-source")
        try FileManager.default.createDirectory(at: wideFolder, withIntermediateDirectories: true)
        let wideTake = RecorderTakeStore.Take(id: UUID(), folder: wideFolder)
        try await writePhaseVideo(to: wideTake.videoURL, seconds: 1, width: 1_000, height: 1_000)
        for (percent, side) in [(100, 1_000), (50, 500)] {
            var document = RecorderEditDocument()
            document.showsPointer = false
            document.zoomEnabled = false
            document.gifScalePercent = percent
            let url = folder.appendingPathComponent("full-size-\(percent).gif")
            let failure = await RecorderExporter().export(take: wideTake, document: document,
                                                          output: .gif, to: url, progress: { _ in })
            let image = CGImageSourceCreateWithURL(url as CFURL, nil)
                .flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
            suite.expect(failure == nil && image?.width == side && image?.height == side,
                         "a \(percent)% GIF is \(side) px, got \(image.map { "\($0.width)x\($0.height)" } ?? "none")")
        }
        let pasteboard = NSPasteboard.withUniqueName()
        pasteboard.clearContents()
        pasteboard.setString("keep me", forType: .string)
        let originalChangeCount = pasteboard.changeCount
        suite.expect(!RecorderGIFClipboard.publish(fileURL: gifURL, to: pasteboard, shouldPublish: { false })
                        && pasteboard.changeCount == originalChangeCount
                        && pasteboard.string(forType: .string) == "keep me",
                     "cancelling after GIF preparation leaves the clipboard untouched")
        suite.expect(RecorderGIFClipboard.publish(fileURL: gifURL, to: pasteboard),
                     "the production GIF publishes to a private pasteboard")
        let nativeGIFType = NSPasteboard.PasteboardType("com.compuserve.gif")
        suite.expect(RecorderGIFClipboard.pasteboardType == nativeGIFType,
                     "the clipboard helper declares the native GIF pasteboard type")
        if let copied = pasteboard.data(forType: nativeGIFType),
           let source = CGImageSourceCreateWithData(copied as CFData, nil) {
            suite.expect(copied == (try? Data(contentsOf: gifURL)),
                         "copy publishes the encoded GIF bytes rather than a flattened image")
            suite.expect(CGImageSourceGetCount(source) == 6,
                         "the copied GIF keeps every animation frame")
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as NSDictionary?
            let gif = properties?[kCGImagePropertyGIFDictionary] as? NSDictionary
            let delay = gif?[kCGImagePropertyGIFUnclampedDelayTime] as? NSNumber
            // GIF stores delays in centiseconds, so ImageIO quantizes 1/12 s
            // to 8 cs while retaining the exporter-selected cadence.
            suite.expectClose(delay?.doubleValue ?? -1, 0.08,
                              "the copied GIF keeps its animation timing", tol: 0.0001)
        } else {
            suite.expect(false, "copied GIF data decodes from its native pasteboard type")
        }
        // A long recording's GIF goes on the pasteboard as its file alone,
        // rather than as data every clipboard reader would copy whole.
        let gifBytes = (try? gifURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        pasteboard.clearContents()
        pasteboard.setString("keep me", forType: .string)
        suite.expect(RecorderGIFClipboard.publish(fileURL: gifURL, to: pasteboard,
                                                  inlineByteLimit: gifBytes - 1),
                     "a GIF past the inline limit still copies")
        suite.expect(pasteboard.data(forType: nativeGIFType) == nil
                        && pasteboard.string(forType: .fileURL) == gifURL.absoluteString,
                     "a GIF past the inline limit is copied as its file alone")
        suite.expect(RecorderGIFClipboard.publish(fileURL: gifURL, to: pasteboard,
                                                  inlineByteLimit: gifBytes)
                        && pasteboard.data(forType: nativeGIFType) == (try? Data(contentsOf: gifURL)),
                     "a GIF within the inline limit keeps its animation data")
        pasteboard.clearContents()
        pasteboard.setString("keep me", forType: .string)
        suite.expect(!RecorderGIFClipboard.publish(
                        fileURL: folder.appendingPathComponent("missing.gif"), to: pasteboard)
                        && pasteboard.string(forType: .string) == "keep me",
                     "a missing GIF leaves the existing clipboard untouched")
        let longFolder = folder.appendingPathComponent("long-gif-source")
        try FileManager.default.createDirectory(at: longFolder, withIntermediateDirectories: true)
        let longTake = RecorderTakeStore.Take(id: UUID(), folder: longFolder)
        try await writePhaseVideo(to: longTake.videoURL, seconds: 30)
        let longURL = folder.appendingPathComponent("thirty-seconds.gif")
        var longDocument = RecorderEditDocument(gifFrameRate: 15)
        longDocument.backdrop = ""
        longDocument.showsPointer = false
        longDocument.zoomEnabled = false
        let scratchBefore = Set((try? FileManager.default.contentsOfDirectory(
            atPath: RecorderGIFWorkspace.root.path)) ?? [])
        let gifProgress = ProgressLog()
        let longFailure = await RecorderExporter().export(take: longTake, document: longDocument,
            output: .gif, to: longURL, progress: gifProgress.record)
        suite.expect(longFailure == nil, "30-second GIF at 15 fps exports beyond the old 20-second cap")
        expectThrottledProgress(suite, gifProgress.entries, frameReportsUpTo: 0.99, "GIF export")
        if let source = CGImageSourceCreateWithURL(longURL as CFURL, nil) {
            suite.expect(CGImageSourceGetCount(source) == 450,
                         "long production GIF retains all 450 frames")
            var duration = 0.0
            for index in 0..<CGImageSourceGetCount(source) {
                let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as NSDictionary?
                let gif = properties?[kCGImagePropertyGIFDictionary] as? NSDictionary
                duration += (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? NSNumber)?.doubleValue ?? 0
            }
            suite.expectClose(duration, 30, "long production GIF keeps its playback duration", tol: 0.005)
            let first = CGImageSourceCreateImageAtIndex(source, 0, nil).map(meanRGB)
            let last = CGImageSourceCreateImageAtIndex(source, 449, nil).map(meanRGB)
            suite.expect(first.map { $0.red > $0.green * 2 && $0.red > $0.blue * 2 } == true
                    && last.map { $0.red > 100 && $0.green > 100 && $0.blue > 100 } == true,
                         "long GIF includes its opening and closing source phases")
        } else { suite.expect(false, "long production GIF decodes") }
        suite.expect(RecorderGIFClipboard.publish(fileURL: longURL, to: pasteboard),
                     "long GIF copies through the production clipboard helper")
        if let copied = pasteboard.data(forType: nativeGIFType),
           let source = CGImageSourceCreateWithData(copied as CFData, nil) {
            suite.expect(CGImageSourceGetCount(source) == 450,
                         "clipboard retains all frames of the long GIF")
        } else { suite.expect(false, "long copied GIF decodes") }
        try await stillClipStaysCompact(suite, folder: folder)
        try await damagedFramesHold(suite, folder: folder)
        let scratchAfter = Set((try? FileManager.default.contentsOfDirectory(
            atPath: RecorderGIFWorkspace.root.path)) ?? [])
        suite.expect(scratchAfter.subtracting(scratchBefore).isEmpty,
                     "completed GIF export leaves no scratch workspace")
        let invalidURL = folder.appendingPathComponent("not-a-gif.gif")
        try Data("not a gif".utf8).write(to: invalidURL)
        pasteboard.clearContents()
        pasteboard.setString("keep me", forType: .string)
        suite.expect(!RecorderGIFClipboard.publish(fileURL: invalidURL, to: pasteboard)
                && pasteboard.string(forType: .string) == "keep me",
                     "invalid GIF preparation leaves the existing clipboard untouched")
        if let artifactPath = ProcessInfo.processInfo.environment["VORSSAINT_RECORDER_FIXTURE_DIR"] {
            let artifactDirectory = URL(fileURLWithPath: artifactPath, isDirectory: true)
            try FileManager.default.createDirectory(at: artifactDirectory,
                                                    withIntermediateDirectories: true)
            let sourceCopy = artifactDirectory.appendingPathComponent("source-two-seconds.mov")
            let gifCopy = artifactDirectory.appendingPathComponent("trimmed-half-second.gif")
            try? FileManager.default.removeItem(at: sourceCopy)
            try? FileManager.default.removeItem(at: gifCopy)
            try FileManager.default.copyItem(at: gifTake.videoURL, to: sourceCopy)
            try FileManager.default.copyItem(at: gifURL, to: gifCopy)
            let longCopy = artifactDirectory.appendingPathComponent("thirty-seconds.gif")
            try? FileManager.default.removeItem(at: longCopy)
            try FileManager.default.copyItem(at: longURL, to: longCopy)
        }
        // Esc while the GIF is still taking frames: the saved GIF stays and
        // nothing hidden is left beside it.
        let cancelFolder = folder.appendingPathComponent("cancelled-gif")
        try FileManager.default.createDirectory(at: cancelFolder, withIntermediateDirectories: true)
        let savedGIF = cancelFolder.appendingPathComponent("saved.gif")
        let previousGIF = Data("previous gif".utf8)
        try previousGIF.write(to: savedGIF)
        let gifExporter = RecorderExporter()
        let gifCancel = await gifExporter.export(take: take, document: RecorderEditDocument(),
                                                 output: .gif, to: savedGIF,
                                                 progress: { _ in gifExporter.cancel() })
        suite.expect(gifCancel == .cancelled && (try? Data(contentsOf: savedGIF)) == previousGIF,
                     "cancelled GIF export preserves the existing destination")
        let leftovers = (try? FileManager.default.contentsOfDirectory(atPath: cancelFolder.path)) ?? []
        suite.expect(leftovers == ["saved.gif"],
                     "cancelled GIF export leaves nothing beside the destination \(leftovers)")
        let scratchCancelled = Set((try? FileManager.default.contentsOfDirectory(
            atPath: RecorderGIFWorkspace.root.path)) ?? [])
        suite.expect(scratchCancelled.subtracting(scratchBefore).isEmpty,
                     "cancelled GIF export removes its scratch workspace")
        let missingFolder = folder.appendingPathComponent("missing-destination", isDirectory: true)
        let failedGIF = await RecorderExporter().export(take: gifTake, document: gifDocument,
            output: .gif, to: missingFolder.appendingPathComponent("failed.gif"), progress: { _ in })
        suite.expect(failedGIF == .writeFailed && !FileManager.default.fileExists(atPath: missingFolder.path),
                     "failed GIF publication reports the error without creating a destination folder")
        let scratchFailed = Set((try? FileManager.default.contentsOfDirectory(
            atPath: RecorderGIFWorkspace.root.path)) ?? [])
        suite.expect(scratchFailed.subtracting(scratchBefore).isEmpty,
                     "failed GIF export removes its completed scratch file")
        let destination = folder.appendingPathComponent("preserved.mp4")
        let original = Data("previous export".utf8)
        try original.write(to: destination)
        let cancelled = RecorderExporter()
        cancelled.cancel()
        let failure = await cancelled.export(take: take, document: RecorderEditDocument(exportSpeed: 0.5),
                                             output: .video, to: destination, progress: { _ in })
        suite.expect(failure == .cancelled && (try? Data(contentsOf: destination)) == original,
                     "cancelled retimed export preserves the existing destination")
    }

    /// A still gradient with a small moving square, saved through the
    /// production exporter and compared with the same decoded frames through
    /// one multi-image ImageIO destination, the encoder used before chunking.
    private static func stillClipStaysCompact(_ suite: TestSuite, folder: URL) async throws {
        let stillFolder = folder.appendingPathComponent("still-gif-source")
        try FileManager.default.createDirectory(at: stillFolder, withIntermediateDirectories: true)
        let take = RecorderTakeStore.Take(id: UUID(), folder: stillFolder)
        try await writePhaseVideo(to: take.videoURL, movingSquare: true)
        var document = RecorderEditDocument()
        document.backdrop = ""
        document.showsPointer = false
        document.zoomEnabled = false
        let url = folder.appendingPathComponent("still.gif")
        let failure = await RecorderExporter().export(take: take, document: document, output: .gif,
                                                      to: url, progress: { _ in })
        guard failure == nil, let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let size = (try? Data(contentsOf: url))?.count else {
            suite.expect(false, "still production GIF exports")
            return
        }
        let count = CGImageSourceGetCount(source)
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: take.videoURL))
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        generator.maximumSize = CGSize(width: 128, height: 128)
        let reference = NSMutableData()
        guard count > 1, let sink = CGImageDestinationCreateWithData(
            reference as CFMutableData, "com.compuserve.gif" as CFString, count, nil) else {
            suite.expect(false, "still production GIF has frames to compare")
            return
        }
        for index in 0..<count {
            let time = CMTime(seconds: Double(index) / Double(document.resolvedGIFFrameRate),
                              preferredTimescale: 600)
            guard let frame = try? await generator.image(at: time).image else { continue }
            CGImageDestinationAddImage(sink, frame, nil)
        }
        guard CGImageDestinationFinalize(sink) else {
            suite.expect(false, "still reference GIF encodes")
            return
        }
        // Both runs are ImageIO's multi-image encoder on the same frames, so
        // they should match to a few header bytes; 25% absorbs decoding
        // differences between the edit timeline and the plain asset. Encoding
        // each frame alone measured 2.8x on the trimmed fixture.
        suite.expect(size <= reference.length * 5 / 4,
                     "a mostly still GIF stays as compact as the single encoder (\(size) vs \(reference.length))")
    }

    /// A movie damaged on disk, as one brought in through Media tools can be:
    /// every frame is a key frame, and three stretches of them hold zeros.
    private static func damagedFramesHold(_ suite: TestSuite, folder: URL) async throws {
        let damagedFolder = folder.appendingPathComponent("damaged-gif-source")
        try FileManager.default.createDirectory(at: damagedFolder, withIntermediateDirectories: true)
        let take = RecorderTakeStore.Take(id: UUID(), folder: damagedFolder)
        var document = RecorderEditDocument()
        document.showsPointer = false
        document.zoomEnabled = false
        let destination = folder.appendingPathComponent("damaged.gif")
        document.gifScalePercent = 100
        // 2 s of red, green, blue and white at 60 fps, sampled at 12 fps:
        // GIF frame i shows source frame 5i.
        // Qualify for sequential decoding so a stopped reader has to retry
        // through the generator before it can recover the later pictures.
        try await writePhaseVideo(to: take.videoURL, everyFrameKey: true, width: 512, height: 512)
        try await zeroFrames(Array(0...29) + Array(60...64) + Array(110...119), in: take.videoURL)
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: take.videoURL))
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let lost = try? await generator.image(at: CMTime(value: 60, timescale: 60))
        let kept = try? await generator.image(at: CMTime(value: 65, timescale: 60))
        suite.expect(lost == nil && kept != nil, "the damaged fixture leaves its zeroed frames undecodable")

        let failure = await RecorderExporter().export(take: take, document: document, output: .gif,
                                                      to: destination, progress: { _ in })
        suite.expect(failure == nil, "a GIF exports past frames that do not decode")
        guard let source = CGImageSourceCreateWithURL(destination as CFURL, nil) else {
            suite.expect(false, "the GIF of a damaged movie decodes")
            return
        }
        let colours = (0..<CGImageSourceGetCount(source)).compactMap {
            CGImageSourceCreateImageAtIndex(source, $0, nil).map(meanRGB)
        }
        func phase(_ colour: (red: Double, green: Double, blue: Double)) -> Character {
            if colour.red > 100, colour.green > 100, colour.blue > 100 { return "W" }
            if colour.red > colour.green * 2, colour.red > colour.blue * 2 { return "R" }
            if colour.green > colour.red * 2, colour.green > colour.blue * 2 { return "G" }
            if colour.blue > colour.red * 2, colour.blue > colour.green * 2 { return "B" }
            return "?"
        }
        // Frames before the first that decodes take it, and one that does
        // not decode repeats the one before it, so the length is kept.
        let phases = String(colours.map(phase))
        let expected = ["GGGGGG", "GGGGGG", "G", "BBBBB", "WWWW", "WW"].joined()
        suite.expect(phases == expected,
                     "undecodable frames take their nearest earlier frame, or the first one \(phases)")

        let previous = Data("previous gif".utf8)
        try previous.write(to: destination)
        try await writePhaseVideo(to: take.videoURL, everyFrameKey: true, width: 512, height: 512)
        try await zeroFrames(Array(0...119), in: take.videoURL)
        let nothing = await RecorderExporter().export(take: take, document: document, output: .gif,
                                                      to: destination, progress: { _ in })
        suite.expect(nothing == .readFailed && (try? Data(contentsOf: destination)) == previous,
                     "a movie with no frame that decodes fails and keeps the existing GIF")
    }

    /// Overwrites the stored bytes of the given source frames with zeros.
    private static func zeroFrames(_ frames: [Int], in url: URL) async throws {
        let track = try await AVURLAsset(url: url).loadTracks(withMediaType: .video)[0]
        var data = try Data(contentsOf: url)
        for frame in frames {
            guard let cursor = track.makeSampleCursor(
                presentationTimeStamp: CMTime(value: Int64(frame), timescale: 60)) else {
                throw FixtureFailure.writeFailed
            }
            let range = cursor.currentSampleStorageRange
            let start = Int(range.offset)
            data.resetBytes(in: start..<(start + Int(range.length)))
        }
        try data.write(to: url)
    }

    private final class ProgressLog: @unchecked Sendable {
        private let lock = NSLock()
        private var recorded: [(time: TimeInterval, value: Double)] = []

        func record(_ value: Double) {
            let time = ProcessInfo.processInfo.systemUptime
            lock.withLock { recorded.append((time, value)) }
        }

        var entries: [(time: TimeInterval, value: Double)] { lock.withLock { recorded } }
    }

    /// Frame by frame progress reaches the editor a few times a second and
    /// in visible steps, then rises to one once the file is done (#3075).
    /// The exporter allows ten reports a second; the bound here leaves room
    /// for a busy test machine between its clock and this one.
    private static func expectThrottledProgress(_ suite: TestSuite,
                                                _ entries: [(time: TimeInterval, value: Double)],
                                                frameReportsUpTo ceiling: Double,
                                                _ label: String) {
        let values = entries.map(\.value)
        suite.expect(values.last == 1 && zip(values, values.dropFirst()).allSatisfy { $0 <= $1 },
                     "\(label) progress only rises and ends at one")
        let frames = entries.filter { $0.value <= ceiling }
        let gaps = zip(frames, frames.dropFirst()).map { ($1.time - $0.time, $1.value - $0.value) }
        suite.expect(!frames.isEmpty && gaps.allSatisfy { $0.0 >= 0.05 && $0.1 >= 0.0049 },
                     "\(label) progress reaches the editor a few times a second, in visible steps (\(frames.count) reports)")
    }

    private static func readAudio(_ url: URL) async throws -> [Float] {
        let asset = AVURLAsset(url: url)
        let track = try await asset.loadTracks(withMediaType: .audio)[0]
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false,
        ])
        reader.add(output)
        reader.startReading()
        var result: [Float] = []
        while let sample = output.copyNextSampleBuffer(), let block = CMSampleBufferGetDataBuffer(sample) {
            let count = CMBlockBufferGetDataLength(block) / MemoryLayout<Float>.size
            var floats = [Float](repeating: 0, count: count)
            _ = floats.withUnsafeMutableBytes { bytes in
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: bytes.count, destination: bytes.baseAddress!)
            }
            result.append(contentsOf: floats)
        }
        return result
    }

    private static func contrast(of image: CGImage) -> Double {
        let context = CIContext()
        var bytes = [UInt8](repeating: 0, count: 128 * 128 * 4)
        context.render(CIImage(cgImage: image), toBitmap: &bytes, rowBytes: 128 * 4,
                       bounds: CGRect(x: 0, y: 0, width: 128, height: 128),
                       format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        let samples = (32..<96).flatMap { y in
            (32..<96).map { x in
                let offset = (y * 128 + x) * 4
                return Double(bytes[offset])
            }
        }
        let mean = samples.reduce(0, +) / Double(samples.count)
        return sqrt(samples.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(samples.count))
    }

    private static func writePhaseVideo(to url: URL, seconds: Int = 2,
                                        movingSquare: Bool = false,
                                        everyFrameKey: Bool = false,
                                        width: Int = 128, height: Int = 128,
                                        transform: CGAffineTransform = .identity) async throws {
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        var settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        ]
        if everyFrameKey {
            settings[AVVideoCompressionPropertiesKey] = [AVVideoMaxKeyFrameIntervalKey: 1]
        }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.transform = transform
        let adapter = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            ])
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        let framesPerPhase = seconds * 15
        func makeFrame(_ frame: Int) throws -> CVPixelBuffer {
            var maybe: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, adapter.pixelBufferPool!, &maybe)
            guard let pixel = maybe else { throw FixtureFailure.writeFailed }
            CVPixelBufferLockBaseAddress(pixel, [])
            let pointer = CVPixelBufferGetBaseAddress(pixel)!.assumingMemoryBound(to: UInt8.self)
            let stride = CVPixelBufferGetBytesPerRow(pixel)
            for y in 0..<height { for x in 0..<width {
                let value: UInt8 = ((x / 4 + y / 4) % 2 == 0) ? 0 : 255
                let offset = y * stride + x * 4
                if movingSquare {
                    // A still gradient; a white square moves one point per frame.
                    let inSquare = (frame..<(frame + 12)).contains(x) && (40..<52).contains(y)
                    pointer[offset] = inSquare ? 255 : UInt8(x * 2)
                    pointer[offset + 1] = inSquare ? 255 : UInt8(y * 2)
                    pointer[offset + 2] = inSquare ? 255 : 64
                    pointer[offset + 3] = 255
                    continue
                }
                switch frame / framesPerPhase {
                case 0: pointer[offset] = 0; pointer[offset + 1] = 0; pointer[offset + 2] = value
                case 1: pointer[offset] = 0; pointer[offset + 1] = value; pointer[offset + 2] = 0
                case 2: pointer[offset] = value; pointer[offset + 1] = 0; pointer[offset + 2] = 0
                default:
                    pointer[offset] = value; pointer[offset + 1] = value; pointer[offset + 2] = value
                }
                pointer[offset + 3] = 255
            } }
            CVPixelBufferUnlockBaseAddress(pixel, [])
            return pixel
        }
        // The checkerboard only changes colour at phase boundaries. Reuse
        // each immutable buffer while still encoding every timestamp at 60 fps.
        var pixel: CVPixelBuffer?
        for frame in 0..<(seconds * 60) {
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 1_000_000) }
            if movingSquare || frame.isMultiple(of: framesPerPhase) {
                pixel = try makeFrame(frame)
            }
            let time = CMTime(value: Int64(frame), timescale: 60)
            guard let pixel, adapter.append(pixel, withPresentationTime: time) else { throw FixtureFailure.writeFailed }
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw FixtureFailure.writeFailed }
    }

    private static func meanRGB(of image: CGImage) -> (red: Double, green: Double, blue: Double) {
        let context = CIContext()
        let width = image.width
        let height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        context.render(CIImage(cgImage: image), toBitmap: &bytes, rowBytes: width * 4,
                       bounds: CGRect(x: 0, y: 0, width: width, height: height),
                       format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        var red = 0.0
        var green = 0.0
        var blue = 0.0
        for offset in stride(from: 0, to: bytes.count, by: 4) {
            red += Double(bytes[offset])
            green += Double(bytes[offset + 1])
            blue += Double(bytes[offset + 2])
        }
        let count = Double(width * height)
        return (red / count, green / count, blue / count)
    }
}
