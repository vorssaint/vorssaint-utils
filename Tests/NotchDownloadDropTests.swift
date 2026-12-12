// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Files dropped on the island's Downloads page: where they go, which of
/// them are copied, and the names they take beside existing files.
enum NotchDownloadDropTests {
    static func run(_ suite: TestSuite) {
        routing(suite)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("notch-download-drop-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: root) }
            try importable(suite, root: root)
            try destinations(suite, root: root)
        } catch { suite.expect(false, "download drop fixture failed: \(error)") }
    }

    private static func routing(_ suite: TestSuite) {
        suite.expect(NotchDownloadSupport.downloadsReceivesDrop(expanded: false, selected: .downloads,
                                                                showingSections: false, showingAppPanel: false)
                     && NotchDownloadSupport.downloadsReceivesDrop(expanded: true, selected: .downloads,
                                                                   showingSections: false, showingAppPanel: false),
                     "a drag that closed the island on Downloads still drops into the folder when it comes back")
        suite.expect(!NotchDownloadSupport.downloadsReceivesDrop(expanded: false, selected: .files,
                                                                 showingSections: false, showingAppPanel: false)
                     && !NotchDownloadSupport.downloadsReceivesDrop(expanded: true, selected: .downloads,
                                                                    showingSections: true, showingAppPanel: false)
                     && !NotchDownloadSupport.downloadsReceivesDrop(expanded: true, selected: .downloads,
                                                                    showingSections: false, showingAppPanel: true),
                     "other pages and the overlays on top of Downloads keep handing files to the Shelf")
        suite.expect(NotchDownloadSupport.dropTarget(showsDownloads: true, folderWatched: true,
                                                     carriesFiles: true, shelfAccepts: true) == .downloads,
                     "files dropped on the open Downloads page go to its folder, not the Shelf")
        suite.expect(NotchDownloadSupport.dropTarget(showsDownloads: true, folderWatched: true,
                                                     carriesFiles: true, shelfAccepts: false) == .downloads,
                     "the Downloads page takes files without the Shelf")
        suite.expect(NotchDownloadSupport.dropTarget(showsDownloads: true, folderWatched: true,
                                                     carriesFiles: false, shelfAccepts: true) == .shelf,
                     "text or links on the Downloads page still reach the Shelf as before")
        suite.expect(NotchDownloadSupport.dropTarget(showsDownloads: true, folderWatched: false,
                                                     carriesFiles: true, shelfAccepts: true) == .shelf,
                     "a Downloads page without a folder leaves drops to the Shelf")
        suite.expect(NotchDownloadSupport.dropTarget(showsDownloads: false, folderWatched: true,
                                                     carriesFiles: true, shelfAccepts: true) == .shelf,
                     "drops elsewhere on the island keep going to the Shelf")
        suite.expect(NotchDownloadSupport.dropTarget(showsDownloads: false, folderWatched: true,
                                                     carriesFiles: true, shelfAccepts: false) == nil,
                     "without the Shelf, the island refuses drops away from the Downloads page")
    }

    private static func importable(_ suite: TestSuite, root: URL) throws {
        let folder = root.appendingPathComponent("Downloads", isDirectory: true)
        let elsewhere = root.appendingPathComponent("Desktop", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        let outside = elsewhere.appendingPathComponent("report.pdf")
        let inside = folder.appendingPathComponent("already.zip")
        try Data([1]).write(to: outside)
        try Data([2]).write(to: inside)
        let link = root.appendingPathComponent("folder-link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder)

        let files = NotchDownloadSupport.importableFiles(
            [outside, inside, folder, root, link, outside, URL(string: "https://example.com/a.zip")!], into: folder)
        suite.expect(files == [outside], "only a file from elsewhere is copied in, once")
        suite.expect(NotchDownloadSupport.importableFiles([link.appendingPathComponent("already.zip")], into: folder).isEmpty,
                     "a file reached through a link to the folder is already there")
        suite.expect(NotchDownloadSupport.importableFiles([elsewhere], into: folder) == [elsewhere],
                     "a folder from elsewhere is copied in whole")
    }

    private static func destinations(_ suite: TestSuite, root: URL) throws {
        let folder = root.appendingPathComponent("Target", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data([1]).write(to: folder.appendingPathComponent("photo.jpg"))
        let first = root.appendingPathComponent("a/photo.jpg")
        let second = root.appendingPathComponent("b/photo.jpg")
        let fresh = root.appendingPathComponent("notes.txt")
        let bare = root.appendingPathComponent("Project")

        let names = NotchDownloadSupport.importDestinations(for: [fresh, first, second, bare], in: folder)
            .map(\.lastPathComponent)
        suite.expect(names == ["notes.txt", "photo 2.jpg", "photo 3.jpg", "Project"],
                     "dropped files keep their names and number around existing or earlier ones: \(names)")
        suite.expect(NotchDownloadSupport.importDestinations(for: [first], in: folder)
                        .allSatisfy { $0.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL },
                     "every dropped file lands directly in the watched folder")
        suite.expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("photo.jpg").path),
                     "choosing names never replaces an existing file")
    }
}
