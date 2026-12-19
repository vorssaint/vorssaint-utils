// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// Pure state machine and geometry checks for moving a native macOS
/// full-screen window to another display. Native full-screen windows live in
/// their own Space and reject direct Accessibility frame writes, so the move
/// exits full screen, relocates the window onto the destination display once
/// the Space teardown settles, and enters full screen again there.
struct WindowFullScreenDisplayMoveState: Equatable {
    enum Phase: Equatable {
        case exitingFullScreen(elapsed: TimeInterval)
        case settlingAfterExit(elapsed: TimeInterval)
        case movingToDestination(elapsed: TimeInterval, applyAttempts: Int)
        case settlingBeforeFullScreen(elapsed: TimeInterval)
        case enteringFullScreen(elapsed: TimeInterval, enterAttempts: Int)
    }

    struct Observation: Equatable {
        let isFullScreen: Bool
        /// Whether WindowServer still places the window on a native
        /// full-screen Space. Nil when Space topology is unavailable.
        let isOnFullScreenSpace: Bool?
        let canSetPosition: Bool
        let currentAppKitFrame: CGRect?
        let destinationFrame: CGRect?
        let allScreenFrames: [CGRect]
    }

    enum Step: Equatable {
        case wait
        case applyDestinationFrame
        case requestEnterFullScreen
        case completed
        case failed
    }

    static let pollInterval: TimeInterval = 0.05
    static let exitTimeout: TimeInterval = 3.0
    static let postExitSettleDelay: TimeInterval = 0.15
    static let moveTimeout: TimeInterval = 1.2
    static let moveRetryInterval: TimeInterval = 0.2
    static let maxMoveApplyAttempts = 4
    static let preEnterSettleDelay: TimeInterval = 0.1
    static let enterTimeout: TimeInterval = 2.0
    static let enterRetryInterval: TimeInterval = 0.25
    static let maxEnterAttempts = 4

    var phase: Phase = .exitingFullScreen(elapsed: 0)
    let sourceDisplayID: CGDirectDisplayID
    var destinationDisplayID: CGDirectDisplayID

    mutating func advance(by delta: TimeInterval, observation: Observation) -> Step {
        let stepDelta = max(0, delta)
        switch phase {
        case .exitingFullScreen(let elapsed):
            if !observation.isFullScreen,
               observation.isOnFullScreenSpace != true,
               observation.canSetPosition,
               observation.currentAppKitFrame != nil {
                phase = .settlingAfterExit(elapsed: 0)
                return .wait
            }
            let nextElapsed = elapsed + stepDelta
            guard nextElapsed < Self.exitTimeout else { return .failed }
            phase = .exitingFullScreen(elapsed: nextElapsed)
            return .wait

        case .settlingAfterExit(let elapsed):
            let nextElapsed = elapsed + stepDelta
            guard nextElapsed >= Self.postExitSettleDelay else {
                phase = .settlingAfterExit(elapsed: nextElapsed)
                return .wait
            }
            if destinationDisplayID == sourceDisplayID {
                phase = .enteringFullScreen(elapsed: 0, enterAttempts: 1)
                return .requestEnterFullScreen
            }
            guard observation.destinationFrame != nil else { return .failed }
            phase = .movingToDestination(elapsed: 0, applyAttempts: 1)
            return .applyDestinationFrame

        case .movingToDestination(let elapsed, let applyAttempts):
            guard let destinationFrame = observation.destinationFrame else { return .failed }
            if let currentFrame = observation.currentAppKitFrame,
               Self.isFrame(currentFrame,
                            onDestination: destinationFrame,
                            allScreens: observation.allScreenFrames) {
                phase = .settlingBeforeFullScreen(elapsed: 0)
                return .wait
            }
            let nextElapsed = elapsed + stepDelta
            guard nextElapsed < Self.moveTimeout else { return .failed }
            if applyAttempts == 0
                || (applyAttempts < Self.maxMoveApplyAttempts
                    && nextElapsed >= TimeInterval(applyAttempts) * Self.moveRetryInterval) {
                phase = .movingToDestination(elapsed: nextElapsed, applyAttempts: applyAttempts + 1)
                return .applyDestinationFrame
            }
            phase = .movingToDestination(elapsed: nextElapsed, applyAttempts: applyAttempts)
            return .wait

        case .settlingBeforeFullScreen(let elapsed):
            guard let destinationFrame = observation.destinationFrame else { return .failed }
            if let currentFrame = observation.currentAppKitFrame,
               !Self.isFrame(currentFrame,
                             onDestination: destinationFrame,
                             allScreens: observation.allScreenFrames) {
                return .failed
            }
            let nextElapsed = elapsed + stepDelta
            guard nextElapsed >= Self.preEnterSettleDelay else {
                phase = .settlingBeforeFullScreen(elapsed: nextElapsed)
                return .wait
            }
            phase = .enteringFullScreen(elapsed: 0, enterAttempts: 1)
            return .requestEnterFullScreen

        case .enteringFullScreen(let elapsed, let enterAttempts):
            if observation.isFullScreen || observation.isOnFullScreenSpace == true {
                return .completed
            }
            let nextElapsed = elapsed + stepDelta
            guard nextElapsed < Self.enterTimeout else { return .failed }
            if enterAttempts < Self.maxEnterAttempts,
               nextElapsed >= TimeInterval(enterAttempts) * Self.enterRetryInterval {
                phase = .enteringFullScreen(elapsed: nextElapsed, enterAttempts: enterAttempts + 1)
                return .requestEnterFullScreen
            }
            phase = .enteringFullScreen(elapsed: nextElapsed, enterAttempts: enterAttempts)
            return .wait
        }
    }

    /// Updates the destination display while a transfer is still before
    /// re-entering full screen, so rapid Next/Previous display presses on a
    /// three-or-more-monitor setup can step straight to the final monitor.
    mutating func retarget(to newDestinationDisplayID: CGDirectDisplayID) -> Bool {
        switch phase {
        case .exitingFullScreen, .settlingAfterExit:
            destinationDisplayID = newDestinationDisplayID
            return true
        case .movingToDestination, .settlingBeforeFullScreen:
            destinationDisplayID = newDestinationDisplayID
            phase = .movingToDestination(elapsed: 0, applyAttempts: 0)
            return true
        case .enteringFullScreen:
            return false
        }
    }

    /// True when more than half of `frame` lies inside `destinationFrame` and
    /// no other display holds an equal or larger share, matching how macOS
    /// chooses which display hosts a new full-screen Space.
    static func isFrame(_ frame: CGRect,
                        onDestination destinationFrame: CGRect,
                        allScreens: [CGRect]) -> Bool {
        let frameArea = area(frame)
        guard frameArea > 0 else { return false }
        let destinationOverlap = area(frame.intersection(destinationFrame))
        guard destinationOverlap > frameArea * 0.5 else { return false }
        for screen in allScreens where screen != destinationFrame {
            if area(frame.intersection(screen)) >= destinationOverlap {
                return false
            }
        }
        return true
    }

    private static func area(_ rect: CGRect) -> CGFloat {
        guard !rect.isNull, !rect.isEmpty else { return 0 }
        return rect.width * rect.height
    }
}
