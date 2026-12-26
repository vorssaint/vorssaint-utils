// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The trackpad swipe that opens the App Switcher: when contact frames become a
/// swipe, how far it moves, and when macOS already owns the fingers.
enum SwitcherSwipeTests {
    /// One finger count and position, 10 ms after the one before it.
    private struct Pad {
        var tracker = SwitcherSwipeTracker()
        var fingers = 3
        var mayBegin = true
        var sinceKeyDown: TimeInterval = 60
        var now: TimeInterval = 0

        mutating func frame(_ count: Int, _ x: Float = 0.5, _ y: Float = 0.5, after: TimeInterval = 0.01,
                            readable: Bool = true) -> SwitcherSwipeEvent? {
            now += after
            return tracker.update(count: count, center: readable ? (x, y) : nil, fingers: fingers, now: now,
                                  mayBegin: mayBegin, secondsSinceLastKeyDown: sinceKeyDown)
        }

        /// Events of a touch, in order.
        mutating func play(_ frames: [(Int, Float, Float)]) -> [SwitcherSwipeEvent] {
            frames.compactMap { frame($0.0, $0.1, $0.2) }
        }
    }

    static func run(_ suite: TestSuite) {
        checkOpening(suite)
        checkSteps(suite)
        checkLifting(suite)
        checkSystemUse(suite)
        checkPreference(suite)
    }

    private static func checkOpening(_ suite: TestSuite) {
        for fingers in [3, 4] {
            var pad = Pad(fingers: fingers)
            suite.expect(pad.play([(1, 0.1, 0.5), (2, 0.3, 0.5), (fingers, 0.4, 0.5), (fingers, 0.42, 0.5)]) .isEmpty,
                         "fingers landing one by one are not movement")
            suite.expect(pad.frame(fingers, 0.44) == .began(fingers: fingers, reversed: false),
                         "\(fingers) fingers moving right open the switcher")
            var left = Pad(fingers: fingers)
            suite.expect(left.play([(fingers, 0.6, 0.5), (fingers, 0.55, 0.51), (0, 0, 0)])
                            == [.began(fingers: fingers, reversed: true), .ended],
                         "\(fingers) fingers moving left open it backward")
        }
        var wrong = Pad()
        suite.expect(wrong.play([(2, 0.2, 0.5), (2, 0.6, 0.5), (0, 0, 0)]).isEmpty, "a two-finger scroll is left alone")
        suite.expect(wrong.play([(3, 0.4, 0.5), (4, 0.4, 0.5), (4, 0.6, 0.5), (3, 0.4, 0.5), (3, 0.7, 0.5), (0, 0, 0)]).isEmpty,
                     "a touch that had an extra finger never turns into a three-finger swipe")
        suite.expect(wrong.play([(3, 0.4, 0.5), (3, 0.5, 0.5)]) == [.began(fingers: 3, reversed: false)],
                     "an empty pad clears the way for the next swipe")

        var vertical = Pad()
        suite.expect(vertical.play([(3, 0.5, 0.3), (3, 0.51, 0.4), (3, 0.9, 0.4), (0, 0, 0)]).isEmpty,
                     "a swipe up or down belongs to macOS for the whole touch")
        var tap = Pad()
        let still = MiddleClickSupport.tapMovementLimit
        suite.expect(tap.play([(3, 0.5, 0.5), (3, 0.5 + still, 0.5), (0, 0, 0)]).isEmpty
                     && SwitcherSwipeTracker.startTravel > still,
                     "movement a three-finger tap allows never opens the switcher")

        var typing = Pad()
        typing.sinceKeyDown = 0.1
        suite.expect(typing.play([(3, 0.4, 0.5), (3, 0.6, 0.5)]).isEmpty, "a palm while typing does not open the switcher")
        typing.sinceKeyDown = 60
        suite.expect(typing.frame(3, 0.8) == nil, "and stays ignored until the pad is empty")
        var pressed = Pad()
        _ = pressed.frame(3, 0.4)
        pressed.tracker.noteButtonPress()
        suite.expect(pressed.frame(3, 0.6) == nil, "a pressed trackpad is a click or a drag")
        var busy = Pad()
        busy.mayBegin = false
        suite.expect(busy.play([(3, 0.4, 0.5), (3, 0.6, 0.5)]).isEmpty, "a second trackpad waits for the first")
        var unreadable = Pad()
        _ = unreadable.frame(3, 0.2)
        suite.expect(unreadable.frame(3, readable: false) == nil && unreadable.frame(3, 0.8) == nil,
                     "travel is not measured across a frame without positions")
    }

    private static func checkSteps(_ suite: TestSuite) {
        let first = SwitcherSwipeTracker.firstStepTravel
        let step = SwitcherSwipeTracker.stepTravel
        func opened() -> Pad {
            var pad = Pad()
            _ = pad.play([(3, 0.2, 0.5), (3, 0.25, 0.5)])
            return pad
        }
        var pad = opened()
        suite.expect(pad.frame(3, 0.25 + first - 0.005) == nil, "a flick that ends early moves by one window only")
        suite.expect(pad.frame(3, 0.25 + first + 0.001) == .moved(1), "moving on steps to the next window")
        suite.expect(pad.frame(3, 0.25 + first + step + 0.002) == .moved(1), "later steps need less travel")
        suite.expect(pad.frame(3, 0.25 + first - 0.001) == .moved(-1), "moving back steps back")
        var fast = opened()
        suite.expect(fast.frame(3, 0.25 + first + 2 * step + 0.002) == .moved(3), "a fast move keeps every step it crossed")

        let row = SwitcherSwipeTracker.rowTravel
        var down = opened()
        suite.expect(down.frame(3, 0.25, 0.5 - row + 0.01) == nil, "a small move down keeps the row")
        suite.expect(down.frame(3, 0.25, 0.5 - row - 0.001) == .movedRows(1), "moving down goes to the next row")
        suite.expect(down.frame(3, 0.25, 0.501) == .movedRows(-1), "moving up goes back")
        suite.expect(down.frame(3, 0.25 + step + 0.001, 0.501) == .moved(1), "sideways moves continue inside the row")
        var deep = opened()
        suite.expect(deep.frame(3, 0.25, 0.5 - 2 * row - 0.002) == .movedRows(2), "a long move down crosses two rows")
        var slanted = opened()
        var slantedEvents: [SwitcherSwipeEvent] = []
        for index in 1...12 {
            if let event = slanted.frame(3, 0.25 + Float(index) * 0.05, 0.5 - Float(index) * 0.03) { slantedEvents.append(event) }
        }
        suite.expect(slantedEvents.count >= 10 && slantedEvents.allSatisfy { if case .moved = $0 { true } else { false } },
                     "a long sideways move that drifts down never changes the row")

        var drift = opened()
        _ = drift.frame(2, 0.6)
        suite.expect(drift.frame(3, 0.7) == nil && drift.frame(3, 0.71) == nil,
                     "the jump when a finger lifts and lands again is not movement")
        _ = drift.frame(4, 0.2)
        suite.expect(drift.frame(3, 0.9) == nil && drift.tracker.isSwiping, "an extra finger pauses the swipe without ending it")
        suite.expect(drift.frame(3, readable: false) == nil && drift.tracker.isSwiping, "so does a frame without positions")
        drift.tracker.noteButtonPress()
        suite.expect(drift.tracker.isSwiping, "pressing down does not end an open swipe")
    }

    private static func checkLifting(_ suite: TestSuite) {
        func opened() -> Pad {
            var pad = Pad()
            _ = pad.play([(3, 0.2, 0.5), (3, 0.25, 0.5)])
            return pad
        }
        var lifted = opened()
        suite.expect(lifted.play([(2, 0.4, 0.5), (1, 0.6, 0.5), (0, 0, 0)]) == [.ended],
                     "fingers leaving one after another end the swipe once, without stepping")
        var resting = opened()
        suite.expect(resting.frame(2, 0.3) == nil, "one finger leaving may still come back")
        suite.expect(resting.frame(2, 0.3, after: SwitcherSwipeTracker.liftGrace) == .ended,
                     "two fingers left resting on the pad do not hold the switcher open")
        suite.expect(resting.play([(3, 0.3, 0.5), (3, 0.7, 0.5)]).isEmpty, "the same touch cannot open the switcher again")
        suite.expect(resting.frame(0) == nil && resting.play([(3, 0.3, 0.5), (3, 0.4, 0.5)]).count == 1, "a new touch can")
    }

    private static func checkSystemUse(_ suite: TestSuite) {
        let three = "TrackpadThreeFingerHorizSwipeGesture"
        let four = "TrackpadFourFingerHorizSwipeGesture"
        let drag = "TrackpadThreeFingerDrag"
        func use(_ fingers: Int, _ settings: [String: Int]) -> SwitcherSwipeSystemUse? {
            SwitcherSwipeSystemUse.detect(fingers: fingers) { settings[$0] ?? 0 }
        }
        suite.expect(use(3, [:]) == nil && use(4, [:]) == nil, "both finger counts are free when macOS uses neither")
        suite.expect(use(3, [four: 2]) == nil && use(4, [four: 2]) == .fullScreenApps,
                     "full-screen apps on four fingers leave three free")
        suite.expect(use(3, [three: 2, four: 2]) == .fullScreenApps && use(4, [three: 2, four: 2]) == .fullScreenApps,
                     "full-screen apps on three fingers can hold both")
        suite.expect(use(3, [three: 1]) == .pages && use(4, [three: 1]) == nil, "swiping between pages takes three fingers")
        suite.expect(use(3, [drag: 1]) == .threeFingerDrag && use(4, [drag: 1]) == nil, "three-finger drag takes three fingers")
        suite.expect(use(3, ["TrackpadThreeFingerVertSwipeGesture": 2]) == nil,
                     "Mission Control moves up and down, so it does not block a sideways swipe")

        for language in AppLanguage.allCases {
            let strings = FeatureStrings.switcherSwipe(language)
            let notes = [strings.note(for: .fullScreenApps, fingers: 3), strings.note(for: .fullScreenApps, fingers: 4),
                         strings.note(for: .pages, fingers: 3), strings.note(for: .threeFingerDrag, fingers: 3)]
            suite.expect(Set(notes).count == notes.count, "each macOS gesture has its own instructions in \(language.rawValue)")
        }
    }

    private static func checkPreference(_ suite: TestSuite) {
        let key = DefaultsKey.switcherSwipeFingers
        suite.expect(Defaults.registeredDefaults[key] as? Int == 0 && SettingsBackupSupport.exportKeys().contains(key),
                     "the swipe is off by default and its choice travels in backups")
        suite.expect([-1, 0, 1, 2, 3, 4, 5].map(Defaults.sanitizedSwitcherSwipeFingers) == [0, 0, 0, 0, 3, 4, 0],
                     "only three or four fingers turn the swipe on")
    }
}
