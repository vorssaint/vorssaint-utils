// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// Placement for the cut-and-paste HUD. The card opens at the top-center of
/// the screen with the pointer, 14 pt below the top of the visible frame, and
/// from there the person can drag it anywhere. What is remembered is the
/// offset from that default spot rather than a place on one display: "a
/// little left and down" means the same on every screen, and a monitor that
/// is no longer plugged in cannot strand the card off-screen.
enum CutPastePanelSupport {
    /// Gap between the top of the visible frame and the card's top edge.
    static let topInset: CGFloat = 14
    /// Closest the card may sit to any edge of the visible frame.
    static let edgeMargin: CGFloat = 8

    /// The point the card's top-center rests on before it is dragged.
    static func defaultTopCenter(in visibleFrame: CGRect) -> CGPoint {
        CGPoint(x: visibleFrame.midX, y: visibleFrame.maxY - topInset)
    }

    /// The card's origin for a top-center point, kept fully inside the visible
    /// frame. A card larger than the frame pins its top-left corner to the
    /// margin instead of producing an inverted range.
    static func clampedOrigin(topCenter: CGPoint, size: CGSize, in visibleFrame: CGRect) -> CGPoint {
        let minX = visibleFrame.minX + edgeMargin
        let maxX = max(minX, visibleFrame.maxX - size.width - edgeMargin)
        let minY = visibleFrame.minY + edgeMargin
        let maxY = max(minY, visibleFrame.maxY - size.height - edgeMargin)
        return CGPoint(x: min(max(topCenter.x - size.width / 2, minX), maxX),
                       y: min(max(topCenter.y - size.height, minY), maxY))
    }

    /// Origin when the card opens on `visibleFrame` with a saved offset.
    static func origin(size: CGSize, in visibleFrame: CGRect, offset: CGSize) -> CGPoint {
        let anchor = defaultTopCenter(in: visibleFrame)
        return clampedOrigin(topCenter: CGPoint(x: anchor.x + offset.width, y: anchor.y + offset.height),
                             size: size, in: visibleFrame)
    }

    /// Offset of a card at `origin` from the default top-center spot.
    static func offset(origin: CGPoint, size: CGSize, in visibleFrame: CGRect) -> CGSize {
        let anchor = defaultTopCenter(in: visibleFrame)
        return CGSize(width: origin.x + size.width / 2 - anchor.x,
                      height: origin.y + size.height - anchor.y)
    }

    /// Decodes the stored "dx,dy" value. Unreadable text reads as no offset.
    static func decodeOffset(_ raw: String) -> CGSize {
        let parts = raw.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let width = Double(parts[0]), width.isFinite,
              let height = Double(parts[1]), height.isFinite
        else { return .zero }
        return CGSize(width: width, height: height)
    }

    /// Whole points, so the value does not drift with subpixel drags; an
    /// offset at the default spot is stored as an empty string.
    static func encodeOffset(_ offset: CGSize) -> String {
        let rounded = CGSize(width: offset.width.rounded(), height: offset.height.rounded())
        guard rounded != .zero,
              let width = Int(exactly: rounded.width),
              let height = Int(exactly: rounded.height)
        else { return "" }
        return "\(width),\(height)"
    }
}
