// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// Exercise the production formatter and field delegate without showing a
/// window, posting a key, or changing application preferences.
enum NotchTimerInputTests {
    static func run(_ suite: TestSuite) {
        for maximum in [23, 59, 180] {
            let formatter = NotchTimerNumberFormatter(range: 0...maximum)
            for input in ["", "0", "9", "١٢", "１２", String(maximum)] {
                suite.expect(formatter.isPartialStringValid(input, newEditingString: nil, errorDescription: nil),
                             "the native number field accepts decimal digits and an empty editing draft: \(input)")
            }
            for input in ["abc", "12a", "-1", "+1", "1.5", "1:30", " 5", "5\n", "⑨", "²", "½", "Ⅸ",
                          "999999999999999999999", String(maximum + 1)] {
                suite.expect(!formatter.isPartialStringValid(input, newEditingString: nil, errorDescription: nil),
                             "invalid keys and pasted values are rejected before changing the native field: \(input)")
            }
        }

        var value = 12
        let field = NotchTimerNumberNativeField()
        let input = NotchTimerNumberField(value: Binding(get: { value }, set: { value = $0 }),
                                         range: 0...59, label: "Seconds")
        let delegate = input.makeCoordinator()
        let editor = NSTextView()
        field.stringValue = "٣٧"
        delegate.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
        suite.expect(value == 37, "native editing updates the bound duration before Start can be clicked")
        field.stringValue = "9"
        delegate.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
        delegate.controlTextDidEndEditing(Notification(name: NSControl.textDidEndEditingNotification, object: field))
        suite.expect(field.stringValue == "09", "ending an edit normalizes a one-digit component")
        value = 59
        _ = delegate.control(field, textView: editor, doCommandBy: #selector(NSResponder.moveUp(_:)))
        suite.expect(value == 59, "arrow adjustment cannot exceed a component's maximum")
        value = 0
        _ = delegate.control(field, textView: editor, doCommandBy: #selector(NSResponder.moveDown(_:)))
        suite.expect(value == 0, "arrow adjustment cannot underflow a component")

        let focusFormatter = NotchTimerNumberFormatter(range: NotchPomodoroConfiguration.focusRange)
        suite.expect(!focusFormatter.isPartialStringValid("0", newEditingString: nil, errorDescription: nil)
                  && focusFormatter.isPartialStringValid("", newEditingString: nil, errorDescription: nil),
                     "Pomodoro rejects zero but permits clearing an unfinished draft")
        var focus = 25
        let focusInput = NotchTimerNumberField(value: Binding(get: { focus }, set: { focus = $0 }),
                                               range: NotchPomodoroConfiguration.focusRange, label: "Focus")
        let focusDelegate = focusInput.makeCoordinator()
        field.stringValue = ""
        focusDelegate.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
        focusDelegate.controlTextDidEndEditing(Notification(name: NSControl.textDidEndEditingNotification, object: field))
        suite.expect(focus == 25 && field.stringValue == "25",
                     "clearing focus and leaving the field preserves the previous duration")
        focus = 1
        _ = focusDelegate.control(field, textView: editor, doCommandBy: #selector(NSResponder.moveDown(_:)))
        suite.expect(focus == 1, "Pomodoro arrow adjustment respects its one-minute minimum")

        for seconds in [Int.min, 0, 1, 59, 60, 86_399, Int.max] {
            var session = NotchTimerSession()
            session.start(mode: .timer, seconds: seconds, now: 100)
            let expected = min(86_399, max(1, seconds))
            suite.expect(session.duration == Double(expected), "session input clamps safely at second precision")
            suite.expect(!session.finishIfDue(at: 100 + Double(expected) - 0.001),
                         "a precise timer never completes before its last millisecond")
            suite.expect(session.finishIfDue(at: 100 + Double(expected)),
                         "a precise timer completes at its exact deadline")
        }
        escapeAfterFocus(suite)
        keyLoop(suite)
    }

    /// Escape restores the value a field had when it took focus.
    private static func escapeAfterFocus(_ suite: TestSuite) {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: CGRect(x: -10_000, y: -10_000, width: 120, height: 60),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        var value = 25
        let delegate = NotchTimerNumberField(value: Binding(get: { value }, set: { value = $0 }),
                                             range: NotchPomodoroConfiguration.focusRange, label: "Focus").makeCoordinator()
        let field = NotchTimerNumberNativeField(frame: CGRect(x: 10, y: 15, width: 60, height: 30))
        field.delegate = delegate
        window.contentView?.addSubview(field)
        let edits: [(name: String, edited: Int, edit: (NSTextView) -> Void)] = [
            ("nothing", 25, { _ in }),
            ("an arrow key", 26, { $0.doCommand(by: #selector(NSResponder.moveUp(_:))) }),
            ("typing", 7, { $0.insertText("7", replacementRange: $0.selectedRange()) }),
        ]
        for (name, edited, edit) in edits {
            value = 25
            window.makeFirstResponder(field)
            let editor = window.firstResponder as? NSTextView
            editor.map(edit)
            let changed = value
            editor?.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
            suite.expect(changed == edited && value == 25,
                         "Escape after \(name) restores the value from when the field took focus")
        }
    }

    /// Plain fields stand in for the island's controls on either side of the page.
    private static func keyLoop(_ suite: TestSuite) {
        _ = NSApplication.shared
        let tab = #selector(NSResponder.insertTab(_:)), backTab = #selector(NSResponder.insertBacktab(_:))
        let text = FeatureStrings.notchActivities(.enUS)
        let pages: [(mode: String, view: AnyView, fields: Int)] = [
            ("timer", AnyView(NotchTimerDurationPicker(seconds: .constant(90), text: text)), 3),
            ("Pomodoro", AnyView(NotchTimerNumberField(value: .constant(25), range: NotchPomodoroConfiguration.focusRange,
                                                       label: text.focus).frame(width: 64, height: 34)), 1),
        ]
        for page in pages {
            let window = NSWindow(contentRect: CGRect(x: -10_000, y: -10_000, width: 400, height: 80),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.autorecalculatesKeyViewLoop = false
            defer { window.contentView = nil; window.close() }
            let content = NSView(frame: CGRect(x: 0, y: 0, width: 400, height: 80))
            window.contentView = content
            let before = NSTextField(frame: CGRect(x: 0, y: 25, width: 40, height: 30))
            let after = NSTextField(frame: CGRect(x: 360, y: 25, width: 40, height: 30))
            let host = NSHostingView(rootView: AnyView(EmptyView()))
            host.frame = CGRect(x: 50, y: 0, width: 300, height: 80)
            for view in [before, host, after] { content.addSubview(view) }
            // The loop is built before the page mounts, as in the island.
            window.recalculateKeyViewLoop()
            window.selectKeyView(following: before)
            host.rootView = page.view
            NotchCompactTests.settle(host)
            let shown = NotchCompactTests.descendants(host).compactMap { $0 as? NotchTimerNumberNativeField }
                .sorted { $0.convert(.zero, to: nil).x < $1.convert(.zero, to: nil).x }
            guard shown.count == page.fields else {
                suite.expect(false, "the \(page.mode) page shows \(page.fields) duration fields, got \(shown.count)")
                continue
            }
            func press(_ command: Selector, in field: NSView) -> NSView? {
                window.makeFirstResponder(field)
                (window.firstResponder as? NSTextView)?.doCommand(by: command)
                return (window.firstResponder as? NSTextView)?.delegate as? NSView
            }
            suite.expect(press(tab, in: before) === shown[0] && press(backTab, in: after) === shown[page.fields - 1],
                         "Tab and Shift-Tab from the island's other controls enter the \(page.mode) duration fields at either end")
            // SwiftUI can relink a mounted page and leave its fields out.
            shown.forEach { $0.nextKeyView = nil }
            for index in shown.indices.dropLast() {
                suite.expect(press(tab, in: shown[index]) === shown[index + 1]
                             && press(backTab, in: shown[index + 1]) === shown[index],
                             "Tab and Shift-Tab step between neighboring \(page.mode) duration fields")
            }
            suite.expect(press(tab, in: shown[page.fields - 1]) === after,
                         "Tab from the last \(page.mode) duration field continues to the island's next control")
            suite.expect(press(backTab, in: shown[0]) === before,
                         "Shift-Tab from the first \(page.mode) duration field returns to the island's previous control")
        }
    }
}
