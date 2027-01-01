// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

enum AppAccentTintTests {
    private struct Editor: NSViewRepresentable {
        @Binding var text: String
        let created: (NSTextField) -> Void

        final class Coordinator: NSObject, NSTextFieldDelegate {
            var text: Binding<String>
            init(text: Binding<String>) { self.text = text }
            func controlTextDidChange(_ notification: Notification) {
                guard let field = notification.object as? NSTextField else { return }
                text.wrappedValue = field.stringValue
            }
        }

        func makeCoordinator() -> Coordinator { Coordinator(text: $text) }
        func makeNSView(context: Context) -> NSTextField {
            let field = NSTextField(string: text)
            field.delegate = context.coordinator
            created(field)
            return field
        }
        func updateNSView(_ field: NSTextField, context: Context) {
            context.coordinator.text = $text
            if field.stringValue != text { field.stringValue = text }
        }
    }

    private struct Draft: View {
        @State private var text = "saved text"
        let created: (NSTextField) -> Void
        var body: some View { Editor(text: $text, created: created) }
    }

    static func run(_ suite: TestSuite) {
        let appearance = AppAppearanceController.shared
        let original = appearance.accentColorHex
        defer { appearance.accentColorHex = original }
        appearance.accentColorHex = nil
        var fields: [NSTextField] = []
        let host = NSHostingView(rootView: Draft { fields.append($0) }.appAccentTint())
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 280, height: 60),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.contentView = nil; window.close() }
        func settle() {
            host.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.08))
            host.layoutSubtreeIfNeeded()
        }
        settle()
        guard let field = fields.first else {
            suite.expect(false, "accent test mounts its native editor")
            return
        }
        let draft = "unfinished edit"
        field.stringValue = draft
        field.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: field))
        suite.expect(window.makeFirstResponder(field), "the draft editor accepts focus")
        let editor = field.currentEditor()
        suite.expect(editor != nil, "the draft has an active field editor")
        editor?.selectedRange = NSRange(location: 3, length: 4)
        for color: String? in ["#007AFF", "#FF9500", nil] {
            appearance.accentColorHex = color
            settle()
            suite.expect(fields.count == 1 && fields.first === field,
                         "switching system/custom accents preserves the mounted editor")
            suite.expect(field.stringValue == draft, "accent changes preserve the unfinished draft")
            suite.expect(editor != nil && window.firstResponder === editor,
                         "accent changes preserve first responder")
            suite.expect(editor?.selectedRange == NSRange(location: 3, length: 4),
                         "accent changes preserve the editing selection")
        }
    }
}
