// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import AVFoundation
import CoreImage
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

private final class ShelfFileToolsTestBox: @unchecked Sendable { var value: Any? }

enum ShelfFileToolsTests {
    static func run(_ suite: TestSuite) {
        catalogChecks(suite)
        orientationChecks(suite)
        for language in AppLanguage.allCases {
            LocalizationTests.check(ShelfFileToolsStrings.localized(language), against: ShelfFileToolsStrings.enUS,
                                    name: "shelf-file-tools/\(language.rawValue)", suite: suite)
        }
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("vorssaint-shelf-file-tools-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        imageChecks(suite, in: directory)
        pdfChecks(suite, in: directory)
        audioChecks(suite, in: directory)
        videoChecks(suite, in: directory)
        runChecks(suite, in: directory)
    }

    private static func url(_ name: String) -> URL { URL(fileURLWithPath: "/tmp/shelf/\(name)") }

    private static func catalogChecks(_ suite: TestSuite) {
        suite.expect(ShelfFileKind(fileExtension: "HEIC") == .image && ShelfFileKind(fileExtension: "pdf") == .pdf
                     && ShelfFileKind(fileExtension: "m4a") == .audio && ShelfFileKind(fileExtension: "mp3") == .audio
                     && ShelfFileKind(fileExtension: "mp4") == .video && ShelfFileKind(fileExtension: "mov") == .video
                     && ShelfFileKind(fileExtension: "zip") == .other && ShelfFileKind(fileExtension: "") == .other,
                     "shelf file kinds come from the name alone, audio before movie")
        let photo = ShelfFileToolsSupport.tools(for: [url("a.JPEG")])
        suite.expect(!photo.contains(.convert("jpg")) && photo.contains(.convert("png"))
                     && photo.contains(.readQRCode) && photo.contains(.stripMetadata)
                     && !photo.contains(.combineIntoPDF) && photo.last == .archiveZIP,
                     "one photo offers conversions to other formats, QR reading and an archive")
        let photos = ShelfFileToolsSupport.tools(for: [url("a.jpg"), url("b.png")])
        suite.expect(photos.contains(.combineIntoPDF) && photos.contains(.convert("jpg")),
                     "several photos can be combined, and mixed formats can all become JPEG")
        suite.expect(ShelfFileToolsSupport.tools(for: [url("a.jpg"), url("b.pdf")]) == [.archiveZIP]
                     && ShelfFileToolsSupport.tools(for: [url("Folder")]) == [.archiveZIP]
                     && ShelfFileToolsSupport.tools(for: []).isEmpty,
                     "mixed kinds and folders only offer the archive; nothing selected offers nothing")
        let pdfs = ShelfFileToolsSupport.tools(for: [url("a.pdf"), url("b.pdf")])
        suite.expect(pdfs.first == .mergePDFs && !ShelfFileToolsSupport.tools(for: [url("a.pdf")]).contains(.mergePDFs),
                     "merging needs at least two PDFs")
        let clips = ShelfFileToolsSupport.tools(for: [url("a.mov"), url("b.mp4")])
        suite.expect(clips.contains(.joinVideos) && !clips.contains(.compress) && !clips.contains(.makeGIF)
                     && ShelfFileToolsSupport.tools(for: [url("a.mov")]).contains(.makeGIF)
                     && !ShelfFileToolsSupport.tools(for: [url("a.mov")]).contains(.convert("mov")),
                     "the Media encoder's one-clip tools only appear for one clip")
        suite.expect(ShelfFileToolsSupport.tools(for: [url("a.mp3")])
                     == ShelfFileToolsSupport.audioTargets.map { .convert($0) } + [.archiveZIP],
                     "MP3 is read and converted to every format the system can write")
        suite.expect(ShelfFileToolsSupport.usesMediaService(.convert("png"), kind: .image)
                     && ShelfFileToolsSupport.usesMediaService(.compress, kind: .video)
                     && !ShelfFileToolsSupport.usesMediaService(.compress, kind: .pdf)
                     && !ShelfFileToolsSupport.usesMediaService(.convert("mp4"), kind: .video),
                     "image encoding and one-clip compression stay on the Media service")
        suite.expect(ShelfFileToolsSupport.compressionFormat(for: [url("a.heif")]) == .heic
                     && ShelfFileToolsSupport.compressionFormat(for: [url("a.png")]) == .jpeg
                     && ShelfFileToolsSupport.resizeFormat(for: [url("a.png")]) == .png
                     && ShelfFileToolsSupport.resizeFormat(for: [url("a.webp")]) == .jpeg,
                     "compression writes a format that shrinks; resizing keeps one the encoder writes")
    }

    private static func orientationChecks(_ suite: TestSuite) {
        suite.expect(ShelfFileToolsSupport.rotatedOrientation(1, clockwise: true) == 6
                     && ShelfFileToolsSupport.rotatedOrientation(6, clockwise: true) == 3
                     && ShelfFileToolsSupport.rotatedOrientation(1, clockwise: false) == 8
                     && ShelfFileToolsSupport.rotatedOrientation(2, clockwise: true) == 7,
                     "quarter turns follow the EXIF orientation table, mirrored ones included")
        suite.expect((1...8).allSatisfy { start in
            var value = UInt32(start)
            for _ in 0..<4 { value = ShelfFileToolsSupport.rotatedOrientation(value, clockwise: true) }
            return value == UInt32(start)
                && ShelfFileToolsSupport.rotatedOrientation(
                    ShelfFileToolsSupport.rotatedOrientation(UInt32(start), clockwise: true), clockwise: false)
                    == UInt32(start)
        }, "four turns or a turn back return every orientation to where it started")
    }

    // MARK: - Fixtures

    private static func solidImage(width: Int, height: Int, red: CGFloat = 1) -> CGImage {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: red, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    private static func writeImage(_ image: CGImage, to url: URL, type: UTType, properties: [CFString: Any] = [:]) {
        let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        CGImageDestinationFinalize(destination)
    }

    private static func properties(_ url: URL) -> [CFString: Any] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return [:] }
        return CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
    }

    private static func orientation(_ url: URL) -> Int {
        (properties(url)[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
    }

    private static func job() -> ShelfFileToolsJob { ShelfFileToolsJob() }

    private static func pdf(pages: Int, author: String? = nil, at url: URL) {
        let document = PDFDocument()
        for index in 0..<pages {
            let image = NSImage(cgImage: solidImage(width: 200, height: 100, red: CGFloat(index + 1) / CGFloat(pages)),
                                size: NSSize(width: 200, height: 100))
            document.insert(PDFPage(image: image)!, at: index)
        }
        if let author { document.documentAttributes = [PDFDocumentAttribute.authorAttribute: author] }
        document.write(to: url)
    }

    private static func centerRed(_ image: CGImage) -> Bool {
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: -CGFloat(image.width) / 2, y: -CGFloat(image.height) / 2,
                                       width: CGFloat(image.width), height: CGFloat(image.height)))
        return pixel[0] > 90 && pixel[1] < 60 && pixel[2] < 60
    }

    // MARK: - Images

    private static func imageChecks(_ suite: TestSuite, in directory: URL) {
        let photo = directory.appendingPathComponent("photo.jpg")
        writeImage(solidImage(width: 40, height: 20), to: photo, type: .jpeg, properties: [
            kCGImagePropertyOrientation: 6,
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:01:02 03:04:05"],
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 41.0, kCGImagePropertyGPSLatitudeRef: "N"],
        ])
        let photoBytes = try? Data(contentsOf: photo)
        let rotated = ShelfFileToolsSupport.outputURL(for: photo, fileExtension: "jpg")
        suite.expect(rotated.lastPathComponent == "photo 2.jpg", "outputs take a free name beside the original")
        do {
            _ = try ShelfFileToolsSupport.install(rotated, job: job()) {
                try ShelfFileToolsSupport.rotateImage(photo, clockwise: true, to: $0)
            }
            suite.expect(orientation(rotated) == 3
                         && (properties(rotated)[kCGImagePropertyPixelWidth] as? Int) == 40
                         && (try? Data(contentsOf: photo)) == photoBytes,
                         "rotation turns the orientation tag and leaves the original untouched")
        } catch {
            suite.expect(false, "JPEG rotation failed: \(error)")
        }
        let stripped = directory.appendingPathComponent("stripped.jpg")
        do {
            try ShelfFileToolsSupport.stripImageMetadata(photo, to: stripped)
            let values = properties(stripped)
            let exif = values[kCGImagePropertyExifDictionary] as? [CFString: Any]
            suite.expect(values[kCGImagePropertyGPSDictionary] == nil
                         && exif?[kCGImagePropertyExifDateTimeOriginal] == nil
                         && orientation(stripped) == 6,
                         "removing metadata drops GPS and EXIF dates but keeps the orientation")
        } catch {
            suite.expect(false, "metadata removal failed: \(error)")
        }
        let png = directory.appendingPathComponent("drawing.png")
        writeImage(solidImage(width: 8, height: 8), to: png, type: .png)
        let turnedPNG = directory.appendingPathComponent("drawing-left.png")
        suite.expect((try? ShelfFileToolsSupport.rotateImage(png, clockwise: false, to: turnedPNG)) != nil
                     && orientation(turnedPNG) == 8, "PNG rotation works too")

        let qr = directory.appendingPathComponent("code.png")
        let filter = CIFilter(name: "CIQRCodeGenerator")!
        filter.setValue(Data("https://example.com/shelf".utf8), forKey: "inputMessage")
        let code = filter.outputImage!.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        let padded = code.composited(over: CIImage(color: .white).cropped(to: code.extent.insetBy(dx: -48, dy: -48)))
        let rendered = CIContext().createCGImage(padded, from: padded.extent)!
        writeImage(rendered, to: qr, type: .png)
        suite.expect((try? ShelfFileToolsSupport.qrPayloads(in: qr)) == ["https://example.com/shelf"],
                     "a QR code's content is read from the image")
        suite.expect((try? ShelfFileToolsSupport.qrPayloads(in: png)) == [],
                     "an image without a code reads as empty")

        let combined = directory.appendingPathComponent("combined.pdf")
        try? ShelfFileToolsSupport.combineImagesIntoPDF([photo, png], to: combined, job: job())
        suite.expect(PDFDocument(url: combined)?.pageCount == 2, "images combine into one PDF page each")
    }

    // MARK: - PDF

    private static func pdfChecks(_ suite: TestSuite, in directory: URL) {
        let first = directory.appendingPathComponent("first.pdf")
        let second = directory.appendingPathComponent("second.pdf")
        pdf(pages: 3, author: "Someone", at: first)
        pdf(pages: 2, at: second)
        let merged = directory.appendingPathComponent("merged.pdf")
        try? ShelfFileToolsSupport.mergePDFs([first, second], to: merged, job: job())
        suite.expect(PDFDocument(url: merged)?.pageCount == 5, "merging keeps every page in selection order")

        let pages = directory.appendingPathComponent("pages", isDirectory: true)
        try? FileManager.default.createDirectory(at: pages, withIntermediateDirectories: true)
        try? ShelfFileToolsSupport.splitPDF(first, into: pages, job: job())
        let split = ((try? FileManager.default.contentsOfDirectory(atPath: pages.path)) ?? []).sorted()
        suite.expect(split == ["first 1.pdf", "first 2.pdf", "first 3.pdf"]
                     && PDFDocument(url: pages.appendingPathComponent("first 2.pdf"))?.pageCount == 1,
                     "splitting writes one numbered PDF per page")

        let images = directory.appendingPathComponent("images", isDirectory: true)
        try? FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        try? ShelfFileToolsSupport.exportPages(second, fileExtension: "png", into: images, job: job())
        let page = images.appendingPathComponent("second 1.png")
        suite.expect((properties(page)[kCGImagePropertyPixelWidth] as? Int) == 400
                     && (properties(page)[kCGImagePropertyPixelHeight] as? Int) == 200,
                     "pages render at twice their point size")

        let rotated = directory.appendingPathComponent("rotated.pdf")
        try? ShelfFileToolsSupport.rotatePDF(second, clockwise: true, to: rotated)
        // A page draws only while its document is alive.
        let turnedDocument = PDFDocument(url: rotated)
        let turned = turnedDocument?.page(at: 0)
        suite.expect(turned?.rotation == 90, "rotating a PDF turns every page")
        if let turned, let image = ShelfFileToolsSupport.render(turned, scale: 1) {
            suite.expect(image.width == 100 && image.height == 200 && centerRed(image),
                         "a turned page renders upright with its content (\(image.width)x\(image.height) red \(centerRed(image)))")
        } else {
            suite.expect(false, "a turned page renders")
        }

        let clean = directory.appendingPathComponent("clean.pdf")
        try? ShelfFileToolsSupport.stripPDFMetadata(first, to: clean)
        suite.expect(PDFDocument(url: first)?.documentAttributes?[PDFDocumentAttribute.authorAttribute] as? String
                     == "Someone"
                     && PDFDocument(url: clean)?.documentAttributes?[PDFDocumentAttribute.authorAttribute] == nil,
                     "removing PDF metadata clears the author")

        let locked = directory.appendingPathComponent("text.pdf")
        try? Data("not a pdf".utf8).write(to: locked)
        suite.expect((try? ShelfFileToolsSupport.splitPDF(locked, into: pages, job: job())) == nil,
                     "a file that is not a readable PDF fails instead of writing pages")
    }

    // MARK: - Audio and video

    private static func writeTone(to url: URL, seconds: Double = 0.5) {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
        let frames = AVAudioFrameCount(44_100 * seconds)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        for channel in 0..<2 {
            for frame in 0..<Int(frames) {
                buffer.floatChannelData![channel][frame] = Float(sin(Double(frame) * 0.06)) * 0.4
            }
        }
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44_100,
                                       AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 16,
                                       AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false]
        let file = try! AVAudioFile(forWriting: url, settings: settings)
        try! file.write(from: buffer)
    }

    private static func audioChecks(_ suite: TestSuite, in directory: URL) {
        let tone = directory.appendingPathComponent("tone.wav")
        writeTone(to: tone)
        for ext in ShelfFileToolsSupport.audioTargets {
            let output = directory.appendingPathComponent("tone-out.\(ext)")
            do {
                try ShelfFileToolsSupport.convertAudio(tone, to: output, job: job())
                let length = (try? AVAudioFile(forReading: output))?.length ?? 0
                suite.expect(length >= 20_000, "audio converts to \(ext) with its length (\(length) frames)")
            } catch {
                suite.expect(false, "audio conversion to \(ext) failed: \(error)")
            }
        }
    }

    /// A short H.264 clip with an AAC track, built from a silent movie and
    /// the tone, the way a phone recording carries both.
    private static func writeClip(to url: URL, tone: URL, in directory: URL) -> Bool {
        let silent = directory.appendingPathComponent("silent-\(UUID().uuidString).mov")
        guard let writer = try? AVAssetWriter(outputURL: silent, fileType: .mov) else { return false }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 64, AVVideoHeightKey: 48,
        ])
        let adapter = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 64, kCVPixelBufferHeightKey as String: 48,
        ])
        writer.add(input)
        guard writer.startWriting() else { return false }
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<15 {
            while !input.isReadyForMoreMediaData { usleep(1_000) }
            var buffer: CVPixelBuffer?
            guard let pool = adapter.pixelBufferPool,
                  CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer else {
                return false
            }
            CVPixelBufferLockBaseAddress(buffer, [])
            memset(CVPixelBufferGetBaseAddress(buffer), Int32(frame * 16), CVPixelBufferGetDataSize(buffer))
            CVPixelBufferUnlockBaseAddress(buffer, [])
            adapter.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 30))
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: 15, timescale: 30))
        let finished = DispatchSemaphore(value: 0)
        writer.finishWriting { finished.signal() }
        finished.wait()
        guard writer.status == .completed else { return false }

        let composition = AVMutableComposition()
        let picture = AVURLAsset(url: silent)
        let sound = AVURLAsset(url: tone)
        let range = CMTimeRange(start: .zero, duration: CMTime(value: 15, timescale: 30))
        guard let video = loaded({ try await picture.loadTracks(withMediaType: .video) })?.first,
              let audio = loaded({ try await sound.loadTracks(withMediaType: .audio) })?.first,
              (try? composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)?
                .insertTimeRange(range, of: video, at: .zero)) != nil,
              (try? composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)?
                .insertTimeRange(range, of: audio, at: .zero)) != nil,
              let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality)
        else { return false }
        session.outputURL = url
        session.outputFileType = .mov
        let exported = DispatchSemaphore(value: 0)
        session.exportAsynchronously { exported.signal() }
        exported.wait()
        return session.status == .completed
    }

    private static func loaded<T>(_ operation: @escaping () async throws -> T) -> T? {
        let box = ShelfFileToolsTestBox()
        let done = DispatchSemaphore(value: 0)
        Task {
            box.value = try? await operation()
            done.signal()
        }
        done.wait()
        return box.value as? T
    }

    private static func tracks(_ url: URL, _ type: AVMediaType) -> Int {
        loaded { try await AVURLAsset(url: url).loadTracks(withMediaType: type) }?.count ?? -1
    }

    private static func videoChecks(_ suite: TestSuite, in directory: URL) {
        let tone = directory.appendingPathComponent("clip-tone.wav")
        writeTone(to: tone)
        let clip = directory.appendingPathComponent("clip.mov")
        guard writeClip(to: clip, tone: tone, in: directory) else {
            suite.expect(false, "the video fixture could be written")
            return
        }
        let mp4 = directory.appendingPathComponent("clip.mp4")
        do {
            try ShelfFileToolsSupport.convertVideo(clip, to: mp4, job: job())
            suite.expect(tracks(mp4, .video) == 1 && tracks(mp4, .audio) == 1,
                         "a MOV becomes an MP4 with its picture and sound")
        } catch {
            suite.expect(false, "video conversion failed: \(error)")
        }
        let muted = directory.appendingPathComponent("muted.mov")
        do {
            try ShelfFileToolsSupport.removeAudio(clip, to: muted, job: job())
            suite.expect(tracks(muted, .video) == 1 && tracks(muted, .audio) == 0, "removing audio keeps the picture")
        } catch {
            suite.expect(false, "removing audio failed: \(error)")
        }
        let sound = directory.appendingPathComponent("sound.m4a")
        do {
            try ShelfFileToolsSupport.extractAudio(clip, to: sound, job: job())
            suite.expect(tracks(sound, .audio) == 1 && tracks(sound, .video) == 0, "the soundtrack is extracted alone")
        } catch {
            suite.expect(false, "extracting audio failed: \(error)")
        }
        let joined = directory.appendingPathComponent("joined.mp4")
        do {
            try ShelfFileToolsSupport.joinVideos([clip, mp4], to: joined, job: job())
            let seconds = loaded { try await AVURLAsset(url: joined).load(.duration) }?.seconds ?? 0
            suite.expect(seconds > 0.9 && seconds < 1.2, "joined clips play one after the other (\(seconds) s)")
        } catch {
            suite.expect(false, "joining videos failed: \(error)")
        }
        suite.expect((try? ShelfFileToolsSupport.removeAudio(tone, to: directory.appendingPathComponent("x.mov"),
                                                             job: job())) == nil,
                     "a file without a picture is refused")
    }

    // MARK: - Running

    private static func runChecks(_ suite: TestSuite, in directory: URL) {
        let good = directory.appendingPathComponent("good.pdf")
        let bad = directory.appendingPathComponent("bad.pdf")
        pdf(pages: 1, at: good)
        try? Data("nope".utf8).write(to: bad)
        let outcome = ShelfFileToolsSupport.run(.rotate(clockwise: true), inputs: [bad, good], job: job())
        suite.expect(outcome.files.map(\.lastPathComponent) == ["good 2.pdf"] && outcome.failure != nil,
                     "one unreadable input reports a failure without losing the others' outputs")
        let leftovers = ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
            .filter { $0.hasPrefix("bad ") }
        suite.expect(leftovers.isEmpty, "a failed tool leaves no partial file beside the original")

        let cancelled = job()
        cancelled.cancel()
        let stopped = ShelfFileToolsSupport.run(.stripMetadata, inputs: [good], job: cancelled)
        suite.expect(stopped.files.isEmpty && stopped.failure is CancellationError,
                     "a cancelled tool writes nothing")

        let taken = directory.appendingPathComponent("taken.pdf")
        try? Data("keep".utf8).write(to: taken)
        let replaced = try? ShelfFileToolsSupport.install(taken, job: job()) {
            try Data("new".utf8).write(to: $0)
        }
        suite.expect(replaced == nil && (try? String(contentsOf: taken, encoding: .utf8)) == "keep",
                     "installing never replaces an item that took the name meanwhile")

        let stopping = job()
        var stopCalls = 0
        _ = try? stopping.running(stoppable: { stopCalls += 1 }) { stopping.cancel() }
        let late = try? stopping.running(stoppable: { stopCalls += 1 }) { 1 }
        suite.expect(stopCalls == 1 && late == nil,
                     "cancelling stops the work in flight once, and later work never starts")

        let qr = ShelfFileToolsSupport.run(.readQRCode, inputs: [good], job: job())
        suite.expect(qr.text == nil && (qr.failure as? ShelfFileToolsError) != nil,
                     "a QR read without a code reports it instead of shelving empty text")
    }
}
