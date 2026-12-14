// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import Darwin
import Foundation

enum RecorderProjectTests {
    static func run(_ suite: TestSuite) {
        for language in AppLanguage.allCases {
            let labels = RecorderProjectStrings.localized(language)
            let strings = [labels.projects, labels.empty, labels.refresh, labels.saveBeforeClosing,
                           labels.closeWithoutSaving, labels.save, labels.open, labels.export, labels.autosave,
                           labels.replace, labels.voiceover, labels.alignment, labels.saveFailed, labels.openFailed]
            suite.expect(strings.allSatisfy { !$0.isEmpty }, "project controls have labels in \(language)")
        }
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            defer { done.signal() }
            do { try await exercise(suite) }
            catch { suite.expect(false, "project round trip failed: \(error)") }
        }
        suite.expect(done.wait(timeout: .now() + 90) == .success, "project tests finish")
    }

    private static func exercise(_ suite: TestSuite) async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let library = root.appendingPathComponent("Library")
        let store = RecorderTakeStore(root: root.appendingPathComponent("Working", isDirectory: true))
        let empty = try RecorderProject.entries(in: library)
        suite.expect(empty.isEmpty && !fm.fileExists(atPath: library.path),
                     "opening an empty library does not create folders")
        let original = try await RecorderExportEndingTests.record(slots: [0, 10, 20, 30],
            seconds: 1, sound: true, in: root.appendingPathComponent("Initial"))
        let master = try Data(contentsOf: original.videoURL)
        let pointer = Data([1, 2, 3])
        try pointer.write(to: original.pointerURL)
        try Data("[]".utf8).write(to: original.typingURL)
        let logo = original.folder.appendingPathComponent("logo.png")
        let bytes = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=")!
        try bytes.write(to: logo)
        var edit = RecorderEditDocument(trimStart: 0.1, trimEnd: 0.9,
            backdrop: ScreenshotSupport.BackdropStyle(kind: .image, imagePath: logo.path).encoded(),
            images: [RecorderImageOverlay(path: logo.path, start: 0, end: 1)], systemAudioGain: 0.21)
        let first = try RecorderProject.create(named: "Test", from: original, document: edit, in: library)
        for bad in ["", "..", "outside/project", "Test"] {
            let duplicate = try? RecorderProject.create(named: bad, from: original, document: edit, in: library)
            suite.expect(duplicate == nil, "invalid or duplicate project names cannot overwrite a project")
        }
        let replacement = UUID()
        edit.microphoneReplacement = replacement
        guard let url = edit.audioFiles(in: original.folder)[.microphone],
              let writer = RecorderWriter(url: url, pixelSize: .zero, audioOnly: true,
            frameRate: 60, capturesSystemAudio: true, capturesMicrophone: false, pauseClock: RecorderPauseClock()),
              writer.start() else { throw RecorderCaptureRateTests.FixtureFailure.writerFailed }
        writer.beginSession(at: .zero)
        for i in 0..<50 {
            let time = CMTime(value: Int64(i), timescale: 100)
            let sample = RecorderSampleTimingTests.audio(count: 480, time: time)
            try await RecorderExportEndingTests.feed(sample, kind: .systemAudio, to: writer)
        }
        guard await writer.finish(at: CMTime(value: 1, timescale: 2)) else {
            throw RecorderCaptureRateTests.FixtureFailure.writerFailed
        }
        let music = UUID()
        edit.systemReplacement = music
        guard let imported = edit.audioFiles(in: original.folder)[.system] else {
            throw RecorderCaptureRateTests.FixtureFailure.readFailed
        }
        try await RecorderProject.importAudio(url, to: imported)
        let lease = try RecorderDirectoryLease.acquire(first.folder)
        let racing = try? first.update(from: original, document: edit)
        close(lease)
        suite.expect(racing == nil, "a second writer cannot pass the same revision check during a save")
        let saved = try first.update(from: original, document: edit)
        let stale = try? first.update(from: original, document: RecorderEditDocument())
        suite.expect(stale == nil, "a stale editor cannot overwrite a newer save")
        var missing = edit
        missing.systemReplacement = UUID()
        let broken = try? saved.update(from: original, document: missing)
        suite.expect(broken == nil, "missing audio fails before committing edits")
        store.delete(original)
        let moved = library.appendingPathComponent("Moved", isDirectory: true)
        try fm.moveItem(at: saved.folder, to: moved)
        let entries = try RecorderProject.entries(in: library)
        suite.expect(entries.count == 1 && entries.first?.folder.standardizedFileURL.path == moved.standardizedFileURL.path, "history finds a renamed project")
        guard let entry = entries.first else { throw RecorderCaptureRateTests.FixtureFailure.readFailed }
        suite.expect(entry.canOpen, "the library offers a valid project for editing")
        let preview = await RecorderProject.preview(entry)
        suite.expect(preview != nil, "history has a thumbnail")
        let (_, take) = try await RecorderProject.open(moved, store: store)
        let reopened = try JSONDecoder().decode(RecorderEditDocument.self, from: Data(contentsOf: take.editURL))
        suite.expect(reopened.systemAudioGain == 0.21 && reopened.trimStart == 0.1
                     && reopened.microphoneReplacement == replacement && reopened.systemReplacement == music, "all saved edits survive reopening")
        suite.expect((try? Data(contentsOf: take.videoURL)) == master
                     && (try? Data(contentsOf: take.pointerURL)) == pointer && fm.fileExists(atPath: take.typingURL.path),
                     "the original media, typing and pointer survive closing and moving")
        let image = URL(fileURLWithPath: reopened.images[0].path)
        suite.expect((try? Data(contentsOf: image)) == bytes && reopened.resolvedBackdrop.imagePath == image.path,
                     "images and backdrops use private copies")
        let files = reopened.audioFiles(in: take.folder)
        let output = await RecorderComposition.build(from: AVURLAsset(url: take.videoURL),
            ranges: reopened.keptRanges(duration: 1), includesAudio: true, replacements: files)
        suite.expect(output?.audioTrackIDs.count == 2, "a new microphone track coexists with the system track")
        let exportURL = root.appendingPathComponent("output.mp4")
        let error = await RecorderExporter().export(take: take, document: reopened, output: .video,
                                                     to: exportURL) { _ in }
        let tracks = try await AVURLAsset(url: exportURL).loadTracks(withMediaType: .audio)
        suite.expect(error == nil && tracks.count == 1, "a restored project renders a mixed MP4")
        let restore = RecorderEditDocument()
        suite.expect(restore.audioFiles(in: take.folder).isEmpty && restore.replacesAudio(comparedTo: reopened),
                     "restoring original sources clears both sidecars and rebuilds the timeline")
        let noFile = await RecorderComposition.build(from: AVURLAsset(url: take.videoURL),
            ranges: [0...0.4], includesAudio: true, replacements: [.system: root.appendingPathComponent("gone.m4a")])
        suite.expect(noFile == nil, "a missing audio replacement never falls back to private original audio")
        store.delete(take)
        let masterURL = moved.appendingPathComponent(RecorderSupport.takeVideoName)
        suite.expect((try? Data(contentsOf: masterURL)) == master, "closing a reopened take keeps the project intact")
        try fm.removeItem(at: masterURL)
        let missingMaster = try RecorderProject.entries(in: library)
        suite.expect(missingMaster.count == 1 && missingMaster.first?.canOpen == false,
                     "a missing master stays visible for recovery in Finder")
        try fm.createSymbolicLink(at: masterURL, withDestinationURL: exportURL)
        let unsafe = try? await RecorderProject.open(moved, store: store)
        suite.expect(unsafe == nil && store.takes().isEmpty, "a symlink cannot import unrelated media or leak a take")
        try fm.removeItem(at: masterURL)
        try master.write(to: masterURL)
        try Data("{}".utf8).write(to: moved.appendingPathComponent("project.json"))
        let invalid = try RecorderProject.entries(in: library)
        suite.expect(invalid.first?.canOpen == false, "a damaged manifest cannot be opened as a new project")
    }
}
