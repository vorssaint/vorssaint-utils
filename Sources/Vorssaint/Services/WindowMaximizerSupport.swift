// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

enum WindowMaximizerSupport {
    /// An app on the exception list keeps the green button's own behavior, so
    /// a game, an emulator or a player can still enter macOS full screen.
    static func excludes(bundleIdentifier: String?, excludedBundleIdentifiers: [String]) -> Bool {
        guard let bundleIdentifier else { return false }
        return Defaults.sanitizedBundleIdentifierList(excludedBundleIdentifiers).contains(bundleIdentifier)
    }

    /// Some apps keep a window edge out from under a Dock at the side of the
    /// screen and refuse a size that would put it there: a window dragged in
    /// from another display stays wider than the target, by a few points or by
    /// the whole Dock. Within the frame tolerance that still reads as done while
    /// the window sits under the Dock, so any excess counts, not only one past
    /// the tolerance; half a point absorbs rounding.
    static func overshoots(_ actual: CGSize, target: CGSize) -> Bool {
        actual.width > target.width + 0.5 || actual.height > target.height + 0.5
    }

    /// Taking the target size a tolerance up and to the left keeps the far
    /// edges clear of the Dock, so those apps accept it in full; the move back
    /// onto the target is not limited the same way and lands where native zoom
    /// does. Growing into the target instead stops a point short.
    static func approachOrigin(for target: CGPoint, tolerance: CGFloat) -> CGPoint {
        CGPoint(x: target.x - tolerance, y: target.y - tolerance)
    }

    /// Skips the 60 fps frame interpolation when macOS Reduce Motion is on so
    /// maximize and restore jump straight to the settled target frame.
    static func shouldAnimateFrame(reduceMotion: Bool) -> Bool {
        !reduceMotion
    }

    /// Maximum height of the top chrome band accepted as a title bar or unified
    /// toolbar. Capping keeps a full-window toolbar container from turning the
    /// whole window body into a double-click maximize target.
    static let maxTitleBarHeight: CGFloat = 88

    private static let blockedTitleBarRoles: Set<String> = [
        "AXButton",
        "AXCheckBox",
        "AXRadioButton",
        "AXPopUpButton",
        "AXMenuButton",
        "AXTextField",
        "AXSearchField",
        "AXComboBox",
        "AXSegmentedControl",
        "AXSlider",
        "AXIncrementor",
        "AXDisclosureTriangle",
        "AXLink",
        "AXTab",
        "AXImage",
        "AXMenu",
        "AXMenuItem",
        "AXMenuBar",
        "AXMenuBarItem",
        "AXWebArea",
        "AXScrollArea",
        "AXTextArea",
        "AXTable",
        "AXOutline",
        "AXList",
        "AXBrowser",
        "AXSheet",
        "AXDrawer",
        "AXPopover",
        "AXColorWell",
        "AXDateField",
        "AXRelevanceIndicator",
        "AXBusyIndicator",
        "AXProgressIndicator",
    ]

    private static let allowedTitleBarLeafRoles: Set<String> = [
        "AXWindow",
        "AXToolbar",
        "AXGroup",
        "AXTabGroup",
        "AXStaticText",
        "AXLayoutArea",
    ]

    /// Whether `point` sits inside the window's title bar / top toolbar chrome
    /// rather than its content body or traffic-light buttons. Windows with no
    /// title-bar chrome at all (frameless HUDs, overlays) are rejected.
    static func isTitleBarPoint(_ point: CGPoint,
                                inWindowFrame windowFrame: CGRect,
                                toolbarFrame: CGRect?,
                                titleFrame: CGRect?,
                                buttonFrames: [CGRect]) -> Bool {
        guard windowFrame.contains(point) else { return false }
        guard toolbarFrame != nil || titleFrame != nil || !buttonFrames.isEmpty else { return false }

        var titleBarMaxY = windowFrame.minY + 32
        for buttonFrame in buttonFrames {
            if buttonFrame.insetBy(dx: -3, dy: -3).contains(point) {
                return false
            }
            if buttonFrame.minY >= windowFrame.minY - 4,
               buttonFrame.maxY <= windowFrame.minY + maxTitleBarHeight {
                titleBarMaxY = max(titleBarMaxY, buttonFrame.maxY + 14)
            }
        }
        if let titleFrame,
           titleFrame.minY >= windowFrame.minY - 4,
           titleFrame.maxY <= windowFrame.minY + maxTitleBarHeight {
            titleBarMaxY = max(titleBarMaxY, titleFrame.maxY + 10)
        }
        if let toolbarFrame,
           toolbarFrame.minY >= windowFrame.minY - 4,
           toolbarFrame.minY <= windowFrame.minY + 48,
           toolbarFrame.height <= maxTitleBarHeight {
            titleBarMaxY = max(titleBarMaxY, toolbarFrame.maxY)
        }
        titleBarMaxY = min(titleBarMaxY, windowFrame.minY + maxTitleBarHeight, windowFrame.maxY)
        return point.y >= windowFrame.minY && point.y <= titleBarMaxY
    }

    /// Whether the Accessibility element chain from the hit element up to (but
    /// excluding) the window represents empty title-bar space or the window's
    /// own title text, rather than an interactive control or document content.
    static func allowsTitleBarDoubleClick(roleChain: [String], isWindowTitleElement: Bool) -> Bool {
        if isWindowTitleElement { return true }
        guard let leafRole = roleChain.first else { return true }
        guard allowedTitleBarLeafRoles.contains(leafRole) else { return false }
        return roleChain.allSatisfy { !blockedTitleBarRoles.contains($0) }
    }
}
