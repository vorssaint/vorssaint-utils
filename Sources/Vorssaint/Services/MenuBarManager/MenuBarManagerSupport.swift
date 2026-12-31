// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// Geometry and timing rules for the menu bar manager, kept free of AppKit so
/// they can be tested with plain numbers.
///
/// Hiding works the way macOS itself lays out status items: a divider item
/// grows to the left and takes the items beyond it with it. Nothing is ever
/// moved on the user's behalf; items change side only when the user drags them
/// across the divider with Command held.
enum MenuBarManagerSupport {
    static let dividerAutosaveName = "VorssaintMenuBarDivider"
    static let toggleAutosaveName = "VorssaintMenuBarToggle"

    /// A zero-length item can stay a synthetic AppKit window that never gets
    /// a WindowServer frame, so items are born one point wide.
    static let materializationLength: CGFloat = 1

    /// Up to macOS 26 a divider this wide pushes every item on its left past
    /// the screen edge, whatever the display width.
    static let offscreenHiddenLength: CGFloat = 10_000

    /// macOS 27 no longer pushes items off the screen: items that stop
    /// fitting move into the system overflow menu, and a divider whose left
    /// edge would cross about a fifth of the display is dropped by itself,
    /// which brings every hidden item back. Measured on a 1920 point display:
    /// the frame stops at x = 408 and a longer divider is evicted. On a 1135
    /// point Sidecar display the estimate, at 251, sits inside the range
    /// that hides without a clamp.
    static let overflowFloorFraction: CGFloat = 0.2
    static let overflowFloorInset: CGFloat = 24
    /// Keeps the divider clear of the floor so rounding never evicts it.
    static let overflowFloorMargin: CGFloat = 8
    /// What a status item window adds around its length on macOS 27; a
    /// clamped frame corrects it when a release changes it.
    static let windowChrome: CGFloat = 16

    static let rehideChoices = [0, 5, 10, 30, 60]
    static let defaultRehideSeconds = 10
    /// While the pointer rests on the menu bar the user is about to click a
    /// revealed item, so hiding waits this long and checks again.
    static let rehidePostponeSeconds: TimeInterval = 2

    static func usesOverflowMenu(osMajor: Int) -> Bool {
        osMajor >= 27
    }

    static func sanitizedRehideSeconds(_ value: Int) -> Int {
        rehideChoices.contains(value) ? value : defaultRehideSeconds
    }

    /// The x a divider may not cross on macOS 27, estimated from the display
    /// until a clamped frame reports the real one. On a notched display the
    /// items only fit right of the camera, so the floor is the camera's
    /// right edge: measured on a 1512 point display, items hide into the «
    /// from a divider of any length that stops there, while the fifth of
    /// the display, at 326, got the divider dropped.
    static func estimatedOverflowFloor(screenFrame: CGRect, cameraMaxX: CGFloat?) -> CGFloat {
        cameraMaxX ?? screenFrame.minX + (screenFrame.width * overflowFloorFraction).rounded() + overflowFloorInset
    }

    /// The divider length that hides the items on its left. macOS 27 also
    /// drops an item wider than half its display: measured on 27.3.1 on a
    /// 1920 point display, a 960 point window hides and a 1016 point one
    /// brings every hidden item back.
    ///
    /// - Parameters:
    ///   - shownMaxX: the divider's right edge while it is shown. The divider
    ///     grows leftwards, so this edge does not move while it is hidden.
    ///   - chrome: what the item window adds around its length.
    ///   - cameraMaxX: the right edge of the display's camera housing, if any.
    static func hiddenLength(osMajor: Int,
                             shownMaxX: CGFloat,
                             screenFrame: CGRect,
                             cameraMaxX: CGFloat?,
                             chrome: CGFloat) -> CGFloat {
        guard usesOverflowMenu(osMajor: osMajor) else { return offscreenHiddenLength }
        let floor = estimatedOverflowFloor(screenFrame: screenFrame, cameraMaxX: cameraMaxX)
        let length = shownMaxX - floor - overflowFloorMargin - max(0, chrome)
        let widest = screenFrame.width / 2 - overflowFloorMargin - max(0, chrome)
        return max(materializationLength, min(length, widest).rounded(.down))
    }

    /// The floor macOS 27 enforced, when the frame shows the divider was
    /// clamped: its left edge stopped and the window spilled past the edge
    /// it had while shown.
    static func clampedFloor(frame: CGRect, shownMaxX: CGFloat) -> CGFloat? {
        frame.maxX > shownMaxX + 2 ? frame.minX : nil
    }

    /// Whether a hidden divider ended up left of the camera, which only the
    /// open system overflow does on macOS 27. Measured on a notched 1512
    /// point display, camera from 663.5: a 100 point divider from 973
    /// should start at 857 and started at 534.
    static func wasCarriedPastCamera(frameMinX: CGFloat, cameraMinX: CGFloat?) -> Bool {
        guard let cameraMinX else { return false }
        return frameMinX < cameraMinX
    }

    /// The saved position that places a new item just left of `anchor`.
    /// macOS counts positions in points from the right edge of the display.
    static func seedPosition(leftOf anchor: CGRect, screenFrame: CGRect, gap: CGFloat) -> Double? {
        guard anchor.width > 0, screenFrame.intersects(anchor) else { return nil }
        return Double((screenFrame.maxX - anchor.minX + gap).rounded())
    }

    /// The shown divider's width on macOS 27, where it is given a fixed one:
    /// the » draws 12 points wide, and this keeps its gaps those of a glyph.
    static let shownDividerLength: CGFloat = 16
    /// How long macOS 27 takes to slide revealed items into place.
    static let revealSettleDelay: TimeInterval = 0.3
    /// How long the bar may keep moving after a resize of ours or a change
    /// of the active display. Measured on macOS 27: a display change drew
    /// the hidden divider 48 ms after its resize.
    static let layoutSettleDelay: TimeInterval = 0.8
    /// How long reports of a change of display are gathered before following.
    static let followDelay: TimeInterval = 0.1

    /// The display whose bar holds an item. A long divider can reach into the
    /// display on its left, so its right edge decides; one macOS dropped
    /// spills past the right edge, and then its left edge does.
    static func displayIndex(ofItem frame: CGRect, screenFrames: [CGRect]) -> Int? {
        [frame.maxX - 1, frame.minX].lazy.compactMap { x in
            screenFrames.firstIndex { $0.contains(CGPoint(x: x, y: frame.midY)) }
        }.first
    }

    /// How long a drawn divider waits for a change of display to be reported
    /// before it counts as a click on «.
    static let displayChangeGrace: TimeInterval = 0.15
    /// The click on « that reveals is ignored by the » that appears under it.
    static let revealClickGrace: TimeInterval = 1.0
    static let maxUnclickedReveals = 2
    /// How often the main icon is checked while the divider is off the bar.
    /// A full bar can stay that way for good, so the check is rare and lets
    /// the system coalesce it with other wakeups.
    static let roomWatchInterval: TimeInterval = 2
    static let roomWatchTolerance: TimeInterval = 1
    /// Looks in a row that must find room before the divider comes back.
    static let roomyLooksBeforeHiding = 2

    /// macOS 27 keeps the items that do not fit beside the camera in its
    /// overflow: parked under the camera or behind the «, undrawn, or drawn
    /// left of the camera while the overflow is open. Only a main icon drawn
    /// right of the camera shows room on the bar. A display without a camera
    /// (`cameraMaxX` nil) only needs the icon drawn.
    static func hasRoomBesideCamera(mainFrameMinX: CGFloat, mainIsDrawn: Bool, cameraMaxX: CGFloat?) -> Bool {
        guard mainIsDrawn else { return false }
        return cameraMaxX.map { mainFrameMinX >= $0 } ?? true
    }

    /// Whether a window is an open menu of another app: those sit on the pop
    /// up menu level. A transparent or empty one there is not a menu anyone
    /// is reading.
    static func isOpenMenu(layer: Int?, ownerPID: Int32?, ownPID: Int32,
                           alpha: Double?, bounds: CGRect?) -> Bool {
        guard let layer, let ownerPID, ownerPID != ownPID,
              let alpha, alpha > 0, let bounds, bounds.width > 0, bounds.height > 0 else { return false }
        return layer == Int(CGWindowLevelForKey(.popUpMenuWindow))
    }

    /// Whether hiding should wait because the pointer is on the menu bar,
    /// where the user is likely reaching for a revealed item.
    static func pointerIsOnMenuBar(_ point: CGPoint, screenFrames: [CGRect], barHeight: CGFloat) -> Bool {
        screenFrames.contains { frame in
            point.x >= frame.minX && point.x <= frame.maxX
                && point.y <= frame.maxY && point.y >= frame.maxY - barHeight
        }
    }

    /// An item of our own left of the divider would be hidden with the rest,
    /// which for the main icon means losing the way back into the app.
    static func wouldHide(_ frame: CGRect?, dividerMinX: CGFloat) -> Bool {
        guard let frame, frame.width > 0 else { return false }
        return frame.maxX <= dividerMinX + 1
    }
}
