// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// What a sideways trackpad swipe asks of the App Switcher.
enum SwitcherSwipeEvent: Equatable {
    case began(fingers: Int, reversed: Bool)
    /// Selection steps, positive to the right.
    case moved(Int)
    /// Row steps, positive downward.
    case movedRows(Int)
    case ended
    /// The trackpad went away or reading stopped, so nobody chose a window.
    case cancelled
}

/// The tick under the fingers when a swipe changes the selection. macOS plays it
/// only on a trackpad that has haptics, and only while they are turned on.
enum SwitcherSwipeHaptics {
    static func tick() {
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
    }
}

/// Turns one trackpad's contact frames into a switcher swipe. Pure: it reads
/// no preference, posts nothing and is told the time.
///
/// One touch is one decision. It opens the switcher at most once, and once it
/// turned out to be something else it stays ignored until the pad is empty.
struct SwitcherSwipeTracker {
    // Distances are fractions of the pad, from 0 to 1. They are the whole feel
    // of the gesture and need a real hand to judge.

    /// Travel that opens the switcher. Above `MiddleClickSupport.tapMovementLimit`,
    /// so no touch can be both a tap and a swipe.
    static let startTravel: Float = 0.035
    /// Travel for each further window.
    static let stepTravel: Float = 0.045
    /// The first step asks for more, so a quick flick moves by one window.
    static let firstStepTravel: Float = 0.075
    /// Travel up or down for each row. The pad is less tall than it is wide, so
    /// the same finger distance counts for more here than it does sideways.
    static let rowTravel: Float = 0.07
    /// Fingers never leave together. This is how long some may stay behind
    /// before the swipe counts as lifted.
    static let liftGrace: TimeInterval = 0.08

    private enum Phase {
        case watching
        case swiping
        case spent
    }

    private var phase = Phase.watching
    /// Where the travel is measured from. Nil after the finger count changed:
    /// the average position jumps with it, which is not movement.
    private var anchor: (x: Float, y: Float)?
    private var hasStepped = false
    private var liftingSince: TimeInterval?

    var isSwiping: Bool { phase == .swiping }

    /// A press before the swipe starts is a click or a drag.
    mutating func noteButtonPress() {
        if phase == .watching { phase = .spent }
    }

    /// `mayBegin` is false while another trackpad has the switcher open.
    mutating func update(count: Int,
                         center: (x: Float, y: Float)?,
                         fingers: Int,
                         now: TimeInterval,
                         mayBegin: Bool = true,
                         secondsSinceLastKeyDown: @autoclosure () -> TimeInterval) -> SwitcherSwipeEvent? {
        guard count > 0 else {
            let wasSwiping = isSwiping
            self = SwitcherSwipeTracker()
            return wasSwiping ? .ended : nil
        }
        switch phase {
        case .spent:
            return nil
        case .watching:
            guard count <= fingers else {
                phase = .spent
                return nil
            }
            // Fewer fingers are still landing.
            guard count == fingers, let center else {
                anchor = nil
                return nil
            }
            guard let start = anchor else {
                anchor = center
                return nil
            }
            let x = center.x - start.x
            let y = center.y - start.y
            guard max(abs(x), abs(y)) >= Self.startTravel else { return nil }
            guard abs(x) > abs(y), mayBegin,
                  secondsSinceLastKeyDown() >= MiddleClickSupport.tapKeyboardIdle else {
                phase = .spent
                return nil
            }
            phase = .swiping
            anchor = center
            return .began(fingers: fingers, reversed: x < 0)
        case .swiping:
            if count < fingers {
                anchor = nil
                let since = liftingSince ?? now
                liftingSince = since
                guard count == 1 || now - since >= Self.liftGrace else { return nil }
                phase = .spent
                return .ended
            }
            liftingSince = nil
            guard count == fingers, let center else {
                anchor = nil
                return nil
            }
            guard let from = anchor else {
                anchor = center
                return nil
            }
            return step(from: from, to: center)
        }
    }

    /// One frame moves along one axis, the one further past its own step.
    /// Stepping forgets the drift across it, so a long sideways move never
    /// adds up to a row.
    private mutating func step(from: (x: Float, y: Float), to center: (x: Float, y: Float)) -> SwitcherSwipeEvent? {
        let needed = hasStepped ? Self.stepTravel : Self.firstStepTravel
        let columns = (center.x - from.x) / needed
        let rows = (center.y - from.y) / Self.rowTravel
        guard max(abs(columns), abs(rows)) >= 1 else { return nil }
        hasStepped = true
        if abs(rows) > abs(columns) {
            let steps = Int(rows)
            anchor = (center.x, from.y + Float(steps) * Self.rowTravel)
            // The pad counts upward, the rows count downward.
            return .movedRows(-steps)
        }
        let direction: Float = columns < 0 ? -1 : 1
        let more = Int((abs(center.x - from.x) - needed) / Self.stepTravel)
        anchor = (from.x + direction * (needed + Float(more) * Self.stepTravel), center.y)
        return .moved(Int(direction) * (1 + more))
    }
}

/// The macOS gesture that already owns a sideways move with these fingers.
/// Contacts can only be observed, never taken from macOS, so the switcher
/// leaves the fingers alone and Settings says what to turn off.
enum SwitcherSwipeSystemUse: Equatable {
    case threeFingerDrag
    case pages
    case fullScreenApps

    static let builtInDomain = "com.apple.AppleMultitouchTrackpad"
    static let bluetoothDomain = "com.apple.driver.AppleBluetoothMultitouch.trackpad"

    /// `setting` answers 0 for a gesture that is off or was never set. Moves up
    /// or down are left out: they do not collide with a sideways swipe.
    static func detect(fingers: Int, setting: (String) -> Int) -> SwitcherSwipeSystemUse? {
        switch fingers {
        case 3:
            if setting("TrackpadThreeFingerDrag") != 0 { return .threeFingerDrag }
            switch setting("TrackpadThreeFingerHorizSwipeGesture") {
            case 0: return nil
            case 1: return .pages
            default: return .fullScreenApps
            }
        case 4:
            return setting("TrackpadFourFingerHorizSwipeGesture") == 0 ? nil : .fullScreenApps
        default:
            return nil
        }
    }

    /// Reads System Settings every time, so turning the macOS gesture off or
    /// on takes effect with the next swipe.
    static func current(fingers: Int) -> SwitcherSwipeSystemUse? {
        detect(fingers: fingers) { key in
            [builtInDomain, bluetoothDomain].map { domain in
                (CFPreferencesCopyAppValue(key as CFString, domain as CFString) as? NSNumber)?.intValue ?? 0
            }.max() ?? 0
        }
    }
}
