// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The real exporter's output, which the editor's selection hands over;
/// inside the checks that name belongs to the double.
typealias RecorderUploadOutput = RecorderExporter.Output

/// Runs the recorder editor's real upload task and completion. The export
/// and the transfer are doubles the checks release by hand, so a reply can
/// land after a cancel exactly as it can over a real connection.
enum RecorderUploadTests {
    /// Hands back a staged file without encoding anything, and keeps the
    /// format it was asked for.
    final class RecorderExporter {
        enum Failure { case cancelled, tooLargeForSharing, writeFailed }

        final class ShareArtifact {
            let fileURL = URL(fileURLWithPath: "/tmp/upload")
            var discarded = false
            func discard() { discarded = true }
        }

        static var outputs: [RecorderUploadOutput] = []
        static var artifacts: [ShareArtifact] = []
        static var failure: Failure?

        func cancel() {}

        func exportForUpload(take: Int,
                             document: RecorderEditDocument,
                             output: RecorderUploadOutput,
                             progress: @escaping (Double) -> Void) async
            -> (artifact: ShareArtifact?, failure: Failure?) {
            Self.outputs.append(output)
            if let failure = Self.failure { return (nil, failure) }
            let artifact = ShareArtifact()
            Self.artifacts.append(artifact)
            return (artifact, nil)
        }
    }

    /// Holds every transfer until a check answers it. Like a reply already
    /// on its way, the held transfer does not notice a cancel.
    final class CaptureUploadService {
        static let shared = CaptureUploadService()
        struct Outcome { let stored: Bool }
        enum Failure: Error { case invalidArtifact, invalidDestination, unavailable, rejected(Int) }

        let destination = "https://example.com/u"
        var formats: [RecorderSupport.ExportFormat] = []
        var transfer: CheckedContinuation<Outcome, Error>?
        var announced: [Outcome] = []
        var failures: [Failure] = []

        func upload(recordingAt file: URL,
                    format: RecorderSupport.ExportFormat,
                    to destination: String) async throws -> Outcome {
            formats.append(format)
            return try await withCheckedThrowingContinuation { transfer = $0 }
        }
        func announce(_ outcome: Outcome) { announced.append(outcome) }
        func announce(failure: Failure) { failures.append(failure) }
    }

    class ModelState {
        var isExporting = false
        var exportProgress = 0.0
        var exportPhase = ExportPhase.saving
        var document = RecorderEditDocument()
        let take = 1
        var exporter: RecorderExporter?
        var shareTask: Task<Void, Never>?
        var clipboardPublication: RecorderClipboardPublication?
        var pauses = 0
        func pause() { pauses += 1 }
    }

    class ControllerState {
        let model = Model()
        var exported = false
        let shareStrings = FeatureStrings.recorderShare(.enUS)
        enum NSSound { static func beep() {} }
        enum QuickToolHUD { static func show(icon: String, message: String) {} }
    }

    static func run(_ suite: TestSuite) {
        var finished = false
        Task { @MainActor in
            await checks(suite)
            finished = true
        }
        let deadline = Date().addingTimeInterval(10)
        while !finished && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.005))
        }
        suite.expect(finished, "recorder upload tests finish")
    }

    @MainActor static func checks(_ suite: TestSuite) async {
        let service = CaptureUploadService.shared

        func heldTransfer() async -> CheckedContinuation<CaptureUploadService.Outcome, Error>? {
            let deadline = Date().addingTimeInterval(5)
            while service.transfer == nil && Date() < deadline { await Task.yield() }
            defer { service.transfer = nil }
            return service.transfer
        }
        func finish(_ controller: Controller) async {
            let deadline = Date().addingTimeInterval(5)
            while controller.model.isExporting && Date() < deadline { await Task.yield() }
        }

        let accepted = Controller()
        accepted.model.document.exportFormat = RecorderSupport.ExportFormat.gif.rawValue
        accepted.upload()
        suite.expect(accepted.model.isExporting && accepted.model.pauses == 1
                && accepted.model.exportPhase == .compressing,
               "an upload pauses playback and starts by preparing the file")
        let acceptedTransfer = await heldTransfer()
        suite.expect(RecorderExporter.outputs.last == .gif && service.formats.last == .gif
                && accepted.model.exportPhase == .uploading,
               "with GIF picked, a GIF is made and sent as one")
        acceptedTransfer?.resume(returning: CaptureUploadService.Outcome(stored: false))
        await finish(accepted)
        suite.expect(!accepted.model.isExporting && service.announced.count == 1 && !accepted.exported
                && RecorderExporter.artifacts.last?.discarded == true,
               "a 202 is reported but keeps the close confirmation, and the staged file goes")

        let stored = Controller()
        stored.model.document.exportFormat = RecorderSupport.ExportFormat.video.rawValue
        stored.upload()
        await heldTransfer()?.resume(returning: CaptureUploadService.Outcome(stored: true))
        await finish(stored)
        suite.expect(RecorderExporter.outputs.last == .video && service.formats.last == .video
                && stored.exported && service.announced.count == 2,
               "a stored upload counts as saved, and video picked sends a video")

        let cancelled = Controller()
        cancelled.upload()
        let late = await heldTransfer()
        cancelled.model.cancelExport()
        late?.resume(returning: CaptureUploadService.Outcome(stored: true))
        await finish(cancelled)
        suite.expect(!cancelled.model.isExporting && cancelled.model.shareTask == nil
                && cancelled.model.exporter == nil,
               "an upload cancelled as its reply lands still releases the editor")
        suite.expect(!cancelled.exported && service.announced.count == 2
                && RecorderExporter.artifacts.last?.discarded == true,
               "an upload cancelled as its reply lands is not saved and copies no link")

        let refused = Controller()
        refused.upload()
        await heldTransfer()?.resume(throwing: CaptureUploadService.Failure.rejected(500))
        await finish(refused)
        suite.expect(!refused.exported && service.failures.count == 1 && service.announced.count == 2,
               "a refused upload is reported and not saved")

        RecorderExporter.failure = .tooLargeForSharing
        let large = Controller()
        large.model.document.exportFormat = RecorderSupport.ExportFormat.gif.rawValue
        let sent = service.formats.count
        large.upload()
        await finish(large)
        RecorderExporter.failure = nil
        suite.expect(!large.model.isExporting && !large.exported && service.formats.count == sent,
               "a file over the ceiling is refused before anything is sent")
    }
}
