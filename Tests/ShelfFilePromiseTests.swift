// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// AppKit restricts its real receive method to a live drag destination callback.
/// This receiver supplies those callbacks on the requested queue; the transfer,
/// coordinated-reader copy boundary, filesystem and cancellation code are real.
enum ShelfFilePromiseTests {
    final class Receiver: NSFilePromiseReceiver {
        let names: [String]
        private(set) var destination: URL?
        private var reader: ((URL, Error?) -> Void)?
        private var queue: OperationQueue?
        var finishDuringReceive = false
        var types = ["public.data"]
        override var fileTypes: [String] { types }
        override var fileNames: [String] { destination == nil ? [] : names }
        init(_ names: [String]) { self.names = names; super.init() }
        required init?(pasteboardPropertyList: Any, ofType: NSPasteboard.PasteboardType) { return nil }
        override func receivePromisedFiles(atDestination destinationDir: URL,
                                           options: [AnyHashable: Any] = [:],
                                           operationQueue: OperationQueue,
                                           reader: @escaping (URL, Error?) -> Void) {
            destination = destinationDir
            queue = operationQueue
            self.reader = reader
            if finishDuringReceive { send(0); drain() }
        }
        func send(_ index: Int, text: String = "complete", error: Error? = nil, url: URL? = nil) {
            let destination = url ?? destination!.appendingPathComponent(names[index])
            queue!.addOperation { [reader] in
                if error == nil, url == nil { try! Data(text.utf8).write(to: destination) }
                reader?(destination, error)
            }
        }
        func drain() { queue?.waitUntilAllOperationsAreFinished() }
    }

    private final class SlowImage: NSPasteboardItem {
        let started = DispatchSemaphore(value: 0)
        let resumeRead = DispatchSemaphore(value: 0)
        let finished = DispatchSemaphore(value: 0)
        var readOnMain = false
        override func data(forType type: NSPasteboard.PasteboardType) -> Data? {
            guard type == .png else { return super.data(forType: type) }
            readOnMain = Thread.isMainThread
            started.signal()
            _ = resumeRead.wait(timeout: .now() + 8)
            defer { finished.signal() }
            return super.data(forType: type)
        }
    }

    static func run(_ suite: TestSuite) {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("vorss-promise-tests-\(UUID())")
        defer { try? fm.removeItem(at: root) }
        func fixture(_ name: String) -> (URL, URL) {
            let incoming = root.appendingPathComponent(name + "/incoming")
            let store = root.appendingPathComponent(name + "/store")
            return (incoming, store)
        }
        func pump() { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
        func settle(_ condition: () -> Bool) {
            let deadline = Date().addingTimeInterval(3)
            while !condition() && Date() < deadline { pump() }
            suite.expect(condition(), "file promise completion arrives without a polling timer")
        }
        func entries(_ url: URL) -> [URL] {
            (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
        }
        do {
            let (incoming, store) = fixture("completion")
            var result: ShelfFilePromiseTransfer.Result?
            let transfer = ShelfFilePromiseTransfer(temporaryDirectory: incoming, storeDirectory: store) { result = $0 }!
            let receiver = Receiver(["  attachment.txt  "])
            transfer.receive([receiver])
            let partial = receiver.destination!.appendingPathComponent(receiver.names[0])
            try Data("first byte".utf8).write(to: partial)
            let pauseEnd = Date().addingTimeInterval(0.25)
            while Date() < pauseEnd { pump() }
            suite.expect(result == nil && entries(store).isEmpty, "a paused, unfinished save never becomes a shelf file")
            receiver.send(0, text: "all bytes")
            settle { result != nil }
            suite.expect(result?.failed == false && result?.urls.count == 1, "a confirmed complete file is delivered once")
            let saved = result!.urls[0]
            suite.expect(saved.lastPathComponent == "  attachment.txt  ", "original spaces in the filename survive")
            suite.expect(try String(contentsOf: saved, encoding: .utf8) == "all bytes", "the shelf copy contains the completed bytes")
            receiver.drain()
            suite.expect(entries(incoming).isEmpty, "completed incoming files are removed")
            suite.expect(ShelfPersistenceSupport.containsKeptFile(under: saved.deletingLastPathComponent().path,
                                                          keptPaths: [saved.path]), "startup keeps the parent of a stored attachment")
            suite.expect(!ShelfPersistenceSupport.containsKeptFile(under: store.appendingPathComponent("other").path,
                                                           keptPaths: [saved.path]), "startup can remove an unreferenced sibling directory")
            let mode = try fm.attributesOfItem(atPath: saved.deletingLastPathComponent().path)[.posixPermissions] as! NSNumber
            suite.expect(mode.intValue & 0o777 == 0o700, "stored attachments have an owner-only parent")
        } catch { suite.expect(false, "file promise completion fixture failed: \(error)") }

        do {
            let (incoming, store) = fixture("same-names")
            var result: ShelfFilePromiseTransfer.Result?
            let transfer = ShelfFilePromiseTransfer(temporaryDirectory: incoming, storeDirectory: store) { result = $0 }!
            let receiver = Receiver(["same.txt", "same.txt", "last.txt"])
            transfer.receive([receiver])
            receiver.send(0, text: "first")
            receiver.drain(); pump()
            suite.expect(result == nil, "one advertised file type does not truncate a legacy batch")
            receiver.send(1, text: "second")
            receiver.send(2, text: "third")
            settle { result != nil }
            let urls = result!.urls
            suite.expect(urls.count == 3 && Set(urls).count == 3, "repeated names have separate destinations without a crash")
            suite.expect(try urls.map { try String(contentsOf: $0, encoding: .utf8) } == ["first", "second", "third"],
                   "each same-name callback is copied inside its reader before the source replaces it")
            receiver.drain()
            suite.expect(entries(incoming).isEmpty, "multi-file incoming directory is cleaned after all callbacks")
        } catch { suite.expect(false, "duplicate-name fixture failed: \(error)") }

        let (incoming, store) = fixture("cancel")
        var cancelledResults = 0
        let transfer = ShelfFilePromiseTransfer(temporaryDirectory: incoming, storeDirectory: store) { _ in cancelledResults += 1 }!
        let receiver = Receiver(["one.txt", "two.txt"])
        transfer.receive([receiver])
        receiver.send(0)
        receiver.drain()
        transfer.cancel()
        receiver.send(1)
        receiver.drain(); pump()
        suite.expect(cancelledResults == 0, "cancellation never publishes a partial or late delivery")
        suite.expect(entries(store).isEmpty && entries(incoming).isEmpty, "cancellation removes copies and eventual incoming files")

        let (queuedIncoming, queuedStore) = fixture("cancel-queued")
        var queuedResults = 0
        let queuedTransfer = ShelfFilePromiseTransfer(temporaryDirectory: queuedIncoming, storeDirectory: queuedStore) { _ in queuedResults += 1 }!
        let queuedReceiver = Receiver(["queued.txt"])
        queuedTransfer.receive([queuedReceiver])
        queuedReceiver.send(0)
        queuedReceiver.drain()
        queuedTransfer.cancel()
        // A single run loop pass failed this check intermittently on the
        // macOS 26 CI runner; wait until the queued block has visibly run.
        let queuedDeadline = Date().addingTimeInterval(3)
        while queuedResults == 0, !entries(queuedStore).isEmpty, Date() < queuedDeadline { pump() }
        queuedReceiver.drain()
        suite.expect(queuedResults == 0, "cancel wins over an already queued main-thread completion")
        suite.expect(entries(queuedStore).isEmpty, "the queued completion discards its copies after cancellation")

        let (errorIncoming, errorStore) = fixture("errors")
        var failed: ShelfFilePromiseTransfer.Result?
        let failedTransfer = ShelfFilePromiseTransfer(temporaryDirectory: errorIncoming, storeDirectory: errorStore) { failed = $0 }!
        let failedReceiver = Receiver(["good.txt", "failed.txt"])
        failedTransfer.receive([failedReceiver])
        failedReceiver.send(0)
        failedReceiver.send(1, error: CocoaError(.fileWriteUnknown), url: root)
        settle { failed != nil }
        suite.expect(failed!.failed && failed!.urls.count == 1, "a failed native callback preserves successful files and reports failure")
        suite.expect(fm.fileExists(atPath: root.path), "the URL accompanying an error is ignored")
        failedReceiver.drain()

        do {
            let outside = root.appendingPathComponent("outside.txt")
            try Data("keep me".utf8).write(to: outside)
            let (unsafeIncoming, unsafeStore) = fixture("outside")
            var unsafe: ShelfFilePromiseTransfer.Result?
            let transfer = ShelfFilePromiseTransfer(temporaryDirectory: unsafeIncoming, storeDirectory: unsafeStore) { unsafe = $0 }!
            let receiver = Receiver(["unsafe.txt"])
            transfer.receive([receiver])
            receiver.send(0, url: outside)
            settle { unsafe != nil }
            suite.expect(unsafe!.failed && unsafe!.urls.isEmpty, "a promised URL outside its private destination is rejected")
            ShelfFilePromiseTransfer.discard([outside, store], in: store)
            suite.expect(try String(contentsOf: outside, encoding: .utf8) == "keep me", "cleanup never deletes a caller-supplied outside path")
            receiver.drain()
        } catch { suite.expect(false, "path containment fixture failed: \(error)") }

        do {
            let (incoming, store) = fixture("ambiguous-url")
            var result: ShelfFilePromiseTransfer.Result?
            let transfer = ShelfFilePromiseTransfer(temporaryDirectory: incoming, storeDirectory: store) { result = $0 }!
            let receiver = Receiver(["file.txt"])
            transfer.receive([receiver])
            let file = receiver.destination!.appendingPathComponent("file.txt")
            try Data("complete".utf8).write(to: file)
            receiver.send(0, url: URL(string: file.absoluteString + "#fragment")!)
            settle { result != nil }
            suite.expect(result?.failed == true && result?.urls.isEmpty == true,
                         "a promised URL with a fragment cannot be converted into a local copy")
            receiver.drain()
        } catch { suite.expect(false, "ambiguous promise fixture failed: \(error)") }

        let (batchIncoming, batchStore) = fixture("reverse-order")
        var batch: ShelfFilePromiseTransfer.Result?
        let batchTransfer = ShelfFilePromiseTransfer(temporaryDirectory: batchIncoming, storeDirectory: batchStore) { batch = $0 }!
        let batchReceiver = Receiver(["first.txt", "second.txt"])
        batchTransfer.receive([batchReceiver])
        batchReceiver.send(1); batchReceiver.send(0)
        settle { batch != nil }
        suite.expect(batch!.urls.map(\.lastPathComponent) == ["first.txt", "second.txt"], "source order survives out-of-order completion")
        batchReceiver.drain()

        let (largeIncoming, largeStore) = fixture("over-capacity")
        var oversized = false
        let largeTransfer = ShelfFilePromiseTransfer(temporaryDirectory: largeIncoming, storeDirectory: largeStore,
                                                     maximumFiles: 1) { _ in oversized = true }!
        let largeReceiver = Receiver(["one.txt", "two.txt"])
        suite.expect(!largeTransfer.receive([largeReceiver]), "actual legacy names are checked against capacity before accepting")
        largeReceiver.send(0); largeReceiver.send(1); largeReceiver.drain(); pump()
        suite.expect(!oversized && entries(largeIncoming).isEmpty && entries(largeStore).isEmpty,
               "over-capacity receipts are cleaned without adding files")

        do {
            let (partialIncoming, partialStore) = fixture("partial-error")
            var partialFailure: ShelfFilePromiseTransfer.Result?
            let transfer = ShelfFilePromiseTransfer(temporaryDirectory: partialIncoming, storeDirectory: partialStore) { partialFailure = $0 }!
            let receiver = Receiver(["partial.txt"])
            transfer.receive([receiver])
            let partial = receiver.destination!.appendingPathComponent("partial.txt")
            try Data("incomplete".utf8).write(to: partial)
            receiver.send(0, error: CocoaError(.fileWriteUnknown), url: partial)
            settle { partialFailure != nil }
            suite.expect(partialFailure!.failed && partialFailure!.urls.isEmpty, "even an existing partial file is ignored when AppKit reports failure")
            receiver.drain()

            let (directoryIncoming, directoryStore) = fixture("directory")
            var directoryResult: ShelfFilePromiseTransfer.Result?
            let directoryTransfer = ShelfFilePromiseTransfer(temporaryDirectory: directoryIncoming, storeDirectory: directoryStore) { directoryResult = $0 }!
            let directoryReceiver = Receiver(["folder"])
            directoryTransfer.receive([directoryReceiver])
            let directory = directoryReceiver.destination!.appendingPathComponent("folder")
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data("nested".utf8).write(to: directory.appendingPathComponent("child.txt"))
            directoryReceiver.send(0, url: directory)
            settle { directoryResult != nil }
            suite.expect(try String(contentsOf: directoryResult!.urls[0].appendingPathComponent("child.txt"), encoding: .utf8) == "nested",
                   "a completed promised directory is copied with its contents")
            directoryReceiver.drain()

            let (linkIncoming, linkStore) = fixture("symbolic-link")
            var linkResult: ShelfFilePromiseTransfer.Result?
            let linkTransfer = ShelfFilePromiseTransfer(temporaryDirectory: linkIncoming, storeDirectory: linkStore) { linkResult = $0 }!
            let linkReceiver = Receiver(["link"])
            linkTransfer.receive([linkReceiver])
            let link = linkReceiver.destination!.appendingPathComponent("link")
            try fm.createSymbolicLink(at: link, withDestinationURL: root)
            linkReceiver.send(0, url: link)
            settle { linkResult != nil }
            suite.expect(linkResult!.failed && linkResult!.urls.isEmpty && fm.fileExists(atPath: root.path),
                   "a promised symlink cannot redirect copying or cleanup outside the incoming directory")
            linkReceiver.drain()
        } catch { suite.expect(false, "failed-file and directory fixtures failed: \(error)") }

        let (earlyIncoming, earlyStore) = fixture("early-callback")
        var earlyResult: ShelfFilePromiseTransfer.Result?
        let earlyTransfer = ShelfFilePromiseTransfer(temporaryDirectory: earlyIncoming, storeDirectory: earlyStore) { earlyResult = $0 }!
        let earlyReceiver = Receiver(["early.txt"])
        earlyReceiver.finishDuringReceive = true
        earlyTransfer.receive([earlyReceiver])
        settle { earlyResult != nil }
        suite.expect(earlyResult!.urls.count == 1 && !earlyResult!.failed,
               "a reader that finishes before receive returns cannot outrun initialization")
        earlyReceiver.drain()

        // Use the production receiver loop, with private drag items and
        // synthetic callbacks in place of a live dragging session.
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2,
                                      bitsPerSample: 8, samplesPerPixel: 3, hasAlpha: false, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let png = bitmap.representation(using: .png, properties: [:])!
        let webp = Data(base64Encoded: "UklGRiIAAABXRUJQVlA4IBYAAAAwAQCdASoBAAEADsD+JaQAA3AAAAAA")!
        for (format, type) in [(NSBitmapImageRep.FileType.jpeg, "public.jpeg"), (.gif, "com.compuserve.gif")] {
            let data = bitmap.representation(using: format, properties: [:])!
            suite.expect(ShelfPasteboardSupport.matchesInlineImage(data, type: type)
                         && !ShelfPasteboardSupport.matchesInlineImage(data.dropLast(), type: type),
                         "only a complete \(type) container is eligible")
        }
        func imageItem(_ type: String, _ data: Data, chromium: Bool = true,
                       item: NSPasteboardItem = NSPasteboardItem()) -> NSPasteboardItem {
            if chromium { item.setString("1", forType: .init("org.chromium.chromium-initiated-drag")) }
            item.setString(type, forType: .init("com.apple.pasteboard.promised-file-content-type"))
            item.setString("", forType: .init("com.apple.pasteboard.promised-file-url"))
            item.setString("https://example.invalid/my%20image.jpg?size=1", forType: .URL)
            item.setData(data, forType: .init(type))
            return item
        }
        func imageReceiver(_ type: String = "public.png") -> Receiver {
            let receiver = Receiver(["original"])
            receiver.types = [type]
            return receiver
        }
        do {
            let (incoming, store) = fixture("inline-mixed")
            var result: ShelfFilePromiseTransfer.Result?
            let transfer = ShelfFilePromiseTransfer(temporaryDirectory: incoming, storeDirectory: store) { result = $0 }!
            let first = imageReceiver("org.webmproject.webp"), last = imageReceiver("org.webmproject.webp")
            let native = Receiver(["attachment.txt", "error.txt"])
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            let image = imageItem("org.webmproject.webp", webp)
            image.setData(png, forType: .png)
            let other = imageItem("org.webmproject.webp", webp)
            other.setPropertyList("org.webmproject.webp", forType: .init("com.apple.pasteboard.promised-file-content-type"))
            suite.expect(board.writeObjects([image, imageItem("public.data", Data(), chromium: false),
                                              other]), "private drag is available")
            let advertised = board.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil)
                as? [NSFilePromiseReceiver]
            suite.expect(advertised?.map(\.fileTypes) == [first.types, native.types, last.types],
                         "AppKit identifies both string and property list types in drag order")
            // Leave room for a cold ImageIO launch on a loaded test host.
            suite.expect(transfer.receive([first, native, last], promisedItems: board.pasteboardItems ?? [],
                                          inlineBudget: .seconds(3)),
                         "a mixed drag is accepted")
            suite.expect(first.destination == nil && last.destination == nil && native.destination != nil,
                         "only the ordinary attachment requests its promise")
            if first.destination != nil { first.send(0, error: URLError(.timedOut)) }
            if last.destination != nil { last.send(0, error: URLError(.timedOut)) }
            native.send(1, error: URLError(.timedOut))
            native.send(0)
            settle { result != nil }
            let urls = result?.urls ?? []
            suite.expect(result?.failed == true && result?.receiverIndices == [0, 1, 2]
                         && urls.map(\.lastPathComponent) == ["my image.webp", "attachment.txt", "my image.webp"],
                         "a failed sibling leaves both original WebPs and the ordinary attachment in order")
            if urls.count == 3 {
                suite.expect(try urls[0] != urls[2] && Data(contentsOf: urls[0]) == webp
                             && Data(contentsOf: urls[2]) == webp, "same names keep separate byte-exact files")
                let mode = try fm.attributesOfItem(atPath: urls[0].path)[.posixPermissions] as? NSNumber
                suite.expect(mode?.intValue == 0o600, "the inline file is private and never executable")
            }
            native.drain()
            suite.expect(entries(incoming).isEmpty, "mixed delivery clears its incoming folder")
        } catch { suite.expect(false, "mixed image delivery failed: \(error)") }

        do {
            let (incoming, store) = fixture("inline-fallback")
            var result: ShelfFilePromiseTransfer.Result?
            let transfer = ShelfFilePromiseTransfer(temporaryDirectory: incoming, storeDirectory: store) { result = $0 }!
            let fallback = [imageItem("public.png", png, chromium: false), imageItem("public.png", webp),
                            imageItem("public.png", Data()), imageItem("public.png", png.dropLast(8)),
                            imageItem("public.svg-image", Data("<svg/>".utf8)), imageItem("public.png", png)]
            let receivers = fallback.indices.map { index -> Receiver in
                let receiver = Receiver(["original-\(index).txt"])
                receiver.types = index == 4 ? ["public.svg-image"] : ["public.png"]
                return receiver
            }
            receivers.last?.types = ["public.png", "public.png"]
            transfer.receive(receivers, promisedItems: fallback, inlineBudget: .seconds(3))
            suite.expect(receivers.allSatisfy { $0.destination != nil },
                         "other apps, mismatched, empty, truncated, vector and multiple promises stay native")
            for receiver in receivers where receiver.destination != nil { receiver.send(0, text: "original") }
            settle { result != nil }
            suite.expect(result?.failed == false && result?.urls.map(\.lastPathComponent) == receivers.flatMap(\.names),
                         "the ordinary promised files retain their names")
            if let result {
                let contents = try result.urls.map { try Data(contentsOf: $0) }
                suite.expect(contents.allSatisfy { $0 == Data("original".utf8) }, "only promised bytes are saved")
            }
        } catch { suite.expect(false, "native fallback failed: \(error)") }

        do {
            let (incoming, store) = fixture("inline-unmatched")
            var result: ShelfFilePromiseTransfer.Result?
            let transfer = ShelfFilePromiseTransfer(temporaryDirectory: incoming, storeDirectory: store) { result = $0 }!
            let receiver = imageReceiver()
            transfer.receive([receiver], promisedItems: [imageItem("public.png", png), imageItem("public.png", png)])
            suite.expect(receiver.destination != nil, "unequal receiver and promise counts never guess an image")
            if receiver.destination != nil { receiver.send(0) }
            settle { result != nil }
            suite.expect(result?.urls.map(\.lastPathComponent) == ["original"],
                         "an unmatched promise still delivers its original file")
        }

        do {
            let (incoming, store) = fixture("inline-cancel")
            var completed = false
            let transfer = ShelfFilePromiseTransfer(temporaryDirectory: incoming, storeDirectory: store) { _ in completed = true }!
            let inline = imageReceiver(), native = Receiver(["ordinary.txt"])
            transfer.receive([inline, native], promisedItems: [imageItem("public.png", png), NSPasteboardItem()],
                             inlineBudget: .seconds(3))
            native.drain()
            suite.expect(inline.destination == nil && entries(store).count == 1,
                         "the inline copy waits for its sibling before delivery")
            transfer.cancel()
            if inline.destination != nil { inline.send(0, error: URLError(.timedOut)) }
            native.send(0)
            native.drain(); pump()
            suite.expect(!completed && entries(store).isEmpty && entries(incoming).isEmpty,
                         "cancellation removes the inline folder and late promised file")
        }

        do {
            let (incoming, store) = fixture("inline-delay")
            let slow = SlowImage()
            let receiver = imageReceiver()
            var result: ShelfFilePromiseTransfer.Result?
            let transfer = ShelfFilePromiseTransfer(temporaryDirectory: incoming, storeDirectory: store) { result = $0 }!
            transfer.receive([receiver], promisedItems: [imageItem("public.png", png, item: slow)],
                             inlineBudget: .milliseconds(500))
            suite.expect(slow.started.wait(timeout: .now()) == .success && !slow.readOnMain
                         && slow.finished.wait(timeout: .now()) == .timedOut,
                         "a stalled image provider runs off main and cannot hold the drop open")
            suite.expect(receiver.destination != nil, "the fallback is requested inside the original drop")
            transfer.cancel()
            if receiver.destination != nil { receiver.send(0) }
            receiver.drain()
            let next = imageReceiver()
            var delivered: ShelfFilePromiseTransfer.Result?
            let second = ShelfFilePromiseTransfer(temporaryDirectory: incoming, storeDirectory: store) { delivered = $0 }!
            second.receive([next], promisedItems: [imageItem("public.png", png)], inlineBudget: .seconds(3))
            suite.expect(next.destination == nil && slow.finished.wait(timeout: .now()) == .timedOut,
                         "a cancelled provider does not hold the next image behind it")
            if next.destination != nil { next.send(0) }
            slow.resumeRead.signal()
            suite.expect(slow.finished.wait(timeout: .now() + 3) == .success, "the late read returns")
            settle { delivered != nil }
            suite.expect(result == nil && delivered?.urls.map(\.lastPathComponent) == ["my image.png"]
                         && entries(store).count == 1, "only the second drop survives cancellation and late delivery")
        }

        for language in AppLanguage.allCases {
            let strings = Mirror(reflecting: ShelfPromiseDeliveryStrings.localized(language)).children
                .compactMap { $0.value as? String }
            suite.expect(!strings.isEmpty && strings.allSatisfy { !$0.isEmpty && !$0.contains("—") },
                   "file promise messages are complete in \(language.rawValue)")
        }
    }
}
