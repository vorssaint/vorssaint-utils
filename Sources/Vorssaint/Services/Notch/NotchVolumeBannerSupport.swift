// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics

/// Whether the island shows a volume level, is kept from showing one, or
/// has no volume notice up.
enum NotchVolumeBannerState { case shown, covered, quiet }

/// macOS raises its own volume banner for a level set outside the volume keys,
/// such as a swipe on AirPods, so taking the keys alone never kept it away.
/// The island shows that level too. While it does, the banner leaves the screen.
enum NotchVolumeBannerSupport {
    /// The menu bar process that draws the banner, on macOS 27 and later.
    static let host = "com.apple.MenuBarAgent"
    static let identifier = "volume-system-banner"

    static func isOffScreen(_ frame: CGRect, screens: [CGRect]) -> Bool {
        let union = screens.reduce(CGRect.null) { $0.union($1) }
        return !union.isNull && !frame.intersects(union)
    }

    /// Beyond every display, the same way hidden notification banners go.
    /// Nil once the banner is out of sight or no display can be read.
    static func hiddenOrigin(for frame: CGRect, screens: [CGRect]) -> CGPoint? {
        let union = screens.reduce(CGRect.null) { $0.union($1) }
        guard !union.isNull, frame.intersects(union) else { return nil }
        return CGPoint(x: union.minX - frame.width - 1_000, y: union.minY - frame.height - 1_000)
    }

    /// The display that shows most of the banner.
    static func display(for frame: CGRect, screens: [CGRect]) -> CGRect? {
        screens.filter { $0.intersects(frame) }.max { area($0.intersection(frame)) < area($1.intersection(frame)) }
    }

    /// Where a hidden banner goes back to. Its own place while a display still
    /// shows all of it, pulled inside the display that shows most of it when
    /// one shows only part. Once no display shows that place, the same spot on
    /// the main display, the first of `screens`, kept inside it, so a covered
    /// island never leaves the level out of sight. Nil when no display can be
    /// read.
    static func restoredOrigin(size: CGSize, origin: CGPoint, display: CGRect, screens: [CGRect]) -> CGPoint? {
        guard let main = screens.first else { return nil }
        let saved = CGRect(origin: origin, size: size)
        if screens.contains(where: { $0.contains(saved) }) { return origin }
        if let partial = Self.display(for: saved, screens: screens) {
            return CGPoint(x: max(partial.minX, min(origin.x, partial.maxX - size.width)),
                           y: max(partial.minY, min(origin.y, partial.maxY - size.height)))
        }
        // Across the room the banner had to move in, and down from the top.
        let room = display.width - size.width
        let across = room > 0 ? min(1, max(0, (origin.x - display.minX) / room)) : 0.5
        let down = min(max(0, origin.y - display.minY), max(0, main.height - size.height))
        return CGPoint(x: (main.minX + across * max(0, main.width - size.width)).rounded(), y: main.minY + down)
    }

    private static func area(_ rect: CGRect) -> CGFloat { rect.isNull ? 0 : rect.width * rect.height }
}
