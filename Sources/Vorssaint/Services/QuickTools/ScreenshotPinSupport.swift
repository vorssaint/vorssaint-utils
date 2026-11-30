// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics

/// Geometry for pinned captures, kept apart from the window so it is
/// testable without one.
enum ScreenshotPinSupport {
    /// A pin grows or shrinks with the scroll wheel around the pointer,
    /// keeping its proportions: scrolling up enlarges it. It never goes below
    /// `minimumSize` and stays inside `bounds`, the visible frame of its
    /// screen in global coordinates. The point under the pointer stays under
    /// it unless that would push the pin past an edge of `bounds`; then the
    /// pin slides back in instead.
    static func zoomedFrame(_ frame: CGRect, scrollDelta: CGFloat, anchor: CGPoint,
                            minimumSize: CGSize, bounds: CGRect) -> CGRect {
        guard frame.width > 0, frame.height > 0, scrollDelta.isFinite, scrollDelta != 0,
              !bounds.isNull, !bounds.isInfinite, bounds.width > 0, bounds.height > 0
        else { return frame }
        let step = min(max(scrollDelta, -12), 12)
        var factor = 1 + step * 0.025
        let smallest = max(minimumSize.width / frame.width, minimumSize.height / frame.height)
        let largest = min(bounds.width / frame.width, bounds.height / frame.height)
        factor = min(max(factor, smallest), max(largest, smallest))
        guard abs(factor - 1) > 0.0001 else { return frame }
        let size = CGSize(width: min((frame.width * factor).rounded(), bounds.width.rounded(.down)),
                          height: min((frame.height * factor).rounded(), bounds.height.rounded(.down)))
        // The point under the pointer stays under it.
        let relativeX = min(max((anchor.x - frame.minX) / frame.width, 0), 1)
        let relativeY = min(max((anchor.y - frame.minY) / frame.height, 0), 1)
        let origin = CGPoint(x: (anchor.x - size.width * relativeX).rounded(),
                             y: (anchor.y - size.height * relativeY).rounded())
        return clamped(CGRect(origin: origin, size: size), to: bounds)
    }

    /// Moves a frame the least distance that puts it inside `bounds`. One
    /// larger than `bounds` keeps its left and top edges on screen, where
    /// the pin's title and its first pixels are.
    static func clamped(_ frame: CGRect, to bounds: CGRect) -> CGRect {
        var origin = frame.origin
        origin.x = max(min(origin.x, bounds.maxX - frame.width), bounds.minX)
        origin.y = min(max(origin.y, bounds.minY), bounds.maxY - frame.height)
        return CGRect(origin: origin, size: frame.size)
    }

    /// Scroll deltas in wheel lines: a trackpad reports pixels, which would
    /// zoom four times as fast.
    static func wheelLines(_ delta: CGFloat, precise: Bool) -> CGFloat {
        precise ? delta / 4 : delta
    }
}
