// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum NotchTrackpadSwipeTests {
    private typealias Support = NotchTrackpadSwipeSupport
    private static let began: Int64 = 1, changed: Int64 = 2, ended: Int64 = 4, cancelled: Int64 = 8
    private static let down = 0.4, up = -0.4

    static func run(_ suite: TestSuite) {
        suite.expect(Support.isVerticalSwipe(hidType: 23, motion: 2)
               && !Support.isVerticalSwipe(hidType: 23, motion: 1)
               && !Support.isVerticalSwipe(hidType: 6, motion: 2),
               "only vertical system swipes reach the island; sideways swipes keep switching Spaces")

        var swipe = Support()
        var decisions = [
            swipe.handleSwipe(phase: began, progress: 0, velocityY: 0, islandOpen: false),
            swipe.handleSwipe(phase: changed, progress: down, velocityY: 0, islandOpen: false),
            swipe.handleSwipe(phase: changed, progress: down * 2, velocityY: 0, islandOpen: true),
            swipe.handleSwipe(phase: ended, progress: down * 2, velocityY: 300, islandOpen: true)
        ]
        suite.expect(decisions.map(\.action) == [nil, .open, nil, nil] && decisions.allSatisfy(\.passes),
               "a swipe down opens the closed island once, and macOS still sees the swipe")

        decisions = [
            swipe.handleSwipe(phase: began, progress: 0, velocityY: 0, islandOpen: false),
            swipe.handleSwipe(phase: changed, progress: up, velocityY: 0, islandOpen: false),
            swipe.handleSwipe(phase: ended, progress: up, velocityY: -300, islandOpen: false)
        ]
        suite.expect(decisions.allSatisfy { $0 == .pass },
               "with the island closed, the swipe up is left to Mission Control")

        let openBegan = swipe.handleSwipe(phase: began, progress: 0, velocityY: 0, islandOpen: true)
        let companionDuring = swipe.passesCompanionGesture()
        let close = swipe.handleSwipe(phase: changed, progress: up, velocityY: 0, islandOpen: true)
        // The island is already closing; the rest of the swipe must still stay away from the Dock.
        let rest = swipe.handleSwipe(phase: ended, progress: up, velocityY: -300, islandOpen: false)
        suite.expect(!openBegan.passes && !companionDuring && close == .init(passes: false, action: .close)
               && rest == .init(passes: false, action: nil) && swipe.passesCompanionGesture(),
               "with the island open, the swipe up closes it and never reaches Mission Control")

        decisions = [
            swipe.handleSwipe(phase: began, progress: 0, velocityY: 0, islandOpen: true),
            swipe.handleSwipe(phase: changed, progress: down, velocityY: 0, islandOpen: true),
            swipe.handleSwipe(phase: cancelled, progress: 0, velocityY: 0, islandOpen: true)
        ]
        suite.expect(decisions.allSatisfy { !$0.passes && $0.action == nil } && swipe.passesCompanionGesture(),
               "a swipe down on the open island does nothing, and a cancelled swipe releases the companion events")

        decisions = [
            swipe.handleSwipe(phase: began, progress: 0, velocityY: 0, islandOpen: false),
            swipe.handleSwipe(phase: ended, progress: 0, velocityY: 500, islandOpen: false)
        ]
        suite.expect(decisions.map(\.action) == [nil, .open],
               "a quick flick that ends without movement is judged by its velocity")

        var late = Support()
        let unseenStart = late.handleSwipe(phase: changed, progress: up, velocityY: 0, islandOpen: true)
        suite.expect(unseenStart == .init(passes: false, action: .close),
               "a swipe already under way when the tap arrives is judged by the state it finds")
    }
}
