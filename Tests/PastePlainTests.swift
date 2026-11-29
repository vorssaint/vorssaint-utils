// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Production paste routing with an in-memory clipboard and recorded
/// shortcuts. Tests never read or replace the user's general pasteboard.
enum PastePlainTests {
    final class NSPasteboard {
        typealias PasteboardType = AppKit.NSPasteboard.PasteboardType
        static let general = NSPasteboard()
        var contents: [PasteboardType: Data] = [:]
        var reads = 0
        var dataReads = 0
        var changeCount = 0
        var types: [PasteboardType]? { Array(contents.keys) }
        func string(forType type: PasteboardType) -> String? {
            reads += 1
            return contents[type].flatMap { String(data: $0, encoding: .utf8) }
        }
        func data(forType type: PasteboardType) -> Data? {
            reads += 1
            dataReads += 1
            return contents[type]
        }
    }
    final class GeneralPasteboardAccess {
        static let shared = GeneralPasteboardAccess()
        func async<T>(_ work: () -> T, then: (T) -> Void) { then(work()) }
    }
    struct GlobalShortcut {
        static var standardPaste = true
        static let pastePlainDefault = GlobalShortcut()
        static func saved(for key: String, fallback: GlobalShortcut) -> GlobalShortcut { GlobalShortcut() }
        var isStandardPasteCommand: Bool { Self.standardPaste }
    }
    final class Permissions {
        static let shared = Permissions()
        func requestAccessibility() {}
    }
    enum NSSound { static func beep() {} }
    final class Hotkey {
        var registered = true
        func unregister() { registered = false }
    }
    final class TransientPaste {
        static let shared = TransientPaste()
        var pastedText: String?
        var targetPID: pid_t?
        var busy = false
        var postFails = false
        var originalPastes = 0
        var registeredDuringPost: Bool?
        weak var host: Service?
        func paste(_ text: String, targetPID: pid_t? = nil,
                   willPostShortcut: (() -> Void)?,
                   didPostShortcut: (() -> Void)?,
                   didFail: (() -> Void)? = nil) -> Bool {
            self.targetPID = targetPID
            guard !busy else { return false }
            pastedText = text
            return post(willPostShortcut, didPostShortcut, didFail)
        }
        func pasteCurrentContents(targetPID: pid_t? = nil,
                                  willPostShortcut: (() -> Void)?,
                                  didPostShortcut: (() -> Void)?,
                                  didFail: (() -> Void)? = nil) -> Bool {
            self.targetPID = targetPID
            guard !busy else { return false }
            originalPastes += 1
            return post(willPostShortcut, didPostShortcut, didFail)
        }
        private func post(_ willPost: (() -> Void)?, _ didPost: (() -> Void)?,
                          _ didFail: (() -> Void)?) -> Bool {
            willPost?()
            registeredDuringPost = host?.hotkey.registered
            if postFails {
                // The paste was admitted and then failed, like a snapshot or
                // key post the lane could not complete.
                didFail?()
                return true
            }
            didPost?()
            return true
        }
    }
    class Fixture {
        var promptedForAccessibility = false
        let hotkey = Hotkey()
        var hasNativeMatchStyle = false
        var nativeAttempts = 0
        func AXIsProcessTrusted() -> Bool { true }
        func syncWithPreferences() { hotkey.registered = true }
        func pressNativeMatchStyleItem() -> Bool {
            nativeAttempts += 1
            return hasNativeMatchStyle
        }
    }

    /// Exercises the real forwarding method while the unchanged event-post
    /// helper is held pending, including its busy guard and completion.
    final class OriginalPasteHost {
        typealias NSPasteboard = PastePlainTests.NSPasteboard
        typealias GeneralPasteboardAccess = PastePlainTests.GeneralPasteboardAccess
        var isPerforming = false
        static var pending: (() -> Void)?
        static func postPasteWhenModifiersReleased(attempt: Int,
                                                  expectedChangeCount: Int,
                                                  targetPID: pid_t?,
                                                  willPost: (() -> Void)?,
                                                  didPost: (() -> Void)?,
                                                  didFail: (() -> Void)?,
                                                  completion: @escaping () -> Void) {
            pending = { willPost?(); didPost?(); completion() }
        }
    }

    static func run(_ suite: TestSuite) {
        let board = NSPasteboard.general
        let transient = TransientPaste.shared
        func service(_ contents: [AppKit.NSPasteboard.PasteboardType: Data]) -> Service {
            board.contents = contents
            board.reads = 0
            board.dataReads = 0
            transient.pastedText = nil
            transient.targetPID = nil
            transient.busy = false
            transient.postFails = false
            transient.originalPastes = 0
            transient.registeredDuringPost = nil
            GlobalShortcut.standardPaste = true
            let host = Service()
            transient.host = host
            return host
        }
        // The alternate string is common for images copied in a browser and
        // files copied in Finder. It must not replace the image or file.
        let fileTypes = ["public.file-url", "NSFilenamesPboardType",
                         "NSFileContentsPboardType", "com.apple.NSFilePromiseItemMetaData",
                         "Apple files promise pasteboard type", "com.apple.pasteboard.promised-file-url"]
        let mediaTypes = ["public.png", "public.tiff", "public.jpeg", "public.heic",
                          "public.mpeg-4", "public.video", "com.apple.quicktime-movie",
                          "public.mp3", "com.adobe.pdf"]
        let fallbacks: [String?] = [nil, "https://example.com/image.png", "IMG_1234.HEIC",
                                    "data:image/png;base64,AAAA", "  \n"]
        for type in fileTypes + mediaTypes {
            for fallback in fallbacks {
                var content = [AppKit.NSPasteboard.PasteboardType(type): Data([0, 1, 2, 3])]
                if let fallback { content[.string] = Data(fallback.utf8) }
                let host = service(content)
                host.hasNativeMatchStyle = true
                host.performPastePlain()
                suite.expect(transient.originalPastes == 1 && transient.pastedText == nil
                             && host.nativeAttempts == 0,
                             "\(type), text=\(fallback ?? "none"): media bypasses text conversion and matching-style paste")
                suite.expect(board.contents == content && board.dataReads == 0
                             && (!fileTypes.contains(type) || board.reads == 0),
                             "\(type): media and promised contents are neither fetched nor rewritten")
                suite.expect(transient.registeredDuringPost == false && host.hotkey.registered,
                             "\(type): a captured Cmd-V is released for forwarding and registered afterward")
            }
        }
        // Spreadsheets, slides and documents put a picture or PDF of what was
        // copied beside its text. That text still pastes plain.
        let table = "Item\tQty\nA\t1"
        for (text, extras) in [(table, ["com.adobe.pdf", "public.tiff"]),
                               (table, ["public.png"]),
                               ("Total", ["com.adobe.pdf"]),
                               ("Total:", ["public.tiff"]),
                               ("1.2.3", ["com.adobe.pdf"]),
                               ("example.com", ["com.adobe.pdf"]),
                               ("2.4GHz", ["public.tiff"]),
                               ("john@example.com", ["com.adobe.pdf"]),
                               ("https://example.com/report", ["com.adobe.pdf", "public.rtf"]),
                               ("photo.png", ["public.tiff", "public.rtf"])] {
            var content: [AppKit.NSPasteboard.PasteboardType: Data] = [
                .string: Data(text.utf8), .html: Data("<table><tr><td>\(text)</td></tr></table>".utf8)]
            for extra in extras { content[AppKit.NSPasteboard.PasteboardType(extra)] = Data([0, 1, 2, 3]) }
            let host = service(content)
            host.performPastePlain()
            suite.expect(transient.pastedText == text && transient.originalPastes == 0
                         && host.nativeAttempts == 1 && board.dataReads == 0,
                         "\(text) with \(extras): copied text with a picture of itself still pastes plain")
        }
        let filed = service([.string: Data(table.utf8), AppKit.NSPasteboard.PasteboardType("public.file-url"): Data([1])])
        filed.performPastePlain()
        suite.expect(transient.originalPastes == 1 && transient.pastedText == nil,
                     "a file copy pastes the file even when it also carries text")

        for content: [AppKit.NSPasteboard.PasteboardType: Data] in [[:], [.string: Data()]] {
            let host = service(content)
            host.performPastePlain()
            suite.expect(transient.originalPastes == 1 && transient.pastedText == nil,
                         "an empty or non-text result still forwards the original paste")
        }
        let richText = Data(#"{\rtf1\ansi hello \b world\b0}"#.utf8)
        for content: [AppKit.NSPasteboard.PasteboardType: Data] in [
            [.string: Data("hello world".utf8)], [.rtf: richText],
            [.string: Data("hello world".utf8), .rtf: richText],
        ] {
            let host = service(content)
            host.performPastePlain()
            suite.expect(transient.pastedText == "hello world" && transient.originalPastes == 0
                         && host.nativeAttempts == 1,
                         "plain and formatted text keep the existing text-only paste")
            suite.expect(transient.registeredDuringPost == false && host.hotkey.registered,
                         "text fallback still releases Cmd-V while posting the paste")
        }
        let native = service([.string: Data("hello".utf8)])
        native.hasNativeMatchStyle = true
        native.performPastePlain()
        suite.expect(native.nativeAttempts == 1 && transient.originalPastes == 0
                     && transient.pastedText == nil && native.hotkey.registered,
                     "text still prefers the destination's native matching-style command")

        // Clipboard history: the entry's own text is what goes to the
        // destination, and the matching-style command is skipped because the
        // clipboard holds something else.
        let entryContent: [AppKit.NSPasteboard.PasteboardType: Data] = [.string: Data("clipboard".utf8)]
        let entryHost = service(entryContent)
        entryHost.hasNativeMatchStyle = true
        _ = entryHost.pasteAsPlainText("entry text")
        suite.expect(transient.pastedText == "entry text" && transient.originalPastes == 0
                     && entryHost.nativeAttempts == 0 && board.contents == entryContent,
                     "a history entry pastes its own text as plain text without reading or rewriting the clipboard")

        // The history row closes before this starts, so a refused admission
        // and a post that fails have to reach its failure handler; nothing
        // else can tell the person the entry stayed unpasted.
        let aimedHost = service(entryContent)
        _ = aimedHost.pasteAsPlainText("aimed entry", targetPID: 400)
        suite.expect(transient.targetPID == 400,
                     "a history entry carries its destination process to the transient paste")

        let busyHost = service(entryContent)
        transient.busy = true
        var busyFailures = 0
        suite.expect(!busyHost.pasteAsPlainText("busy entry", didFail: { busyFailures += 1 })
                     && transient.pastedText == nil && busyFailures == 1,
                     "a history entry does not paste over another transient paste, and reports it")

        let failedHost = service(entryContent)
        transient.postFails = true
        var postFailures = 0
        suite.expect(failedHost.pasteAsPlainText("lost entry", didFail: { postFailures += 1 })
                     && postFailures == 1,
                     "a history entry reports a transient paste that did not post")

        let custom = service([.png: Data([0, 1])])
        GlobalShortcut.standardPaste = false
        custom.performPastePlain()
        suite.expect(transient.originalPastes == 1 && transient.registeredDuringPost == true,
                     "a custom plain-text shortcut forwards media without releasing an unrelated hotkey")

        let forwarding = OriginalPasteHost()
        var events: [String] = []
        suite.expect(forwarding.pasteCurrentContents(willPostShortcut: { events.append("will") },
                                                     didPostShortcut: { events.append("did") })
                     && forwarding.isPerforming && events.isEmpty,
                     "forwarding waits for the shared modifier-release path before posting")
        suite.expect(!forwarding.pasteCurrentContents(),
                     "an in-flight paste cannot be overlapped by another forwarding request")
        OriginalPasteHost.pending?()
        OriginalPasteHost.pending = nil
        suite.expect(events == ["will", "did"] && !forwarding.isPerforming,
                     "forwarding brackets the post and clears its busy state on completion")
        board.contents = [:]
        transient.host = nil
    }
}
