// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum NotchTrackpadSwipeTests {
    private typealias Support = NotchTrackpadSwipeSupport
    private static let began: Int64 = 1, changed: Int64 = 2, ended: Int64 = 4, cancelled: Int64 = 8
    private static let down = 0.4, up = -0.4

    static func run(_ suite: TestSuite) {
        let domain = "NotchTrackpadSwipeTests-\(UUID().uuidString)"
        if let defaults = UserDefaults(suiteName: domain) {
            defaults.set(true, forKey: AppFeature.notch.availabilityKey)
            defaults.set(true, forKey: DefaultsKey.notchEnabled)
            defaults.set(false, forKey: AppFeature.notchGestures.availabilityKey)
            defaults.set(false, forKey: DefaultsKey.notchGesturesEnabled)
            defaults.set(true, forKey: DefaultsKey.notchTrackpadSwipeEnabled)
            let alone = Support.isEnabled(in: defaults)
            defaults.set(false, forKey: DefaultsKey.notchEnabled)
            let islandOff = Support.isEnabled(in: defaults)
            defaults.removePersistentDomain(forName: domain)
            suite.expect(alone && !islandOff,
                         "the trackpad swipe works without the scroll gestures, but not without the island")
        }
        var time: TimeInterval = 100
        func clock() -> TimeInterval { time += 0.01; return time }
        suite.expect(Support.isVerticalSwipe(hidType: 23, motion: 2)
               && !Support.isVerticalSwipe(hidType: 23, motion: 1)
               && !Support.isVerticalSwipe(hidType: 23, motion: 3)
               && !Support.isVerticalSwipe(hidType: 23, motion: 8)
               && !Support.isVerticalSwipe(hidType: 6, motion: 2),
               "only vertical system swipes reach the island; Spaces, pinches and edge swipes stay with macOS")

        var swipe = Support()
        var decisions = [
            swipe.handleSwipe(phase: began, progress: 0, velocityY: 0, islandOpen: false, now: clock()),
            swipe.handleSwipe(phase: changed, progress: down, velocityY: 0, islandOpen: false, now: clock()),
            swipe.handleSwipe(phase: changed, progress: down * 2, velocityY: 0, islandOpen: true, now: clock()),
            swipe.handleSwipe(phase: ended, progress: down * 2, velocityY: 300, islandOpen: true, now: clock())
        ]
        suite.expect(decisions.map(\.action) == [nil, .open, nil, nil] && decisions.allSatisfy(\.passes),
               "a swipe down opens the closed island once, and macOS still sees the swipe")

        decisions = [
            swipe.handleSwipe(phase: began, progress: 0, velocityY: 0, islandOpen: false, now: clock()),
            swipe.handleSwipe(phase: changed, progress: up, velocityY: 0, islandOpen: false, now: clock()),
            swipe.handleSwipe(phase: ended, progress: up, velocityY: -300, islandOpen: false, now: clock())
        ]
        suite.expect(decisions.allSatisfy { $0 == .pass },
               "with the island closed, the swipe up is left to Mission Control")

        let openBegan = swipe.handleSwipe(phase: began, progress: 0, velocityY: 0, islandOpen: true, now: clock())
        let companionDuring = swipe.passesCompanionGesture(now: clock())
        let close = swipe.handleSwipe(phase: changed, progress: up, velocityY: 0, islandOpen: true, now: clock())
        // The island is already closing; the rest of the swipe must still stay away from the Dock.
        let rest = swipe.handleSwipe(phase: ended, progress: up, velocityY: -300, islandOpen: false, now: clock())
        suite.expect(!openBegan.passes && !companionDuring && close == .init(passes: false, action: .close)
               && rest == .init(passes: false, action: nil) && swipe.passesCompanionGesture(now: clock()),
               "with the island open, the swipe up closes it and never reaches Mission Control")

        decisions = [
            swipe.handleSwipe(phase: began, progress: 0, velocityY: 0, islandOpen: true, now: clock()),
            swipe.handleSwipe(phase: changed, progress: down, velocityY: 0, islandOpen: true, now: clock()),
            swipe.handleSwipe(phase: cancelled, progress: 0, velocityY: 0, islandOpen: true, now: clock())
        ]
        suite.expect(decisions.allSatisfy { !$0.passes && $0.action == nil } && swipe.passesCompanionGesture(now: clock()),
               "a swipe down on the open island does nothing, and a cancelled swipe releases the companion events")

        decisions = [
            swipe.handleSwipe(phase: began, progress: 0, velocityY: 0, islandOpen: false, now: clock()),
            swipe.handleSwipe(phase: ended, progress: 0, velocityY: 500, islandOpen: false, now: clock())
        ]
        suite.expect(decisions.map(\.action) == [nil, .open],
               "a quick flick that ends without movement is judged by its velocity")

        decisions = [
            swipe.handleSwipe(phase: began, progress: 0, velocityY: 0, islandOpen: false, islandUsable: false, now: clock()),
            swipe.handleSwipe(phase: changed, progress: down, velocityY: 0, islandOpen: false, islandUsable: false, now: clock()),
            // Mission Control is gone by now and the island usable again; the swipe stays macOS's.
            swipe.handleSwipe(phase: changed, progress: down * 2, velocityY: 0, islandOpen: false, now: clock()),
            swipe.handleSwipe(phase: ended, progress: down * 2, velocityY: 300, islandOpen: false, now: clock())
        ]
        suite.expect(decisions.allSatisfy { $0 == .pass } && swipe.passesCompanionGesture(now: clock()),
               "the swipe down that leaves Mission Control does not also open the island")
        let afterMissionControl = [
            swipe.handleSwipe(phase: began, progress: 0, velocityY: 0, islandOpen: false, now: clock()),
            swipe.handleSwipe(phase: changed, progress: down, velocityY: 0, islandOpen: false, now: clock())
        ]
        suite.expect(afterMissionControl.map(\.action) == [nil, .open],
               "the next swipe down on the desktop opens the island again")

        var late = Support()
        let unseenStart = [
            late.handleSwipe(phase: changed, progress: up, velocityY: 0, islandOpen: true, now: clock()),
            late.handleSwipe(phase: ended, progress: up, velocityY: -300, islandOpen: true, now: clock())
        ]
        suite.expect(unseenStart.allSatisfy { $0 == .pass },
               "a swipe whose start the island missed already reached the Dock and passes whole")

        var lost = Support()
        _ = lost.handleSwipe(phase: began, progress: 0, velocityY: 0, islandOpen: true, now: clock())
        let heldDuring = lost.passesCompanionGesture(now: clock())
        time += 5
        suite.expect(!heldDuring && lost.passesCompanionGesture(now: clock()),
               "a swipe that lost its end stops holding other gestures back once it goes stale")

        var resting = Support()
        _ = resting.handleSwipe(phase: began, progress: 0, velocityY: 0, islandOpen: true, now: clock())
        time += 5
        let afterRest = [
            resting.handleSwipe(phase: changed, progress: up, velocityY: 0, islandOpen: true, now: clock()),
            resting.handleSwipe(phase: ended, progress: up, velocityY: -300, islandOpen: false, now: clock())
        ]
        suite.expect(afterRest == [.init(passes: false, action: .close), .init(passes: false, action: nil)],
               "a finger resting mid-swipe does not split the swipe between the island and the Dock")

        var orphan = Support()
        let first = orphan.handleSwipe(phase: changed, progress: down, velocityY: 0, islandOpen: false, now: clock())
        time += 5
        let second = orphan.handleSwipe(phase: changed, progress: down, velocityY: 0, islandOpen: false, now: clock())
        suite.expect(first.action == .open && second.action == .open,
               "a swipe that lost its end does not stop the next one from opening the island")
    }
}
