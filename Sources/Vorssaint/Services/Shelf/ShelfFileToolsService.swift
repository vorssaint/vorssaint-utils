// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import AVFoundation
import Combine

/// Runs one File Tools action on shelved files at a time. Outputs are
/// written beside their originals, which are never changed, and come back to
/// the shelf as new items. Image encoding, video compression and GIFs reuse
/// the Media tools' service and their saved quality settings.
final class ShelfFileToolsService {
    static let shared = ShelfFileToolsService()

    private let media = MediaService(replacesExistingOutputs: false)
    private var mediaResults: AnyCancellable?
    private let queue = DispatchQueue(label: "com.vorssaint.shelf.file-tools", qos: .userInitiated)
    private var job: ShelfFileToolsJob?
    private var runningTitle: String?

    private init() {}

    var isAvailable: Bool {
        AppFeature.shelfFileTools.isAvailable && AppFeature.shelf.isAvailable
    }

    var isRunning: Bool { runningTitle != nil }

    /// Uninstalling the tools, or the shelf under them, stops what is running.
    func syncWithPreferences() {
        if !isAvailable { cancel() }
    }

    func cancel() {
        guard isRunning else { return }
        job?.cancel()
        job = nil
        mediaResults = nil
        media.cancel(immediately: true)
        runningTitle = nil
    }

    func run(_ tool: ShelfFileTool, title: String, inputs: [URL]) {
        guard isAvailable, !isRunning, !inputs.isEmpty, inputs.allSatisfy(ShelfFileResolution.isLocalFile),
              ShelfFileToolsSupport.tools(for: inputs).contains(tool) else { return }
        runningTitle = title
        let kind = ShelfFileKind(fileExtension: inputs[0].pathExtension)
        if ShelfFileToolsSupport.usesMediaService(tool, kind: kind) {
            runOnMedia(tool, kind: kind, inputs: inputs)
            return
        }
        let job = ShelfFileToolsJob()
        self.job = job
        queue.async { [weak self] in
            let outcome = tool == .archiveZIP
                ? Self.archive(inputs, job: job)
                : ShelfFileToolsSupport.run(tool, inputs: inputs, job: job)
            DispatchQueue.main.async {
                guard let self, self.job === job else { return }
                self.finish(files: outcome.files, text: outcome.text, failure: outcome.failure.flatMap(Self.message))
            }
        }
    }

    /// The island's archiver, one ZIP beside each selected item.
    private static func archive(_ inputs: [URL], job: ShelfFileToolsJob) -> ShelfFileToolsOutcome {
        var outcome = ShelfFileToolsOutcome()
        for input in inputs {
            let output = ShelfFileToolsSupport.archiveURL(for: input)
            let archiver = NotchArchiveOperation()
            do {
                try job.running(stoppable: { archiver.cancel() }) { try archiver.archive(input, to: output) }
                outcome.files.append(output)
            } catch {
                outcome.failure = error
                if error is CancellationError { break }
            }
        }
        return outcome
    }

    private func runOnMedia(_ tool: ShelfFileTool, kind: ShelfFileKind, inputs: [URL]) {
        mediaResults = media.$state.dropFirst().sink { [weak self] state in
            guard let self, self.isRunning else { return }
            switch state {
            case let .completed(result):
                self.finish(files: result.outputURLs, text: nil, failure: nil)
            case let .failed(failure):
                self.finish(files: [], text: nil, failure: failure.localizedMessage)
            case .cancelled:
                self.finish(files: [], text: nil, failure: nil)
            case .idle, .ready, .running:
                break
            }
        }
        let defaults = UserDefaults.standard
        let input = inputs[0]
        let directory = input.deletingLastPathComponent()
        switch (tool, kind) {
        case (.compress, .video):
            media.compressVideo(inputURL: input, outputURL: ShelfFileToolsSupport.outputURL(for: input,
                                                                                           fileExtension: "mp4"),
                                options: MediaVideoOptions(
                                    start: 0, end: 0,
                                    quality: defaults.double(forKey: DefaultsKey.mediaVideoQuality),
                                    maxDimension: defaults.integer(forKey: DefaultsKey.mediaVideoMaxDimension),
                                    fps: defaults.double(forKey: DefaultsKey.mediaVideoFPS),
                                    keepAudio: defaults.bool(forKey: DefaultsKey.mediaVideoKeepAudio),
                                    codec: MediaVideoCodec.sanitized(
                                        defaults.string(forKey: DefaultsKey.mediaVideoCodec) ?? "")))
        case (.makeGIF, _):
            media.makeGIF(inputURL: input, outputURL: ShelfFileToolsSupport.outputURL(for: input, fileExtension: "gif"),
                          options: MediaGIFOptions(
                              start: 0, end: 0,
                              quality: defaults.double(forKey: DefaultsKey.mediaGIFQuality),
                              width: defaults.integer(forKey: DefaultsKey.mediaGIFWidth),
                              fps: defaults.double(forKey: DefaultsKey.mediaGIFFPS),
                              loops: defaults.bool(forKey: DefaultsKey.mediaGIFLoops)))
        default:
            // shortcut: a selection from several folders writes every image
            // beside the first one; per-folder runs would queue Media jobs.
            media.processImages(inputURLs: inputs, outputDirectory: directory,
                                options: Self.imageOptions(tool, inputs: inputs,
                                                           quality: defaults.double(forKey: DefaultsKey.mediaImageQuality)))
        }
    }

    /// Pure conversions keep every pixel: the Media options otherwise default
    /// to a 1600 px limit.
    private static func imageOptions(_ tool: ShelfFileTool, inputs: [URL], quality: Double) -> MediaImageOptions {
        switch tool {
        case let .convert(ext):
            let format = MediaImageFormat.allCases.first { $0.fileExtension == ext } ?? .jpeg
            return MediaImageOptions(quality: 0.9, maxDimension: 1600, format: format, stripMetadata: false,
                                     resizeMode: MediaImageResizeMode.none)
        case let .resize(side):
            return MediaImageOptions(quality: 0.9, maxDimension: side,
                                     format: ShelfFileToolsSupport.resizeFormat(for: inputs), stripMetadata: false,
                                     resizeMode: .maxDimension(side),
                                     renamePattern: MediaImageRenamePattern("{name} {width}x{height}"))
        default:
            return MediaImageOptions(quality: quality, maxDimension: 1600,
                                     format: ShelfFileToolsSupport.compressionFormat(for: inputs),
                                     stripMetadata: false, resizeMode: MediaImageResizeMode.none)
        }
    }

    private func finish(files: [URL], text: String?, failure: String?) {
        let title = runningTitle ?? ""
        runningTitle = nil
        job = nil
        mediaResults = nil
        guard AppFeature.shelf.isAvailable else { return }
        if !files.isEmpty { ShelfService.shared.addFiles(files) }
        if let text { ShelfService.shared.addText(text) }
        if let failure { ShelfService.shared.reportProblem(title: title, body: failure) }
    }

    private static func message(for error: Error) -> String? {
        let language = L10n.shared.language
        let strings = L10n.shared.s
        switch error {
        case is CancellationError: return nil
        case let error as ShelfFileToolsError:
            switch error {
            case .unsupported: return strings.mediaErrorUnsupported
            case .noVideoTrack: return strings.mediaErrorNoVideo
            case .noQRCode: return ShelfFileToolsStrings.localized(language).noQRCode
            case .notSmaller: return strings.mediaResultGrewCaption
            }
        default: return error.localizedDescription
        }
    }
}
