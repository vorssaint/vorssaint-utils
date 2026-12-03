// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// The fonts measured and drawn in the closed island.
enum NotchCompactTypography {
    static let reading = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium)
    static let secondary = NSFont.systemFont(ofSize: 9, weight: .medium)
    static let title = NSFont.systemFont(ofSize: 11, weight: .semibold)
    static let message = NSFont.systemFont(ofSize: 11, weight: .regular)

    static func watchFont(_ value: String) -> NSFont {
        value.contains(where: \.isNumber) && !value.contains(where: \.isLetter) ? reading : title
    }

    static func width(_ text: String, font: NSFont) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
    }

    /// Keep the desired center when it fits. A shorter strip can need to
    /// move the content just enough to keep its whole frame inside.
    static func center(_ desired: CGFloat, in height: CGFloat, contentHeight: CGFloat, padding: CGFloat = 0) -> CGFloat {
        let half = min(contentHeight / 2 + padding, height / 2)
        return min(height - half, max(half, desired))
    }
}
