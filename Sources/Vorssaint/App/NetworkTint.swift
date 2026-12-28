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

    /// One snapshot for sizing, coloring and formatting a pair of live rates.
    struct RateStyle {
        let colored: Bool
        let showsArrows: Bool
        let decimalPlaces: Int
        let download: NSColor
        let upload: NSColor
        let cacheKey: String

        init(colored: Bool, differentiateWithoutColor: Bool = false,
             downloadHex: String = "", uploadHex: String = "", decimalPlaces: Int = 2) {
            self.colored = colored
            self.decimalPlaces = MetricFormat.networkDecimals(decimalPlaces)
            let down = MenuBarUsageBarSupport.normalizedColorHex(downloadHex)
            let up = MenuBarUsageBarSupport.normalizedColorHex(uploadHex)
            download = down.map(Self.color) ?? NetworkTint.download
            upload = up.map(Self.color) ?? NetworkTint.upload
            // A matching pair of custom colors cannot identify the direction on its own.
            showsArrows = !colored || differentiateWithoutColor || (down != nil && down == up)
            cacheKey = colored ? "\(down ?? "")|\(up ?? "")|\(self.decimalPlaces)|\(showsArrows)" : "plain"
        }

        static func current(in defaults: UserDefaults = .standard,
                            differentiateWithoutColor: Bool = false) -> Self {
            Self(colored: defaults.bool(forKey: DefaultsKey.networkDirectionColors),
                 differentiateWithoutColor: differentiateWithoutColor,
                 downloadHex: defaults.string(forKey: DefaultsKey.networkDownloadColor) ?? "",
                 uploadHex: defaults.string(forKey: DefaultsKey.networkUploadColor) ?? "",
                 decimalPlaces: defaults.object(forKey: DefaultsKey.networkDecimalPlaces) as? Int ?? 2)
        }

        private static func color(_ hex: String) -> NSColor {
            let rgb = MenuBarUsageBarSupport.rgb(for: hex, fallback: hex)
            return NSColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
        }

        func rate(_ bytesPerSecond: Double, inBits: Bool, compactWhenPlain: Bool = false) -> String {
            if !colored && compactWhenPlain {
                return MetricFormat.networkRateCompact(bytesPerSecond, inBits: inBits)
            }
            return MetricFormat.networkRate(bytesPerSecond, inBits: inBits,
                                             decimalPlaces: colored ? decimalPlaces : nil)
        }

        var widthSamples: [String] {
            let fraction = decimalPlaces == 0 ? "" : "." + String(repeating: "9", count: decimalPlaces)
            let samples = colored ? ["1023\(fraction) MB/s", "999\(fraction) Mbps"] : ["999Kb", "1023M"]
            return showsArrows ? samples.flatMap { ["↓" + $0, "↑" + $0] } : samples
        }

        func lines(down: String, up: String, uploadFirst: Bool) -> [(String, NSColor)] {
            let received = (showsArrows ? "↓\(down)" : down, colored ? download : NSColor.labelColor)
            let sent = (showsArrows ? "↑\(up)" : up, colored ? upload : NSColor.labelColor)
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
