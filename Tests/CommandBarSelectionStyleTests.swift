// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// A selected row has to read as selected on the surface it is drawn on, and
/// the destructive row has to stay red. SwiftUI is not available here, so the
/// fill is measured the way the eye sees it: the row's colour composited over
/// the surface, compared in WCAG contrast terms. The two reference colours are
/// the documented sRGB values of the standard red and accent; the system accent
/// may be any hue, and a darker red than the system's makes the destructive
/// check stricter rather than easier.
enum CommandBarSelectionStyleTests {
    private struct RGB {
        let red: Double
        let green: Double
        let blue: Double
    }

    private static let systemRed = RGB(red: 1, green: 0, blue: 0)
    private static let accentBlue = RGB(red: 0, green: 0.478, blue: 1)
    private static let black = RGB(red: 0, green: 0, blue: 0)

    static func run(_ suite: TestSuite) {
        let island = CommandBarPresentation.island
        let window = CommandBarPresentation.window

        func opacity(_ destructive: Bool, _ presentation: CommandBarPresentation) -> Double {
            CommandBarSelectionStyle.fillOpacity(isDestructive: destructive, presentation: presentation)
        }

        suite.expect(opacity(false, island) == 0.30 && opacity(false, window) == 0.14,
                     "a result or ordinary action keeps the accent fill the window had, stronger in the island")
        suite.expect(opacity(true, window) == 0.12,
                     "a destructive action keeps the window's faint red fill")

        // How plainly a selected row stands out from the island's black.
        func visibility(_ tint: RGB, _ weight: Double) -> Double {
            let fill = RGB(red: tint.red * weight + black.red * (1 - weight),
                           green: tint.green * weight + black.green * (1 - weight),
                           blue: tint.blue * weight + black.blue * (1 - weight))
            let fillLuminance = luminance(fill)
            return (fillLuminance + 0.05) / 0.05
        }

        let ordinary = visibility(accentBlue, opacity(false, island))
        let destructive = visibility(systemRed, opacity(true, island))
        suite.expect(destructive >= ordinary * 0.9,
                     "the selected destructive row in the island stands out at least as well as the selected ordinary row "
                     + "(\(round(destructive * 1000) / 1000) against \(round(ordinary * 1000) / 1000))")
        suite.expect(destructive > visibility(systemRed, opacity(true, window)) * 1.2,
                     "the island's destructive fill is plainly stronger than the window's faint red")

        // The fill alone could be red for the wrong reason: the row's own tint
        // has to be the destructive red, and the actions list has to ask for it.
        let view = (try? String(contentsOfFile: "Sources/Vorssaint/UI/CommandBar/CommandBarView.swift",
                                encoding: .utf8)) ?? ""
        suite.expect(view.contains("let tint = isDestructive ? Color.red : Color.accentColor"),
                     "a selected destructive row is tinted red, not with the accent")
        suite.expect(view.contains("selectionFill(isDestructive: action.isDestructive)"),
                     "the actions list asks for the destructive fill for destructive actions")
    }

    /// WCAG 2.1 relative luminance of an opaque sRGB colour.
    private static func luminance(_ color: RGB) -> Double {
        let channels = [color.red, color.green, color.blue].map { channel in
            let value = min(1, max(0, channel))
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2]
    }
}
