// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// A tab of the menu panel closes on a click away like any other; only a
/// hosted tool, a confirmation or a running job holds the panel open. Quick
/// toggles once held it for as long as its tab showed, from when losing
/// activation closed the panel, and that left a click away doing nothing.
enum MenuPanelHoldContract {
    static func run(_ suite: TestSuite) {
        let source = (try? String(contentsOfFile:
                "Sources/Vorssaint/UI/MenuPanel/QuickTogglesSection.swift", encoding: .utf8)) ?? ""
        let code = source.components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        suite.expect(code.contains("struct QuickTogglesSection: View"),
                     "the Quick toggles section source is readable from the repo root")
        suite.expect(!code.contains("viewKeepsPopoverOpen"),
                     "the Quick toggles tab never holds the menu panel open against a click away")
    }
}
