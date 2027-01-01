// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// Visual style options for the Menu Bar Hider toggle icon.
enum MenuBarHiderIconStyle: String, CaseIterable, Identifiable {
    case chevron
    case dots
    case eye
    case slash

    var id: String { rawValue }

    func symbolName(isCollapsed: Bool) -> String {
        switch self {
        case .chevron:
            return isCollapsed ? "chevron.left" : "chevron.right"
        case .dots:
            return isCollapsed ? "ellipsis.circle" : "ellipsis.circle.fill"
        case .eye:
            return isCollapsed ? "eye.slash" : "eye"
        case .slash:
            return isCollapsed ? "line.diagonal" : "line.diagonal.arrow"
        }
    }
}

/// Pure calculations and constants for the Menu Bar Hider feature.
/// Lives in Services without importing SwiftUI or AppKit window servers,
/// keeping logic directly testable by unit tests.
enum MenuBarHiderSupport {
    static let toggleAutosaveName = "VorssaintMenuBarHider.toggle"
    static let separatorAutosaveName = "VorssaintMenuBarHider.separator"
    static let alwaysHiddenAutosaveName = "VorssaintMenuBarHider.alwaysHidden"

    /// MenuBarAgent may expose a placeholder NSWindow number. Never convert
    /// a negative number to the unsigned WindowServer identifier.
    static func statusWindowID(_ windowNumber: Int) -> CGWindowID? {
        guard windowNumber > 0 else { return nil }
        return CGWindowID(exactly: windowNumber)
    }

    /// AppKit remembers placement as distance from the right edge. Unlike
    /// status window numbers, this remains available when an item is hidden.
    static func preferredSeparatorRolesSwapped(in defaults: UserDefaults) -> Bool? {
        let normalKey = "NSStatusItem Preferred Position \(separatorAutosaveName)"
        let permanentKey = "NSStatusItem Preferred Position \(alwaysHiddenAutosaveName)"
        guard let normal = defaults.object(forKey: normalKey) as? NSNumber,
              let permanent = defaults.object(forKey: permanentKey) as? NSNumber else { return nil }
        let normalPosition = normal.doubleValue
        let permanentPosition = permanent.doubleValue
        guard normalPosition.isFinite, permanentPosition.isFinite,
              normalPosition >= 0, permanentPosition >= 0,
              normalPosition != permanentPosition else { return nil }
        return normalPosition > permanentPosition
    }

    /// Remembered placement of the three hider items. Any app preference write
    /// posts the same notification, so only a change here is worth measuring.
    static func placementSnapshot(in defaults: UserDefaults) -> [Double?] {
        [toggleAutosaveName, separatorAutosaveName, alwaysHiddenAutosaveName].map {
            (defaults.object(forKey: "NSStatusItem Preferred Position \($0)") as? NSNumber)?.doubleValue
        }
    }

    /// Rendered order of the two separators, or nil when it cannot be trusted.
    /// An expanded separator is wider than the room beside the notch, so the
    /// system relocates it (past the camera, or into the overflow on macOS 27)
    /// and its frame no longer reflects the order. Swapping roles on that
    /// reading widens the other separator, which moves in turn: a feedback
    /// loop that flickers the menu bar. Only two separators at their resting
    /// width say which one the user placed first.
    static func renderedSeparatorRolesSwapped(normal: CGRect, permanent: CGRect) -> Bool? {
        let restingLimit = 2 * max(normalSeparatorWidth, normalAlwaysHiddenWidth)
        guard normal.width <= restingLimit, permanent.width <= restingLimit,
              normal.midX != permanent.midX else { return nil }
        return normal.midX < permanent.midX
    }

    static let defaultToggleWidth: Double = 24.0
    static let normalSeparatorWidth: Double = 10.0
    static let normalAlwaysHiddenWidth: Double = 12.0

    static let defaultAutoCollapseDelay = 5
    static let allowedAutoCollapseDelays = [3, 5, 10, 15, 30]

    enum DisplayState: Equatable {
        case collapsed
        case expanded
        case showAll
    }

    /// Sanitizes the auto-collapse delay in seconds against allowed options.
    static func sanitizeAutoCollapseDelay(_ delay: Int) -> Int {
        if allowedAutoCollapseDelays.contains(delay) {
            return delay
        }
        return defaultAutoCollapseDelay
    }

    /// Slack added on top of the usable width so the last item clears the edge.
    static let expansionMargin: Double = 8.0

    /// Fallback usable width when no screen can be measured.
    static let fallbackUsableWidth: Double = 1440.0

    /// Geometry of one display's menu bar strip. On a notched display, status
    /// items live to the right of the camera cutout (`auxiliaryTopRightArea`);
    /// on an unnotched display they can span the full screen width.
    struct DisplayBarMetrics: Equatable {
        let frame: CGRect
        let rightOfNotchWidth: Double?
        let safeAreaTop: CGFloat
        let visibleTopInset: CGFloat
        let isPrimaryMenuBar: Bool

        init(frame: CGRect,
             rightOfNotchWidth: Double?,
             safeAreaTop: CGFloat,
             visibleTopInset: CGFloat = 0,
             isPrimaryMenuBar: Bool) {
            self.frame = frame
            self.rightOfNotchWidth = rightOfNotchWidth
            self.safeAreaTop = safeAreaTop
            self.visibleTopInset = visibleTopInset
            self.isPrimaryMenuBar = isPrimaryMenuBar
        }

        var stripWidth: Double {
            if let rightOfNotchWidth, rightOfNotchWidth.isFinite, rightOfNotchWidth > 0 {
                return rightOfNotchWidth
            }
            let width = Double(frame.width)
            return width.isFinite ? max(width, 0) : 0
        }

        var screenWidth: Double {
            let width = Double(frame.width)
            return width.isFinite ? max(width, 0) : 0
        }

        func menuBarBand(defaultHeight: CGFloat) -> CGRect {
            let safeTop = safeAreaTop.isFinite ? max(safeAreaTop, 0) : 0
            let topInset = visibleTopInset.isFinite ? max(visibleTopInset, 0) : 0
            let baseHeight = defaultHeight.isFinite ? max(defaultHeight, 0) : 0
            let height = min(max(frame.height, 0), max(baseHeight, max(safeTop, topInset)))
            return CGRect(x: frame.minX, y: frame.maxY - height, width: max(frame.width, 0), height: height)
        }
    }

    /// Approximate horizontal chrome AppKit / MenuBarAgent adds around an
    /// `NSStatusItem.length` (~16 pt), plus a safety margin so the rendered
    /// width stays strictly under MenuBarAgent's 50%-of-display rejection limit.
    static let menuBarAgentWidthAllowance: Double = 24.0

    /// Returns the displays that actually host a menu bar with status items.
    /// With separate Spaces every display mirrors the menu bar; without them
    /// only the primary menu-bar display hosts status items.
    static func hostingDisplays(from displays: [DisplayBarMetrics],
                                screensHaveSeparateSpaces: Bool) -> [DisplayBarMetrics] {
        if screensHaveSeparateSpaces {
            return displays
        }
        let primary = displays.filter(\.isPrimaryMenuBar)
        if !primary.isEmpty {
            return primary
        }
        return displays.first.map { [$0] } ?? []
    }

    /// Computes the usable menu bar strip width that covers every display
    /// hosting the status items.
    ///
    /// Because an `NSStatusItem` has one shared length across all displays,
    /// this takes the widest hosting strip so hidden items cannot remain
    /// visible on a wider external display, while keeping standalone notched
    /// Macs sized to their right-of-notch strip.
    ///
    /// On macOS 27+ (`MenuBarAgent`), any single status item whose rendered
    /// width (`length + ~16 pt`) exceeds half of a display's width is silently
    /// dropped by `MenuBarAgent` on that display, causing all hidden icons to
    /// reappear. When `hostedByMenuBarAgent` is true, the returned width is
    /// clamped so the resulting expansion length stays under every hosting
    /// display's 50% ceiling.
    static func hostingMenuBarWidth(displays: [DisplayBarMetrics],
                                    screensHaveSeparateSpaces: Bool,
                                    hostedByMenuBarAgent: Bool = false) -> Double {
        let hosting = hostingDisplays(from: displays, screensHaveSeparateSpaces: screensHaveSeparateSpaces)
        let widths = hosting.map(\.stripWidth).filter { $0.isFinite && $0 > 0 }
        let desired = widths.max() ?? fallbackUsableWidth
        guard hostedByMenuBarAgent else { return desired }
        let screenWidths = hosting.map(\.screenWidth).filter { $0.isFinite && $0 > 0 }
        guard let narrowestScreen = screenWidths.min() else { return desired }
        let maxSafeLength = floor(narrowestScreen / 2.0) - menuBarAgentWidthAllowance
        let maxUsableForLength = max(0, maxSafeLength - expansionMargin)
        return min(desired, maxUsableForLength)
    }

    /// Length the separator needs so every item to its left is pushed past the
    /// leading edge of every hosting menu bar.
    ///
    /// Sized to the widest strip hosting the status items rather than to an
    /// arbitrary huge constant: on a standalone notched Mac that stays within
    /// the strip beside the notch, while with a wider external display also
    /// hosting the menu bar it covers that display too. The toggle stays at
    /// variable length to the right of the separators and Command-reordering
    /// compacts them, keeping the reveal control reachable on the narrower
    /// notched display.
    static func expansionLength(for usableWidth: Double?) -> Double {
        let base = usableWidth ?? fallbackUsableWidth
        return max(base, 0) + expansionMargin
    }

    /// Computes the length of the standard separator item given the current state.
    static func separatorLength(state: DisplayState, usableWidth: Double?) -> Double {
        switch state {
        case .collapsed:
            return expansionLength(for: usableWidth)
        case .expanded, .showAll:
            return normalSeparatorWidth
        }
    }

    /// Computes the length of the always-hidden separator item given current state.
    static func alwaysHiddenLength(state: DisplayState, usableWidth: Double?, isEnabled: Bool) -> Double {
        guard isEnabled else { return 0.0 }
        switch state {
        case .collapsed, .expanded:
            return expansionLength(for: usableWidth)
        case .showAll:
            return normalAlwaysHiddenWidth
        }
    }

    /// Glyph rendered on the standard separator button. A non-empty space keeps
    /// `MenuBarAgent` from collapsing an expanded spacer to zero width without
    /// drawing a centered `|` across an empty stretch of the menu bar.
    static func separatorTitle(state: DisplayState) -> String {
        state == .collapsed ? " " : "|"
    }

    /// Glyph rendered on the always-hidden separator button.
    static func alwaysHiddenTitle(state: DisplayState) -> String {
        state == .showAll ? "‖" : " "
    }

    /// Grace period between the cursor leaving the toggle and the bar closing
    /// again, so brushing past on the way somewhere else does not collapse it.
    static let hoverCollapseDelay: Double = 0.8

    /// Honor the same interval AppKit uses to classify the click sequence.
    static func revealGestureInterval(systemDoubleClickInterval: Double) -> Double {
        max(systemDoubleClickInterval, 0)
    }

    /// SF Symbol icon name for the toggle button based on state and style.
    static func toggleSymbolName(isCollapsed: Bool, style: MenuBarHiderIconStyle = .chevron) -> String {
        style.symbolName(isCollapsed: isCollapsed)
    }

    /// Tooltip for the toggle button based on collapse state and always-hidden status.
    /// Takes the strings so the choice stays a pure function the tests can drive
    /// for every language, instead of baking English into the service.
    static func toggleTooltip(isCollapsed: Bool,
                              isShowingAll: Bool,
                              alwaysHiddenEnabled: Bool,
                              strings: MenuBarHiderStrings) -> String {
        if isCollapsed {
            return strings.tooltipExpand
        }
        if alwaysHiddenEnabled {
            return isShowingAll ? strings.tooltipCollapseHideAlways : strings.tooltipCollapseShowAll
        }
        return strings.tooltipCollapse
    }

    static func pointerIsOnMenuBar(_ point: CGPoint, screenFrames: [CGRect], barHeight: CGFloat) -> Bool {
        screenFrames.contains { frame in
            point.x >= frame.minX && point.x <= frame.maxX
                && point.y <= frame.maxY && point.y >= frame.maxY - barHeight
        }
    }

    /// Checks whether `point` lies inside the menu bar band of any display
    /// hosting status items, honoring taller notched menu bars via `safeAreaTop`.
    static func pointerIsOnMenuBar(_ point: CGPoint,
                                   displays: [DisplayBarMetrics],
                                   defaultBarHeight: CGFloat,
                                   screensHaveSeparateSpaces: Bool) -> Bool {
        let hosting = hostingDisplays(from: displays, screensHaveSeparateSpaces: screensHaveSeparateSpaces)
        return hosting.contains { display in
            let band = display.menuBarBand(defaultHeight: defaultBarHeight)
            return point.x >= band.minX && point.x <= band.maxX
                && point.y <= band.maxY && point.y >= band.minY
        }
    }
}
