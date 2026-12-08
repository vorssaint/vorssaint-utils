// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import Foundation

/// The production poll, metadata/text reader and history mutations run against
/// a private pasteboard. App attribution, delivery timing and disk writes are
/// inert; these checks do not read or replace the user's clipboard.
private typealias RealClipboardFileCapture = ClipboardHistoryFileCapture

enum ClipboardCaptureRestoreTests {
    class Fixture: ClipboardPreviewContract.Fixture {
        enum NSPasteboard {
            typealias PasteboardType = AppKit.NSPasteboard.PasteboardType
            static let general = AppKit.NSPasteboard.withUniqueName()
        }
        final class Sources {
            static let shared = Sources()
            var excluded = false
            var bundleID = "com.example.editor"
            var lastRemote = false
            func setHistoryRunning(_ running: Bool) {}
            func sourceSinceLastCheck(declared: String?, remote: Bool,
                                      historyPanelIsKey: Bool, historyPanelClosing: Bool)
                -> (excluded: Bool, bundleID: String?, fromHistoryPanel: Bool) {
                lastRemote = remote
                return (excluded, bundleID, false)
            }
        }
        typealias ClipboardIgnoredApps = Sources
        enum ClipboardHistoryFileCapture {
            static var scheduled = 0
            static var defersCompletion = false
            static var pending: [([ClipboardCapturedFile]) -> Void] = []
            static func captureAsync(_ urls: [URL], completion: @escaping ([ClipboardCapturedFile]) -> Void) {
                scheduled += 1
                if defersCompletion { pending.append(completion) }
                else { RealClipboardFileCapture.captureAsync(urls, completion: completion) }
            }
        }
        enum ClipboardFileStore {
            struct Batch {
                let references: [ClipboardHistoryFileReference]
                func finish(keeping: Bool) {}
            }
            static func persist(_ files: [ClipboardCapturedFile],
                                previous: [ClipboardHistoryFileReference],
                                completion: @escaping (Batch) -> Void) {}
        }
        final class Lane {
            static let shared = Lane()
            var defersDelivery = false
            var pending: (() -> Void)?
            func async<T>(timeout: TimeInterval,
                          _ work: @escaping (_ isExpired: () -> Bool) -> T?,
                          then completion: @escaping (T?) -> Void,
                          didFinish: @escaping (T?) -> Void) {
                let value = work { false }
                let deliver = { didFinish(value); completion(value) }
                if defersDelivery { pending = deliver } else { deliver() }
            }
        }
        typealias GeneralPasteboardAccess = Lane
        var isRunning = true
        var lastChangeCount = 0
        var captureState = ClipboardHistoryCaptureState()
        var panel: NSPanel?
        var timer: Timer?
        var retentionTimer: Timer?
        static let pasteboardTimeout: TimeInterval = 5
        var capturedImageSizes: [CGSize] = []
        var capturedFilePaths: [String] = []
        static func sha256Hex(_ data: Data) -> String { data.base64EncodedString() }
        func promoteFiles(_ paths: [String], urls: [URL] = [], source: String?, keepsSource: Bool) {
            capturedFilePaths = paths
        }
        func promoteImage(_ image: (data: Data, width: Int, height: Int), source: String?, keepsSource: Bool) {
            capturedImageSizes.append(CGSize(width: image.width, height: image.height))
        }
    }

    private final class PromisedFileName: NSObject, NSPasteboardItemDataProvider {
        var reads = 0
        func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem,
                        provideDataForType type: NSPasteboard.PasteboardType) {
            reads += 1
            item.setString("report.xlsx", forType: type)
        }
    }

    static func run(_ suite: TestSuite) {
        let board = Fixture.NSPasteboard.general
        let transient = "org.nspasteboard.TransientType"
        defer {
            board.releaseGlobally()
            Fixture.UserDefaults.standard.skipSensitive = false
            Fixture.UserDefaults.standard.includeImages = false
            Fixture.Lane.shared.pending = nil
            Fixture.Lane.shared.defersDelivery = false
        }
        func start() -> Service {
            board.clearContents()
            Fixture.Sources.shared.excluded = false
            Fixture.Sources.shared.bundleID = "com.example.editor"
            Fixture.UserDefaults.standard.skipSensitive = false
            let service = Service()
            service.captureIfChanged()
            return service
        }
        func copy(_ text: String, to service: Service, mark: String? = nil) {
            board.clearContents()
            board.setString(text, forType: .string)
            if let mark { board.setString("1", forType: AppKit.NSPasteboard.PasteboardType(mark)) }
            service.captureIfChanged()
        }
        let ordinary = start()
        var ordinaryNotices: [String] = []
        let ordinarySubscription = ordinary.capturedEntry.sink { ordinaryNotices.append($0.text) }
        defer { ordinarySubscription.cancel() }
        copy("A", to: ordinary)
        copy("B", to: ordinary)
        let b = ordinary.entries.first { $0.text == "B" }!
        copy("A", to: ordinary)
        suite.expect(ordinary.entries.map(\.text) == ["A", "B"]
                     && ordinary.entries.contains { $0.id == b.id },
                     "ordinary A-B-A copies keep the intermediate history entry")
        suite.expect(ordinaryNotices == ["A", "B", "A"],
                     "ordinary repeated copies keep their copy notices")

        for mark in [transient, "org.nspasteboard.AutoGeneratedType"] {
            let service = start()
            var notices = 0
            let subscription = service.capturedEntry.sink { _ in notices += 1 }
            defer { subscription.cancel() }
            copy("A", to: service)
            let original = service.latestPasteboardEntry!
            Fixture.Sources.shared.bundleID = "com.example.dictation"
            copy("Temporary text", to: service, mark: mark)
            let deadline = service.pendingRestore?.at
            suite.expect(service.entries.map(\.text) == ["A"] && service.latestPasteboardEntry == nil,
                         "marked temporary text is neither stored nor previewed")
            service.captureIfChanged()
            copy("More temporary text", to: service, mark: mark)
            suite.expect(deadline != nil && service.pendingRestore?.at == deadline,
                         "successive marked writes keep the original restore deadline")
            copy("A", to: service)
            suite.expect(service.latestPasteboardEntry?.id == original.id
                         && service.latestPasteboardEntry?.sourceBundleID == original.sourceBundleID
                         && notices == 1 && service.pendingRestore == nil,
                         "a marked temporary write restores the saved entry without another notice")
        }

        for excluded in [false, true] {
            let service = start()
            var notices = 0
            let subscription = service.capturedEntry.sink { _ in notices += 1 }
            defer { subscription.cancel() }
            copy("A", to: service)
            Fixture.Sources.shared.excluded = excluded
            copy("Hidden text", to: service,
                 mark: excluded ? nil : "org.nspasteboard.ConcealedType")
            Fixture.Sources.shared.excluded = false
            copy("A", to: service)
            suite.expect(service.entries.map(\.text) == ["A"] && notices == 2,
                         "an ignored or concealed write does not prove a temporary restore")
        }

        let credential = "export GITHUB_TOKEN=exampleCredential"
        for precedingWrite in ["repeated", "ordinary", "transient"] {
            let service = start()
            copy(credential, to: service)
            switch precedingWrite {
            case "repeated":
                // Two writes between polls are still ordinary copies.
                board.clearContents()
                board.setString(credential, forType: .string)
            case "ordinary":
                copy("Ordinary text", to: service)
            default:
                copy("Temporary text", to: service, mark: transient)
            }
            Fixture.UserDefaults.standard.skipSensitive = true
            copy(credential, to: service)
            suite.expect(service.latestPasteboardEntry == nil
                         && service.entries.count == (precedingWrite == "ordinary" ? 2 : 1),
                         "the sensitive filter blocks a re-copy after a \(precedingWrite) write without removing history")
        }

        for boundary in ["expired", "stopped", "server restarted"] {
            let service = start()
            var notices = 0
            let subscription = service.capturedEntry.sink { _ in notices += 1 }
            defer { subscription.cancel() }
            copy("A", to: service)
            copy("Temporary text", to: service, mark: transient)
            switch boundary {
            case "expired":
                service.pendingRestore?.at = Date().addingTimeInterval(-ClipboardHistoryPasteRestore.window - 1)
            case "stopped":
                service.stop()
                suite.expect(service.pendingRestore == nil, "stopping history clears its pending restore")
                service.isRunning = true
                service.captureState.restart()
                service.captureIfChanged()
            default:
                service.lastChangeCount = Int.max
            }
            copy("A", to: service)
            suite.expect(notices == 2 && service.latestPasteboardEntry?.text == "A",
                         "a restore after history \(boundary) is handled as a fresh copy")
        }

        let stopped = start()
        copy("A", to: stopped)
        Fixture.Lane.shared.defersDelivery = true
        copy("Late copy", to: stopped)
        stopped.stop()
        Fixture.Lane.shared.pending?()
        suite.expect(stopped.entries.map(\.text) == ["A"] && stopped.latestPasteboardEntry == nil,
                     "a delayed capture cannot restore or record content after history stops")
        Fixture.Lane.shared.pending = nil
        Fixture.Lane.shared.defersDelivery = false
        baselineFiles(suite, board: board)
        restoredFilesRefreshCapture(suite, board: board)
        recaptureRejectsOlderCompletion(suite)

        Fixture.Lane.shared.defersDelivery = false
        defer { Fixture.UserDefaults.standard.includeImages = false }
        let pixels = ScreenshotCanvasSupportTests.image(width: 2, height: 2)
        guard let tiff = NSBitmapImageRep(cgImage: pixels).tiffRepresentation else {
            suite.expect(false, "the private clipboard image fixture encodes as TIFF")
            return
        }
        func writeCells(_ text: String, html: String? = nil) {
            board.clearContents()
            board.setString(text, forType: .string)
            if let html {
                board.setData(Data(html.utf8), forType: .html)
            } else {
                board.setData(Data(text.utf8), forType: .tabularText)
            }
            board.setData(tiff, forType: .tiff)
        }

        for includeImages in [false, true] {
            Fixture.UserDefaults.standard.includeImages = includeImages
            let singleCell = start()
            writeCells(" B1 ", html: "<table><tr><td> B1 </td></tr></table>")
            singleCell.captureIfChanged()
            suite.expect(singleCell.latestPasteboardEntry?.text == " B1 " && singleCell.capturedImageSizes.isEmpty,
                         "a single HTML table cell preserves its contents when image capture is \(includeImages)")
        }

        let largeText = String(repeating: "data\t", count: ClipboardHistoryEditing.maxCharacters / 5 + 1)
        let large = start()
        writeCells(largeText)
        large.captureIfChanged()
        suite.expect(large.entries.isEmpty && large.capturedImageSizes == [CGSize(width: 2, height: 2)],
                     "a grid above the text limit still captures its available picture")
        let filtered = start()
        Fixture.UserDefaults.standard.skipSensitive = true
        writeCells("\texampleTestPass12345!!\t")
        filtered.captureIfChanged()
        suite.expect(filtered.entries.isEmpty && filtered.capturedImageSizes.isEmpty,
                     "filtering sensitive grid text does not save it as a picture")
        writeCells(credential + "\t" + largeText)
        filtered.captureIfChanged()
        suite.expect(filtered.entries.isEmpty && filtered.capturedImageSizes.isEmpty,
                     "an oversized grid containing a credential cannot fall back to a picture with filtering on")

        let file = start()
        let fileURL = URL(fileURLWithPath: "/tmp/report.xlsx")
        let provider = PromisedFileName()
        let fileItem = NSPasteboardItem()
        fileItem.setString(fileURL.absoluteString, forType: .fileURL)
        fileItem.setDataProvider(provider, forTypes: [.string])
        board.clearContents()
        suite.expect(board.writeObjects([fileItem]), "the private clipboard accepts a file with a promised name")
        file.captureIfChanged()
        suite.expect(file.capturedFilePaths == [fileURL.standardizedFileURL.path] && provider.reads == 0,
                     "copying a file captures its URL without requesting its promised plain-text name")

        let wrapper = FileWrapper(regularFileWithContents: tiff)
        wrapper.preferredFilename = "picture.tiff"
        let attachment = NSAttributedString(attachment: NSTextAttachment(fileWrapper: wrapper))
        let rtfd = attachment.rtfd(from: NSRange(location: 0, length: attachment.length), documentAttributes: [:])
        suite.expect(rtfd != nil, "the image fixture encodes as an RTFD attachment")
        for webImage in [false, true] {
            let picture = start()
            board.clearContents()
            board.setData(tiff, forType: .tiff)
            if webImage {
                let url = "https://example.com/picture.png"
                board.setString(url, forType: .URL)
                board.setString(url, forType: .string)
                board.setData(rtfd, forType: .rtfd)
                board.setString("<img src='\(url)'>", forType: .html)
            }
            picture.captureIfChanged()
            suite.expect(picture.entries.isEmpty && picture.capturedImageSizes == [CGSize(width: 2, height: 2)],
                         "a copied picture stays an image with or without browser URL and attachment formats")
        }

        let spreadsheet = start()
        let cells = "\tB1\r\nA2\t"
        writeCells(cells)
        board.setString("B1\r\nA2", forType: .string)
        spreadsheet.captureIfChanged()
        guard let table = spreadsheet.latestPasteboardEntry else {
            suite.expect(false, "the spreadsheet with a TIFF preview enters history as text")
            return
        }
        suite.expect(table.kind == .text && table.text == cells && spreadsheet.capturedImageSizes.isEmpty,
                     "a spreadsheet copy preserves blank edge cells and row separators")
        copy("B1\r\nA2", to: spreadsheet)
        writeCells(cells)
        spreadsheet.captureIfChanged()
        suite.expect(spreadsheet.entries.count == 2 && spreadsheet.latestPasteboardEntry?.id == table.id,
                     "the tabular representation reuses the exact grid without merging a differently shaped copy")
        var restoreNotices = 0
        let restoreSubscription = spreadsheet.capturedEntry.sink { _ in restoreNotices += 1 }
        defer { restoreSubscription.cancel() }
        copy("Temporary text", to: spreadsheet, mark: transient)
        let write = ClipboardHistoryWrite.text(table.text).write(to: board, isExpired: { false })
        suite.expect(write?.succeeded == true && board.string(forType: .string) == cells,
                     "pasting the saved entry writes the original cells and separators to the private clipboard")
        spreadsheet.captureIfChanged()
        suite.expect(spreadsheet.latestPasteboardEntry?.id == table.id && restoreNotices == 0,
                     "restoring only the plain text matches the saved grid without another capture notice")
        spreadsheet.stop()
        spreadsheet.isRunning = true
        spreadsheet.captureState.restart()
        spreadsheet.captureIfChanged()
        suite.expect(spreadsheet.latestPasteboardEntry?.id == table.id,
                     "a fresh baseline recognizes the exact grid previously written as plain text")

        let link = "https://example.org/café"
        writeCells(link)
        spreadsheet.captureIfChanged()
        let linkID = spreadsheet.latestPasteboardEntry?.id
        copy(link, to: spreadsheet)
        suite.expect(linkID != nil && spreadsheet.latestPasteboardEntry?.id == linkID
                     && spreadsheet.latestPasteboardEntry?.text == link,
                     "republishing a URL cell as plain text keeps its literal spelling and identity")
    }

    private static func recaptureRejectsOlderCompletion(_ suite: TestSuite) {
        let capture = Fixture.ClipboardHistoryFileCapture.self
        capture.defersCompletion = true
        capture.pending = []
        defer { capture.defersCompletion = false; capture.pending = [] }
        let url = URL(fileURLWithPath: "/tmp/recaptured-file.txt")
        let entry = ClipboardHistoryEntry(text: "", kind: .files, filePaths: [url.path])
        let service = Service()
        service.setEntries([entry])
        service.retainFileResources([url], for: entry.id)
        service.retainFileResources([url], for: entry.id)
        guard capture.pending.count == 2 else {
            suite.expect(false, "both file reads were scheduled")
            return
        }
        let older = ClipboardCapturedFile(url: url,
            reference: ClipboardHistoryFileReference(path: url.path, bookmark: Data([1]), snapshotDirectory: nil),
            snapshot: nil)
        let newer = ClipboardCapturedFile(url: url,
            reference: ClipboardHistoryFileReference(path: url.path, bookmark: Data([2]), snapshotDirectory: nil),
            snapshot: nil)
        capture.pending[0]([older])
        suite.expect(service.entries[0].fileReferences.isEmpty,
                     "an older baseline file read cannot attach to a newer capture with the same timestamp")
        capture.pending[1]([newer])
        suite.expect(service.entries[0].fileReferences.first?.bookmark == Data([2]),
                     "the newest baseline file read attaches to the matching entry")
    }

    private static func restoredFilesRefreshCapture(_ suite: TestSuite, board: AppKit.NSPasteboard) {
        let capture = Fixture.ClipboardHistoryFileCapture.self
        capture.defersCompletion = true
        capture.pending = []
        Fixture.UserDefaults.standard.includeImages = true
        Fixture.Sources.shared.excluded = false
        defer {
            capture.defersCompletion = false
            capture.pending = []
            Fixture.UserDefaults.standard.includeImages = false
        }
        let url = URL(fileURLWithPath: "/tmp/restored-file.pdf")
        let old = ClipboardHistoryFileReference(path: url.path, bookmark: Data([1]), snapshotDirectory: UUID().uuidString)
        let entry = ClipboardHistoryEntry(text: "", kind: .files, filePaths: [url.path], fileReferences: [old])
        let service = Service()
        service.setEntries([entry])
        service.captureState.didBaseline()
        service.lastChangeCount = board.changeCount
        board.clearContents()
        service.pendingRestore = (entry, Date())
        board.writeObjects([url as NSURL])
        service.captureIfChanged()
        suite.expect(capture.pending.count == 1 && service.entries[0].fileReferences.isEmpty,
                     "restored file paths trigger a fresh capture and clear unverified previous bytes")
    }

    private static func baselineFiles(_ suite: TestSuite, board: AppKit.NSPasteboard) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("baseline-\(UUID()).pdf")
        defer {
            try? FileManager.default.removeItem(at: url)
            Fixture.UserDefaults.standard.includeImages = false
            Fixture.Sources.shared.excluded = false
        }
        do {
            try Data("%PDF-1.4\noriginal copy\n".utf8).write(to: url)
            var original = ClipboardHistoryEntry(text: "", copiedAt: .distantPast, pinnedAt: .distantPast,
                                                 kind: .files, filePaths: [url.path])
            original.sourceBundleID = "com.tencent.xinWeChat"
            let other = ClipboardHistoryEntry(text: "another saved entry")
            Fixture.UserDefaults.standard.includeImages = true
            for excluded in [false, true] {
                board.clearContents()
                board.writeObjects([url as NSURL])
                board.setString("com.example.current", forType: .source)
                if excluded { board.setString("1", forType: .remoteClipboard) }
                Fixture.Sources.shared.excluded = excluded
                let service = Service()
                Fixture.ClipboardHistoryFileCapture.scheduled = 0
                service.setEntries([other, original])
                var notices = 0
                let subscription = service.capturedEntry.sink { _ in notices += 1 }
                service.captureIfChanged()
                if !excluded {
                    let deadline = Date().addingTimeInterval(5)
                    while service.entries[1].fileReferences.isEmpty && Date() < deadline {
                        RunLoop.current.run(until: Date().addingTimeInterval(0.005))
                    }
                }
                let repaired = service.entries[1]
                suite.expect(service.entries.map(\.id) == [other.id, original.id]
                             && repaired.copiedAt == original.copiedAt && repaired.pinnedAt == original.pinnedAt
                             && repaired.sourceBundleID == original.sourceBundleID && notices == 0,
                             "baseline file access repair preserves history identity, order, timing, source and notices")
                suite.expect(excluded ? repaired.fileReferences.isEmpty : repaired.fileReferences.first?.bookmark != nil,
                             "baseline repairs access only after the current source passes exclusions")
                suite.expect(Fixture.ClipboardHistoryFileCapture.scheduled == (excluded ? 0 : 1),
                             "excluded sources never schedule a file-content read")
                suite.expect(Fixture.Sources.shared.lastRemote == excluded,
                             "baseline file admission checks remote clipboard metadata before retaining contents")
                subscription.cancel()
            }
        } catch { suite.expect(false, "baseline file fixture: \(error)") }
    }

}
