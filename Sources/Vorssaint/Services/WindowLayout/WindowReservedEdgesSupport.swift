// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreGraphics

/// Space kept clear along chosen edges of a display, such as a damaged strip of
/// a panel. It narrows the frame every placement works in, so shortcuts, edge
/// snapping and the green button treat the strip as off screen, unlike the
/// screen gap, which is the same on every side and only spaces snapped windows.
enum WindowReservedEdgesSupport {
    struct Insets: Equatable {
        var top: CGFloat = 0
        var left: CGFloat = 0
        var bottom: CGFloat = 0
        var right: CGFloat = 0

        var isEmpty: Bool { top <= 0 && left <= 0 && bottom <= 0 && right <= 0 }
    }

    static let pointsRange = 0...1000

    static var insets: Insets {
        let defaults = UserDefaults.standard
        func value(_ key: String) -> CGFloat { CGFloat(sanitized(defaults.integer(forKey: key))) }
        return Insets(top: value(DefaultsKey.windowLayoutReservedEdgeTop),
                      left: value(DefaultsKey.windowLayoutReservedEdgeLeft),
                      bottom: value(DefaultsKey.windowLayoutReservedEdgeBottom),
                      right: value(DefaultsKey.windowLayoutReservedEdgeRight))
    }

    static func sanitized(_ points: Int) -> Int {
        min(max(points, pointsRange.lowerBound), pointsRange.upperBound)
    }

    static func visibleFrame(_ visibleFrame: CGRect, for screen: NSScreen) -> CGRect {
        let insets = insets
        guard !insets.isEmpty else { return visibleFrame }
        let builtInOnly = UserDefaults.standard.bool(forKey: DefaultsKey.windowLayoutReservedEdgesBuiltInOnly)
        guard !builtInOnly || screen.isBuiltInDisplay else { return visibleFrame }
        return adjustedFrame(visibleFrame, insets: insets)
    }

    /// AppKit coordinates: `top` trims from maxY. Each axis keeps at least 80pt,
    /// like the screen gap; when the two sides of an axis ask for more than
    /// that allows, both shrink in proportion so neither edge wins outright.
    static func adjustedFrame(_ frame: CGRect, insets: Insets) -> CGRect {
        guard !insets.isEmpty else { return frame }
        func fitted(_ first: CGFloat, _ second: CGFloat, in length: CGFloat) -> (CGFloat, CGFloat) {
            let first = max(0, first), second = max(0, second)
            let room = max(0, length - 80)
            guard first + second > room else { return (first, second) }
            let scale = room / (first + second)
            return (first * scale, second * scale)
        }
        let (left, right) = fitted(insets.left, insets.right, in: frame.width)
        let (bottom, top) = fitted(insets.bottom, insets.top, in: frame.height)
        return CGRect(x: frame.minX + left, y: frame.minY + bottom,
                      width: frame.width - left - right, height: frame.height - bottom - top)
    }
}

extension NSScreen {
    var isBuiltInDisplay: Bool {
        guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return false
        }
        return CGDisplayIsBuiltin(number.uint32Value) != 0
    }
}
