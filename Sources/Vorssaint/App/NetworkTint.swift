// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Tiny text needs a deeper shade on light backgrounds and a lighter shade
/// on dark ones. Resolve at drawing time, including in cached menu bar images.
enum NetworkTint {
    static let download = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.38, green: 0.80, blue: 1.00, alpha: 1)
            : NSColor(srgbRed: 0.00, green: 0.33, blue: 0.67, alpha: 1)
    }
    static let upload = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 1.00, green: 0.69, blue: 0.32, alpha: 1)
            : NSColor(srgbRed: 0.65, green: 0.27, blue: 0.00, alpha: 1)
    }

    static func lines(down: String, up: String, uploadFirst: Bool, colored: Bool) -> [(String, NSColor)] {
        let received = ("↓\(down)", colored ? download : NSColor.labelColor)
        let sent = ("↑\(up)", colored ? upload : NSColor.labelColor)
        return uploadFirst ? [sent, received] : [received, sent]
    }

    static func dot(_ status: NetworkReachability.Status) -> NSColor {
        switch status {
        case .online: return .systemGreen
        case .checking, .unverified: return .systemYellow
        case .offline: return .systemRed
        }
    }
}
