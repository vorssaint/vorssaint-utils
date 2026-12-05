// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Darwin
import Foundation

enum WindowLayoutTargetCapability: Equatable {
    case position
    case frame
    case fullScreen
}

enum WindowLayoutShortcutConflict: Equatable {
    case directional
    case action(WindowLayoutAction)

    static func find(_ shortcut: GlobalShortcut, directional: GlobalShortcut?,
                     excluding excluded: WindowLayoutAction? = nil,
                     actionShortcut: (WindowLayoutAction) -> GlobalShortcut?) -> Self? {
        if directional == shortcut { return .directional }
        guard let action = WindowLayoutAction.shortcutActions.first(where: {
            $0 != excluded && actionShortcut($0) == shortcut
        }) else { return nil }
        return .action(action)
    }
}

enum WindowLayoutAction: String, CaseIterable, Identifiable {
    case leftHalf, rightHalf, topHalf, bottomHalf, centerHalf
    case leftThird, centerThird, rightThird, leftTwoThirds, rightTwoThirds, centerTwoThirds
    case topThird, middleThird, bottomThird, topTwoThirds, bottomTwoThirds
    case topQuarter, upperMiddleQuarter, lowerMiddleQuarter, bottomQuarter
    case leftQuarter, leftMiddleQuarter, rightMiddleQuarter, rightQuarter
    case topLeftSixth, topCenterSixth, topRightSixth
    case bottomLeftSixth, bottomCenterSixth, bottomRightSixth
    case topLeft, topRight, bottomLeft, bottomRight
    case maximize, marginMaximize, fullScreen, center
    case makeLarger, makeSmaller
    case previousDisplay, nextDisplay, restore

    var id: String { rawValue }

    static let shortcutActions: [WindowLayoutAction] = [
        .leftHalf, .rightHalf, .topHalf, .bottomHalf, .centerHalf,
        .leftThird, .centerThird, .rightThird, .leftTwoThirds, .rightTwoThirds, .centerTwoThirds,
        .topThird, .middleThird, .bottomThird, .topTwoThirds, .bottomTwoThirds,
        .topQuarter, .upperMiddleQuarter, .lowerMiddleQuarter, .bottomQuarter,
        .leftQuarter, .leftMiddleQuarter, .rightMiddleQuarter, .rightQuarter,
        .topLeftSixth, .topCenterSixth, .topRightSixth,
        .bottomLeftSixth, .bottomCenterSixth, .bottomRightSixth,
        .topLeft, .topRight, .bottomLeft, .bottomRight,
        .maximize, .marginMaximize, .fullScreen, .center, .restore,
        .makeLarger, .makeSmaller,
        .previousDisplay, .nextDisplay,
    ]

    var supportsShortcut: Bool {
        Self.shortcutActions.contains(self)
    }

    /// Make Larger and Make Smaller move from the window's own frame, so they
    /// are judged against that frame rather than against a screen section.
    var isStepResize: Bool {
        self == .makeLarger || self == .makeSmaller
    }

    var targetCapability: WindowLayoutTargetCapability {
        switch self {
        case .center, .restore:
            return .position
        case .fullScreen:
            return .fullScreen
        default:
            return .frame
        }
    }

    var shortcutID: UInt32 {
        switch self {
        case .leftHalf: return 30
        case .rightHalf: return 31
        case .topHalf: return 32
        case .bottomHalf: return 33
        case .topLeft: return 34
        case .topRight: return 35
        case .bottomLeft: return 36
        case .bottomRight: return 37
        case .maximize: return 38
        case .center: return 39
        case .restore: return 40
        case .leftThird: return 41
        case .centerThird: return 42
        case .rightThird: return 43
        case .leftTwoThirds: return 44
        case .rightTwoThirds: return 45
        case .nextDisplay: return 46
        case .topLeftSixth: return 47
        case .topCenterSixth: return 48
        case .topRightSixth: return 49
        case .bottomLeftSixth: return 50
        case .bottomCenterSixth: return 51
        case .bottomRightSixth: return 52
        case .fullScreen: return 53
        case .previousDisplay: return 54
        case .marginMaximize: return 55
        case .centerTwoThirds: return 56
        case .centerHalf: return 57
        case .upperMiddleQuarter: return 58
        case .lowerMiddleQuarter: return 59
        case .bottomQuarter: return 60
        case .topThird: return 61
        case .middleThird: return 62
        case .bottomThird: return 63
        case .topTwoThirds: return 64
        case .bottomTwoThirds: return 65
        // 56 went to center two thirds upstream, so the top quarter takes the
        // next free id rather than moving an already-registered shortcut.
        case .topQuarter: return 66
        case .leftQuarter: return 67
        case .leftMiddleQuarter: return 68
        case .rightMiddleQuarter: return 69
        case .rightQuarter: return 70
        case .makeLarger: return 71
        case .makeSmaller: return 72
        }
    }

    init?(shortcutID: UInt32) {
        guard let action = Self.allCases.first(where: { $0.shortcutID == shortcutID }) else { return nil }
        self = action
    }

    var shortcutKey: String {
        switch self {
        case .leftHalf: return DefaultsKey.windowLayoutShortcutLeft
        case .rightHalf: return DefaultsKey.windowLayoutShortcutRight
        case .topHalf: return DefaultsKey.windowLayoutShortcutTop
        case .bottomHalf: return DefaultsKey.windowLayoutShortcutBottom
        case .centerHalf: return DefaultsKey.windowLayoutShortcutCenterHalf
        case .topLeft: return DefaultsKey.windowLayoutShortcutTopLeft
        case .topRight: return DefaultsKey.windowLayoutShortcutTopRight
        case .bottomLeft: return DefaultsKey.windowLayoutShortcutBottomLeft
        case .bottomRight: return DefaultsKey.windowLayoutShortcutBottomRight
        case .maximize: return DefaultsKey.windowLayoutShortcutMaximize
        case .marginMaximize: return DefaultsKey.windowLayoutShortcutMarginMaximize
        case .fullScreen: return DefaultsKey.windowLayoutShortcutFullScreen
        case .center: return DefaultsKey.windowLayoutShortcutCenter
        case .restore: return DefaultsKey.windowLayoutShortcutRestore
        case .leftThird: return DefaultsKey.windowLayoutShortcutLeftThird
        case .centerThird: return DefaultsKey.windowLayoutShortcutCenterThird
        case .rightThird: return DefaultsKey.windowLayoutShortcutRightThird
        case .leftTwoThirds: return DefaultsKey.windowLayoutShortcutLeftTwoThirds
        case .rightTwoThirds: return DefaultsKey.windowLayoutShortcutRightTwoThirds
        case .centerTwoThirds: return DefaultsKey.windowLayoutShortcutCenterTwoThirds
        case .topThird: return DefaultsKey.windowLayoutShortcutTopThird
        case .middleThird: return DefaultsKey.windowLayoutShortcutMiddleThird
        case .bottomThird: return DefaultsKey.windowLayoutShortcutBottomThird
        case .topTwoThirds: return DefaultsKey.windowLayoutShortcutTopTwoThirds
        case .bottomTwoThirds: return DefaultsKey.windowLayoutShortcutBottomTwoThirds
        case .topQuarter: return DefaultsKey.windowLayoutShortcutTopQuarter
        case .upperMiddleQuarter: return DefaultsKey.windowLayoutShortcutUpperMiddleQuarter
        case .lowerMiddleQuarter: return DefaultsKey.windowLayoutShortcutLowerMiddleQuarter
        case .bottomQuarter: return DefaultsKey.windowLayoutShortcutBottomQuarter
        case .leftQuarter: return DefaultsKey.windowLayoutShortcutLeftQuarter
        case .leftMiddleQuarter: return DefaultsKey.windowLayoutShortcutLeftMiddleQuarter
        case .rightMiddleQuarter: return DefaultsKey.windowLayoutShortcutRightMiddleQuarter
        case .rightQuarter: return DefaultsKey.windowLayoutShortcutRightQuarter
        case .previousDisplay: return DefaultsKey.windowLayoutShortcutPreviousDisplay
        case .nextDisplay: return DefaultsKey.windowLayoutShortcutNextDisplay
        case .topLeftSixth: return DefaultsKey.windowLayoutShortcutTopLeftSixth
        case .topCenterSixth: return DefaultsKey.windowLayoutShortcutTopCenterSixth
        case .topRightSixth: return DefaultsKey.windowLayoutShortcutTopRightSixth
        case .bottomLeftSixth: return DefaultsKey.windowLayoutShortcutBottomLeftSixth
        case .bottomCenterSixth: return DefaultsKey.windowLayoutShortcutBottomCenterSixth
        case .bottomRightSixth: return DefaultsKey.windowLayoutShortcutBottomRightSixth
        case .makeLarger: return DefaultsKey.windowLayoutShortcutMakeLarger
        case .makeSmaller: return DefaultsKey.windowLayoutShortcutMakeSmaller
        }
    }

    /// Existing actions keep their established shortcuts. New actions start
    /// unassigned so enabling Window Layout never claims extra system-wide
    /// combinations without an explicit choice.
    var defaultShortcut: GlobalShortcut? {
        switch self {
        case .leftHalf: return .windowLayoutLeftDefault
        case .rightHalf: return .windowLayoutRightDefault
        case .topHalf: return .windowLayoutTopDefault
        case .bottomHalf: return .windowLayoutBottomDefault
        case .topLeft: return .windowLayoutTopLeftDefault
        case .topRight: return .windowLayoutTopRightDefault
        case .bottomLeft: return .windowLayoutBottomLeftDefault
        case .bottomRight: return .windowLayoutBottomRightDefault
        case .maximize: return .windowLayoutMaximizeDefault
        case .center: return .windowLayoutCenterDefault
        case .restore: return .windowLayoutRestoreDefault
        case .leftThird: return .windowLayoutLeftThirdDefault
        case .centerThird: return .windowLayoutCenterThirdDefault
        case .rightThird: return .windowLayoutRightThirdDefault
        case .leftTwoThirds: return .windowLayoutLeftTwoThirdsDefault
        case .rightTwoThirds: return .windowLayoutRightTwoThirdsDefault
        case .nextDisplay: return .windowLayoutNextDisplayDefault
        case .topLeftSixth, .topCenterSixth, .topRightSixth,
                .bottomLeftSixth, .bottomCenterSixth, .bottomRightSixth,
                .topThird, .middleThird, .bottomThird, .topTwoThirds, .bottomTwoThirds,
                .topQuarter, .upperMiddleQuarter, .lowerMiddleQuarter, .bottomQuarter,
                .leftQuarter, .leftMiddleQuarter, .rightMiddleQuarter, .rightQuarter,
                .marginMaximize, .fullScreen, .previousDisplay, .centerHalf, .centerTwoThirds,
                .makeLarger, .makeSmaller:
            // New actions must never claim a system-wide combination unasked.
            return nil
        }
    }

    /// Stored value meaning the user removed this action's shortcut (issue
    /// #169): most people use a handful of layouts, and every registered
    /// hotkey occupies a system-wide key combo other apps then cannot use.
    static let clearedShortcutStorageValue = "none"

    /// Resolves a stored shortcut value: the saved shortcut, the default when
    /// nothing was saved or the value is corrupt, or nil when the user
    /// explicitly cleared it.
    static func resolvedShortcut(storedValue: String?,
                                 defaultShortcut: GlobalShortcut?) -> GlobalShortcut? {
        guard let storedValue else { return defaultShortcut }
        if storedValue == clearedShortcutStorageValue { return nil }
        return GlobalShortcut(storageValue: storedValue) ?? defaultShortcut
    }

    /// The action's effective shortcut; nil when the user removed it.
    var savedShortcut: GlobalShortcut? {
        Self.resolvedShortcut(storedValue: UserDefaults.standard.string(forKey: shortcutKey),
                              defaultShortcut: defaultShortcut)
    }

    /// Which actions the user hid from the layout grid, parsed from the
    /// stored comma-separated list. Unknown names are dropped, so a value
    /// written by a newer version never corrupts the set. Hiding only
    /// declutters the grid; an assigned shortcut keeps working.
    static func hiddenActions(from storedValue: String) -> Set<WindowLayoutAction> {
        Set(storedValue.split(separator: ",")
            .compactMap { WindowLayoutAction(rawValue: $0.trimmingCharacters(in: .whitespaces)) })
    }

    /// The storage value for a hidden set: sorted so equal sets always
    /// serialize identically.
    static func hiddenActionsStorageValue(_ actions: Set<WindowLayoutAction>) -> String {
        actions.map(\.rawValue).sorted().joined(separator: ",")
    }

    func title(_ text: WindowLayoutFeatureStrings) -> String {
        switch self {
        case .leftHalf: return text.leftHalf
        case .rightHalf: return text.rightHalf
        case .topHalf: return text.topHalf
        case .bottomHalf: return text.bottomHalf
        case .centerHalf: return text.centerHalf
        case .topLeft: return text.topLeft
        case .topRight: return text.topRight
        case .bottomLeft: return text.bottomLeft
        case .bottomRight: return text.bottomRight
        case .maximize: return text.maximize
        case .marginMaximize: return text.marginMaximize
        case .fullScreen: return text.fullScreen
        case .center: return text.center
        case .restore: return text.restore
        case .leftThird: return text.leftThird
        case .centerThird: return text.centerThird
        case .rightThird: return text.rightThird
        case .leftTwoThirds: return text.leftTwoThirds
        case .rightTwoThirds: return text.rightTwoThirds
        case .centerTwoThirds: return text.centerTwoThirds
        case .topThird: return text.topThird
        case .middleThird: return text.middleThird
        case .bottomThird: return text.bottomThird
        case .topTwoThirds: return text.topTwoThirds
        case .bottomTwoThirds: return text.bottomTwoThirds
        case .topQuarter: return text.topQuarter
        case .upperMiddleQuarter: return text.upperMiddleQuarter
        case .lowerMiddleQuarter: return text.lowerMiddleQuarter
        case .bottomQuarter: return text.bottomQuarter
        case .leftQuarter: return text.leftQuarter
        case .leftMiddleQuarter: return text.leftMiddleQuarter
        case .rightMiddleQuarter: return text.rightMiddleQuarter
        case .rightQuarter: return text.rightQuarter
        case .topLeftSixth: return text.topLeftSixth
        case .topCenterSixth: return text.topCenterSixth
        case .topRightSixth: return text.topRightSixth
        case .bottomLeftSixth: return text.bottomLeftSixth
        case .bottomCenterSixth: return text.bottomCenterSixth
        case .bottomRightSixth: return text.bottomRightSixth
        case .previousDisplay: return text.previousDisplay
        case .nextDisplay: return text.nextDisplay
        case .makeLarger: return text.makeLarger
        case .makeSmaller: return text.makeSmaller
        }
    }

    /// Shared by every place that presents an individual placement action.
    var symbolName: String {
        switch self {
        case .leftHalf: return "rectangle.lefthalf.inset.filled"
        case .rightHalf: return "rectangle.righthalf.inset.filled"
        case .leftThird: return "rectangle.leftthird.inset.filled"
        case .rightThird: return "rectangle.rightthird.inset.filled"
        case .topHalf: return "rectangle.tophalf.filled"
        case .bottomHalf: return "rectangle.bottomhalf.filled"
        case .centerHalf, .centerThird: return "rectangle.center.inset.filled"
        case .leftTwoThirds: return "rectangle.leadinghalf.filled"
        case .rightTwoThirds: return "rectangle.trailinghalf.filled"
        case .leftQuarter: return "rectangle.portrait.leftthird.inset.filled"
        case .leftMiddleQuarter: return "rectangle.portrait.lefthalf.inset.filled"
        case .rightMiddleQuarter: return "rectangle.portrait.righthalf.inset.filled"
        case .rightQuarter: return "rectangle.portrait.rightthird.inset.filled"
        case .centerTwoThirds: return "rectangle.center.inset.filled"
        case .topThird: return "rectangle.portrait.topthird.inset.filled"
        case .middleThird: return "rectangle.portrait.center.inset.filled"
        case .bottomThird: return "rectangle.portrait.bottomthird.inset.filled"
        case .topTwoThirds: return "rectangle.portrait.tophalf.inset.filled"
        case .bottomTwoThirds: return "rectangle.portrait.bottomhalf.inset.filled"
        case .topQuarter: return "rectangle.topthird.inset.filled"
        case .upperMiddleQuarter: return "rectangle.tophalf.inset.filled"
        case .lowerMiddleQuarter: return "rectangle.bottomhalf.inset.filled"
        case .bottomQuarter: return "rectangle.bottomthird.inset.filled"
        case .topLeftSixth, .topLeft: return "arrow.up.left"
        case .topCenterSixth: return "arrow.up"
        case .topRightSixth, .topRight: return "arrow.up.right"
        case .bottomLeftSixth, .bottomLeft: return "arrow.down.left"
        case .bottomCenterSixth: return "arrow.down"
        case .bottomRightSixth, .bottomRight: return "arrow.down.right"
        case .maximize: return "arrow.up.left.and.arrow.down.right"
        case .marginMaximize: return "rectangle.inset.filled"
        case .fullScreen: return "rectangle.fill"
        case .center: return "scope"
        case .previousDisplay: return "arrow.left.to.line"
        case .nextDisplay: return "arrow.right.to.line"
        case .restore: return "arrow.uturn.backward"
        case .makeLarger: return "plus.rectangle"
        case .makeSmaller: return "minus.rectangle"
        }
    }
}

/// The configurable spacing around snapped windows (issue #1068). Values are
/// in pixels, offering standard spacing presets (0 to 128 px).
enum WindowLayoutGaps {
    static let presets: [Int] = [0, 8, 16, 32, 64, 128]

    static var windowGap: CGFloat {
        CGFloat(UserDefaults.standard.integer(forKey: DefaultsKey.windowLayoutWindowGap))
    }

    static var screenGap: CGFloat {
        CGFloat(UserDefaults.standard.integer(forKey: DefaultsKey.windowLayoutScreenGap))
    }
}

enum WindowLayoutMargin {
    static let defaultPercent = 5.0
    static let percentRange = 0.0...25.0

    static var percent: Double {
        sanitizedPercent(UserDefaults.standard.object(forKey: DefaultsKey.windowLayoutMarginPercent) as? Double
            ?? defaultPercent)
    }

    static func sanitizedPercent(_ value: Double) -> Double {
        guard value.isFinite else { return defaultPercent }
        return min(max(value, percentRange.lowerBound), percentRange.upperBound)
    }
}

/// Whether a repeated Left or Right cycles the window through half, two thirds
/// and one third of the same display instead of
/// pushing it onto the display beside it.
enum WindowLayoutSideRepeat {
    static var cyclesThirds: Bool {
        UserDefaults.standard.bool(forKey: DefaultsKey.windowLayoutSideRepeatCyclesThirds)
    }
}

enum WindowLayoutGeometry {
    enum DisplayDirection {
        case left, right, up, down
    }

    /// Points the settle path allows a window to miss its target by. Display
    /// transfer uses the same value to treat a window as filling the source
    /// or flush with an edge, so tuning settle cannot split those checks.
    static let frameTolerance: CGFloat = 8

    static func effectiveAction(for action: WindowLayoutAction,
                                current _: CGRect,
                                visibleFrame _: CGRect,
                                previousAction: WindowLayoutAction? = nil,
                                sideRepeatCyclesThirds: Bool = false) -> WindowLayoutAction {
        if action == .topHalf, previousAction == .topHalf {
            return .maximize
        }
        if sideRepeatCyclesThirds, let next = sideCycleAction(for: action, previousAction: previousAction) {
            return next
        }
        return action
    }

    /// The window size cycle for a repeated side action: half, then
    /// two thirds, then one third, then back to the half. Only sizes reached
    /// from the same side count, so a left after a right third starts over.
    static func sideCycleAction(for action: WindowLayoutAction,
                                previousAction: WindowLayoutAction?) -> WindowLayoutAction? {
        let cycle: [WindowLayoutAction]
        switch action {
        case .leftHalf: cycle = [.leftHalf, .leftTwoThirds, .leftThird]
        case .rightHalf: cycle = [.rightHalf, .rightTwoThirds, .rightThird]
        default: return nil
        }
        guard let previousAction, let index = cycle.firstIndex(of: previousAction) else { return nil }
        return cycle[(index + 1) % cycle.count]
    }

    /// The key a placement records for the size cycle: only a left or right
    /// half pressed while the cycle is on. Every other placement records none,
    /// so a two thirds shortcut or a pointer snap is never read back for the
    /// cycle and the next side press starts again at the half.
    static func sideCyclePress(for action: WindowLayoutAction,
                               cyclesThirds: Bool) -> WindowLayoutAction? {
        guard cyclesThirds, action == .leftHalf || action == .rightHalf else { return nil }
        return action
    }

    /// Whether the previous placement was asked for with the same side key,
    /// the only case in which repeating that key carries on the cycle.
    static func sideCycleResumes(pressing action: WindowLayoutAction,
                                 settled: WindowLayoutSettledFrame?) -> Bool {
        guard let pressed = settled?.pressedAction else { return false }
        return pressed == action
    }

    /// Whether the size cycle may advance: only from a window still sitting
    /// where the previous step left it, either the frame it was read back at
    /// (an app's minimum size included, so a clamped half still cycles) or the
    /// frame it asked for (an app that commits its resize late is read back at
    /// the old frame). A window widened or dragged by hand matches neither.
    static func sideCycleContinues(current: WindowLayoutFrame,
                                   settled: WindowLayoutSettledFrame?,
                                   tolerance: CGFloat) -> Bool {
        guard let settled else { return false }
        return current.isClose(to: settled.actual, tolerance: tolerance)
            || current.isClose(to: settled.requested, tolerance: tolerance)
    }

    /// Whether a frame read back after the placement was accepted is the app
    /// committing that placement late rather than a change by hand: every
    /// edge sits at least as close to the requested frame as the earlier read
    /// did, within tolerance. A clamped resize that lands moves toward the
    /// request; a window widened or dragged in the meantime moves away.
    static func settledFrameRefreshAccepts(actual: WindowLayoutFrame,
                                           settled: WindowLayoutSettledFrame,
                                           tolerance: CGFloat) -> Bool {
        if actual.isClose(to: settled.requested, tolerance: tolerance) { return true }
        func approaches(_ read: CGFloat, _ earlier: CGFloat, _ requested: CGFloat) -> Bool {
            abs(read - requested) <= abs(earlier - requested) + tolerance
        }
        let requested = settled.requested
        let earlier = settled.actual
        return approaches(actual.origin.x, earlier.origin.x, requested.origin.x)
            && approaches(actual.origin.y, earlier.origin.y, requested.origin.y)
            && approaches(actual.size.width, earlier.size.width, requested.size.width)
            && approaches(actual.size.height, earlier.size.height, requested.size.height)
    }

    /// Where a repeated half action goes: asking for the same half again keeps
    /// pushing that way, so the window leaves through that edge and lands
    /// against the opposite one on the neighbouring display. With the size
    /// cycle on, a repeated left or right half is spent on the same display
    /// and never crosses; top and bottom still cross.
    static func displayCrossing(
        for action: WindowLayoutAction,
        previousAction: WindowLayoutAction?,
        sideRepeatCyclesThirds: Bool = false
    ) -> (action: WindowLayoutAction, direction: DisplayDirection)? {
        guard action == previousAction else { return nil }
        if sideRepeatCyclesThirds, action == .leftHalf || action == .rightHalf { return nil }
        switch action {
        case .leftHalf: return (.rightHalf, .left)
        case .rightHalf: return (.leftHalf, .right)
        case .topHalf: return (.bottomHalf, .up)
        case .bottomHalf: return (.topHalf, .down)
        default: return nil
        }
    }

    /// The display in one physical direction. Sideways, only a display starting
    /// further along that axis counts. Vertically, it must lie fully beyond the
    /// current display edge. The nearest one wins, then the closest center on
    /// the other axis breaks ties. Next and previous display keep their own
    /// order, which cycles through every screen.
    static func neighbourIndex(currentIndex: Int,
                               frames: [CGRect],
                               direction: DisplayDirection) -> Int? {
        guard frames.indices.contains(currentIndex) else { return nil }
        let current = frames[currentIndex]
        return frames.indices
            .filter {
                switch direction {
                case .left: frames[$0].minX < current.minX
                case .right: frames[$0].minX > current.minX
                case .up: frames[$0].minY >= current.maxY
                case .down: frames[$0].maxY <= current.minY
                }
            }
            .min { lhs, rhs in
                let lhsFrame = frames[lhs]
                let rhsFrame = frames[rhs]
                let lhsPosition: CGFloat
                let rhsPosition: CGFloat
                let lhsCenterDistance: CGFloat
                let rhsCenterDistance: CGFloat
                switch direction {
                case .left, .right:
                    lhsPosition = lhsFrame.minX
                    rhsPosition = rhsFrame.minX
                    lhsCenterDistance = abs(lhsFrame.midY - current.midY)
                    rhsCenterDistance = abs(rhsFrame.midY - current.midY)
                case .up:
                    lhsPosition = lhsFrame.minY
                    rhsPosition = rhsFrame.minY
                    lhsCenterDistance = abs(lhsFrame.midX - current.midX)
                    rhsCenterDistance = abs(rhsFrame.midX - current.midX)
                case .down:
                    // minY is the far edge when moving down. Rank by the
                    // candidate's facing (top) edge, so a taller display
                    // directly below beats a shorter, offset one.
                    lhsPosition = lhsFrame.maxY
                    rhsPosition = rhsFrame.maxY
                    lhsCenterDistance = abs(lhsFrame.midX - current.midX)
                    rhsCenterDistance = abs(rhsFrame.midX - current.midX)
                }
                if lhsPosition != rhsPosition {
                    return switch direction {
                    case .right, .up: lhsPosition < rhsPosition
                    case .left, .down: lhsPosition > rhsPosition
                    }
                }
                if lhsCenterDistance != rhsCenterDistance {
                    return lhsCenterDistance < rhsCenterDistance
                }
                return lhs < rhs
            }
    }

    static func rect(for action: WindowLayoutAction,
                     current: CGRect,
                     visibleFrame: CGRect,
                     windowGap: CGFloat = 0,
                     screenGap: CGFloat = 0,
                     marginPercent: Double = WindowLayoutMargin.defaultPercent) -> CGRect {
        // Only placements that tile against the screen edge take the screen
        // gap. The exempt actions keep their own geometry: margin maximize's
        // percentage margin, center's size clamp, the step resizes that grow
        // or shrink the current frame, and the pass-through actions that
        // return the current frame.
        let frame: CGRect
        switch action {
        case .marginMaximize, .center, .makeLarger, .makeSmaller,
                .restore, .previousDisplay, .nextDisplay, .fullScreen:
            frame = visibleFrame
        default:
            frame = screenGapFrame(visibleFrame, screenGap: screenGap)
        }
        let rect = ungappedRect(for: action, current: current, visibleFrame: frame,
                               marginPercent: marginPercent)
        return windowGapped(rect, for: action, in: frame, windowGap: windowGap)
    }

    /// The visible frame pulled in by the screen gap on every side. The inset
    /// keeps at least 80pt of layout space per axis, so an oversized gap on a
    /// small display degrades instead of inverting the frame.
    static func screenGapFrame(_ visibleFrame: CGRect, screenGap: CGFloat) -> CGRect {
        guard screenGap > 0 else { return visibleFrame }
        let dx = min(screenGap, max(0, (visibleFrame.width - 80) / 2))
        let dy = min(screenGap, max(0, (visibleFrame.height - 80) / 2))
        return visibleFrame.insetBy(dx: dx, dy: dy)
    }

    /// Shaves half the window gap off every edge a placement shares with a
    /// neighbouring one, so two adjacent windows end up exactly `windowGap`
    /// apart — the gap is the total distance, not applied by both sides. An
    /// edge is shared exactly when it does not lie on the (screen-gapped)
    /// visible frame. Actions that do not tile the screen have no neighbours
    /// and keep their frames.
    private static func windowGapped(_ rect: CGRect,
                                     for action: WindowLayoutAction,
                                     in frame: CGRect,
                                     windowGap: CGFloat) -> CGRect {
        guard windowGap > 0 else { return rect }
        switch action {
        case .maximize, .marginMaximize, .fullScreen, .center, .restore,
                .makeLarger, .makeSmaller, .previousDisplay, .nextDisplay:
            return rect
        default:
            break
        }
        let half = windowGap / 2
        var result = rect
        if result.minX - frame.minX > 1 {
            result.origin.x += half
            result.size.width -= half
        }
        if frame.maxX - result.maxX > 1 {
            result.size.width -= half
        }
        if result.minY - frame.minY > 1 {
            result.origin.y += half
            result.size.height -= half
        }
        if frame.maxY - result.maxY > 1 {
            result.size.height -= half
        }
        result.size.width = max(1, result.size.width)
        result.size.height = max(1, result.size.height)
        return result.integral
    }

    private static func ungappedRect(for action: WindowLayoutAction,
                                     current: CGRect,
                                     visibleFrame: CGRect,
                                     marginPercent: Double) -> CGRect {
        let halfWidth = visibleFrame.width / 2
        let halfHeight = visibleFrame.height / 2
        let thirdWidth = visibleFrame.width / 3
        let twoThirdsWidth = thirdWidth * 2
        let thirdHeight = visibleFrame.height / 3
        let twoThirdsHeight = thirdHeight * 2
        let quarterHeight = visibleFrame.height / 4
        let quarterWidth = visibleFrame.width / 4
        switch action {
        case .leftHalf:
            return CGRect(x: visibleFrame.minX, y: visibleFrame.minY,
                          width: halfWidth, height: visibleFrame.height).integral
        case .rightHalf:
            return CGRect(x: visibleFrame.midX, y: visibleFrame.minY,
                          width: halfWidth, height: visibleFrame.height).integral
        case .topHalf:
            return CGRect(x: visibleFrame.minX, y: visibleFrame.midY,
                          width: visibleFrame.width, height: halfHeight).integral
        case .bottomHalf:
            return CGRect(x: visibleFrame.minX, y: visibleFrame.minY,
                          width: visibleFrame.width, height: halfHeight).integral
        case .centerHalf:
            return CGRect(x: visibleFrame.midX - halfWidth / 2, y: visibleFrame.minY,
                          width: halfWidth, height: visibleFrame.height).integral
        case .leftThird:
            return CGRect(x: visibleFrame.minX, y: visibleFrame.minY,
                          width: thirdWidth, height: visibleFrame.height).integral
        case .centerThird:
            return CGRect(x: visibleFrame.minX + thirdWidth, y: visibleFrame.minY,
                          width: thirdWidth, height: visibleFrame.height).integral
        case .rightThird:
            return CGRect(x: visibleFrame.maxX - thirdWidth, y: visibleFrame.minY,
                          width: thirdWidth, height: visibleFrame.height).integral
        case .leftTwoThirds:
            return CGRect(x: visibleFrame.minX, y: visibleFrame.minY,
                          width: twoThirdsWidth, height: visibleFrame.height).integral
        case .rightTwoThirds:
            return CGRect(x: visibleFrame.maxX - twoThirdsWidth, y: visibleFrame.minY,
                          width: twoThirdsWidth, height: visibleFrame.height).integral
        case .centerTwoThirds:
            return CGRect(x: visibleFrame.midX - twoThirdsWidth / 2, y: visibleFrame.minY,
                          width: twoThirdsWidth, height: visibleFrame.height).integral
        case .topThird:
            return CGRect(x: visibleFrame.minX, y: visibleFrame.maxY - thirdHeight,
                          width: visibleFrame.width, height: thirdHeight).integral
        case .middleThird:
            return CGRect(x: visibleFrame.minX, y: visibleFrame.minY + thirdHeight,
                          width: visibleFrame.width, height: thirdHeight).integral
        case .bottomThird:
            return CGRect(x: visibleFrame.minX, y: visibleFrame.minY,
                          width: visibleFrame.width, height: thirdHeight).integral
        case .topTwoThirds:
            return CGRect(x: visibleFrame.minX, y: visibleFrame.maxY - twoThirdsHeight,
                          width: visibleFrame.width, height: twoThirdsHeight).integral
        case .bottomTwoThirds:
            return CGRect(x: visibleFrame.minX, y: visibleFrame.minY,
                          width: visibleFrame.width, height: twoThirdsHeight).integral
        case .topQuarter:
            return CGRect(x: visibleFrame.minX, y: visibleFrame.maxY - quarterHeight,
                          width: visibleFrame.width, height: quarterHeight).integral
        case .upperMiddleQuarter:
            return CGRect(x: visibleFrame.minX, y: visibleFrame.minY + quarterHeight * 2,
                          width: visibleFrame.width, height: quarterHeight).integral
        case .lowerMiddleQuarter:
            return CGRect(x: visibleFrame.minX, y: visibleFrame.minY + quarterHeight,
                          width: visibleFrame.width, height: quarterHeight).integral
        case .bottomQuarter:
            return CGRect(x: visibleFrame.minX, y: visibleFrame.minY,
                          width: visibleFrame.width, height: quarterHeight).integral
        case .leftQuarter:
            return CGRect(x: visibleFrame.minX, y: visibleFrame.minY,
                          width: quarterWidth, height: visibleFrame.height).integral
        case .leftMiddleQuarter:
            return CGRect(x: visibleFrame.minX + quarterWidth, y: visibleFrame.minY,
                          width: quarterWidth, height: visibleFrame.height).integral
        case .rightMiddleQuarter:
            return CGRect(x: visibleFrame.minX + quarterWidth * 2, y: visibleFrame.minY,
                          width: quarterWidth, height: visibleFrame.height).integral
        case .rightQuarter:
            return CGRect(x: visibleFrame.maxX - quarterWidth, y: visibleFrame.minY,
                          width: quarterWidth, height: visibleFrame.height).integral
        case .topLeftSixth:
            return CGRect(x: visibleFrame.minX, y: visibleFrame.midY,
                          width: thirdWidth, height: halfHeight).integral
        case .topCenterSixth:
            return CGRect(x: visibleFrame.minX + thirdWidth, y: visibleFrame.midY,
                          width: thirdWidth, height: halfHeight).integral
        case .topRightSixth:
            return CGRect(x: visibleFrame.maxX - thirdWidth, y: visibleFrame.midY,
                          width: thirdWidth, height: halfHeight).integral
        case .bottomLeftSixth:
            return CGRect(x: visibleFrame.minX, y: visibleFrame.minY,
                          width: thirdWidth, height: halfHeight).integral
        case .bottomCenterSixth:
            return CGRect(x: visibleFrame.minX + thirdWidth, y: visibleFrame.minY,
                          width: thirdWidth, height: halfHeight).integral
        case .bottomRightSixth:
            return CGRect(x: visibleFrame.maxX - thirdWidth, y: visibleFrame.minY,
                          width: thirdWidth, height: halfHeight).integral
        case .topLeft:
            return CGRect(x: visibleFrame.minX, y: visibleFrame.midY,
                          width: halfWidth, height: halfHeight).integral
        case .topRight:
            return CGRect(x: visibleFrame.midX, y: visibleFrame.midY,
                          width: halfWidth, height: halfHeight).integral
        case .bottomLeft:
            return CGRect(x: visibleFrame.minX, y: visibleFrame.minY,
                          width: halfWidth, height: halfHeight).integral
        case .bottomRight:
            return CGRect(x: visibleFrame.midX, y: visibleFrame.minY,
                          width: halfWidth, height: halfHeight).integral
        case .maximize:
            return visibleFrame.integral
        case .marginMaximize:
            let fraction = CGFloat(WindowLayoutMargin.sanitizedPercent(marginPercent) / 100)
            return visibleFrame.insetBy(dx: visibleFrame.width * fraction,
                                        dy: visibleFrame.height * fraction).integral
        case .center:
            let width = min(current.width, visibleFrame.width)
            let height = min(current.height, visibleFrame.height)
            return CGRect(x: visibleFrame.midX - width / 2,
                          y: visibleFrame.midY - height / 2,
                          width: width,
                          height: height).integral
        case .makeLarger:
            return steppedRect(current, by: resizeStep, in: visibleFrame)
        case .makeSmaller:
            return steppedRect(current, by: -resizeStep, in: visibleFrame)
        case .previousDisplay, .nextDisplay:
            return current.integral
        case .restore:
            return current.integral
        case .fullScreen:
            // Handled by the system, not by a frame.
            return current.integral
        }
    }

    /// Points each edge moves for one Make Larger or Make Smaller press, so
    /// both axes change by twice this per step.
    static let resizeStep: CGFloat = 10

    /// The smallest width or height Make Smaller shrinks a window to. It stays
    /// clear of the 80pt floor below which a window is no longer a layout target.
    static let resizeMinimumLength: CGFloat = 200

    /// The current frame with every edge moved out (positive step) or in
    /// (negative step), keeping its center. Growth stops at the visible frame
    /// and a window against an edge grows away from it; shrinking stops at
    /// the minimum length and never enlarges a window already below it.
    static func steppedRect(_ current: CGRect, by step: CGFloat, in visibleFrame: CGRect) -> CGRect {
        func length(_ value: CGFloat, limit: CGFloat) -> CGFloat {
            if step >= 0 { return min(max(limit, value), max(value, value + step * 2)) }
            return min(value, max(resizeMinimumLength, value + step * 2))
        }
        let width = length(current.width, limit: visibleFrame.width)
        let height = length(current.height, limit: visibleFrame.height)
        var x = current.midX - width / 2
        var y = current.midY - height / 2
        if step >= 0 {
            // The visible frame joined with the window's own frame: a window
            // against the screen edge still grows away from it, while a side
            // that hangs past the frame (under a Dock, past a screen side or
            // partly on another display) keeps hanging instead of being
            // pulled inward, which would shrink it.
            let joined = visibleFrame.union(current)
            x = min(max(x, joined.minX), joined.maxX - width)
            y = min(max(y, joined.minY), joined.maxY - height)
        }
        return CGRect(x: x, y: y, width: width, height: height).integral
    }

    static func anchoredRect(for action: WindowLayoutAction,
                             targetRect: CGRect,
                             actualSize: CGSize,
                             visibleFrame: CGRect) -> CGRect {
        guard action != .maximize, action != .restore,
              action != .previousDisplay, action != .nextDisplay,
              action != .fullScreen else { return targetRect.integral }

        let size = CGSize(width: max(1, actualSize.width),
                          height: max(1, actualSize.height))
        var origin = targetRect.origin

        switch action {
        case .leftHalf:
            origin.x = targetRect.minX
            origin.y = targetRect.minY
        case .rightHalf:
            origin.x = targetRect.maxX - size.width
            origin.y = targetRect.minY
        case .topHalf, .topThird, .topTwoThirds, .topQuarter, .upperMiddleQuarter:
            origin.x = targetRect.minX
            origin.y = targetRect.maxY - size.height
        case .bottomHalf, .bottomThird, .bottomTwoThirds, .bottomQuarter, .lowerMiddleQuarter:
            origin.x = targetRect.minX
            origin.y = targetRect.minY
        case .leftThird, .leftTwoThirds, .leftQuarter, .leftMiddleQuarter:
            origin.x = targetRect.minX
            origin.y = targetRect.minY
        case .centerThird, .centerHalf, .centerTwoThirds:
            origin.x = targetRect.midX - size.width / 2
            origin.y = targetRect.minY
        case .middleThird:
            origin.x = targetRect.minX
            origin.y = targetRect.midY - size.height / 2
        case .rightThird, .rightTwoThirds, .rightMiddleQuarter, .rightQuarter:
            origin.x = targetRect.maxX - size.width
            origin.y = targetRect.minY
        case .topLeftSixth:
            origin.x = targetRect.minX
            origin.y = targetRect.maxY - size.height
        case .topCenterSixth:
            origin.x = targetRect.midX - size.width / 2
            origin.y = targetRect.maxY - size.height
        case .topRightSixth:
            origin.x = targetRect.maxX - size.width
            origin.y = targetRect.maxY - size.height
        case .bottomLeftSixth:
            origin.x = targetRect.minX
            origin.y = targetRect.minY
        case .bottomCenterSixth:
            origin.x = targetRect.midX - size.width / 2
            origin.y = targetRect.minY
        case .bottomRightSixth:
            origin.x = targetRect.maxX - size.width
            origin.y = targetRect.minY
        case .topLeft:
            origin.x = targetRect.minX
            origin.y = targetRect.maxY - size.height
        case .topRight:
            origin.x = targetRect.maxX - size.width
            origin.y = targetRect.maxY - size.height
        case .bottomLeft:
            origin.x = targetRect.minX
            origin.y = targetRect.minY
        case .bottomRight:
            origin.x = targetRect.maxX - size.width
            origin.y = targetRect.minY
        case .marginMaximize, .center, .makeLarger, .makeSmaller:
            origin.x = targetRect.midX - size.width / 2
            origin.y = targetRect.midY - size.height / 2
        case .maximize, .previousDisplay, .nextDisplay, .restore, .fullScreen:
            break
        }

        // A step follows the window's own frame, which may hang past the
        // visible frame under a Dock, past a screen side or partly on another
        // display, and the refused size of a hanging window does too. Clamping
        // such a step inside the visible frame alone would pull the window
        // inward and make it miss the step, so a step is clamped inside the
        // visible frame joined with its own target instead.
        let clampRect = action.isStepResize ? visibleFrame.union(targetRect) : visibleFrame
        if size.width <= clampRect.width {
            origin.x = min(max(origin.x, clampRect.minX), clampRect.maxX - size.width)
        } else {
            origin.x = clampRect.minX
        }
        if size.height <= clampRect.height {
            origin.y = min(max(origin.y, clampRect.minY), clampRect.maxY - size.height)
        } else {
            origin.y = clampRect.minY
        }
        return CGRect(origin: origin, size: size).integral
    }

    static func accepts(actualRect: CGRect,
                        targetRect: CGRect,
                        action: WindowLayoutAction,
                        anchorTolerance: CGFloat) -> Bool {
        guard actualRect.width > 80, actualRect.height > 80 else { return false }
        let intersection = actualRect.intersection(targetRect)
        let overlap = area(intersection) / max(1, area(targetRect))
        let fullWidth = actualRect.width >= targetRect.width * 0.82
            || (abs(actualRect.minX - targetRect.minX) <= anchorTolerance
                && abs(actualRect.maxX - targetRect.maxX) <= anchorTolerance)
        let fullHeight = actualRect.height >= targetRect.height * 0.82
            || (abs(actualRect.minY - targetRect.minY) <= anchorTolerance
                && abs(actualRect.maxY - targetRect.maxY) <= anchorTolerance)

        switch action {
        case .leftHalf:
            return abs(actualRect.minX - targetRect.minX) <= anchorTolerance
                && fullHeight
                && overlap > 0.45
        case .rightHalf:
            return abs(actualRect.maxX - targetRect.maxX) <= anchorTolerance
                && fullHeight
                && overlap > 0.45
        case .topHalf, .topThird, .topTwoThirds, .topQuarter, .upperMiddleQuarter:
            return abs(actualRect.maxY - targetRect.maxY) <= anchorTolerance
                && fullWidth
                && overlap > 0.45
        case .bottomHalf, .bottomThird, .bottomTwoThirds, .bottomQuarter, .lowerMiddleQuarter:
            return abs(actualRect.minY - targetRect.minY) <= anchorTolerance
                && fullWidth
                && overlap > 0.45
        case .leftThird, .leftTwoThirds, .leftQuarter, .leftMiddleQuarter:
            return abs(actualRect.minX - targetRect.minX) <= anchorTolerance
                && fullHeight
                && overlap > 0.45
        case .centerThird, .centerHalf, .centerTwoThirds:
            return abs(actualRect.midX - targetRect.midX) <= anchorTolerance
                && fullHeight
                && overlap > 0.45
        case .middleThird:
            return abs(actualRect.midY - targetRect.midY) <= anchorTolerance
                && fullWidth
                && overlap > 0.45
        case .rightThird, .rightTwoThirds, .rightMiddleQuarter, .rightQuarter:
            return abs(actualRect.maxX - targetRect.maxX) <= anchorTolerance
                && fullHeight
                && overlap > 0.45
        case .topLeftSixth:
            return abs(actualRect.minX - targetRect.minX) <= anchorTolerance
                && abs(actualRect.maxY - targetRect.maxY) <= anchorTolerance
                && overlap > 0.35
        case .topCenterSixth:
            return abs(actualRect.midX - targetRect.midX) <= anchorTolerance
                && abs(actualRect.maxY - targetRect.maxY) <= anchorTolerance
                && overlap > 0.35
        case .topRightSixth:
            return abs(actualRect.maxX - targetRect.maxX) <= anchorTolerance
                && abs(actualRect.maxY - targetRect.maxY) <= anchorTolerance
                && overlap > 0.35
        case .bottomLeftSixth:
            return abs(actualRect.minX - targetRect.minX) <= anchorTolerance
                && abs(actualRect.minY - targetRect.minY) <= anchorTolerance
                && overlap > 0.35
        case .bottomCenterSixth:
            return abs(actualRect.midX - targetRect.midX) <= anchorTolerance
                && abs(actualRect.minY - targetRect.minY) <= anchorTolerance
                && overlap > 0.35
        case .bottomRightSixth:
            return abs(actualRect.maxX - targetRect.maxX) <= anchorTolerance
                && abs(actualRect.minY - targetRect.minY) <= anchorTolerance
                && overlap > 0.35
        case .topLeft:
            return abs(actualRect.minX - targetRect.minX) <= anchorTolerance
                && abs(actualRect.maxY - targetRect.maxY) <= anchorTolerance
                && overlap > 0.35
        case .topRight:
            return abs(actualRect.maxX - targetRect.maxX) <= anchorTolerance
                && abs(actualRect.maxY - targetRect.maxY) <= anchorTolerance
                && overlap > 0.35
        case .bottomLeft:
            return abs(actualRect.minX - targetRect.minX) <= anchorTolerance
                && abs(actualRect.minY - targetRect.minY) <= anchorTolerance
                && overlap > 0.35
        case .bottomRight:
            return abs(actualRect.maxX - targetRect.maxX) <= anchorTolerance
                && abs(actualRect.minY - targetRect.minY) <= anchorTolerance
                && overlap > 0.35
        case .maximize:
            return overlap > 0.90
        case .marginMaximize:
            return abs(actualRect.midX - targetRect.midX) <= anchorTolerance
                && abs(actualRect.midY - targetRect.midY) <= anchorTolerance
                && overlap > 0.82
        case .center:
            return abs(actualRect.midX - targetRect.midX) <= anchorTolerance
                && abs(actualRect.midY - targetRect.midY) <= anchorTolerance
        case .makeLarger, .makeSmaller:
            // A whole step is smaller than the anchor tolerance, so the
            // unchanged frame would pass here. Step resizes are judged by
            // stepResizeAccepts, which knows the frame before the step.
            return false
        case .previousDisplay, .nextDisplay:
            return overlap > 0.72
        case .restore:
            return false
        case .fullScreen:
            return false
        }
    }

    /// How far a step resize may land from its center: less than the one step
    /// a late resize drifts it by, so that drift is re-anchored, not accepted.
    static let stepResizeCenterTolerance: CGFloat = 4

    /// Whether a step resize has landed. At least one side must have moved
    /// from the frame before the step toward the target; an unchanged frame
    /// means the app has not committed the size yet (or refuses it). A side
    /// may stop short of or pass the target, as a character grid rounds it,
    /// and the center must hold, so a size committed after the window was
    /// positioned for the old one is re-anchored rather than accepted.
    static func stepResizeAccepts(actualRect: CGRect,
                                  targetRect: CGRect,
                                  originalRect: CGRect) -> Bool {
        func responded(_ actual: CGFloat, _ target: CGFloat, _ original: CGFloat) -> Bool {
            let wanted = target - original
            guard abs(wanted) >= 1 else { return false }
            return (actual - original) * wanted > 0
        }
        let widthResponded = responded(actualRect.width, targetRect.width, originalRect.width)
        let heightResponded = responded(actualRect.height, targetRect.height, originalRect.height)
        return (widthResponded || heightResponded)
            && abs(actualRect.midX - targetRect.midX) <= stepResizeCenterTolerance
            && abs(actualRect.midY - targetRect.midY) <= stepResizeCenterTolerance
    }

    /// Whether a step resize that never landed was refused rather than lost:
    /// the window still has the size it had before the step, as an app at its
    /// minimum size or a grid coarser than the step leaves it. That is a
    /// no-op to drop quietly, not a failure to report.
    static func stepResizeRefused(actualRect: CGRect,
                                  originalRect: CGRect,
                                  tolerance: CGFloat) -> Bool {
        abs(actualRect.width - originalRect.width) <= tolerance
            && abs(actualRect.height - originalRect.height) <= tolerance
    }

    static func rectForDisplay(current: CGRect,
                               sourceVisibleFrame: CGRect,
                               destinationVisibleFrame: CGRect) -> CGRect {
        guard sourceVisibleFrame.width > 0,
              sourceVisibleFrame.height > 0,
              destinationVisibleFrame.width > 0,
              destinationVisibleFrame.height > 0
        else { return current.integral }

        // Scaling by each screen's size stretches a laptop window across an
        // ultrawide and squashes it onto a portrait panel. Keep the current
        // size, only shrinking to fit, and keep the same edge insets rather
        // than spreading leftover space. A window that already fills the
        // source still fills the destination, so Maximize stays Maximize.
        if current.width >= sourceVisibleFrame.width - frameTolerance,
           current.height >= sourceVisibleFrame.height - frameTolerance {
            return destinationVisibleFrame.integral
        }

        let width = min(destinationVisibleFrame.width, max(1, current.width))
        let height = min(destinationVisibleFrame.height, max(1, current.height))
        let x = unscaledOrigin(sourceMin: sourceVisibleFrame.minX,
                               sourceMax: sourceVisibleFrame.maxX,
                               currentMin: current.minX,
                               currentMax: current.maxX,
                               destinationMin: destinationVisibleFrame.minX,
                               destinationMax: destinationVisibleFrame.maxX,
                               size: width,
                               preferMax: false)
        let y = unscaledOrigin(sourceMin: sourceVisibleFrame.minY,
                               sourceMax: sourceVisibleFrame.maxY,
                               currentMin: current.minY,
                               currentMax: current.maxY,
                               destinationMin: destinationVisibleFrame.minY,
                               destinationMax: destinationVisibleFrame.maxY,
                               size: height,
                               preferMax: true)
        let clampedX = min(max(x, destinationVisibleFrame.minX),
                           destinationVisibleFrame.maxX - width)
        let clampedY = min(max(y, destinationVisibleFrame.minY),
                           destinationVisibleFrame.maxY - height)
        return CGRect(x: clampedX, y: clampedY, width: width, height: height).integral
    }

    /// Keeps the inset from the leading edge of an axis, unless the window is
    /// already flush with the trailing one. Horizontal placement prefers the
    /// left so a window in the middle of a laptop does not fly to the middle
    /// of an ultrawide; a right-half stays on the right. Vertical placement
    /// prefers the top (AppKit maxY, under the menu bar) so a full-height
    /// window is not dropped onto the dock of a taller display.
    private static func unscaledOrigin(sourceMin: CGFloat,
                                       sourceMax: CGFloat,
                                       currentMin: CGFloat,
                                       currentMax: CGFloat,
                                       destinationMin: CGFloat,
                                       destinationMax: CGFloat,
                                       size: CGFloat,
                                       preferMax: Bool) -> CGFloat {
        let minInset = currentMin - sourceMin
        let maxInset = sourceMax - currentMax
        let sourceSlack = (sourceMax - sourceMin) - (currentMax - currentMin)
        // Near-zero leftover space makes flush-edge detection a coin flip:
        // a 1pt jitter picks left vs right and becomes a thousand-point
        // jump on an ultrawide. Keep the preferred-edge inset instead;
        // the caller already clamps.
        if sourceSlack <= frameTolerance {
            if preferMax {
                return destinationMax - maxInset - size
            }
            return destinationMin + minInset
        }
        if preferMax {
            if minInset <= frameTolerance, minInset < maxInset {
                return destinationMin + minInset
            }
            return destinationMax - maxInset - size
        }
        if maxInset <= frameTolerance, maxInset < minInset {
            return destinationMax - maxInset - size
        }
        return destinationMin + minInset
    }

    static func adjacentDisplayIndex(currentIndex: Int,
                                     frames: [CGRect],
                                     movingForward: Bool) -> Int? {
        guard frames.count > 1, frames.indices.contains(currentIndex) else { return nil }
        let ordered = frames.indices.sorted { lhsIndex, rhsIndex in
            let lhs = frames[lhsIndex]
            let rhs = frames[rhsIndex]
            if lhs.minX != rhs.minX { return lhs.minX < rhs.minX }
            if lhs.minY != rhs.minY { return lhs.minY < rhs.minY }
            if lhs.width != rhs.width { return lhs.width < rhs.width }
            if lhs.height != rhs.height { return lhs.height < rhs.height }
            return lhsIndex < rhsIndex
        }
        guard let position = ordered.firstIndex(of: currentIndex) else { return nil }
        let destination = (position + (movingForward ? 1 : ordered.count - 1)) % ordered.count
        return ordered[destination]
    }

    private static func area(_ rect: CGRect) -> CGFloat {
        guard !rect.isNull, !rect.isEmpty else { return 0 }
        return rect.width * rect.height
    }

}

struct WindowLayoutFrame: Equatable {
    var origin: CGPoint
    var size: CGSize

    func isClose(to other: WindowLayoutFrame, tolerance: CGFloat) -> Bool {
        abs(origin.x - other.origin.x) <= tolerance
            && abs(origin.y - other.origin.y) <= tolerance
            && abs(size.width - other.size.width) <= tolerance
            && abs(size.height - other.size.height) <= tolerance
    }
}

/// What a placement left behind: the frame it asked for, the one the
/// window was read back at once the placement was accepted, and the side
/// key that was pressed for it, so the size cycle follows the last key rather
/// than the last placement.
struct WindowLayoutSettledFrame: Equatable {
    var requested: WindowLayoutFrame
    var actual: WindowLayoutFrame
    var pressedAction: WindowLayoutAction? = nil
}

/// Process start time in seconds since 1970, used to prune closed processes.
/// It comes from the kernel directly: asking `NSRunningApplication`
/// for the launch date goes through LaunchServices, whose synchronous round
/// trip can hold the main thread for seconds once its per-process cache is
/// stale (measured 1.5 s for one call). A split-second layout action must never
/// wait on that.
func WindowLayoutProcessStartTime(of pid: pid_t) -> TimeInterval? {
    var info = proc_bsdinfo()
    let size = Int32(MemoryLayout<proc_bsdinfo>.size)
    guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
    return TimeInterval(info.pbi_start_tvsec) + TimeInterval(info.pbi_start_tvusec) / 1_000_000
}

struct WindowLayoutWindowKey: Hashable {
    let processID: pid_t
    /// Used when pruning by window-server metadata. A failed kernel lookup
    /// must not change how the same live window finds its history.
    let processLaunchTime: TimeInterval?
    let windowID: CGWindowID
    let application: NSObject
    let element: CFTypeRef

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.processID == rhs.processID && lhs.windowID == rhs.windowID
            && lhs.application.isEqual(rhs.application) && CFEqual(lhs.element, rhs.element)
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(processID)
        hasher.combine(windowID)
    }
}

/// The window server supplies numeric IDs without asking every application
/// for AX windows. Only the current target also has a confirmed AX identity.
struct WindowLayoutActiveWindows {
    private struct WindowIdentifier: Hashable {
        let processID: pid_t
        let windowID: CGWindowID
    }

    private var visibleWindows = Set<WindowIdentifier>()
    private var processStarts: [pid_t: TimeInterval] = [:]
    private var current: WindowLayoutWindowKey?

    var isEmpty: Bool { visibleWindows.isEmpty }

    mutating func insert(processID: pid_t, windowID: CGWindowID,
                         processLaunchTime: TimeInterval?) {
        visibleWindows.insert(WindowIdentifier(processID: processID, windowID: windowID))
        if let processLaunchTime { processStarts[processID] = processLaunchTime }
    }

    mutating func insert(_ key: WindowLayoutWindowKey) {
        current = key
        insert(processID: key.processID, windowID: key.windowID, processLaunchTime: key.processLaunchTime)
    }

    func contains(_ key: WindowLayoutWindowKey) -> Bool {
        if let saved = key.processLaunchTime, let observed = processStarts[key.processID],
           saved != observed { return false }
        if let current, current.processID == key.processID && current.windowID == key.windowID {
            return current == key
        }
        return visibleWindows.contains(WindowIdentifier(processID: key.processID, windowID: key.windowID))
    }
}

/// Recent placements for each window. It stays in memory for this app session
/// and is bounded so repeated layout shortcuts cannot grow it indefinitely.
struct WindowLayoutHistory {
    static let perWindowLimit = 20

    private var framesByWindow: [WindowLayoutWindowKey: [WindowLayoutFrame]] = [:]

    var isEmpty: Bool { framesByWindow.isEmpty }

    mutating func record(_ frame: WindowLayoutFrame, for window: WindowLayoutWindowKey) {
        var frames = framesByWindow[window] ?? []
        frames.append(frame)
        if frames.count > Self.perWindowLimit {
            frames.removeFirst(frames.count - Self.perWindowLimit)
        }
        framesByWindow[window] = frames
    }

    mutating func popPrevious(for window: WindowLayoutWindowKey,
                              current: WindowLayoutFrame) -> WindowLayoutFrame? {
        guard var frames = framesByWindow[window] else { return nil }
        defer {
            if frames.isEmpty {
                framesByWindow.removeValue(forKey: window)
            } else {
                framesByWindow[window] = frames
            }
        }
        while let previous = frames.popLast() {
            if !previous.isClose(to: current, tolerance: 1) {
                return previous
            }
        }
        return nil
    }

    mutating func discardLatest(for window: WindowLayoutWindowKey) {
        guard var frames = framesByWindow[window] else { return }
        frames.removeLast()
        if frames.isEmpty {
            framesByWindow.removeValue(forKey: window)
        } else {
            framesByWindow[window] = frames
        }
    }

    mutating func removeStaleWindows(keeping activeWindows: WindowLayoutActiveWindows) {
        framesByWindow = framesByWindow.filter { activeWindows.contains($0.key) }
    }
}
