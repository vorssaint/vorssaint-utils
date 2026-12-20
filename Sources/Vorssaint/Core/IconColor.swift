// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// How the icons that stand for a feature or section are coloured.
enum IconColorStyle: String, CaseIterable, Identifiable {
    case followAccent, monochrome

    var id: String { rawValue }

    static let fallback: IconColorStyle = .followAccent

    static func sanitized(_ raw: String?) -> IconColorStyle {
        guard let raw, let value = IconColorStyle(rawValue: raw) else { return fallback }
        return value
    }
}

/// The system colours icons take when the Mac's accent colour is Multicolor.
/// A colour belongs to a symbol, so a tool looks the same in the sidebar, the
/// menu bar panel and the Features page.
enum IconHue: CaseIterable {
    case blue, purple, pink, red, orange, yellow, green, teal, cyan, indigo
    /// White in dark mode and black in light mode. Gray looks switched off.
    case neutral

    /// Symbols not listed stay blue, the colour they had before.
    static func forSymbol(_ symbol: String) -> IconHue { table[symbol] ?? .blue }

    private static let table: [String: IconHue] = {
        // Each group follows the Apple app or System Settings pane closest to
        // the tool: Sound is pink, Displays and Bluetooth are blue, Notes is
        // yellow, Focus is indigo. The ones Apple paints gray, such as Keyboard
        // and Desktop & Dock, are neutral.
        let groups: [IconHue: [String]] = [
            .neutral: ["gearshape", "gearshape.2", "menubar.rectangle", "keyboard", "command",
                    "computermouse", "button.programmable", "hand.tap", "cursorarrow.click",
                    "cursorarrow.click.2", "cursorarrow.rays", "cursorarrow.motionlines",
                    "cursorarrow.and.square.on.square.dashed", "arrow.up.arrow.down",
                    "arrow.triangle.swap", "arrow.left.arrow.right",
                    "arrow.up.and.down.text.horizontal", "plus.magnifyingglass",
                    "gauge.with.dots.needle.67percent", "dock.rectangle",
                    "dock.arrow.down.rectangle", "rectangle.on.rectangle",
                    "rectangle.3.group", "rectangle.split.3x1",
                    "arrow.up.left.and.arrow.down.right", "xmark.rectangle",
                    "macwindow.on.rectangle", "macbook", "cpu", "memorychip",
                    "internaldrive", "cable.connector", "rectangle.connected.to.line.below",
                    "togglepower", "camera.viewfinder", "rectangle.stack", "web.camera",
                    "desktopcomputer", "lock.fill", "trash.slash", "wand.and.rays",
                    "info.circle", "externaldrive.badge.plus", "eject.fill"],
            .red: ["trash", "record.circle", "xmark.app", "xmark.octagon", "bell",
                   "bell.badge", "calendar", "music.note"],
            .pink: ["speaker.wave.2", "speaker.wave.2.fill", "hifispeaker", "list.number",
                    "heart.fill"],
            .orange: ["mic.slash", "timer", "shippingbox", "bolt", "bolt.fill",
                      "text.append"],
            .yellow: ["note.text", "star.fill", "sun.max.fill"],
            .green: ["battery.25percent", "battery.75percent", "chart.line.uptrend.xyaxis",
                     "fanblades.fill"],
            .teal: ["bubbles.and.sparkles", "sparkle"],
            .cyan: ["photo.on.rectangle", "sparkles.tv"],
            .indigo: ["moon.fill", "moon.zzz.fill"],
            .purple: ["sparkles", "eyedropper", "photo.on.rectangle.angled", "circle.grid.cross",
                      "face.smiling", "waveform"],
        ]
        var table: [String: IconHue] = [:]
        for (hue, symbols) in groups {
            for symbol in symbols { table[symbol] = hue }
        }
        return table
    }()
}

/// What an icon is painted with, before it becomes a SwiftUI colour.
enum IconPaint: Equatable {
    case accent, primary, hue(IconHue)

    /// Multicolor is what macOS calls having no accent of your own; a fixed
    /// accent paints every icon with that colour.
    static func resolve(style: IconColorStyle, isMulticolor: Bool, symbol: String) -> IconPaint {
        switch style {
        case .monochrome: return .primary
        case .followAccent: return isMulticolor ? .hue(IconHue.forSymbol(symbol)) : .accent
        }
    }
}
