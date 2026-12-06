// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// The pure half of the live Spaces and Mission Control pan (issue #1012) on
/// macOS 27 and later: when a held button's drag counts as a swipe, how far
/// the Dock's own swipe follows the hand, and where a release lands. Nothing
/// here posts an event or reads the window server, so every rule is provable
/// without a mouse.
///
/// The Dock reads its swipe as a progress value: 0 is the Space the swipe
/// began on, positive moves toward the previous Spaces (or opens Mission
/// Control on the vertical axis) and negative toward the next ones.
enum MouseSpacesPanSupport {
    // MARK: - Calibration
    //
    // The values a pointer-following pan was tuned with on macOS 27. They are
    // the whole feel of the gesture; tuning never means hunting through the
    // service.

    /// Points of travel along one axis before a held press counts as a swipe.
    /// No time gate: distance alone tells a swipe from a click.
    static let swipeThreshold: CGFloat = 50
    /// Cross-axis travel a swipe may carry when it commits, so only a
    /// reasonably straight drag counts: the larger of this and
    /// `swipeCrossShare` of the main axis.
    static let swipeDeadzone: CGFloat = 40
    static let swipeCrossShare: CGFloat = 0.35

    /// One Space per screen width of hand travel.
    static let spacesFollow = 1.0
    /// Mission Control opens three times as fast as Spaces move.
    static let missionFollow = 3.0
    /// Gap the Dock draws between two Spaces while they slide, in points.
    static let spaceGap = 63.0
    /// Share of one Space past which a release switches.
    static let commitDistance = 0.5
    /// Progress per frame, toward the side the pan already leans, above which
    /// a release is a flick and switches however short the pan was.
    static let flickThreshold = 0.010
    /// How long the glide onto a new Space runs after a release.
    static let commitSettle: TimeInterval = settleDuration(speed: 70)
    /// How long a pan that returns takes to go back: the Dock's own speed.
    static let snapBackSettle: TimeInterval = settleDuration(speed: 100)

    /// Share of the next Space a pan reaches before it hands over to it: the
    /// Dock switches at most one Space per swipe, so a longer pan ends one
    /// swipe there and begins the next from the new Space.
    static let relayAt = 0.99
    /// Release speed of a hand-over, so the Dock finishes the switch at once.
    static let relaySpeed = 9999.0
    /// How far a pan may stretch toward a side with no Space.
    static let edgeStretch = 0.15
    /// Following resumes even if the Dock never reports a hand-over's switch.
    static let relayTimeout: TimeInterval = 1.5
    /// Release speed that makes the Dock run its own settle.
    static let dockSettleSpeed = 300.0
    /// Step of a self-driven settle: the pace of a trackpad's own Dock swipe.
    static let settleFrame: TimeInterval = 0.004

    /// A settle at `speed`, 1 (slowest) to 100 (the Dock's own): 0 s at 100
    /// up to 4 s at 1, quadratic so the fast end has fine steps.
    static func settleDuration(speed: Int) -> TimeInterval {
        let slow = Double(100 - min(max(speed, 1), 100)) / 99
        return (4000 * slow * slow).rounded() / 1000
    }

    // MARK: - Committing a swipe

    /// The axis a held press has swiped along, or nil while its travel is too
    /// short or too diagonal. +y is down, as in event coordinates.
    static func committedAxis(dx: CGFloat, dy: CGFloat) -> MouseSpacesGestureSupport.Axis? {
        guard dx.isFinite, dy.isFinite else { return nil }
        let (across, along) = (abs(dx), abs(dy))
        let dominant = max(across, along)
        guard dominant >= swipeThreshold else { return nil }
        let crossLimit = max(swipeDeadzone, dominant * swipeCrossShare)
        if across > along { return along > crossLimit ? nil : .horizontal }
        return across > crossLimit ? nil : .vertical
    }

    // MARK: - The pan

    enum Phase: UInt32 {
        case began = 1
        case changed = 2
        case ended = 4
        case cancelled = 8
    }

    /// One Dock swipe event to post.
    struct Frame: Equatable {
        let phase: Phase
        let progress: Double
        let velocity: Double
    }

    /// The Spaces of one display, left to right, and the one showing.
    struct SpaceState: Equatable {
        let current: UInt64
        let ordered: [UInt64]
    }

    /// Whole Spaces a pan may land on each side of where it began.
    struct Room: Equatable {
        let previous: Int
        let next: Int

        init(previous: Int, next: Int) {
            self.previous = previous
            self.next = next
        }

        init?(_ state: SpaceState) {
            guard let index = state.ordered.firstIndex(of: state.current) else { return nil }
            self.init(previous: index, next: state.ordered.count - 1 - index)
        }
    }

    /// Dock progress that one Space spans on a display with `spaces` Spaces.
    static func spaceSpan(spaces: Int) -> Double {
        spaces <= 1 ? 2 : 1 + 1 / Double(spaces - 1)
    }

    /// The progress a pan may show: up to the hand-over point toward a Space
    /// that exists, a short stretch toward one that does not. Past the next
    /// Space the Dock has nothing to draw.
    static func reach(_ offset: Double, span: Double, room: Room) -> Double {
        let limit = { (hasRoom: Bool) in span * (hasRoom ? relayAt : edgeStretch) }
        return min(max(offset, -limit(room.next > 0)), limit(room.previous > 0))
    }

    /// The side (+1: previous) whose neighbouring Space a pan at `offset` has
    /// reached far enough to hand over to, if that Space exists.
    static func crossed(_ offset: Double, span: Double, room: Room) -> Double? {
        let hasRoom = offset > 0 ? room.previous > 0 : room.next > 0
        return abs(offset) >= span * relayAt && hasRoom ? (offset > 0 ? 1 : -1) : nil
    }

    struct Release: Equatable {
        let phase: Phase
        let target: Double
        let settle: TimeInterval
    }

    /// Lands on the whole Space the pan is nearest to: the partial Space past
    /// the last whole one counts once it reaches the commit distance, or when
    /// the pan ends on a flick onward. A pan that lands where it began returns.
    static func release(offset: Double, lastDelta: Double, span: Double, room: Room) -> Release {
        let spaces = offset / span
        let whole = spaces.rounded(.towardZero)
        let sign: Double = offset > 0 ? 1 : (offset < 0 ? -1 : 0)
        let flick = lastDelta != 0 && (lastDelta > 0) == (offset > 0) && abs(lastDelta) >= flickThreshold
        let onward = offset != 0 && (abs(spaces - whole) >= commitDistance || flick)
        let landed = min(max(whole + (onward ? sign : 0), -Double(room.next)), Double(room.previous))
        if landed == 0 { return Release(phase: .cancelled, target: 0, settle: snapBackSettle) }
        return Release(phase: .ended, target: landed * span, settle: commitSettle)
    }

    /// The cubic ease-out a self-driven settle follows, `t` from 0 to 1.
    static func settleProgress(from: Double, to target: Double, t: Double) -> Double {
        let t = min(max(t, 0), 1)
        return from + (target - from) * (1 - pow(1 - t, 3))
    }

    /// One pan's progress, fed hand travel already in progress units. Stays
    /// free of the window server: the Space state it needs is handed in.
    struct Pan {
        let axis: MouseSpacesGestureSupport.Axis
        let span: Double
        private(set) var room: Room
        private(set) var offset: Double
        private(set) var lastDelta = 0.0
        private(set) var began: Bool
        /// A hand-over in flight: the Space it left, and when.
        private(set) var relay: (left: UInt64, since: TimeInterval)?
        private var pending = 0.0
        private var finished = false

        /// `carried` is the progress of a settle this pan caught mid-glide;
        /// it carries on with that very swipe.
        init(axis: MouseSpacesGestureSupport.Axis, span: Double, room: Room, carried: Double? = nil) {
            self.axis = axis
            self.span = span
            self.room = room
            offset = carried ?? 0
            began = carried != nil
        }

        /// Takes more hand travel. While a hand-over's switch is still under
        /// way the Dock takes no new swipe, so travel is kept for the next.
        mutating func push(_ progress: Double, now: TimeInterval,
                           state: () -> SpaceState?) -> [Frame] {
            guard progress.isFinite, !finished else { return [] }
            pending += progress
            if let relay {
                let current = state()
                let switched = current.map { $0.current != relay.left } ?? true
                if !switched && now - relay.since < relayTimeout { return [] }
                // Where the Dock actually landed decides the room from here on.
                if let landed = current.flatMap(Room.init) { room = landed }
                self.relay = nil
            }
            return flush(now: now, state: state)
        }

        private mutating func flush(now: TimeInterval, state: () -> SpaceState?) -> [Frame] {
            guard pending != 0 else { return [] }
            let wanted = offset + pending
            pending = 0
            let shown = axis == .horizontal ? reach(wanted, span: span, room: room) : wanted
            lastDelta = shown - offset
            offset = shown
            if began && lastDelta == 0 { return [] }
            var frames = [Frame(phase: began ? .changed : .began, progress: offset, velocity: 0)]
            began = true
            if axis == .horizontal, let toward = crossed(offset, span: span, room: room) {
                let left = state()?.current ?? 0
                frames.append(Frame(phase: .ended, progress: offset, velocity: toward * relaySpeed))
                // What the hand moved past the hand-over point goes on from there.
                pending = wanted - shown
                offset = 0
                began = false
                relay = (left, now)
            }
            return frames
        }

        enum Ending: Equatable {
            /// Nothing to post: the swipe never began, or a hand-over is
            /// already landing on the next Space.
            case none
            /// Post this frame and the Dock settles by itself.
            case post(Frame)
            /// Glide from `from` to the release target over its settle time.
            case settle(from: Double, Release)
        }

        /// Lets go. Safe to call twice; the second call returns `.none`.
        mutating func finish(animated: Bool, now: TimeInterval,
                             state: () -> SpaceState?) -> (frames: [Frame], ending: Ending) {
            guard !finished else { return ([], .none) }
            finished = true
            guard relay == nil else { return ([], .none) }
            let frames = flush(now: now, state: state)
            guard began, relay == nil else { return (frames, .none) }
            let release = MouseSpacesPanSupport.release(offset: offset, lastDelta: lastDelta,
                                                        span: span, room: room)
            if animated, release.settle > 0 { return (frames, .settle(from: offset, release)) }
            let velocity = release.phase == .ended ? (offset > 0 ? 1 : -1) * dockSettleSpeed : 0
            return (frames, .post(Frame(phase: release.phase, progress: offset, velocity: velocity)))
        }
    }
}
