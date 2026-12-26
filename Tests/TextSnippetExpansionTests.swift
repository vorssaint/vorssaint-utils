// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import CoreGraphics

/// Runs the production expansion routine against recorded key events, a
/// stand-in paste and a stand-in reading of the focused field. No key reaches
/// the system, the clipboard is never touched and Accessibility is never asked.
enum TextSnippetExpansionTests {
    static let syntheticMarker: Int64 = 1
    /// Everything the routine does, in order: "ask" when it reads the focused
    /// field's selection, "ask text" with the range when it reads the text
    /// before it, "⌫" for each backspace, typed text as itself, "key N" for
    /// any other key, and the stand-in paste's own steps.
    static var log: [String] = []
    static var focusedSelection: (range: NSRange, textLength: Int)?
    static var textBefore: String?
    static var ownWindowIsKey = false
    static var onKeyDown: ((CGKeyCode) -> Bool)?

    final class CGEventSource {
        var userData: Int64 = 0
        init?(stateID: CGEventSourceStateID) {}
    }

    final class CGEvent {
        let keyCode: CGKeyCode
        let keyDown: Bool
        var timestamp: CGEventTimestamp = 0
        var flags: CGEventFlags = []
        var text = ""
        init?(keyboardEventSource: CGEventSource?, virtualKey: CGKeyCode, keyDown: Bool) {
            if keyDown && onKeyDown?(virtualKey) == false { return nil }
            keyCode = virtualKey
            self.keyDown = keyDown
        }
        func keyboardSetUnicodeString(stringLength: Int, unicodeString: [UInt16]) {
            text = String(decoding: unicodeString.prefix(stringLength), as: UTF16.self)
        }
        func post(tap: CGEventTapLocation) {
            guard keyDown else { return }
            if !text.isEmpty {
                log.append(text)
            } else {
                log.append(keyCode == CGKeyCode(kVK_Delete) ? "⌫" : "key \(keyCode)")
            }
        }
    }

    enum GlobalShortcut {
        static var label = "X"
        static func layoutKeyLabel(for key: Int64, usesCommand: Bool,
                                   usesShift: Bool, capsLockOn: Bool) -> String? {
            usesShift ? label : "X"
        }
    }

    enum NSWorkspace {
        static let shared = Workspace()
        struct Workspace { let frontmostApplication: Application? = Application() }
        struct Application { let processIdentifier: pid_t = 42 }
    }

    enum SelectedTextReader {
        struct FocusedTextSelection {
            let range: NSRange
            let textLength: Int
            func text(in range: NSRange) -> String? {
                log.append("ask text \(range.location)..<\(NSMaxRange(range))")
                return textBefore
            }
        }
        static func focusedTextSelection(processID: pid_t, timeout: TimeInterval) -> FocusedTextSelection? {
            log.append("ask")
            return focusedSelection.map { FocusedTextSelection(range: $0.range, textLength: $0.textLength) }
        }
    }

    /// Posts at once what the real paste posts after the modifiers come up.
    final class TransientPaste {
        static let shared = TransientPaste()
        var whileWaiting: (() -> Void)?
        var fail = false
        func paste(_ text: String,
                   admit: () -> Bool = { true },
                   prepareShortcut: (() -> Bool)? = nil,
                   willPostShortcut: (() -> Void)? = nil,
                   didPostShortcut: (() -> Void)? = nil,
                   didFail: (() -> Void)? = nil) -> Bool {
            guard admit() else { return false }
            log.append("modifiers up")
            whileWaiting?()
            if fail { didFail?(); return true }
            guard prepareShortcut?() != false else { return true }
            willPostShortcut?()
            log.append("paste \(text)")
            didPostShortcut?()
            return true
        }
        func paste(_ file: SnippetScriptFile, admit: () -> Bool = { true }, prepareShortcut: (() -> Bool)? = nil,
                   willPostShortcut: (() -> Void)? = nil, didPostShortcut: (() -> Void)? = nil,
                   didFail: (() -> Void)? = nil) -> Bool {
            paste("file \(file.url.lastPathComponent)", admit: admit, prepareShortcut: prepareShortcut,
                  willPostShortcut: willPostShortcut, didPostShortcut: didPostShortcut, didFail: didFail)
        }
    }

    /// Stands in for plain-text paste, whose own shortcut can be Command-V.
    final class PastePlainService {
        static let shared = PastePlainService()
        var holdsStandardPaste = false
        func releaseForStandardPaste() -> Bool {
            guard holdsStandardPaste else { return false }
            log.append("release plain paste")
            return true
        }
        func syncWithPreferences() { log.append("restore plain paste") }
    }

    static func run(_ suite: TestSuite) {
        func reset() {
            log = []
            focusedSelection = nil
            textBefore = nil
            ownWindowIsKey = false
            onKeyDown = nil
            GlobalShortcut.label = "X"
            TransientPaste.shared.whileWaiting = nil
            TransientPaste.shared.fail = false
            PastePlainService.shared.holdsStandardPaste = false
        }
        defer { reset() }
        let completion = (range: NSRange(location: 6, length: 2), textLength: 8)
        let deletes = { (count: Int) in Array(repeating: "⌫", count: count) }

        for accepted in [false, true] {
            reset()
            focusedSelection = completion
            textBefore = "gitgra"
            let typed = postExpansion(deleteCount: 6, typedTrigger: "gitgra", text: "StartEnd",
                                      trailingKeyCode: CGKeyCode(kVK_Tab), trailingFlags: [],
                                      commit: { log.append("decide"); return accepted },
                                      didExpand: { log.append("sound") })
            let sent = deletes(7) + ["StartEnd", "key \(kVK_Tab)", "sound"]
            suite.expect(typed == accepted && log == ["ask", "ask text 0..<6", "decide"] + (accepted ? sent : []),
                         "only a decision after both selection reads can start typing, including the delimiter")

            reset()
            let pasted = postExpansion(deleteCount: 1, typedTrigger: ";", text: "one\ntwo",
                                       trailingKeyCode: nil, trailingFlags: [], failureKeyCode: CGKeyCode(kVK_ANSI_X),
                                       commit: { log.append("decide"); return accepted },
                                       didExpand: { log.append("sound") })
            let paste = ["modifiers up", "ask", "⌫", "paste one\ntwo", "sound"]
            suite.expect(pasted == accepted && log == ["decide"] + (accepted ? paste : []),
                         "paste admission decides once and a refused key needs no synthetic fallback")
        }

        reset()
        let expired = postExpansion(deleteCount: 0, typedTrigger: "", text: "replacement",
                                    trailingKeyCode: nil, trailingFlags: [], commit: { false })
        suite.expect(!expired && log.isEmpty, "an expired single-key trigger cannot insert text either")

        for count in [0, 1] {
            reset()
            onKeyDown = { key in log.append("create \(key)"); return false }
            let claimed = postExpansion(deleteCount: count, typedTrigger: count == 0 ? "" : ";",
                                        text: "text", trailingKeyCode: nil, trailingFlags: [],
                                        commit: { log.append("decide"); return true },
                                        didExpand: { log.append("sound") })
            suite.expect(!claimed && log == (count == 0 ? ["create 0"] : ["create \(kVK_Delete)"]),
                         "a missing first event leaves the trigger unclaimed")
        }

        reset()
        onKeyDown = { $0 != CGKeyCode(kVK_Delete) }
        let refused = postExpansion(deleteCount: 1, typedTrigger: ";", text: "a\nb",
                                    trailingKeyCode: nil, trailingFlags: [], failureKeyCode: CGKeyCode(kVK_ANSI_X),
                                    commit: { log.append("decide"); return true })
        suite.expect(!refused && log.isEmpty, "a missing Delete leaves the key native before paste admission")

        reset()
        var pending = true
        onKeyDown = { _ in pending = false; return true }
        let late = postExpansion(deleteCount: 0, typedTrigger: "", text: "body",
                                 trailingKeyCode: nil, trailingFlags: [], commit: { pending })
        suite.expect(!late && log.isEmpty, "creating a single-key expansion can exhaust the deadline")

        for scenario in ["before", "waiting", "write", "layout", "stable"] {
            reset()
            var sameApp = scenario != "before"
            let paste = TransientPaste.shared
            paste.fail = ["write", "layout", "stable"].contains(scenario)
            paste.whileWaiting = {
                if scenario == "waiting" || scenario == "write" { sameApp = false }
                if scenario == "layout" { GlobalShortcut.label = "Z" }
            }
            PastePlainService.shared.holdsStandardPaste = true
            let accepted = postExpansion(deleteCount: 1, typedTrigger: ";", text: "a\nb",
                                         trailingKeyCode: nil, trailingFlags: [],
                                         failureKeyCode: CGKeyCode(kVK_ANSI_X), failureFlags: [.maskShift],
                                         destination: { (sameApp, 42) },
                                         commit: { log.append("decide"); return true },
                                         didExpand: { log.append("sound") })
            let expected = scenario == "before" ? [] : ["decide", "modifiers up"]
            let fallback = scenario == "stable" ? ["key \(kVK_ANSI_X)"] : []
            suite.expect(accepted == (scenario != "before") && log == expected + fallback,
                         "a changed target cancels before selection, and only a stable failure replays the key: \(scenario)")
        }

        reset()
        focusedSelection = completion
        textBefore = "gitgra"
        _ = postExpansion(deleteCount: 6, typedTrigger: "gitgra", text: "StartEnd",
                          trailingKeyCode: nil, trailingFlags: [])
        suite.expect(log == ["ask", "ask text 0..<6"] + deletes(7) + ["StartEnd"],
                     "an inline completion after a typed trigger takes one more backspace (issue #1377)")

        reset()
        _ = postExpansion(deleteCount: 6, typedTrigger: "gitgra", text: "StartEnd",
                          trailingKeyCode: nil, trailingFlags: [])
        suite.expect(log == ["ask"] + deletes(6) + ["StartEnd"],
                     "a field without a completion gets exactly the trigger's backspaces")

        reset()
        focusedSelection = (range: NSRange(location: 6, length: 4), textLength: 31)
        textBefore = "gitgra"
        _ = postExpansion(deleteCount: 6, typedTrigger: "gitgra", text: "StartEnd",
                          trailingKeyCode: nil, trailingFlags: [])
        suite.expect(log == ["ask"] + deletes(6) + ["StartEnd"],
                     "a selection short of the end, like a terminal's scrollback, keeps the trigger's backspaces")

        reset()
        ownWindowIsKey = true
        focusedSelection = completion
        textBefore = "gitgra"
        _ = postExpansion(deleteCount: 6, typedTrigger: "gitgra", text: "StartEnd",
                          trailingKeyCode: nil, trailingFlags: [])
        suite.expect(log == deletes(6) + ["StartEnd"],
                     "a key panel of ours, like the island's scratchpad, never asks the app behind it")

        reset()
        focusedSelection = completion
        textBefore = "search"
        _ = postExpansion(deleteCount: 6, typedTrigger: "gitgra", text: "StartEnd",
                          trailingKeyCode: nil, trailingFlags: [])
        suite.expect(log == ["ask", "ask text 0..<6"] + deletes(6) + ["StartEnd"],
                     "a selection after text other than the typed trigger, as behind a launcher, keeps the count")

        reset()
        focusedSelection = completion
        _ = postExpansion(deleteCount: 6, typedTrigger: "gitgra", text: "StartEnd",
                          trailingKeyCode: nil, trailingFlags: [])
        suite.expect(log == ["ask", "ask text 0..<6"] + deletes(6) + ["StartEnd"],
                     "a field that gives only its selection and length, or runs out of time, keeps the count")

        reset()
        focusedSelection = completion
        textBefore = ";test"
        _ = postExpansion(deleteCount: 5, typedTrigger: ";test", text: "test123",
                          trailingKeyCode: CGKeyCode(kVK_Space), trailingFlags: [], trailingText: " ")
        suite.expect(log == ["ask", "ask text 1..<6"] + deletes(6) + ["test123", "key \(kVK_Space)"],
                     "a delimiter-completed trigger clears the completion before typing and the delimiter")

        reset()
        focusedSelection = completion
        textBefore = ";test"
        _ = postExpansion(deleteCount: 5, typedTrigger: ";test", text: "first\nsecond",
                          trailingKeyCode: CGKeyCode(kVK_Space), trailingFlags: [], trailingText: " ")
        suite.expect(log == ["modifiers up", "ask", "ask text 1..<6"] + deletes(6) + ["paste first\nsecond "],
                     "a multi-line snippet asks the field only when its backspaces go out with the paste")

        // A line break in the middle, at the end, or followed by a blank line
        // (issue #4863): the whole text goes out in one paste, after the
        // trigger's backspaces, with every line break it was saved with.
        for text in ["Line One\nLine Two", "Line One\n\nLine Two", "A line of text,\n", "A line of text,\n\n"] {
            reset()
            _ = postExpansion(deleteCount: 3, typedTrigger: ";;x", text: text,
                              trailingKeyCode: CGKeyCode(kVK_Space), trailingFlags: [], trailingText: " ")
            suite.expect(log == ["modifiers up", "ask"] + deletes(3) + ["paste \(text) "],
                         "a trigger completed by a space pastes \(text.debugDescription) whole, then the space")

            reset()
            _ = postExpansion(deleteCount: 3, typedTrigger: ";;x", text: text,
                              trailingKeyCode: CGKeyCode(kVK_Return), trailingFlags: [], trailingText: "\r")
            suite.expect(log == ["modifiers up", "ask"] + deletes(3) + ["paste \(text)\n"],
                         "a trigger completed by Return pastes \(text.debugDescription) whole, then a line break")

            reset()
            _ = postExpansion(deleteCount: 2, typedTrigger: ";;", text: text,
                              trailingKeyCode: nil, trailingFlags: [])
            suite.expect(log == ["modifiers up", "ask"] + deletes(2) + ["paste \(text)"],
                         "an immediate trigger pastes \(text.debugDescription) whole, with nothing typed")
        }

        // A script's file goes out like a pasted text: the trigger is erased
        // only with the paste, and a paste called off says so once, so the
        // file can be dropped.
        let file = SnippetScriptFile(url: URL(fileURLWithPath: "/x/card.png"), imageData: nil)
        for scenario in ["pasted", "moved on", "failed"] {
            reset()
            var sameApp = true
            TransientPaste.shared.fail = scenario == "failed"
            TransientPaste.shared.whileWaiting = { if scenario == "moved on" { sameApp = false } }
            let accepted = postExpansion(deleteCount: 3, typedTrigger: ";;x", text: "", file: file,
                                         trailingKeyCode: nil, trailingFlags: [],
                                         destination: { (sameApp, 42) },
                                         didExpand: { log.append("kept") }, didNotExpand: { log.append("dropped") })
            let outcome = scenario == "pasted" ? ["ask"] + deletes(3) + ["paste file card.png", "kept"] : ["dropped"]
            suite.expect(accepted && log == ["modifiers up"] + outcome,
                         "a script's file is \(scenario) with the trigger, found \(log)")
        }

        // Plain-text paste can have Command-V as its own shortcut. It lets a
        // snippet's paste through, or it takes that paste for a press of the
        // shortcut when the trigger is already erased.
        reset()
        PastePlainService.shared.holdsStandardPaste = true
        _ = postExpansion(deleteCount: 3, typedTrigger: ";;x", text: "Line One\nLine Two",
                          trailingKeyCode: nil, trailingFlags: [])
        suite.expect(log == ["modifiers up", "ask"] + deletes(3)
                     + ["release plain paste", "paste Line One\nLine Two", "restore plain paste"],
                     "a pasted snippet goes out with plain-text paste's Command-V released, then restored")

        reset()
        _ = postExpansion(deleteCount: 3, typedTrigger: ";;x", text: "Line One\nLine Two",
                          trailingKeyCode: nil, trailingFlags: [])
        suite.expect(log == ["modifiers up", "ask"] + deletes(3) + ["paste Line One\nLine Two"],
                     "a plain-text paste shortcut other than Command-V stays registered")

        reset()
        PastePlainService.shared.holdsStandardPaste = true
        _ = postExpansion(deleteCount: 3, typedTrigger: ";;x", text: "one line",
                          trailingKeyCode: nil, trailingFlags: [])
        suite.expect(log == ["ask"] + deletes(3) + ["one line"],
                     "a typed snippet never touches the plain-text paste shortcut")

        reset()
        focusedSelection = completion
        _ = postExpansion(deleteCount: 0, typedTrigger: "", text: "StartEnd", trailingKeyCode: nil, trailingFlags: [])
        suite.expect(log == ["StartEnd"],
                     "an insertion with no trigger to clear never asks the field or deletes")
    }
}
