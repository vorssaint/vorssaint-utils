// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum MenuBarTrayLayout {
    static func slotWidth(_ width: CGFloat, collapsed: Bool, divider: Bool) -> CGFloat {
        collapsed ? width : (divider ? 10 : 1)
    }

    enum Pointer { case icon, bar, away }

    static func delay(collapsed: Bool, pointer: Pointer, suppressed: Bool) -> TimeInterval? {
        if collapsed && pointer == .icon && !suppressed { return 0.3 }
        if !collapsed && pointer == .away { return 2 }
        return nil
    }

    struct Display {
        let width: CGFloat
        let statusWidth: CGFloat
    }

    /// Leave room for the clock and tray. MenuBarAgent ignores any single
    /// slot wider than half the narrowest screen including AppKit's padding.
    static func lengths(displays: [Display], modern: Bool, inset: CGFloat = 0) -> [CGFloat] {
        guard let narrowest = displays.map(\.width).min(), displays.allSatisfy({
            $0.width.isFinite && $0.width >= 256 && $0.statusWidth.isFinite &&
                $0.statusWidth > 0 && $0.statusWidth <= $0.width
        }) else { return [] }
        if !modern { return [10_000] }
        let limit = floor(narrowest / 2) - 48
        let widths = displays.map(\.statusWidth)
        // Keep a short inner slot next to the tray, so the outer slot
        // overflows before macOS displaces the tray itself.
        let gap = max(1, (widths.min() ?? 0) - max(0, inset) - 36)
        let inner = min(limit, max(1, floor(gap / 2)))
        var result = [inner]
        var room = max(limit, ceil(widths.max() ?? 0) - 64 - inner)
        while room > 0 && result.count < 6 {
            result.append(min(limit, room))
            room -= limit
        }
        return result
    }
}
