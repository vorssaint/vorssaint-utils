// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Tiny text needs a deeper shade on light backgrounds and a lighter shade
/// on dark ones. Resolve at drawing time, including in cached menu bar images.
enum NetworkTint {
    static let download = adaptive(light: NSColor(srgbRed: 0.00, green: 0.33, blue: 0.67, alpha: 1),
                                   dark: NSColor(srgbRed: 0.38, green: 0.80, blue: 1.00, alpha: 1))
    static let upload = adaptive(light: NSColor(srgbRed: 0.65, green: 0.27, blue: 0.00, alpha: 1),
                                 dark: NSColor(srgbRed: 1.00, green: 0.69, blue: 0.32, alpha: 1))

    // The light panel's deeper shades keep the six-point dots visible on white.
    private static let green = adaptive(light: NSColor(srgbRed: 0.00, green: 0.44, blue: 0.18, alpha: 1),
                                        dark: .systemGreen)
    private static let yellow = adaptive(light: NSColor(srgbRed: 0.56, green: 0.36, blue: 0.00, alpha: 1),
                                         dark: .systemYellow)
    private static let red = adaptive(light: NSColor(srgbRed: 0.68, green: 0.08, blue: 0.10, alpha: 1),
                                      dark: .systemRed)

    private static func adaptive(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        }
    }

    // Use the panel's units for colored readings. Leave the original compact
    // layout intact for people who haven't enabled direction colors.
    static func rate(_ bytesPerSecond: Double, colored: Bool, inBits: Bool) -> String {
        colored ? MetricFormat.networkRate(bytesPerSecond, inBits: inBits)
                : MetricFormat.networkRateCompact(bytesPerSecond, inBits: inBits)
    }

    enum RateStyle {
        case plain, colored, coloredWithArrows

        init(colored: Bool, differentiateWithoutColor: Bool) {
            self = colored ? (differentiateWithoutColor ? .coloredWithArrows : .colored) : .plain
        }

        var showsArrows: Bool { self != .colored }

        // Allow a localized thousands separator and a decimal rounding up to
        // 10.0. Keep the same width across samples, including missing values.
        var widthSamples: [String] {
            let samples = self == .plain ? ["999Kb", "1023M"] : ["1,023 MB/s", "10.0 Mbps"]
            return showsArrows ? samples.flatMap { ["↓" + $0, "↑" + $0] } : samples
        }

        func lines(down: String, up: String, uploadFirst: Bool) -> [(String, NSColor)] {
            let received = (showsArrows ? "↓\(down)" : down, self == .plain ? NSColor.labelColor : download)
            let sent = (showsArrows ? "↑\(up)" : up, self == .plain ? NSColor.labelColor : upload)
            return uploadFirst ? [sent, received] : [received, sent]
        }
    }

    static func dot(_ status: NetworkReachability.Status) -> NSColor {
        switch status {
        case .online: return green
        case .checking, .unverified: return yellow
        case .offline: return red
        }
    }
}
