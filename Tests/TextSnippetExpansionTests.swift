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
    static var duringSelection: (() -> Void)?
    static var onCreation: ((CGKeyCode, Bool) -> Bool)?

    final class CGEventSource {
        var userData: Int64 = 0
        init?(stateID: CGEventSourceStateID) {}
    }

    final class CGEvent {
        let keyCode: CGKeyCode
        let keyDown: Bool
        var flags: CGEventFlags = []
        var text = ""
        init?(keyboardEventSource: CGEventSource?, virtualKey: CGKeyCode, keyDown: Bool) {
            guard onCreation?(virtualKey, keyDown) != false else { return nil }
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

    enum NSWorkspace {
        static var shared = Workspace()
        struct Workspace { var frontmostApplication: Application? = Application() }
        struct Application { var processIdentifier: pid_t = 42 }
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
            duringSelection?()
            return focusedSelection.map { FocusedTextSelection(range: $0.range, textLength: $0.textLength) }
        }
    }

    /// Posts at once what the real paste posts after the modifiers come up.
    final class TransientPaste {
        static let shared = TransientPaste()
        var beforePreparation: (() -> Void)?
        var afterPreparation: (() -> Void)?
        var beforePaste: (() -> Void)?
        func paste(_ text: String,
                   expectedChangeCount: Int? = nil,
                   admit: () -> Bool = { true },
                   prepareShortcut: (() -> Bool)? = nil,
                   refreshSelectionIfNeeded: (() -> Bool)? = nil,
                   canPostShortcut: (() -> Bool)? = nil,
                   willPostShortcut: (() -> Void)? = nil,
                   didPostShortcut: (() -> Void)? = nil,
                   didFail: (() -> Void)? = nil) -> Bool {
            guard admit() else { return false }
            log.append("modifiers up")
            beforePreparation?()
            guard prepareShortcut?() != false else { didFail?(); return true }
            afterPreparation?()
            _ = refreshSelectionIfNeeded?()
            guard canPostShortcut?() != false else { didFail?(); return true }
            willPostShortcut?()
            beforePaste?()
            guard canPostShortcut?() != false else { didFail?(); return true }
            log.append("paste \(text)")
            didPostShortcut?()
            return true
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
            NSWorkspace.shared = .init()
            duringSelection = nil
            onCreation = nil
            TransientPaste.shared.beforePreparation = nil
            TransientPaste.shared.afterPreparation = nil
            TransientPaste.shared.beforePaste = nil
            PastePlainService.shared.holdsStandardPaste = false
        }
        defer { reset() }
        let completion = (range: NSRange(location: 6, length: 2), textLength: 8)
        let deletes = { (count: Int) in Array(repeating: "⌫", count: count) }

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
        suite.expect(log == ["modifiers up", "ask", "ask text 1..<6", "ask", "ask text 1..<6"]
                     + deletes(6) + ["paste first\nsecond "],
                     "a multi-line snippet confirms its extra backspace when the paste is ready")

        reset()
        focusedSelection = completion
        textBefore = ";test"
        TransientPaste.shared.afterPreparation = { focusedSelection = nil }
        _ = postExpansion(deleteCount: 5, typedTrigger: ";test", text: "first\nsecond",
                          trailingKeyCode: nil, trailingFlags: [])
        suite.expect(log == ["modifiers up", "ask", "ask text 1..<6", "ask"]
                     + deletes(5) + ["paste first\nsecond"],
                     "a withdrawn completion never deletes a character before the trigger")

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

        for text in ["one line", "first\nsecond"] {
            reset()
            focusedSelection = completion
            textBefore = "gitgra"
            let consumed = postExpansion(deleteCount: 6, typedTrigger: "gitgra", text: text,
                                         trailingKeyCode: CGKeyCode(kVK_Space), trailingFlags: [],
                                         trailingText: " ", failureKeyCode: CGKeyCode(kVK_Space),
                                         commit: { log.append("expired"); return false },
                                         didExpand: { log.append("sound") })
            let reads = text == "one line" ? ["ask", "ask text 0..<6"] : []
            suite.expect(!consumed && log == reads + ["expired"],
                         "expiry after preparation passes the delimiter without deletes, typing, paste or sound")
        }

        reset()
        let consumed = postExpansion(deleteCount: 1, typedTrigger: ";", text: "expanded",
                                     trailingKeyCode: nil, trailingFlags: [],
                                     commit: { log.append("consume"); return true },
                                     didExpand: { log.append("sound") })
        suite.expect(consumed && log == ["ask", "consume", "⌫", "expanded", "sound"],
                     "the field answers before the tap commits, and only then can the first delete go out")

        let switchApp = { NSWorkspace.shared.frontmostApplication = .init(processIdentifier: 87) }
        for text in ["one line", "first\nsecond"] {
            for switchFocus in [false, true] {
                reset()
                onCreation = { key, down in
                    if key == CGKeyCode(kVK_Delete), !down {
                        if switchFocus { switchApp() }
                        return switchFocus
                    }
                    return true
                }
                _ = postExpansion(deleteCount: 1, typedTrigger: ";", text: text,
                                  trailingKeyCode: nil, trailingFlags: [], failureKeyCode: 7,
                                  didExpand: { log.append("sound") })
                let reads = text == "one line" ? ["ask"] : ["modifiers up", "ask"]
                suite.expect(log == reads,
                             "a missing key-up or a switch during creation stops both halves and the replacement")
            }
        }
        reset()
        onCreation = { key, down in key != 0 || down }
        _ = postExpansion(deleteCount: 0, typedTrigger: "", text: "value",
                          trailingKeyCode: CGKeyCode(kVK_Return), trailingFlags: [],
                          didExpand: { log.append("sound") })
        suite.expect(log.isEmpty, "an incomplete text pair never sends Return or reports success")

        reset()
        onCreation = { key, down in
            if key == CGKeyCode(kVK_Tab), down { switchApp() }
            return true
        }
        _ = postExpansion(deleteCount: 0, typedTrigger: "", text: "value",
                          trailingKeyCode: CGKeyCode(kVK_Tab), trailingFlags: [],
                          didExpand: { log.append("sound") })
        suite.expect(log == ["value"], "a late Tab cannot reach the next app or signal success")

        for stage in ["modifiers", "selection", "clipboard", "shortcut"] {
            reset()
            PastePlainService.shared.holdsStandardPaste = true
            switch stage {
            case "modifiers": TransientPaste.shared.beforePreparation = switchApp
            case "selection": duringSelection = switchApp
            case "clipboard": TransientPaste.shared.afterPreparation = switchApp
            default: TransientPaste.shared.beforePaste = switchApp
            }
            let accepted = postExpansion(deleteCount: 1, typedTrigger: ";", text: "one\ntwo",
                                         trailingKeyCode: nil, trailingFlags: [], failureKeyCode: 7,
                                         didExpand: { log.append("sound") })
            var expected = ["modifiers up"]
            if stage != "modifiers" { expected.append("ask") }
            if stage == "shortcut" { expected += ["⌫", "release plain paste", "restore plain paste"] }
            suite.expect(accepted && log == expected,
                         "a switch during \(stage) sends neither the paste nor the swallowed key to another app")
        }
    }
}
