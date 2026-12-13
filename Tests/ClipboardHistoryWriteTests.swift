// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

struct ClipboardHistoryWriteTests {
    static func run(_ suite: TestSuite) {
        let png = Data([1, 2, 3])
        let tiff = Data([4, 5, 6])
        let svg = Data("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\"/>".utf8)
        let rich = NSAttributedString(string: "saved rich text")
        let writes: [(String, ClipboardHistoryWrite, String)] = [
            ("text", .text("saved text"), "string"),
            ("files", .files([NSURL(fileURLWithPath: "/tmp/saved-file")]), "objects"),
            ("rich", .rich(rich, plain: "fallback"), "objects"),
            ("PNG", .image(png: png, tiff: tiff), "png"),
            ("SVG", .svg(svg: svg, png: png, tiff: tiff), "svg"),
        ]
        for (name, write, requiredOperation) in writes {
            let pasteboard = FakeHistoryPasteboard()
            pasteboard.rejectedOperations = [requiredOperation]
            let result = write.write(to: pasteboard, isExpired: { false })
            suite.expect(result?.succeeded == false, "failed \(name) write reports failure")
            suite.expect(result?.changeCount == 12, "failed \(name) preserves final change count")
            suite.expect(pasteboard.operations == ["clear", requiredOperation, "count"],
                   "failed \(name) skips optional representations")
        }

        for (name, write, optionalOperation) in [
            ("PNG", ClipboardHistoryWrite.image(png: png, tiff: tiff), "tiff"),
            ("SVG-xml", ClipboardHistoryWrite.svg(svg: svg, png: png, tiff: tiff), "svgXML"),
            ("SVG-png", ClipboardHistoryWrite.svg(svg: svg, png: png, tiff: tiff), "png"),
            ("SVG-tiff", ClipboardHistoryWrite.svg(svg: svg, png: png, tiff: tiff), "tiff"),
            ("rich", ClipboardHistoryWrite.rich(rich, plain: "fallback"), "string"),
        ] {
            let pasteboard = FakeHistoryPasteboard()
            pasteboard.rejectedOperations = [optionalOperation]
            let result = write.write(to: pasteboard, isExpired: { false })
            suite.expect(result?.succeeded == true,
                   "successful \(name) remains successful if optional representation fails")
            suite.expect(pasteboard.operations.contains(optionalOperation),
                   "successful \(name) attempts optional representation")
            let expectedCount = name.hasPrefix("SVG") ? 15 : 13
            suite.expect(result?.changeCount == expectedCount, "\(name) returns count after optional write")
        }

        for (name, write, _) in writes {
            let pasteboard = FakeHistoryPasteboard()
            let result = write.write(to: pasteboard, isExpired: { false })
            suite.expect(result?.succeeded == true, "successful \(name) reports success")
        }

        // Expire before clear, after each mutation, and during the final
        // count read. Timed-out mutations still need history bookkeeping.
        for (name, write, requiredOperation) in writes {
            var mutations = ["clear", requiredOperation]
            if name == "PNG" { mutations.append("tiff") }
            if name == "SVG" { mutations.append(contentsOf: ["svgXML", "png", "tiff"]) }
            if name == "rich" { mutations.append("string") }
            for allowedCalls in 0...(mutations.count + 1) {
                let pasteboard = FakeHistoryPasteboard()
                let result = write.write(to: pasteboard) {
                    pasteboard.operations.count >= allowedCalls
                }
                if allowedCalls == 0 {
                    suite.expect(result == nil && pasteboard.operations.isEmpty,
                           "expired \(name) leaves clipboard untouched before clear")
                } else {
                    let expectedMutations = Array(mutations.prefix(allowedCalls))
                    suite.expect(result?.succeeded == false,
                           "expired \(name) reports failure at boundary \(allowedCalls)")
                    suite.expect(result?.changeCount == 10 + expectedMutations.count,
                           "expired \(name) retains final change count at boundary \(allowedCalls)")
                    suite.expect(pasteboard.operations == expectedMutations + ["count"],
                           "expired \(name) only reads count after boundary \(allowedCalls)")
                }
            }
        }

        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        for (name, write, _) in writes where name != "rich" {
            let count = board.clearContents()
            let result = write.writeForPaste(to: board, expected: count, isCurrent: { true }, isCancelled: { false })
            suite.expect(result?.succeeded == true && result?.changeCount == board.changeCount,
                         "the Command Bar owns its \(name) write on a private board")
        }
        let images = board.pasteboardItems ?? []
        suite.expect(images.count == 1 && images.first?.data(forType: .png) == png
                     && images.first?.data(forType: .tiff) == tiff,
                     "both image formats are part of a single Command Bar write")
        let files = ["/tmp/first file", "/tmp/second"].map { NSURL(fileURLWithPath: $0) }
        let fileResult = ClipboardHistoryWrite.files(files).writeForPaste(
            to: board, expected: board.changeCount, isCurrent: { true }, isCancelled: { false })
        let paths = board.pasteboardItems?.compactMap { $0.string(forType: .fileURL) }
            .compactMap { URL(string: $0)?.path }
        suite.expect(fileResult?.succeeded == true && paths == files.compactMap(\.path),
                     "a file pick preserves every URL in order")

        for stage in ["clearing", "writing", "refused"] {
            let fake = PasteBoard()
            var cancelled = false
            fake.onClaim = { cancelled = stage == "clearing" }
            fake.onWrite = { cancelled = stage == "writing" }
            fake.refuseWrite = stage == "refused"
            let result = ClipboardHistoryWrite.text("chosen").writeForPaste(
                to: fake, expected: fake.changeCount, isCurrent: { true }, isCancelled: { cancelled })
            suite.expect(result?.succeeded == false && result?.changeCount == fake.changeCount
                         && fake.text == (stage == "writing" ? "chosen" : ""),
                         "an owned change is recorded without sending Paste when \(stage)")
            fake.copy()
            suite.expect(fake.changeCount != result?.changeCount, "the next external copy remains observable")
        }
        for stage in ["queued", "checking target", "cancelled", "lost target", "claim", "write", "control"] {
            let fake = PasteBoard()
            let expected = fake.changeCount
            if stage == "queued" { fake.copy() }
            if stage == "claim" { fake.onClaim = fake.copy }
            if stage == "write" { fake.onWrite = fake.copy }
            let result = ClipboardHistoryWrite.text("chosen").writeForPaste(
                to: fake, expected: expected, isCurrent: {
                    if stage == "checking target" { fake.copy() }
                    return stage != "lost target"
                }, isCancelled: { stage == "cancelled" })
            fake.onClaim = nil
            fake.onWrite = nil
            let original = stage == "cancelled" || stage == "lost target"
            suite.expect(fake.text == (stage == "control" ? "chosen" : original ? "previous" : "new"),
                         "the pending Command Bar write preserves clipboard ownership at \(stage)")
            suite.expect((stage == "control" ? result?.changeCount == fake.changeCount : result == nil),
                         "a lost claim never authorizes or consumes a different copy at \(stage)")
        }

        let textPasteboard = FakeHistoryPasteboard()
        _ = ClipboardHistoryWrite.text("exact saved text").write(to: textPasteboard, isExpired: { false })
        suite.expect(textPasteboard.strings == ["exact saved text"], "text write preserves saved text")
        let imagePasteboard = FakeHistoryPasteboard()
        _ = ClipboardHistoryWrite.image(png: png, tiff: tiff).write(to: imagePasteboard, isExpired: { false })
        suite.expect(imagePasteboard.data == [png, tiff], "image write preserves PNG and TIFF payloads")
        let svgPasteboard = FakeHistoryPasteboard()
        _ = ClipboardHistoryWrite.svg(svg: svg, png: png, tiff: tiff).write(to: svgPasteboard, isExpired: { false })
        suite.expect(svgPasteboard.data == [svg, svg, png, tiff],
                     "svg write preserves SVG vector payloads alongside optional PNG and TIFF fallbacks")
        let svgOnlyPasteboard = FakeHistoryPasteboard()
        let svgOnlyResult = ClipboardHistoryWrite.svg(svg: svg, png: nil, tiff: nil).write(
            to: svgOnlyPasteboard, isExpired: { false })
        suite.expect(svgOnlyResult?.succeeded == true && svgOnlyPasteboard.data == [svg, svg]
                     && svgOnlyPasteboard.operations == ["clear", "svg", "svgXML", "count"],
                     "svg write succeeds even without raster fallback data")
    }
}

/// The server grants a new count on clear. Writing the claimed item uses that count.
private final class PasteBoard: ClipboardHistoryPasteboard {
    var changeCount = 10
    var text = "previous"
    var onClaim: (() -> Void)?
    var onWrite: (() -> Void)?
    var refuseWrite = false
    func copy() { changeCount += 1; text = "new" }
    func clearContents() -> Int {
        changeCount += 1
        let owned = changeCount
        text = ""
        onClaim?()
        return owned
    }
    func writeObjects(_ objects: [NSPasteboardWriting]) -> Bool {
        guard !refuseWrite, let saved = objects.first as? NSString else { return false }
        text = saved as String
        onWrite?()
        return true
    }
    func setString(_ string: String, forType type: NSPasteboard.PasteboardType) -> Bool { false }
    func setData(_ data: Data?, forType type: NSPasteboard.PasteboardType) -> Bool { false }
}

private final class FakeHistoryPasteboard: ClipboardHistoryPasteboard {
    var operations: [String] = []
    var rejectedOperations: Set<String> = []
    var strings: [String] = []
    var data: [Data] = []
    private var count = 10

    var changeCount: Int {
        operations.append("count")
        return count
    }

    func clearContents() -> Int {
        _ = mutate("clear")
        return count
    }

    func setString(_ string: String, forType type: NSPasteboard.PasteboardType) -> Bool {
        strings.append(string)
        return mutate("string")
    }

    func setData(_ value: Data?, forType type: NSPasteboard.PasteboardType) -> Bool {
        if let value { data.append(value) }
        let operation: String
        switch type {
        case .svgImage: operation = "svg"
        case .svgXML: operation = "svgXML"
        case .png: operation = "png"
        default: operation = "tiff"
        }
        return mutate(operation)
    }

    func writeObjects(_ objects: [NSPasteboardWriting]) -> Bool {
        mutate("objects")
    }

    private func mutate(_ operation: String) -> Bool {
        operations.append(operation)
        count += 1
        return !rejectedOperations.contains(operation)
    }
}
