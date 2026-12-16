// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import AVFoundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Vision

/// What a shelved file is, judged from its name alone so building the
/// context menu never waits on the disk. Each tool reads the real content
/// again when it runs and fails cleanly when the name was wrong.
enum ShelfFileKind: Equatable {
    case image, pdf, video, audio, other

    init(fileExtension: String) {
        guard let type = UTType(filenameExtension: fileExtension.lowercased()) else {
            self = .other
            return
        }
        if type.conforms(to: .pdf) { self = .pdf }
        else if type.conforms(to: .image) { self = .image }
        else if type.conforms(to: .audio) { self = .audio }
        else if type.conforms(to: .movie) { self = .video }
        else { self = .other }
    }
}

/// One action of the shelf's File Tools menu. Conversions carry the file
/// extension they write.
enum ShelfFileTool: Hashable {
    case convert(String)
    case compress
    case resize(Int)
    case rotate(clockwise: Bool)
    case stripMetadata
    case readQRCode
    case combineIntoPDF
    case mergePDFs
    case splitPDF
    case exportPages(String)
    case makeGIF
    case removeAudio
    case extractAudio
    case joinVideos
    case archiveZIP
}

enum ShelfFileToolsError: Error, Equatable {
    case unsupported
    case noVideoTrack
    case noQRCode
    case notSmaller
}

/// What a finished tool produced: files written next to their originals, or
/// text (a QR code's content) that becomes a note on the shelf.
struct ShelfFileToolsOutcome {
    var files: [URL] = []
    var text: String?
    var failure: Error?
}

/// The cancellation of one running tool. Whatever is in flight (an export
/// session, an archiver) registers how to stop itself while it runs.
final class ShelfFileToolsJob: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var stopActive: (() -> Void)?

    var isCancelled: Bool { lock.withLock { cancelled } }

    func cancel() {
        let stop: (() -> Void)? = lock.withLock {
            cancelled = true
            defer { stopActive = nil }
            return stopActive
        }
        stop?()
    }

    func check() throws {
        if isCancelled { throw CancellationError() }
    }

    /// Runs `body` with `stop` registered, or stops at once when the job was
    /// already cancelled before the work could start.
    func running<T>(stoppable stop: @escaping () -> Void, _ body: () throws -> T) throws -> T {
        let alreadyCancelled: Bool = lock.withLock {
            if !cancelled { stopActive = stop }
            return cancelled
        }
        guard !alreadyCancelled else { throw CancellationError() }
        defer { lock.withLock { stopActive = nil } }
        return try body()
    }
}

/// Carries an asynchronous load's result back to the waiting thread, which
/// reads it only after the semaphore says it was written.
private final class ShelfFileToolsResultBox<T>: @unchecked Sendable {
    var result: Result<T, Error>?
}

enum ShelfFileToolsSupport {
    /// Targets match what `MediaImageFormat` writes, so image conversions
    /// stay on the Media tools' encoder. ImageIO cannot write WebP.
    static let imageTargets = ["jpg", "png", "heic", "pdf"]
    static let videoTargets = ["mp4", "mov"]
    /// The system has no MP3 encoder, so MP3 is read but never written.
    static let audioTargets = ["m4a", "wav", "aiff", "flac"]
    static let resizeSides = [1920, 1280, 640]
    static let pageImageTargets = ["png", "jpg"]
    /// PDF pages are rendered at twice their point size, 144 dpi.
    static let pageRenderScale: CGFloat = 2

    static func normalizedExtension(_ value: String) -> String {
        let lowered = value.lowercased()
        return ["jpeg": "jpg", "heif": "heic", "aif": "aiff", "tif": "tiff"][lowered] ?? lowered
    }

    /// The tools offered for one selection. Kind-specific tools need every
    /// file to be of the same kind; a ZIP archive works for anything.
    static func tools(for urls: [URL]) -> [ShelfFileTool] {
        guard !urls.isEmpty else { return [] }
        let kinds = urls.map { ShelfFileKind(fileExtension: $0.pathExtension) }
        let kind = kinds.allSatisfy { $0 == kinds[0] } ? kinds[0] : .other
        let multiple = urls.count > 1
        let sources = Set(urls.map { normalizedExtension($0.pathExtension) })
        // Converting a file to its own format only makes a copy.
        func conversions(_ targets: [String]) -> [ShelfFileTool] {
            targets.filter { sources != [$0] }.map { .convert($0) }
        }
        var tools: [ShelfFileTool]
        switch kind {
        case .image:
            tools = conversions(imageTargets) + [.compress] + resizeSides.map { .resize($0) }
                + [.rotate(clockwise: false), .rotate(clockwise: true), .stripMetadata, .readQRCode]
                + (multiple ? [.combineIntoPDF] : [])
        case .pdf:
            tools = (multiple ? [.mergePDFs] : []) + [.splitPDF] + pageImageTargets.map { .exportPages($0) }
                + [.compress, .rotate(clockwise: false), .rotate(clockwise: true), .stripMetadata]
        case .video:
            // The Media tools encode one clip at a time.
            tools = conversions(videoTargets) + (multiple ? [.joinVideos] : [.compress, .makeGIF])
                + [.removeAudio, .extractAudio]
        case .audio:
            tools = conversions(audioTargets)
        case .other:
            tools = []
        }
        return tools + [.archiveZIP]
    }

    /// Whether the Media tools' own service runs this tool, rather than the
    /// shelf's file tools themselves.
    static func usesMediaService(_ tool: ShelfFileTool, kind: ShelfFileKind) -> Bool {
        switch tool {
        case .convert, .compress: return kind == .image || (kind == .video && tool == .compress)
        case .resize, .makeGIF: return true
        default: return false
        }
    }

    /// The ZIP name beside the original keeps its extension, as the island's
    /// archive does: photo.jpg becomes photo.jpg.zip.
    static func archiveURL(for input: URL) -> URL {
        MediaSupport.uniqueOutputURL(in: input.deletingLastPathComponent(),
                                     baseName: input.lastPathComponent, fileExtension: "zip")
    }

    /// The format a one-click compression writes: HEIC stays HEIC, JPEG stays
    /// JPEG and everything else becomes JPEG, the format that shrinks.
    static func compressionFormat(for urls: [URL]) -> MediaImageFormat {
        let sources = Set(urls.map { normalizedExtension($0.pathExtension) })
        return sources == ["heic"] ? .heic : .jpeg
    }

    /// A resize keeps the format where the Media encoder writes it.
    static func resizeFormat(for urls: [URL]) -> MediaImageFormat {
        let sources = Set(urls.map { normalizedExtension($0.pathExtension) })
        guard sources.count == 1, let only = sources.first,
              let format = MediaImageFormat.allCases.first(where: { $0.fileExtension == only }) else {
            return compressionFormat(for: urls)
        }
        return format
    }

    // MARK: - Output locations

    /// A new name beside the original, never one that already exists.
    static func outputURL(for input: URL, fileExtension: String, reserved: Set<String> = []) -> URL {
        MediaSupport.uniqueOutputURL(in: input.deletingLastPathComponent(),
                                     baseName: MediaSupport.visibleOutputBaseName(for: input),
                                     fileExtension: fileExtension, reservedPaths: reserved)
    }

    /// A new folder beside the original for tools that write many files.
    static func outputFolder(for input: URL, fileManager: FileManager = .default) -> URL {
        let directory = input.deletingLastPathComponent()
        let base = MediaSupport.sanitizedFileBaseName(MediaSupport.visibleOutputBaseName(for: input),
                                                      uniquenessSuffixByteReservation: 4)
        var candidate = directory.appendingPathComponent(base, isDirectory: true)
        var index = 2
        while fileManager.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(base) \(index)", isDirectory: true)
            index += 1
        }
        return candidate
    }

    /// Writes into a staged copy and moves it in place only when complete,
    /// so a failed or cancelled tool never leaves half a file, and never
    /// replaces an item that appeared at the same name meanwhile.
    static func install(_ output: URL, directory: Bool = false, job: ShelfFileToolsJob,
                        _ write: (URL) throws -> Void) throws -> URL {
        let staged = try MediaSupport.temporaryOutputURL(for: output)
        defer { MediaSupport.discardStagedOutput(staged) }
        if directory {
            try FileManager.default.createDirectory(at: staged, withIntermediateDirectories: false)
        }
        try write(staged)
        try job.check()
        try MediaSupport.installStagedOutput(staged, at: output, replacingExisting: false)
        MediaSupport.makeVisibleIfNeeded(output)
        return output
    }

    // MARK: - Running

    /// Runs one of the tools that do not go through the Media service. Each
    /// input that works keeps its output even when a later one fails.
    static func run(_ tool: ShelfFileTool, inputs: [URL], job: ShelfFileToolsJob) -> ShelfFileToolsOutcome {
        var outcome = ShelfFileToolsOutcome()
        func each(_ body: (URL) throws -> URL) {
            for input in inputs {
                do {
                    try job.check()
                    outcome.files.append(try body(input))
                } catch is CancellationError {
                    outcome.failure = CancellationError()
                    return
                } catch {
                    if outcome.failure == nil { outcome.failure = error }
                }
            }
        }
        func whole(_ body: () throws -> URL) {
            do { outcome.files.append(try body()) } catch { outcome.failure = error }
        }
        guard let first = inputs.first else {
            outcome.failure = ShelfFileToolsError.unsupported
            return outcome
        }
        let kind = ShelfFileKind(fileExtension: first.pathExtension)
        switch tool {
        case let .convert(ext) where kind == .video:
            each { input in
                try install(outputURL(for: input, fileExtension: ext), job: job) {
                    try convertVideo(input, to: $0, job: job)
                }
            }
        case let .convert(ext) where kind == .audio:
            each { input in
                try install(outputURL(for: input, fileExtension: ext), job: job) {
                    try convertAudio(input, to: $0, job: job)
                }
            }
        case .compress where kind == .pdf:
            each { input in
                try install(outputURL(for: input, fileExtension: "pdf"), job: job) {
                    try compressPDF(input, to: $0)
                }
            }
        case let .rotate(clockwise):
            each { input in
                let ext = input.pathExtension.isEmpty ? "pdf" : input.pathExtension
                return try install(outputURL(for: input, fileExtension: ext), job: job) {
                    kind == .pdf ? try rotatePDF(input, clockwise: clockwise, to: $0)
                        : try rotateImage(input, clockwise: clockwise, to: $0)
                }
            }
        case .stripMetadata:
            each { input in
                let ext = input.pathExtension.isEmpty ? "pdf" : input.pathExtension
                return try install(outputURL(for: input, fileExtension: ext), job: job) {
                    kind == .pdf ? try stripPDFMetadata(input, to: $0) : try stripImageMetadata(input, to: $0)
                }
            }
        case .readQRCode:
            var payloads: [String] = []
            for input in inputs {
                do {
                    try job.check()
                    payloads += try qrPayloads(in: input)
                } catch {
                    outcome.failure = error
                    return outcome
                }
            }
            if payloads.isEmpty { outcome.failure = ShelfFileToolsError.noQRCode }
            else { outcome.text = payloads.joined(separator: "\n") }
        case .combineIntoPDF:
            whole {
                try install(outputURL(for: first, fileExtension: "pdf"), job: job) {
                    try combineImagesIntoPDF(inputs, to: $0, job: job)
                }
            }
        case .mergePDFs:
            whole {
                try install(outputURL(for: first, fileExtension: "pdf"), job: job) {
                    try mergePDFs(inputs, to: $0, job: job)
                }
            }
        case .splitPDF:
            each { input in
                try install(outputFolder(for: input), directory: true, job: job) {
                    try splitPDF(input, into: $0, job: job)
                }
            }
        case let .exportPages(ext):
            each { input in
                try install(outputFolder(for: input), directory: true, job: job) {
                    try exportPages(input, fileExtension: ext, into: $0, job: job)
                }
            }
        case .removeAudio:
            each { input in
                let ext = videoFileType(for: input.pathExtension) == .mov ? "mov" : "mp4"
                return try install(outputURL(for: input, fileExtension: ext), job: job) {
                    try removeAudio(input, to: $0, job: job)
                }
            }
        case .extractAudio:
            each { input in
                try install(outputURL(for: input, fileExtension: "m4a"), job: job) {
                    try extractAudio(input, to: $0, job: job)
                }
            }
        case .joinVideos:
            whole {
                try install(outputURL(for: first, fileExtension: "mp4"), job: job) {
                    try joinVideos(inputs, to: $0, job: job)
                }
            }
        // The Media service and the island's archiver run these.
        case .convert, .compress, .resize, .makeGIF, .archiveZIP:
            outcome.failure = ShelfFileToolsError.unsupported
        }
        return outcome
    }

    // MARK: - Images

    /// EXIF orientations as a mirror flag and a count of clockwise quarter
    /// turns: what is shown is the stored image, mirrored, then turned.
    private static let orientationTurns: [UInt32: (mirrored: Bool, turns: Int)] = [
        1: (false, 0), 6: (false, 1), 3: (false, 2), 8: (false, 3),
        2: (true, 0), 7: (true, 1), 4: (true, 2), 5: (true, 3),
    ]

    static func rotatedOrientation(_ orientation: UInt32, clockwise: Bool) -> UInt32 {
        let current = orientationTurns[orientation] ?? (false, 0)
        let turns = (current.turns + (clockwise ? 1 : 3)) % 4
        return orientationTurns.first { $0.value.mirrored == current.mirrored && $0.value.turns == turns }?.key ?? 1
    }

    private static func imageSource(_ input: URL) throws -> (CGImageSource, CFString, [CFString: Any]) {
        guard let source = CGImageSourceCreateWithURL(input as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let type = CGImageSourceGetType(source), CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            throw ShelfFileToolsError.unsupported
        }
        return (source, type, properties)
    }

    /// Turns the image by its orientation tag, so no pixel is decoded or
    /// compressed again, the way Finder's own rotation does it.
    static func rotateImage(_ input: URL, clockwise: Bool, to output: URL) throws {
        let (source, type, properties) = try imageSource(input)
        let current = (properties[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value ?? 1
        let next = rotatedOrientation(current, clockwise: clockwise)
        try copyImage(source, type: type, to: output,
                      lossless: [kCGImageDestinationOrientation: next],
                      rewritten: [kCGImagePropertyOrientation: next])
    }

    /// Drops EXIF, GPS, IPTC and XMP but keeps the orientation, so the
    /// picture still shows the right way up.
    static func stripImageMetadata(_ input: URL, to output: URL) throws {
        let (source, type, properties) = try imageSource(input)
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value ?? 1
        try copyImage(source, type: type, to: output,
                      lossless: [kCGImageDestinationMetadata: CGImageMetadataCreateMutable(),
                                 kCGImageDestinationMergeMetadata: false,
                                 kCGImageMetadataShouldExcludeGPS: true,
                                 kCGImageMetadataShouldExcludeXMP: true,
                                 kCGImageDestinationOrientation: orientation],
                      rewritten: [kCGImagePropertyExifDictionary: kCFNull as Any,
                                  kCGImagePropertyGPSDictionary: kCFNull as Any,
                                  kCGImagePropertyIPTCDictionary: kCFNull as Any,
                                  kCGImagePropertyTIFFDictionary: kCFNull as Any,
                                  kCGImagePropertyOrientation: orientation])
    }

    /// Copies the encoded image where ImageIO can; other formats are written
    /// again with the same change.
    private static func copyImage(_ source: CGImageSource, type: CFString, to output: URL,
                                  lossless: [CFString: Any], rewritten: [CFString: Any]) throws {
        if let destination = CGImageDestinationCreateWithURL(output as CFURL, type, 1, nil),
           CGImageDestinationCopyImageSource(destination, source, lossless as CFDictionary, nil) {
            return
        }
        let count = CGImageSourceGetCount(source)
        guard let destination = CGImageDestinationCreateWithURL(output as CFURL, type, count, nil) else {
            throw ShelfFileToolsError.unsupported
        }
        for index in 0..<count {
            CGImageDestinationAddImageFromSource(destination, source, index, rewritten as CFDictionary)
        }
        guard CGImageDestinationFinalize(destination) else { throw ShelfFileToolsError.unsupported }
    }

    /// Every QR code in the image, in reading order, without repeats. The
    /// content is only ever shelved as text, never opened.
    static func qrPayloads(in input: URL) throws -> [String] {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        do {
            try VNImageRequestHandler(url: input, options: [:]).perform([request])
        } catch {
            throw ShelfFileToolsError.unsupported
        }
        var seen = Set<String>()
        return (request.results ?? [])
            .sorted { ($0.boundingBox.maxY, -$0.boundingBox.minX) > ($1.boundingBox.maxY, -$1.boundingBox.minX) }
            .compactMap(\.payloadStringValue)
            .filter { seen.insert($0).inserted }
    }

    static func combineImagesIntoPDF(_ inputs: [URL], to output: URL, job: ShelfFileToolsJob) throws {
        let document = PDFDocument()
        for input in inputs {
            try job.check()
            guard let image = NSImage(contentsOf: input), let page = PDFPage(image: image) else {
                throw ShelfFileToolsError.unsupported
            }
            document.insert(page, at: document.pageCount)
        }
        try write(document, to: output)
    }

    // MARK: - PDF

    private static func openPDF(_ input: URL) throws -> PDFDocument {
        // A locked document would need its password; the shelf has no way to ask.
        guard let document = PDFDocument(url: input), !document.isLocked, document.pageCount > 0 else {
            throw ShelfFileToolsError.unsupported
        }
        return document
    }

    private static func write(_ document: PDFDocument, to output: URL,
                              options: [PDFDocumentWriteOption: Any] = [:]) throws {
        guard document.write(to: output, withOptions: options) else { throw CocoaError(.fileWriteUnknown) }
    }

    private static func copiedPage(_ page: PDFPage) -> PDFPage {
        (page.copy() as? PDFPage) ?? page
    }

    static func mergePDFs(_ inputs: [URL], to output: URL, job: ShelfFileToolsJob) throws {
        let merged = PDFDocument()
        for input in inputs {
            try job.check()
            let document = try openPDF(input)
            for index in 0..<document.pageCount {
                guard let page = document.page(at: index) else { continue }
                merged.insert(copiedPage(page), at: merged.pageCount)
            }
        }
        try write(merged, to: output)
    }

    static func splitPDF(_ input: URL, into folder: URL, job: ShelfFileToolsJob) throws {
        let document = try openPDF(input)
        let base = MediaSupport.visibleOutputBaseName(for: input)
        for index in 0..<document.pageCount {
            try job.check()
            guard let page = document.page(at: index) else { continue }
            let single = PDFDocument()
            single.insert(copiedPage(page), at: 0)
            try write(single, to: MediaSupport.outputURL(in: folder, baseName: "\(base) \(index + 1)",
                                                         fileExtension: "pdf"))
        }
    }

    static func exportPages(_ input: URL, fileExtension: String, into folder: URL, job: ShelfFileToolsJob) throws {
        let document = try openPDF(input)
        let base = MediaSupport.visibleOutputBaseName(for: input)
        let type = (fileExtension == "jpg" ? UTType.jpeg : UTType.png).identifier as CFString
        for index in 0..<document.pageCount {
            try job.check()
            guard let page = document.page(at: index), let image = render(page, scale: pageRenderScale) else {
                throw ShelfFileToolsError.unsupported
            }
            let url = MediaSupport.outputURL(in: folder, baseName: "\(base) \(index + 1)", fileExtension: fileExtension)
            guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type, 1, nil) else {
                throw ShelfFileToolsError.unsupported
            }
            CGImageDestinationAddImage(destination, image,
                                       [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { throw ShelfFileToolsError.unsupported }
        }
    }

    /// The page as it is shown, rotation included, on white.
    static func render(_ page: PDFPage, scale: CGFloat) -> CGImage? {
        let box = page.bounds(for: .cropBox)
        let turned = page.rotation % 180 != 0
        let size = CGSize(width: (turned ? box.height : box.width) * scale,
                          height: (turned ? box.width : box.height) * scale)
        guard size.width >= 1, size.height >= 1, MediaSupport.imageRenderSizeIsSafe(size),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(size.width.rounded()), height: Int(size.height.rounded()),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: CGSize(width: context.width, height: context.height)))
        context.scaleBy(x: scale, y: scale)
        page.transform(context, for: .cropBox)
        page.draw(with: .cropBox, to: context)
        return context.makeImage()
    }

    /// Recompresses the document's pictures as JPEG at screen resolution.
    /// A result that is not smaller is discarded.
    static func compressPDF(_ input: URL, to output: URL) throws {
        let document = try openPDF(input)
        try write(document, to: output, options: [.saveImagesAsJPEGOption: true,
                                                   .optimizeImagesForScreenOption: true])
        let before = (try? input.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let after = (try? output.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard after > 0, after < before else { throw ShelfFileToolsError.notSmaller }
    }

    static func rotatePDF(_ input: URL, clockwise: Bool, to output: URL) throws {
        let document = try openPDF(input)
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            page.rotation = (page.rotation + (clockwise ? 90 : 270)) % 360
        }
        try write(document, to: output)
    }

    /// Clears the title, author, subject, keywords and creator fields.
    static func stripPDFMetadata(_ input: URL, to output: URL) throws {
        let document = try openPDF(input)
        document.documentAttributes = [:]
        try write(document, to: output)
    }

    // MARK: - Video and audio

    static func videoFileType(for fileExtension: String) -> AVFileType {
        normalizedExtension(fileExtension) == "mov" ? .mov : .mp4
    }

    /// Waits for AVFoundation's asynchronous loading off the main thread.
    private static func load<T>(_ job: ShelfFileToolsJob, _ operation: @escaping () async throws -> T) throws -> T {
        let box = ShelfFileToolsResultBox<T>()
        let done = DispatchSemaphore(value: 0)
        let task = Task {
            do { box.result = .success(try await operation()) } catch { box.result = .failure(error) }
            done.signal()
        }
        try job.running(stoppable: { task.cancel() }) { done.wait() }
        try job.check()
        guard let result = box.result else { throw ShelfFileToolsError.unsupported }
        return try result.get()
    }

    private static func export(_ asset: AVAsset, preset: String, fileType: AVFileType, to output: URL,
                               job: ShelfFileToolsJob) throws {
        guard let session = AVAssetExportSession(asset: asset, presetName: preset),
              session.supportedFileTypes.contains(fileType) else { throw ShelfFileToolsError.unsupported }
        session.outputURL = output
        session.outputFileType = fileType
        let done = DispatchSemaphore(value: 0)
        try job.running(stoppable: { session.cancelExport() }) {
            session.exportAsynchronously { done.signal() }
            done.wait()
        }
        try job.check()
        guard session.status == .completed else { throw session.error ?? ShelfFileToolsError.unsupported }
    }

    /// Repackages the streams when the new container takes them, and encodes
    /// again at the highest quality only when it does not.
    static func convertVideo(_ input: URL, to output: URL, job: ShelfFileToolsJob) throws {
        let asset = AVURLAsset(url: input)
        guard try !load(job, { try await asset.loadTracks(withMediaType: .video) }).isEmpty else {
            throw ShelfFileToolsError.noVideoTrack
        }
        let fileType = videoFileType(for: output.pathExtension)
        do {
            try export(asset, preset: AVAssetExportPresetPassthrough, fileType: fileType, to: output, job: job)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try? FileManager.default.removeItem(at: output)
            try export(asset, preset: AVAssetExportPresetHighestQuality, fileType: fileType, to: output, job: job)
        }
    }

    static func removeAudio(_ input: URL, to output: URL, job: ShelfFileToolsJob) throws {
        let asset = AVURLAsset(url: input)
        let tracks = try load(job) { try await asset.loadTracks(withMediaType: .video) }
        guard !tracks.isEmpty else { throw ShelfFileToolsError.noVideoTrack }
        let duration = try load(job) { try await asset.load(.duration) }
        let composition = AVMutableComposition()
        for track in tracks {
            let transform = try load(job) { try await track.load(.preferredTransform) }
            guard let copy = composition.addMutableTrack(withMediaType: .video,
                                                         preferredTrackID: kCMPersistentTrackID_Invalid) else {
                throw ShelfFileToolsError.unsupported
            }
            try copy.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: track, at: .zero)
            copy.preferredTransform = transform
        }
        try export(composition, preset: AVAssetExportPresetPassthrough,
                   fileType: videoFileType(for: output.pathExtension), to: output, job: job)
    }

    static func extractAudio(_ input: URL, to output: URL, job: ShelfFileToolsJob) throws {
        let asset = AVURLAsset(url: input)
        guard try !load(job, { try await asset.loadTracks(withMediaType: .audio) }).isEmpty else {
            throw ShelfFileToolsError.unsupported
        }
        try export(asset, preset: AVAssetExportPresetAppleM4A, fileType: .m4a, to: output, job: job)
    }

    /// Plays the clips one after another in the order they were selected.
    /// shortcut: every clip keeps the first clip's frame and orientation; a
    /// mix of sizes needs a video composition that scales each segment.
    static func joinVideos(_ inputs: [URL], to output: URL, job: ShelfFileToolsJob) throws {
        let composition = AVMutableComposition()
        guard let video = composition.addMutableTrack(withMediaType: .video,
                                                      preferredTrackID: kCMPersistentTrackID_Invalid),
              let audio = composition.addMutableTrack(withMediaType: .audio,
                                                      preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ShelfFileToolsError.unsupported
        }
        var cursor = CMTime.zero
        for (index, input) in inputs.enumerated() {
            let asset = AVURLAsset(url: input)
            guard let track = try load(job, { try await asset.loadTracks(withMediaType: .video) }).first else {
                throw ShelfFileToolsError.noVideoTrack
            }
            let duration = try load(job) { try await asset.load(.duration) }
            let range = CMTimeRange(start: .zero, duration: duration)
            try video.insertTimeRange(range, of: track, at: cursor)
            if index == 0 { video.preferredTransform = try load(job) { try await track.load(.preferredTransform) } }
            if let sound = try load(job, { try await asset.loadTracks(withMediaType: .audio) }).first {
                try audio.insertTimeRange(range, of: sound, at: cursor)
            }
            cursor = CMTimeAdd(cursor, duration)
        }
        if audio.segments.isEmpty { composition.removeTrack(audio) }
        try export(composition, preset: AVAssetExportPresetHighestQuality, fileType: .mp4, to: output, job: job)
    }

    /// The settings `AVAudioFile` writes for a target extension. The sample
    /// rate and channels stay; PCM keeps the source's bit depth.
    static func audioSettings(fileExtension: String, sampleRate: Double, channels: AVAudioChannelCount,
                              sourceBitDepth: Int) -> [String: Any] {
        let bits = [16, 24, 32].first { $0 >= sourceBitDepth } ?? 16
        var settings: [String: Any] = [AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: channels]
        switch normalizedExtension(fileExtension) {
        case "m4a":
            settings[AVFormatIDKey] = kAudioFormatMPEG4AAC
        case "flac":
            settings[AVFormatIDKey] = kAudioFormatFLAC
        default:
            settings[AVFormatIDKey] = kAudioFormatLinearPCM
            settings[AVLinearPCMBitDepthKey] = bits
            settings[AVLinearPCMIsFloatKey] = bits == 32
            settings[AVLinearPCMIsBigEndianKey] = normalizedExtension(fileExtension) == "aiff"
            settings[AVLinearPCMIsNonInterleaved] = false
        }
        return settings
    }

    /// shortcut: AAC takes at most 48 kHz, so a higher-rate source fails as
    /// unsupported; resampling would need an AVAudioConverter pass.
    static func convertAudio(_ input: URL, to output: URL, job: ShelfFileToolsJob) throws {
        let source: AVAudioFile
        do { source = try AVAudioFile(forReading: input) } catch { throw ShelfFileToolsError.unsupported }
        let format = source.processingFormat
        let bitDepth = Int(source.fileFormat.streamDescription.pointee.mBitsPerChannel)
        let settings = audioSettings(fileExtension: output.pathExtension, sampleRate: format.sampleRate,
                                     channels: format.channelCount, sourceBitDepth: bitDepth)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 32_768) else {
            throw ShelfFileToolsError.unsupported
        }
        do {
            // The file is finished when it is released at the end of this scope.
            let destination = try AVAudioFile(forWriting: output, settings: settings,
                                              commonFormat: format.commonFormat, interleaved: format.isInterleaved)
            while source.framePosition < source.length {
                try job.check()
                try source.read(into: buffer)
                guard buffer.frameLength > 0 else { break }
                try destination.write(from: buffer)
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ShelfFileToolsError.unsupported
        }
    }
}
