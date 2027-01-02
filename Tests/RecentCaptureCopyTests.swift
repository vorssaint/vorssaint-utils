// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// The history and editor share a unique, named AppKit pasteboard. Only
/// synthetic pixels go through capture storage, rendering and publication.
extension ScreenshotClipboardTests {
    typealias ScreenshotEditorController = Editor

    enum L10n {
        static let shared = Language()
        struct Language { let language = AppLanguage.enUS }
    }

    enum AppFeature {
        case screenshot, screenRecorder
        static var available = true
        var isAvailable: Bool { Self.available }
    }

    enum ScreenshotService {
        static var beforeRender: (() -> Void)?
        static func flatten(_ capture: ScreenshotSelectionController.Capture,
                            downscaleTo1x: Bool) -> ScreenshotRenderer.Export? {
            precondition(!Thread.isMainThread)
            beforeRender?()
            return CaptureRenderer.flatten(capture, downscaleTo1x: downscaleTo1x)
        }
    }

    class HistoryState {
        final class Presentation {
            var visible = true
            func closePopover() { visible = false }
        }

        var popover = Presentation()
        func appDelegate() -> Presentation? { popover }
        func hideHistoryWindow() { popover.visible = false }

        let root: URL?
        let manager = FileManager.default
        var queue = DispatchQueue(label: "Vorssaint.Tests.RecentCaptureCopy")
        let generationLock = NSLock()
        let thumbnailCache = NSCache<NSString, NSImage>()
        var clearGeneration = 0
        var entries: [RecentCaptureEntry] = []
        var copyChangeCount: Int?
        var readingCopyCount = false
        let store: RecentCaptureStore
        init(_ url: URL) {
            root = url
            store = RecentCaptureStore(directoryURL: url)
        }
        func refreshPanelLayout() {}
        /// The history keeps one panel between openings. Never show it here.
        final class Panel: NSPanel {
            override func orderFrontRegardless() {}
            override func makeKey() {}
        }
        private lazy var panel = Panel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                       backing: .buffered, defer: true)
        func ensurePanel() -> NSPanel { panel }
        func position(_ panel: NSPanel, over anchor: NSWindow?) {}
        func installPanelMonitors(for panel: NSPanel) {}
    }

    private static func wait(_ seconds: TimeInterval = 3, until done: () -> Bool) -> Bool {
        let end = Date(timeIntervalSinceNow: seconds)
        while !done(), Date() < end {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.005))
        }
        return done()
    }

    private static func holdLane() -> DispatchSemaphore {
        let release = DispatchSemaphore(value: 0)
        GeneralPasteboardAccess.shared.async { _ = release.wait(timeout: .now() + 12) }
        return release
    }

    private static func legacyGradients(_ suite: TestSuite, in base: URL) throws {
        for color in [CGColorSpace.sRGB, CGColorSpace.displayP3] {
            guard let space = CGColorSpace(name: color) else {
                suite.expect(false, "the requested gradient profile is present")
                continue
            }
            for alpha: CGFloat in [1, 0.08] {
                let title = "\(color) gradient with alpha \(alpha)"
                let root = base.appendingPathComponent(UUID().uuidString, isDirectory: true)
                guard let context = CGContext(data: nil, width: 1177, height: 689,
                    bitsPerComponent: 8, bytesPerRow: 0, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                    let gradient = CGGradient(colorSpace: space,
                        colorComponents: [1, 0.05, 0.16, alpha, 0.13, 0.94, 0.7, 1],
                        locations: nil, count: 2) else {
                    suite.expect(false, "the fixture renders a \(title)")
                    continue
                }
                context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 1177, y: 689), options: [])
                let original = History(root)
                original.recordScreenshot(.init(image: context.makeImage()!, scale: 2, anchorRect: .zero))
                guard wait(until: { !original.entries.isEmpty }), var entry = original.entries.first else {
                    suite.expect(false, "history persists a \(title)")
                    continue
                }
                let persisted = RecentCaptureStore(directoryURL: root)
                suite.expect(persisted.loadIfNeeded() && persisted.entries == [entry], "reopen a \(title)")
                let board = NSPasteboard.general.contents
                func copyAndCheck(_ entry: RecentCaptureEntry, _ label: String) {
                    let service = History(root)
                    service.reload()
                    service.prepareForCopy()
                    guard wait(until: { service.entries.contains(entry) && service.copyChangeCount != nil }) else {
                        suite.expect(false, "the history loads a \(label) \(title)")
                        return
                    }
                    let count = board.changeCount
                    service.copy(entry)
                    let finished = wait { !service.isCopying && !service.readingCopyCount }
                    let image = board.data(forType: .png).flatMap { NSBitmapImageRep(data: $0) }
                    suite.expect(finished && board.changeCount != count && image?.pixelsWide == 1177
                                 && image?.pixelsHigh == 689, "copy a reopened \(label) \(title)")
                }
                copyAndCheck(entry, "current")
                entry.screenshotDigest = nil
                persisted.entries = [entry]
                suite.expect(persisted.persist(), "the old index can reference a \(title)")
                copyAndCheck(entry, "legacy")
            }
        }
    }

    static func recentCaptures(_ suite: TestSuite) {
        let manager = FileManager.default
        // Foundation shortens /private/var back to /var, itself a symlink.
        let base = URL(fileURLWithPath: "/private/tmp", isDirectory: true)
            .appendingPathComponent("RecentCopy-\(UUID().uuidString)", isDirectory: true)
        let root = base.appendingPathComponent("History", isDirectory: true)
        let copies = base.appendingPathComponent("Copies", isDirectory: true)
        let history = History(root)
        let board = NSPasteboard.general
        let contents = board.contents
        func replaceClipboard(_ value: String) {
            contents.clearContents()
            contents.setString(value, forType: .string)
        }
        func files() -> [String] { (try? manager.contentsOfDirectory(atPath: copies.path).sorted()) ?? [] }
        func ready(_ service: History) -> Bool {
            wait { !service.isCopying && service.copyChangeCount != nil && !service.readingCopyCount }
        }
        func record(_ width: Int) -> RecentCaptureEntry? {
            let context = CGContext(data: nil, width: width, height: 16,
                                    bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: 16))
            let prior = history.entries.first?.id
            history.recordScreenshot(.init(image: context.makeImage()!, scale: 2, anchorRect: .zero))
            guard wait(until: { history.entries.first?.id != prior }) else { return nil }
            return history.entries.first
        }
        func decoded(_ type: AppKit.NSPasteboard.PasteboardType) -> NSBitmapImageRep? {
            contents.data(forType: type).flatMap { NSBitmapImageRep(data: $0) }
        }
        defer {
            ScreenshotService.beforeRender = nil
            board.beforeCount = nil
            copyDirectory = nil
            board.acceptsWrites = true
            AppFeature.available = true
            try? manager.removeItem(at: base)
        }
        do {
            try manager.createDirectory(at: base, withIntermediateDirectories: false,
                                        attributes: [.posixPermissions: 0o700])
            copyDirectory = copies
            UserDefaults.standard.set(false, forKey: DefaultsKey.screenshotDownscale)
            UserDefaults.standard.set(false, forKey: DefaultsKey.screenshotCopyImageOnly)
            guard let first = record(40), let second = record(64),
                  let firstURL = first.screenshotURL(in: root), let secondURL = second.screenshotURL(in: root)
            else { suite.expect(false, "synthetic captures enter history"); return }
            let otherPNG = try Data(contentsOf: secondURL)
            let blocked = holdLane()
            history.prepareForCopy()
            history.copy(first)
            replaceClipboard("external before baseline")
            blocked.signal()
            suite.expect(ready(history) && contents.string(forType: .string) == "external before baseline"
                         && files().isEmpty, "a delayed first count cannot arm an earlier click")

            history.copy(first)
            suite.expect(ready(history) && !board.wroteOnMain, "publication finishes off the main thread")
            let url = contents.string(forType: .fileURL).flatMap { URL(string: $0) }
            suite.expect(url?.deletingLastPathComponent().path == copies.path
                         && url.flatMap { try? Data(contentsOf: $0) } == contents.data(forType: .png)
                         && decoded(.png)?.pixelsWide == 40 && decoded(.tiff)?.size.width == 20,
                         "a 2x screenshot copies the selected original and matching PNG, TIFF and file")
            let kept = files()
            replaceClipboard("newer while open")
            history.copy(second)
            suite.expect(ready(history) && wait { files() == kept }
                         && contents.string(forType: .string) == "newer while open",
                         "an already changed clipboard survives a stale request without orphan files")
            UserDefaults.standard.set(true, forKey: DefaultsKey.screenshotDownscale)
            UserDefaults.standard.set(true, forKey: DefaultsKey.screenshotCopyImageOnly)
            history.copy(second)
            suite.expect(ready(history) && decoded(.png)?.pixelsWide == 32
                         && decoded(.tiff)?.pixelsWide == 32 && decoded(.png)?.size.width == 32
                         && contents.string(forType: .fileURL) == nil && files() == kept,
                         "retry after a stale count succeeds with 1x image-only output")
            replaceClipboard("copied while the history was closed")
            _ = NSApplication.shared
            history.showHistoryWindow()
            suite.expect(ready(history), "opening the history again prepares Copy")
            history.copy(second)
            suite.expect(ready(history) && decoded(.png)?.pixelsWide == 32,
                         "the first Copy works after something else was copied")
            // Deliver the first job after the newer one, even though the
            // production history queue ordinarily runs the two in order.
            let delayed = history.queue
            delayed.suspend()
            history.copy(second)
            history.queue = DispatchQueue(label: "Vorssaint.Tests.NewerCopy")
            history.copy(first)
            suite.expect(ready(history) && decoded(.png)?.pixelsWide == 20, "the newer click finishes first")
            let afterNewer = contents.changeCount
            let drained = DispatchSemaphore(value: 0)
            delayed.async { drained.signal() }
            delayed.resume()
            suite.expect(drained.wait(timeout: .now() + 2) == .success && ready(history)
                         && contents.changeCount == afterNewer, "a late first job cannot replace a newer copy")
            UserDefaults.standard.set(false, forKey: DefaultsKey.screenshotDownscale)
            UserDefaults.standard.set(false, forKey: DefaultsKey.screenshotCopyImageOnly)

            let waiting = holdLane()
            history.copy(first)
            suite.expect(wait { history.staged != nil }, "an old click is queued with a staged screenshot")
            history.popover = HistoryState.Presentation()
            replaceClipboard("external during queue wait")
            waiting.signal()
            suite.expect(ready(history) && wait { files() == kept } && history.popover.visible
                         && contents.string(forType: .string) == "external during queue wait",
                         "a copy after the click and a reopened panel survive a blocked pasteboard lane")

            let doubleClick = holdLane()
            history.copy(first)
            suite.expect(wait { history.staged != nil }, "the first copy reaches the blocked lane")
            history.copy(second)
            suite.expect(wait { history.staged != nil },
                         "the second click can prepare while the first awaits publication")
            let messages = QuickToolHUD.messages.count
            history.popover = HistoryState.Presentation()
            doubleClick.signal()
            suite.expect(ready(history) && history.popover.visible && decoded(.png)?.pixelsWide == 64
                         && QuickToolHUD.messages.count == messages + 1
                         && wait { files().count == kept.count + 1 },
                         "only the newest click publishes, confirms and retains a staged file")

            let published = files()
            let replacementGate = holdLane()
            history.copy(first)
            suite.expect(wait { history.staged != nil }, "a staged file awaits the lane")
            if let staged = history.staged {
                let prior = contents.changeCount
                try otherPNG.write(to: staged, options: .atomic)
                replacementGate.signal()
                suite.expect(ready(history) && contents.changeCount == prior
                             && (try? Data(contentsOf: staged)) == otherPNG,
                             "a replaced staging file is neither published nor removed")
                try manager.removeItem(at: staged)
            } else {
                replacementGate.signal()
            }

            func duringCount(_ service: History, _ entry: RecentCaptureEntry,
                             _ change: () throws -> Void) rethrows {
                let reading = DispatchGroup()
                reading.enter()
                let resume = DispatchSemaphore(value: 0)
                defer { resume.signal() }
                board.beforeCount = {
                    board.beforeCount = nil
                    reading.leave()
                    _ = resume.wait(timeout: .now() + 4)
                }
                service.copy(entry)
                guard wait(until: { reading.wait(timeout: .now()) == .success }) else {
                    suite.expect(false, "the copy reaches its final count check")
                    return
                }
                try change()
            }

            let priorCount = contents.changeCount
            let beforeRace = QuickToolHUD.messages.count
            var replaced: URL?
            try duringCount(history, first) {
                guard let staged = history.staged else { throw CocoaError(.fileNoSuchFile) }
                replaced = staged
                try otherPNG.write(to: staged, options: .atomic)
            }
            suite.expect(ready(history) && contents.changeCount == priorCount
                         && replaced.flatMap { try? Data(contentsOf: $0) } == otherPNG,
                         "a file replaced during the count read is neither published nor deleted")
            if let replaced { try manager.removeItem(at: replaced) }
            try duringCount(history, first) {
                guard let staged = history.staged else { throw CocoaError(.fileNoSuchFile) }
                try manager.removeItem(at: staged)
            }
            suite.expect(ready(history) && contents.changeCount == priorCount && files() == published,
                         "cleanup during the count read cannot publish a missing URL")
            duringCount(history, first) { AppFeature.available = false }
            suite.expect(ready(history) && contents.changeCount == priorCount && wait { files() == published },
                         "disabling screenshots during the count read discards the prepared copy")
            AppFeature.available = true
            duringCount(history, first) { replaceClipboard("external during count") }
            suite.expect(ready(history) && contents.string(forType: .string) == "external during count"
                         && QuickToolHUD.messages.count == beforeRace && wait { files() == published },
                         "a newer clipboard survives the count read without a success HUD")
            duringCount(history, first) {
                UserDefaults.standard.set(true, forKey: DefaultsKey.screenshotCopyImageOnly)
                history.copy(second)
                suite.expect(wait { files() == published }, "cancellation releases the file while the read stalls")
            }
            suite.expect(ready(history) && decoded(.png)?.pixelsWide == 64
                         && contents.string(forType: .fileURL) == nil
                         && QuickToolHUD.messages.count == beforeRace + 1 && wait { files() == published },
                         "a second click cancels a first write even inside the pasteboard lane")
            UserDefaults.standard.set(false, forKey: DefaultsKey.screenshotCopyImageOnly)
            let priorMessages = QuickToolHUD.messages.count
            board.acceptsWrites = false
            history.copy(first)
            history.popover = HistoryState.Presentation()
            suite.expect(ready(history) && history.popover.visible && wait { files() == published }
                         && QuickToolHUD.messages.count == priorMessages,
                         "a failed write cleans its file without a success HUD")
            board.acceptsWrites = true

            let timeout = holdLane()
            history.copy(second)
            suite.expect(wait { history.staged != nil }, "the pending copy has a file before expiry")
            suite.expect(wait(7) { !history.isCopying && files() == published },
                         "expiry discards the queued file before the pasteboard lane resumes")
            replaceClipboard("after deadline")
            timeout.signal()
            suite.expect(ready(history) && contents.string(forType: .string) == "after deadline",
                         "an expired write cannot run when the lane resumes")
            UserDefaults.standard.set(true, forKey: DefaultsKey.screenshotCopyImageOnly)
            history.copy(first)
            suite.expect(ready(history) && decoded(.png)?.pixelsWide == 40, "a retry works after expiry")

            let restoredCache = base.appendingPathComponent("Restored", isDirectory: true)
            let restoredRoot = restoredCache.appendingPathComponent("History", isDirectory: true)
            try manager.createDirectory(at: restoredCache, withIntermediateDirectories: false)
            try manager.copyItem(at: root, to: restoredRoot)
            let restored = History(restoredRoot)
            restored.reload()
            restored.prepareForCopy()
            suite.expect(wait { restored.entries.count == 2 } && ready(restored),
                         "reopening a copied cache reconstructs the history with new file identities")
            restored.copy(second)
            suite.expect(ready(restored) && decoded(.png)?.pixelsWide == 64,
                         "a restored capture remains copyable without its previous device or inode")
            let beforePrune = contents.changeCount
            try duringCount(restored, second) {
                try manager.removeItem(at: restoredRoot.appendingPathComponent(secondURL.lastPathComponent))
                restored.reload()
                suite.expect(wait { restored.entries == [first] && !restored.isCopying },
                             "pruning the selected entry cancels the copy during the count read")
            }
            restored.prepareForCopy()
            suite.expect(ready(restored) && contents.changeCount == beforePrune,
                         "the pruned request cannot publish after the next entry takes its place")

            let redirected = base.appendingPathComponent("Redirected", isDirectory: true)
            try manager.createDirectory(at: redirected, withIntermediateDirectories: false)
            copyDirectory = restoredCache.appendingPathComponent("Copies", isDirectory: true)
            UserDefaults.standard.set(false, forKey: DefaultsKey.screenshotCopyImageOnly)
            ScreenshotService.beforeRender = {
                do {
                    try manager.moveItem(at: restoredCache, to: base.appendingPathComponent("Original"))
                    try manager.createSymbolicLink(at: restoredCache, withDestinationURL: redirected)
                } catch {
                    suite.expect(false, "redirect the synthetic cache during rendering: \(error)")
                }
            }
            restored.copy(first)
            suite.expect(ready(restored) && contents.changeCount == beforePrune
                         && (try? manager.destinationOfSymbolicLink(atPath: restoredCache.path)) != nil
                         && (try? manager.contentsOfDirectory(atPath: redirected.path)) == [],
                         "a cache redirected during rendering receives no staged screenshot")
            ScreenshotService.beforeRender = nil
            copyDirectory = copies
            UserDefaults.standard.set(true, forKey: DefaultsKey.screenshotCopyImageOnly)
            let oldRoot = base.appendingPathComponent("Legacy", isDirectory: true)
            let legacyStore = RecentCaptureStore(directoryURL: oldRoot)
            var legacy = first
            legacy.screenshotDigest = nil
            suite.expect(legacyStore.loadIfNeeded(), "legacy fixture opens")
            try manager.copyItem(at: firstURL, to: oldRoot.appendingPathComponent(firstURL.lastPathComponent))
            if let name = legacy.thumbnailName {
                try manager.copyItem(at: root.appendingPathComponent(name), to: oldRoot.appendingPathComponent(name))
            }
            legacyStore.entries = [legacy]
            suite.expect(legacyStore.persist(), "legacy fixture persists without a digest")
            let old = History(oldRoot)
            old.reload()
            old.prepareForCopy()
            suite.expect(wait { old.entries == [legacy] } && ready(old), "older history loads without migration")
            old.copy(legacy)
            suite.expect(ready(old) && decoded(.png)?.pixelsWide == 40, "an older capture is still copyable")
            let unchanged = contents.changeCount
            try duringCount(old, legacy) {
                try otherPNG.write(to: oldRoot.appendingPathComponent(firstURL.lastPathComponent), options: .atomic)
            }
            suite.expect(ready(old) && contents.changeCount == unchanged && files() == published,
                         "an image-only copy rejects a legacy source replaced during the count read")
            old.copy(legacy)
            suite.expect(ready(old) && contents.changeCount == unchanged,
                         "legacy captures reject a substituted file that no longer matches the thumbnail")
            try legacyGradients(suite, in: base)

            let movie = base.appendingPathComponent("Recording.mov")
            try Data("original".utf8).write(to: movie)
            let recording = RecentCaptureEntry(id: UUID(), kind: .recording, createdAt: Date(),
                screenshotName: nil, recordingPath: movie.path, thumbnailName: nil, scale: nil,
                anchorX: nil, anchorY: nil, anchorWidth: nil, anchorHeight: nil)
            history.entries.append(recording)
            try manager.moveItem(at: movie, to: base.appendingPathComponent("Moved.mov"))
            try Data("replacement".utf8).write(to: movie)
            replaceClipboard("keep")
            history.prepareForCopy()
            suite.expect(ready(history), "the next copy is armed")
            history.copy(recording)
            suite.expect(!history.isCopying && contents.string(forType: .string) == "keep",
                         "path-only recordings never publish another file at the old name")
            AppFeature.available = false
            history.copy(first)
            suite.expect(!history.isCopying, "a disabled screenshot feature cannot start copying")
            AppFeature.available = true

            try manager.moveItem(at: firstURL, to: base.appendingPathComponent("Moved.png"))
            history.copy(first)
            suite.expect(ready(history) && contents.string(forType: .string) == "keep",
                         "a moved capture is not copied")
            try otherPNG.write(to: firstURL)
            history.copy(first)
            suite.expect(ready(history) && contents.string(forType: .string) == "keep",
                         "a valid PNG substituted at the old path is rejected")
            let reopened = History(root)
            reopened.reload()
            reopened.prepareForCopy()
            suite.expect(wait { reopened.entries.contains(first) } && ready(reopened), "the index reopens")
            reopened.copy(first)
            suite.expect(ready(reopened) && contents.string(forType: .string) == "keep",
                         "a replacement cannot become the original after reopening the cache")
            try manager.removeItem(at: firstURL)
            try manager.createSymbolicLink(at: firstURL, withDestinationURL: secondURL)
            history.copy(first)
            suite.expect(ready(history) && contents.string(forType: .string) == "keep"
                         && RecentCaptureFileVersion.at(firstURL) == nil,
                         "a symlink to a real capture cannot redirect a copy")

            let gate = holdLane()
            UserDefaults.standard.set(false, forKey: DefaultsKey.screenshotCopyImageOnly)
            history.copy(second)
            suite.expect(wait { history.staged != nil }, "the remaining screenshot stages")
            let beforeRemoval = QuickToolHUD.messages.count
            history.remove(second)
            suite.expect(wait { files() == published && !history.entries.contains(second) },
                         "removing a queued entry releases its staged file immediately")
            gate.signal()
            history.prepareForCopy()
            suite.expect(ready(history) && contents.string(forType: .string) == "keep"
                         && QuickToolHUD.messages.count == beforeRemoval,
                         "a callback after removal cannot publish a deleted capture")
            guard let last = record(80) else { suite.expect(false, "the last capture enters history"); return }
            let entered = DispatchSemaphore(value: 0)
            let release = DispatchSemaphore(value: 0)
            ScreenshotService.beforeRender = {
                entered.signal()
                _ = release.wait(timeout: .now() + 3)
            }
            history.copy(last)
            suite.expect(entered.wait(timeout: .now() + 2) == .success, "rendering starts off main")
            let beforeClear = QuickToolHUD.messages.count
            history.clear()
            release.signal()
            suite.expect(wait { history.entries.isEmpty } && !history.isCopying
                         && contents.string(forType: .string) == "keep" && files() == published
                         && QuickToolHUD.messages.count == beforeClear,
                         "clearing during rendering cancels the copy and all late success callbacks")
        } catch {
            suite.expect(false, "recent screenshot copy fixtures: \(error)")
        }
    }
}
