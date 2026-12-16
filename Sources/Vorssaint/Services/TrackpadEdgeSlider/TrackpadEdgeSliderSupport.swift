// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// What a slide along a trackpad edge adjusts.
enum TrackpadEdgeSliderTarget: Equatable {
    case brightness
    case volume
    /// Steps the frontmost app's video back or forward with the arrow keys.
    case seek
}

/// What one edge does, as stored in preferences.
enum TrackpadEdgeSliderAction: String, CaseIterable {
    case off
    case brightness
    case volume
    case seek

    var target: TrackpadEdgeSliderTarget? {
        switch self {
        case .off: return nil
        case .brightness: return .brightness
        case .volume: return .volume
        case .seek: return .seek
        }
    }

    static func sanitized(_ raw: String?, fallback: TrackpadEdgeSliderAction) -> TrackpadEdgeSliderAction {
        raw.flatMap(TrackpadEdgeSliderAction.init(rawValue:)) ?? fallback
    }
}

/// Which side of the trackpad a finger is on.
enum TrackpadEdge: Equatable, CaseIterable {
    case left
    case right
    case bottom

    /// Side edges follow the finger up and down, the bottom edge left and right.
    var isVertical: Bool { self != .bottom }
}

/// Everything the user can choose about edge sliders.
struct TrackpadEdgeSliderConfig: Equatable {
    var left = TrackpadEdgeSliderAction.brightness
    var right = TrackpadEdgeSliderAction.volume
    var bottom = TrackpadEdgeSliderAction.off
    /// How much of the pad's width, from each side, counts as the edge.
    var zone = Float(Defaults.defaultTrackpadEdgeSliderWidth) / 100
    /// 1 is the default travel; 2 covers the whole range in half of it.
    var sensitivity = Float(Defaults.defaultTrackpadEdgeSliderSensitivity) / 100
    var reversed = false
    var haptics = true

    /// Reads the saved choices, falling back to the defaults for anything
    /// missing or out of range.
    init(defaults: UserDefaults) {
        left = .sanitized(defaults.string(forKey: DefaultsKey.trackpadEdgeSlidersLeft), fallback: .brightness)
        right = .sanitized(defaults.string(forKey: DefaultsKey.trackpadEdgeSlidersRight), fallback: .volume)
        bottom = .sanitized(defaults.string(forKey: DefaultsKey.trackpadEdgeSlidersBottom), fallback: .off)
        zone = Float(Defaults.sanitizedTrackpadEdgeSliderWidth(
            defaults.integer(forKey: DefaultsKey.trackpadEdgeSlidersWidth))) / 100
        sensitivity = Float(Defaults.sanitizedTrackpadEdgeSliderSensitivity(
            defaults.integer(forKey: DefaultsKey.trackpadEdgeSlidersSensitivity))) / 100
        reversed = defaults.bool(forKey: DefaultsKey.trackpadEdgeSlidersReversed)
        haptics = defaults.bool(forKey: DefaultsKey.trackpadEdgeSlidersHaptics)
    }

    init() {}

    func action(for edge: TrackpadEdge) -> TrackpadEdgeSliderAction {
        switch edge {
        case .left: return left
        case .right: return right
        case .bottom: return bottom
        }
    }
}

/// What one contact frame asks for.
struct TrackpadEdgeSliderOutput: Equatable {
    /// What the finger is adjusting; nil while no edge touch is in progress.
    var target: TrackpadEdgeSliderTarget?
    /// Signed fine steps to send for this frame: positive raises the level.
    var steps = 0
    /// The slide passed a step of the system keys: a moment for a light tick.
    var haptic = false
    /// The pointer should stay where it was when the finger touched down, so
    /// the slide does not drag it along the edge of the screen.
    var holdsPointer = false

    static let idle = TrackpadEdgeSliderOutput()
    /// A finger in a corner that has not yet picked its edge: nothing to
    /// adjust, but the pointer already stays put.
    static let pendingCorner = TrackpadEdgeSliderOutput(holdsPointer: true)
}

enum TrackpadEdgeSliderSupport {
    /// A touch that starts in the edge but drifts this far past it before
    /// moving up or down is pointing, not sliding, and is left alone.
    static let zoneExitMargin: Float = 0.03

    /// Vertical travel (a fraction of the pad's height) before a touch becomes
    /// a slide. Short enough to feel immediate, long enough that a tap or a
    /// resting finger never moves a level.
    static let commitTravel: Float = 0.03

    /// A level has 64 fine steps (sixteen steps of the system keys, each in
    /// quarters). Sliding this fraction of the pad's height covers all of them,
    /// which leaves room above and below for the finger to start and stop.
    static let fullRangeTravel: Float = 0.75
    static let fineStepsPerRange = 64
    static let stepTravel: Float = fullRangeTravel / Float(fineStepsPerRange)

    /// Seeking presses an arrow key per step, and players jump several seconds
    /// per press, so a step takes far more travel than a fine level step: the
    /// whole width of the pad is about twenty presses.
    static let seekStepTravel: Float = 0.05

    static func stepTravel(for target: TrackpadEdgeSliderTarget?) -> Float {
        target == .seek ? seekStepTravel : stepTravel
    }

    /// Fine steps that make one step of the system keys, which is when a
    /// slide gives its light tick.
    static let fineStepsPerNotch = 4

    /// A frame that arrives late must not turn into a burst of steps.
    static let maxStepsPerFrame = 8

    /// The edge a touch at `x` (0 at the left of the pad, 1 at the right) is
    /// in, when each side counts `zone` of the width.
    static func edge(atX x: Float, zone: Float) -> TrackpadEdge? {
        if x <= zone { return .left }
        if x >= 1 - zone { return .right }
        return nil
    }

    /// Every edge a touch at (`x`, `y`) is in (y from the bottom). A corner
    /// is in two, and the first move along one of them decides.
    static func edges(atX x: Float, y: Float, zone: Float) -> [TrackpadEdge] {
        var edges: [TrackpadEdge] = []
        if let side = edge(atX: x, zone: zone) { edges.append(side) }
        if y <= zone { edges.append(.bottom) }
        return edges
    }

    static func isStillInside(_ edge: TrackpadEdge, x: Float, zone: Float) -> Bool {
        isStillInside(edge, x: x, y: 0, zone: zone)
    }

    static func isStillInside(_ edge: TrackpadEdge, x: Float, y: Float, zone: Float) -> Bool {
        switch edge {
        case .left: return x <= zone + zoneExitMargin
        case .right: return x >= 1 - zone - zoneExitMargin
        case .bottom: return y <= zone + zoneExitMargin
        }
    }

    /// Arrow keys a seek step presses: left goes back, right goes forward.
    static func seekKeyCode(forward: Bool) -> UInt16 {
        forward ? 124 : 123
    }

    /// The system media key a step of `target` presses: volume up and down are
    /// 0 and 1, brightness up and down 2 and 3 (NX_KEYTYPE_*). Seeking
    /// presses arrow keys instead, see `seekKeyCode`.
    static func keyCode(for target: TrackpadEdgeSliderTarget, raising: Bool) -> Int32? {
        switch (target, raising) {
        case (.volume, true): return 0
        case (.volume, false): return 1
        case (.brightness, true): return 2
        case (.brightness, false): return 3
        case (.seek, _): return nil
        }
    }
}

/// Follows one finger along the left, right or bottom edge of the trackpad and
/// turns its travel along that edge into volume, brightness or seek steps.
///
/// A slide only starts when a single finger lands in an edge zone on an empty
/// pad and nothing was typed just before. A second finger, a physical click, a
/// finger that lands anywhere else, an edge set to Off or a layout the reader
/// cannot trust blocks the touch until the pad is empty again, so scrolling,
/// pointing and system gestures stay what they were.
struct TrackpadEdgeSliderEngine {
    private enum Phase: Equatable {
        /// Waiting for the pad to empty before another touch may count.
        case blocked
        case idle
        /// A finger landed in one edge, or two in a corner, and has not moved
        /// far enough along either to commit.
        case pending(edges: [TrackpadEdge], startX: Float, startY: Float)
        /// `last` is the finger's position along the edge: y for a side, x
        /// for the bottom.
        case sliding(edge: TrackpadEdge, last: Float)
    }

    private var phase = Phase.blocked
    private var carry: Float = 0
    private var stepsSinceTick = 0

    var config = TrackpadEdgeSliderConfig()

    /// A finger that is already on the pad when the engine starts does not
    /// count: the first touch that can start a slide lands on an empty pad.
    mutating func reset() {
        block()
    }

    /// A physical click ends the touch: it is a press, not a slide.
    mutating func cancel() {
        switch phase {
        case .pending, .sliding: block()
        case .blocked, .idle: break
        }
    }

    /// `position` is the normalized position of the finger when exactly one is
    /// down (x from the left, y from the bottom), nil when it cannot be read.
    /// `typedRecently` is only asked for when a touch lands.
    mutating func update(fingerCount: Int,
                         position: (x: Float, y: Float)?,
                         typedRecently: @autoclosure () -> Bool) -> TrackpadEdgeSliderOutput {
        guard fingerCount > 0 else {
            phase = .idle
            carry = 0
            stepsSinceTick = 0
            return .idle
        }
        guard fingerCount == 1, let position else {
            block()
            return .idle
        }

        switch phase {
        case .blocked:
            return .idle

        case .idle:
            let edges = TrackpadEdgeSliderSupport.edges(atX: position.x, y: position.y, zone: config.zone)
                .filter { config.action(for: $0) != .off }
            guard !edges.isEmpty, !typedRecently() else {
                block()
                return .idle
            }
            phase = .pending(edges: edges, startX: position.x, startY: position.y)
            return edges.count == 1 ? output(for: edges[0]) : .pendingCorner

        case let .pending(edges, startX, startY):
            let inside = edges.filter {
                TrackpadEdgeSliderSupport.isStillInside($0, x: position.x, y: position.y, zone: config.zone)
            }
            guard !inside.isEmpty else {
                block()
                return .idle
            }
            let dx = abs(position.x - startX)
            let dy = abs(position.y - startY)
            if let edge = inside.first(where: { edge in
                let along = edge.isVertical ? dy : dx
                let across = edge.isVertical ? dx : dy
                return along >= TrackpadEdgeSliderSupport.commitTravel && along > across
            }) {
                // Counting starts where the slide commits, so crossing the
                // dead zone never jumps the level.
                phase = .sliding(edge: edge, last: edge.isVertical ? position.y : position.x)
                carry = 0
                stepsSinceTick = 0
                return output(for: edge)
            }
            phase = .pending(edges: inside, startX: startX, startY: startY)
            return inside.count == 1 ? output(for: inside[0]) : .pendingCorner

        case let .sliding(edge, last):
            let target = config.action(for: edge).target
            let travel = TrackpadEdgeSliderSupport.stepTravel(for: target) / config.sensitivity
            let now = edge.isVertical ? position.y : position.x
            // Only the edge adjusts. A finger that drifts inward pauses the
            // slide, and coming back goes on from there without a jump.
            guard TrackpadEdgeSliderSupport.isStillInside(edge, x: position.x, y: position.y, zone: config.zone) else {
                phase = .sliding(edge: edge, last: now)
                carry = 0
                return output(for: edge)
            }
            carry += now - last
            phase = .sliding(edge: edge, last: now)
            let whole = Int((carry / travel).rounded(.towardZero))
            carry -= Float(whole) * travel
            let limit = TrackpadEdgeSliderSupport.maxStepsPerFrame
            let raised = max(-limit, min(limit, whole))
            stepsSinceTick += abs(raised)
            // Each seek step is a whole key press, so each one ticks.
            let perNotch = target == .seek ? 1 : TrackpadEdgeSliderSupport.fineStepsPerNotch
            let notches = stepsSinceTick / perNotch
            stepsSinceTick %= perNotch
            return output(for: edge, steps: config.reversed ? -raised : raised,
                          haptic: config.haptics && notches > 0)
        }
    }

    private func output(for edge: TrackpadEdge, steps: Int = 0, haptic: Bool = false) -> TrackpadEdgeSliderOutput {
        TrackpadEdgeSliderOutput(target: config.action(for: edge).target,
                                 steps: steps,
                                 haptic: haptic,
                                 holdsPointer: true)
    }

    private mutating func block() {
        phase = .blocked
        carry = 0
        stepsSinceTick = 0
    }
}
