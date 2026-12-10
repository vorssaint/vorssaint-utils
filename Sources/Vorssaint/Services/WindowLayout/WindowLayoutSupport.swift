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
    case previousDisplay, nextDisplay, decreaseSize, increaseSize, restore
    case nudgeLeft, nudgeRight, nudgeUp, nudgeDown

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
        .previousDisplay, .nextDisplay, .decreaseSize, .increaseSize,
        .nudgeLeft, .nudgeRight, .nudgeUp, .nudgeDown,
    ]

    var supportsShortcut: Bool {
        Self.shortcutActions.contains(self)
    }

    var targetCapability: WindowLayoutTargetCapability {
        switch self {
        case .center, .restore, .nudgeLeft, .nudgeRight, .nudgeUp, .nudgeDown:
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
        case .nudgeLeft: return 71
        case .nudgeRight: return 72
        case .nudgeUp: return 73
        case .nudgeDown: return 74
        case .decreaseSize: return 75
        case .increaseSize: return 76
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
        case .decreaseSize: return DefaultsKey.windowLayoutShortcutDecreaseSize
        case .increaseSize: return DefaultsKey.windowLayoutShortcutIncreaseSize
        case .topLeftSixth: return DefaultsKey.windowLayoutShortcutTopLeftSixth
        case .topCenterSixth: return DefaultsKey.windowLayoutShortcutTopCenterSixth
        case .topRightSixth: return DefaultsKey.windowLayoutShortcutTopRightSixth
        case .bottomLeftSixth: return DefaultsKey.windowLayoutShortcutBottomLeftSixth
        case .bottomCenterSixth: return DefaultsKey.windowLayoutShortcutBottomCenterSixth
        case .bottomRightSixth: return DefaultsKey.windowLayoutShortcutBottomRightSixth
        case .nudgeLeft: return DefaultsKey.windowLayoutShortcutNudgeLeft
        case .nudgeRight: return DefaultsKey.windowLayoutShortcutNudgeRight
        case .nudgeUp: return DefaultsKey.windowLayoutShortcutNudgeUp
        case .nudgeDown: return DefaultsKey.windowLayoutShortcutNudgeDown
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
        case .decreaseSize: return .windowLayoutDecreaseSizeDefault
        case .increaseSize: return .windowLayoutIncreaseSizeDefault
        case .topLeftSixth, .topCenterSixth, .topRightSixth,
                .bottomLeftSixth, .bottomCenterSixth, .bottomRightSixth,
                .topThird, .middleThird, .bottomThird, .topTwoThirds, .bottomTwoThirds,
                .topQuarter, .upperMiddleQuarter, .lowerMiddleQuarter, .bottomQuarter,
                .leftQuarter, .leftMiddleQuarter, .rightMiddleQuarter, .rightQuarter,
                .marginMaximize, .fullScreen, .previousDisplay, .centerHalf, .centerTwoThirds,
                .nudgeLeft, .nudgeRight, .nudgeUp, .nudgeDown:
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

    /// Nudge titles carry the distance, so every list shows how far they move.
    func title(_ text: WindowLayoutFeatureStrings, nudgeStep: Int = WindowLayoutNudge.step) -> String {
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
        case .nudgeLeft: return String(format: text.nudgeLeft, nudgeStep)
        case .nudgeRight: return String(format: text.nudgeRight, nudgeStep)
        case .nudgeUp: return String(format: text.nudgeUp, nudgeStep)
        case .nudgeDown: return String(format: text.nudgeDown, nudgeStep)
        case .decreaseSize: return text.decreaseSize
        case .increaseSize: return text.increaseSize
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
        case .decreaseSize: return "minus.square"
        case .increaseSize: return "plus.square"
        case .restore: return "arrow.uturn.backward"
        case .nudgeLeft: return "arrow.left.square"
        case .nudgeRight: return "arrow.right.square"
        case .nudgeUp: return "arrow.up.square"
        case .nudgeDown: return "arrow.down.square"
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

    /// Stored by an edge override that follows the single screen gap.
    static let sameAsScreenGap = -1

    static var screenGap: CGFloat {
        CGFloat(UserDefaults.standard.integer(forKey: DefaultsKey.windowLayoutScreenGap))
    }

    /// The screen gap per edge: each override that is set wins over the single
    /// screen gap, every other edge keeps following it.
    static var screenInsets: ScreenGapInsets { screenInsets(in: .standard) }

    static func screenInsets(in defaults: UserDefaults) -> ScreenGapInsets {
        func override(_ key: String) -> Int? {
            let value = defaults.integer(forKey: key)
            return value < 0 ? nil : value
        }
        return ScreenGapInsets(all: defaults.integer(forKey: DefaultsKey.windowLayoutScreenGap),
                               top: override(DefaultsKey.windowLayoutScreenGapTop),
                               bottom: override(DefaultsKey.windowLayoutScreenGapBottom),
                               left: override(DefaultsKey.windowLayoutScreenGapLeft),
                               right: override(DefaultsKey.windowLayoutScreenGapRight))
    }
}

/// How far a snapped window stays from each edge of the visible frame.
struct ScreenGapInsets: Equatable {
    var top: CGFloat
    var bottom: CGFloat
    var left: CGFloat
    var right: CGFloat

    static let zero = ScreenGapInsets(all: 0)

    /// `all` for every edge that has no override (nil follows `all`).
    init(all: Int, top: Int? = nil, bottom: Int? = nil, left: Int? = nil, right: Int? = nil) {
        self.top = CGFloat(max(0, top ?? all))
        self.bottom = CGFloat(max(0, bottom ?? all))
        self.left = CGFloat(max(0, left ?? all))
        self.right = CGFloat(max(0, right ?? all))
    }
}

enum WindowLayoutMargin {
    static let defaultPercent = 5.0
    static let percentRange = 0.0...25.0

    /// Margin maximize's inset on each edge, as a percentage of the visible
    /// frame's width (left, right) or height (top, bottom).
    struct Edges: Equatable {
        var top, bottom, left, right: Double

        static func uniform(_ percent: Double) -> Edges {
            Edges(top: percent, bottom: percent, left: percent, right: percent)
        }
    }

    static var edges: Edges {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: DefaultsKey.windowLayoutMarginUniform) as? Bool ?? true {
            return .uniform(stored(DefaultsKey.windowLayoutMarginPercent))
        }
        return Edges(top: stored(DefaultsKey.windowLayoutMarginTopPercent),
                     bottom: stored(DefaultsKey.windowLayoutMarginBottomPercent),
                     left: stored(DefaultsKey.windowLayoutMarginLeftPercent),
                     right: stored(DefaultsKey.windowLayoutMarginRightPercent))
    }

    private static func stored(_ key: String) -> Double {
        sanitizedPercent(UserDefaults.standard.object(forKey: key) as? Double ?? defaultPercent)
    }

    static func sanitizedPercent(_ value: Double) -> Double {
        guard value.isFinite else { return defaultPercent }
        return min(max(value, percentRange.lowerBound), percentRange.upperBound)
    }
}

/// How far one nudge moves the active window, in points.
enum WindowLayoutNudge {
    static let defaultStep = 10
    static let stepRange = 1...100

    static var step: Int {
        sanitizedStep(UserDefaults.standard.object(forKey: DefaultsKey.windowLayoutNudgeStep) as? Int
            ?? defaultStep)
    }

    static func sanitizedStep(_ value: Int) -> Int {
        min(max(value, stepRange.lowerBound), stepRange.upperBound)
    }
}

extension WindowLayoutAction {
    /// The move a nudge makes in Accessibility coordinates (y grows downward),
    /// or nil for every action that places the window instead.
    func nudgeOffset(step: Int) -> CGVector? {
        let step = CGFloat(step)
        switch self {
        case .nudgeLeft: return CGVector(dx: -step, dy: 0)
        case .nudgeRight: return CGVector(dx: step, dy: 0)
        case .nudgeUp: return CGVector(dx: 0, dy: -step)
        case .nudgeDown: return CGVector(dx: 0, dy: step)
        default: return nil
        }
    }
}

enum WindowLayoutResizeStep {
    static let defaultPercent = 5.0
    static let percentRange = 1.0...10.0

    static var percent: Double {
        sanitizedPercent(UserDefaults.standard.object(forKey: DefaultsKey.windowLayoutResizeStepPercent) as? Double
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
                     screenInsets: ScreenGapInsets = .zero,
                     margin: WindowLayoutMargin.Edges = .uniform(WindowLayoutMargin.defaultPercent),
                     resizeStepPercent: Double = WindowLayoutResizeStep.defaultPercent) -> CGRect {
        // Only placements that tile against the screen edge take the screen
        // gap. The exempt actions keep their own geometry: margin maximize's
        // percentage margin, center's size clamp, and the pass-through
        // actions that return the current frame.
        let frame: CGRect
        switch action {
        case .marginMaximize, .center, .restore, .previousDisplay, .nextDisplay, .fullScreen,
                .nudgeLeft, .nudgeRight, .nudgeUp, .nudgeDown, .decreaseSize, .increaseSize:
            frame = visibleFrame
        default:
            frame = screenGapFrame(visibleFrame, insets: screenInsets)
        }
        let rect = ungappedRect(for: action, current: current, visibleFrame: frame,
                               margin: margin,
                               resizeStepPercent: resizeStepPercent)
        return windowGapped(rect, for: action, in: frame, windowGap: windowGap)
    }

    /// The visible frame pulled in by the screen gap on each side. The insets
    /// keep at least 80pt of layout space per axis, so an oversized gap on a
    /// small display degrades instead of inverting the frame; when an axis
    /// has to give, both of its sides shrink in proportion.
    static func screenGapFrame(_ visibleFrame: CGRect, insets: ScreenGapInsets) -> CGRect {
        func fitted(_ first: CGFloat, _ second: CGFloat, length: CGFloat) -> (CGFloat, CGFloat) {
            let room = max(0, length - 80)
            let total = first + second
            guard total > room else { return (first, second) }
            let scale = room / total
            return (first * scale, second * scale)
        }
        let (left, right) = fitted(insets.left, insets.right, length: visibleFrame.width)
        let (bottom, top) = fitted(insets.bottom, insets.top, length: visibleFrame.height)
        return CGRect(x: visibleFrame.minX + left,
                      y: visibleFrame.minY + bottom,
                      width: visibleFrame.width - left - right,
                      height: visibleFrame.height - top - bottom)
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
                .previousDisplay, .nextDisplay, .nudgeLeft, .nudgeRight, .nudgeUp, .nudgeDown,
                .decreaseSize, .increaseSize:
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
                                     margin: WindowLayoutMargin.Edges,
                                     resizeStepPercent: Double) -> CGRect {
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
            // AppKit coordinates: the bottom edge is minY.
            func inset(_ percent: Double, of length: CGFloat) -> CGFloat {
                length * CGFloat(WindowLayoutMargin.sanitizedPercent(percent) / 100)
            }
            let left = inset(margin.left, of: visibleFrame.width)
            let right = inset(margin.right, of: visibleFrame.width)
            let top = inset(margin.top, of: visibleFrame.height)
            let bottom = inset(margin.bottom, of: visibleFrame.height)
            return CGRect(x: visibleFrame.minX + left,
                          y: visibleFrame.minY + bottom,
                          width: visibleFrame.width - left - right,
                          height: visibleFrame.height - top - bottom).integral
        case .center:
            let width = min(current.width, visibleFrame.width)
            let height = min(current.height, visibleFrame.height)
            return CGRect(x: visibleFrame.midX - width / 2,
                          y: visibleFrame.midY - height / 2,
                          width: width,
                          height: height).integral
        case .previousDisplay, .nextDisplay:
            return current.integral
        case .restore, .nudgeLeft, .nudgeRight, .nudgeUp, .nudgeDown:
            return current.integral
        case .decreaseSize:
            return resizedRect(current: current, visibleFrame: visibleFrame,
                               increasing: false, stepPercent: resizeStepPercent)
        case .increaseSize:
            return resizedRect(current: current, visibleFrame: visibleFrame,
                               increasing: true, stepPercent: resizeStepPercent)
            return current.integral
        case .fullScreen:
            // Handled by the system, not by a frame.
            return current.integral
        }
    }

    /// Adjusts both dimensions in small, display-relative steps while keeping
    /// the current center. Window sizes stay above the minimum the layout
    /// engine accepts and growth stops at the usable display bounds.
    static func resizedRect(current: CGRect,
                            visibleFrame: CGRect,
                            increasing: Bool,
                            stepPercent: Double = WindowLayoutResizeStep.defaultPercent) -> CGRect {
        guard visibleFrame.width > 0, visibleFrame.height > 0 else { return current.integral }
        let minimumWidth = min(81, visibleFrame.width)
        let minimumHeight = min(81, visibleFrame.height)
        let fraction = CGFloat(WindowLayoutResizeStep.sanitizedPercent(stepPercent) / 100)
        let widthStep = max(1, visibleFrame.width * fraction)
        let heightStep = max(1, visibleFrame.height * fraction)

        func adjusted(_ dimension: CGFloat,
                      step: CGFloat,
                      minimum: CGFloat,
                      maximum: CGFloat) -> CGFloat {
            if increasing {
                guard dimension < maximum else { return dimension }
                return min(maximum, max(minimum, dimension + step))
            }
            return max(minimum, dimension - step)
        }

        let width = adjusted(current.width, step: widthStep,
                             minimum: minimumWidth, maximum: visibleFrame.width)
        let height = adjusted(current.height, step: heightStep,
                              minimum: minimumHeight, maximum: visibleFrame.height)
        return CGRect(x: current.midX - width / 2,
                      y: current.midY - height / 2,
                      width: width,
                      height: height).integral
    }

    static func anchoredRect(for action: WindowLayoutAction,
                             targetRect: CGRect,
                             actualSize: CGSize,
                             visibleFrame: CGRect) -> CGRect {
        guard action != .maximize, action != .restore,
              action != .previousDisplay, action != .nextDisplay,
              action != .fullScreen, action.nudgeOffset(step: 1) == nil else { return targetRect.integral }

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
        case .marginMaximize, .center, .decreaseSize, .increaseSize:
            origin.x = targetRect.midX - size.width / 2
            origin.y = targetRect.midY - size.height / 2
        case .maximize, .previousDisplay, .nextDisplay, .restore, .fullScreen,
                .nudgeLeft, .nudgeRight, .nudgeUp, .nudgeDown:
            break
        }

        if size.width <= visibleFrame.width {
            origin.x = min(max(origin.x, visibleFrame.minX), visibleFrame.maxX - size.width)
        } else {
            origin.x = visibleFrame.minX
        }
        if size.height <= visibleFrame.height {
            origin.y = min(max(origin.y, visibleFrame.minY), visibleFrame.maxY - size.height)
        } else {
            origin.y = visibleFrame.minY
        }
        return CGRect(origin: origin, size: size).integral
    }

    static func accepts(actualRect: CGRect,
                        targetRect: CGRect,
                        action: WindowLayoutAction,
                        anchorTolerance: CGFloat,
                        originalRect: CGRect? = nil) -> Bool {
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
        case .previousDisplay, .nextDisplay:
            return overlap > 0.72
        case .restore, .nudgeLeft, .nudgeRight, .nudgeUp, .nudgeDown:
            return false
        case .decreaseSize:
            guard let originalRect else { return false }
            let centered = abs(actualRect.midX - targetRect.midX) <= anchorTolerance
                && abs(actualRect.midY - targetRect.midY) <= anchorTolerance
            let withinRequestedBounds = actualRect.width >= targetRect.width - anchorTolerance
                && actualRect.height >= targetRect.height - anchorTolerance
                && actualRect.width <= originalRect.width + anchorTolerance
                && actualRect.height <= originalRect.height + anchorTolerance
            let shrank = actualRect.width < originalRect.width - anchorTolerance
                || actualRect.height < originalRect.height - anchorTolerance
            return centered && withinRequestedBounds && shrank
        case .increaseSize:
            guard let originalRect else { return false }
            let centered = abs(actualRect.midX - targetRect.midX) <= anchorTolerance
                && abs(actualRect.midY - targetRect.midY) <= anchorTolerance
            let withinRequestedBounds = actualRect.width <= targetRect.width + anchorTolerance
                && actualRect.height <= targetRect.height + anchorTolerance
                && actualRect.width >= originalRect.width - anchorTolerance
                && actualRect.height >= originalRect.height - anchorTolerance
            let grew = actualRect.width > originalRect.width + anchorTolerance
                || actualRect.height > originalRect.height + anchorTolerance
            return centered && withinRequestedBounds && grew
        case .fullScreen:
            return false
        }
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
