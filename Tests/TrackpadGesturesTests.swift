// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum TrackpadGesturesTests {
    static func run(_ suite: TestSuite) {
        // MARK: 2-finger support rules
        suite.expect(!TrackpadGestureKind.swipeLeft.isSupported(for: .two),
                     "2-finger swipe left is reserved by macOS")
        suite.expect(!TrackpadGestureKind.swipeRight.isSupported(for: .two),
                     "2-finger swipe right is reserved by macOS")
        suite.expect(!TrackpadGestureKind.swipeUp.isSupported(for: .two),
                     "2-finger swipe up is reserved by macOS")
        suite.expect(!TrackpadGestureKind.swipeDown.isSupported(for: .two),
                     "2-finger swipe down is reserved by macOS")
        suite.expect(!TrackpadGestureKind.pinchIn.isSupported(for: .two),
                     "2-finger pinch in is reserved by macOS")
        suite.expect(!TrackpadGestureKind.pinchOut.isSupported(for: .two),
                     "2-finger pinch out is reserved by macOS")
        suite.expect(TrackpadGestureKind.singleTap.isSupported(for: .two),
                     "2-finger single tap is supported")
        suite.expect(TrackpadGestureKind.doubleTap.isSupported(for: .two),
                     "2-finger double tap is supported")
        suite.expect(TrackpadGestureKind.longTap.isSupported(for: .two),
                     "2-finger long tap is supported")
        for kind in TrackpadGestureKind.allCases {
            suite.expect(kind.isSupported(for: .three), "3-finger \(kind) is supported")
            suite.expect(kind.isSupported(for: .four), "4-finger \(kind) is supported")
        }

        // MARK: Default config & persistence round-trip
        var config = TrackpadGestureConfig.defaultConfig
        suite.expect(config.isEnabled(.three), "3-finger gestures enabled by default in config")
        suite.expect(!config.isEnabled(.two), "2-finger gestures off by default in config")
        suite.expect(!config.isEnabled(.four), "4-finger gestures off by default in config")
        suite.expect(config.action(for: .three, kind: .swipeLeft) == .nextApp,
                     "3-finger swipe left defaults to next app")
        suite.expect(config.action(for: .three, kind: .swipeRight) == .previousApp,
                     "3-finger swipe right defaults to previous app")

        config.setEnabled(true, for: .two)
        config.setAction(.commandBar, for: .two, kind: .swipeLeft) // must be ignored
        suite.expect(config.action(for: .two, kind: .swipeLeft) == .none,
                     "unsupported 2-finger swipe cannot be bound")
        config.setAction(.playPause, for: .two, kind: .longTap)
        let encoded = config.encode()
        let decoded = TrackpadGestureConfig.decode(encoded)
        suite.expect(decoded == config, "config encodes and decodes losslessly")

        // MARK: 3-finger swipe left / right
        var rec = TrackpadGesturesSupport.Recognizer(config: .defaultConfig)
        _ = rec.processFrame(fingerCount: 3, center: (0.5, 0.5), spread: 0.12, now: 1.0, secondsSinceLastKeyDown: 1.0)
        let swipeLeft = rec.processFrame(fingerCount: 3, center: (0.38, 0.5), spread: 0.12, now: 1.05, secondsSinceLastKeyDown: 1.0)
        suite.expect(swipeLeft.fired == .init(fingers: .three, kind: .swipeLeft, action: .nextApp),
                     "3-finger swipe left fires nextApp")
        // Continued motion in the same touch does not fire twice.
        let repeatLeft = rec.processFrame(fingerCount: 3, center: (0.20, 0.5), spread: 0.12, now: 1.10, secondsSinceLastKeyDown: 1.0)
        suite.expect(repeatLeft.fired == nil, "swipe fires at most once per touch")
        _ = rec.processFrame(fingerCount: 0, center: nil, spread: nil, now: 1.15, secondsSinceLastKeyDown: 1.0)

        // Swipe right
        _ = rec.processFrame(fingerCount: 3, center: (0.4, 0.5), spread: 0.12, now: 2.0, secondsSinceLastKeyDown: 1.0)
        let swipeRight = rec.processFrame(fingerCount: 3, center: (0.53, 0.5), spread: 0.12, now: 2.05, secondsSinceLastKeyDown: 1.0)
        suite.expect(swipeRight.fired == .init(fingers: .three, kind: .swipeRight, action: .previousApp),
                     "3-finger swipe right fires previousApp")
        _ = rec.processFrame(fingerCount: 0, center: nil, spread: nil, now: 2.1, secondsSinceLastKeyDown: 1.0)

        // Palm rejection suppresses swipe immediately after typing
        _ = rec.processFrame(fingerCount: 3, center: (0.5, 0.5), spread: 0.12, now: 3.0, secondsSinceLastKeyDown: 0.05)
        let palmSuppressed = rec.processFrame(fingerCount: 3, center: (0.35, 0.5), spread: 0.12, now: 3.05, secondsSinceLastKeyDown: 0.05)
        suite.expect(palmSuppressed.fired == nil, "palm rejection suppresses swipe right after typing")
        _ = rec.processFrame(fingerCount: 0, center: nil, spread: nil, now: 3.1, secondsSinceLastKeyDown: 0.1)

        // MARK: 3-finger pinch in / pinch out
        var pinchConfig = TrackpadGestureConfig.defaultConfig
        pinchConfig.setAction(.minimizeWindow, for: .three, kind: .pinchIn)
        pinchConfig.setAction(.toggleFullscreen, for: .three, kind: .pinchOut)
        rec.updateConfig(pinchConfig)

        _ = rec.processFrame(fingerCount: 3, center: (0.5, 0.5), spread: 0.18, now: 4.0, secondsSinceLastKeyDown: 1.0)
        let pinchIn = rec.processFrame(fingerCount: 3, center: (0.5, 0.5), spread: 0.11, now: 4.08, secondsSinceLastKeyDown: 1.0)
        suite.expect(pinchIn.fired == .init(fingers: .three, kind: .pinchIn, action: .minimizeWindow),
                     "3-finger pinch in fires minimizeWindow")
        _ = rec.processFrame(fingerCount: 0, center: nil, spread: nil, now: 4.15, secondsSinceLastKeyDown: 1.0)

        _ = rec.processFrame(fingerCount: 3, center: (0.5, 0.5), spread: 0.10, now: 5.0, secondsSinceLastKeyDown: 1.0)
        let pinchOut = rec.processFrame(fingerCount: 3, center: (0.5, 0.5), spread: 0.18, now: 5.08, secondsSinceLastKeyDown: 1.0)
        suite.expect(pinchOut.fired == .init(fingers: .three, kind: .pinchOut, action: .toggleFullscreen),
                     "3-finger pinch out fires toggleFullscreen")
        _ = rec.processFrame(fingerCount: 0, center: nil, spread: nil, now: 5.15, secondsSinceLastKeyDown: 1.0)

        // MARK: 2-finger tap, double tap, long tap (swipes never fire for 2 fingers)
        var twoConfig = TrackpadGestureConfig(enabledFingerCounts: [.two], bindings: [:], sensitivity: .medium)
        twoConfig.setAction(.playPause, for: .two, kind: .singleTap)
        twoConfig.setAction(.muteAudio, for: .two, kind: .doubleTap)
        twoConfig.setAction(.commandBar, for: .two, kind: .longTap)
        rec.updateConfig(twoConfig)

        // Double tap fires immediately on second tap
        _ = rec.processFrame(fingerCount: 2, center: (0.5, 0.5), spread: 0.08, now: 6.0, secondsSinceLastKeyDown: 1.0)
        let firstLift = rec.processFrame(fingerCount: 0, center: nil, spread: nil, now: 6.08, secondsSinceLastKeyDown: 1.0)
        suite.expect(firstLift.fired == nil && firstLift.nextDeadline != nil,
                     "first tap waits for double-tap window when doubleTap is also bound")
        _ = rec.processFrame(fingerCount: 2, center: (0.5, 0.5), spread: 0.08, now: 6.18, secondsSinceLastKeyDown: 1.0)
        let secondLift = rec.processFrame(fingerCount: 0, center: nil, spread: nil, now: 6.24, secondsSinceLastKeyDown: 1.0)
        suite.expect(secondLift.fired == .init(fingers: .two, kind: .doubleTap, action: .muteAudio),
                     "second tap within window fires doubleTap")

        // Single tap fires once double-tap deadline expires
        _ = rec.processFrame(fingerCount: 2, center: (0.5, 0.5), spread: 0.08, now: 7.0, secondsSinceLastKeyDown: 1.0)
        let tapLift = rec.processFrame(fingerCount: 0, center: nil, spread: nil, now: 7.06, secondsSinceLastKeyDown: 1.0)
        let expired = rec.checkTimers(at: (tapLift.nextDeadline ?? 7.5) + 0.01, secondsSinceLastKeyDown: 1.0)
        suite.expect(expired.fired == .init(fingers: .two, kind: .singleTap, action: .playPause),
                     "singleTap fires after double-tap window expires")

        // Long tap fires via timer while holding still
        _ = rec.processFrame(fingerCount: 2, center: (0.5, 0.5), spread: 0.08, now: 8.0, secondsSinceLastKeyDown: 1.0)
        let longTick = rec.checkTimers(at: 8.50, secondsSinceLastKeyDown: 1.0)
        suite.expect(longTick.fired == .init(fingers: .two, kind: .longTap, action: .commandBar),
                     "2-finger long tap fires after hold duration")
        _ = rec.processFrame(fingerCount: 0, center: nil, spread: nil, now: 8.60, secondsSinceLastKeyDown: 1.0)

        // MARK: AppCycleSession walks A -> B -> C and steps back C -> B -> A
        var cycle = TrackpadGesturesSupport.AppCycleSession()
        let apps: [pid_t] = [100, 200, 300]
        suite.expect(cycle.step(direction: 1, currentMRU: apps, frontmostPID: 100, now: 10.0) == 200,
                     "first nextApp picks second most recent app")
        suite.expect(cycle.step(direction: 1, currentMRU: [200, 100, 300], frontmostPID: 200, now: 10.6) == 300,
                     "rapid second nextApp advances to third app instead of bouncing back")
        suite.expect(cycle.step(direction: -1, currentMRU: [300, 200, 100], frontmostPID: 300, now: 11.1) == 200,
                     "previousApp steps back cleanly")
        suite.expect(cycle.step(direction: 1, currentMRU: [200, 300, 100], frontmostPID: 200, now: 15.0) == 300,
                     "after timeout a fresh MRU snapshot is used")

        // MARK: Conflict detection
        let conflicts = TrackpadGesturesSupport.conflicts(
            for: .three,
            config: .defaultConfig,
            systemThreeFingerDrag: true,
            systemThreeFingerHorizSwipe: true,
            systemThreeFingerVertSwipe: false,
            systemFourFingerHorizSwipe: false,
            systemFourFingerVertSwipe: false,
            middleClickTapFingers: 3,
            radialMenuTapFingers: 0
        )
        suite.expect(conflicts.contains(.systemThreeFingerDrag), "detects 3-finger drag conflict")
        suite.expect(conflicts.contains(.systemThreeFingerSwipe), "detects 3-finger horizontal swipe conflict")
        suite.expect(!conflicts.contains(.middleClickTap(3)),
                     "no middle-click tap conflict when no 3-finger tap is bound")

        // MARK: Scroll suppression gate for 3/4-finger gestures
        var gate = TrackpadGesturesSupport.ScrollSuppressionGate()
        gate.noteContactFrame(fingerCount: 2, isEnabledMultiFinger: false, now: 1.0)
        suite.expect(!gate.shouldSwallowScroll(isTrackpadScroll: true, scrollPhase: 2, momentumPhase: 0, now: 1.01),
                     "normal 2-finger trackpad scroll passes through")
        gate.noteContactFrame(fingerCount: 3, isEnabledMultiFinger: true, now: 2.0)
        suite.expect(gate.shouldSwallowScroll(isTrackpadScroll: true, scrollPhase: 2, momentumPhase: 0, now: 2.02),
                     "trackpad scroll is swallowed while 3 fingers are active")
        suite.expect(!gate.shouldSwallowScroll(isTrackpadScroll: false, scrollPhase: 0, momentumPhase: 0, now: 2.02),
                     "physical mouse wheel is never swallowed")
        // After lifting 3 fingers, momentum scroll tail is still swallowed
        gate.noteContactFrame(fingerCount: 0, isEnabledMultiFinger: false, now: 2.10)
        suite.expect(gate.shouldSwallowScroll(isTrackpadScroll: true, scrollPhase: 0, momentumPhase: 2, now: 2.25),
                     "post-lift momentum scroll is swallowed during tail window")
        // A fresh 2-finger scroll (began phase) immediately ends the tail
        gate.noteContactFrame(fingerCount: 2, isEnabledMultiFinger: false, now: 2.30)
        suite.expect(!gate.shouldSwallowScroll(isTrackpadScroll: true, scrollPhase: 1, momentumPhase: 0, now: 2.31),
                     "fresh 2-finger scroll begins immediately without waiting for tail")

        // MARK: Continuous gestures (Switcher horizontal + split left/right vertical)
        var contConfig = TrackpadGestureConfig.defaultConfig
        contConfig.setContinuousConfig(
            TrackpadFingerContinuousConfig(
                horizontal: .switcher,
                verticalSplit: true,
                vertical: .none,
                verticalLeft: .brightness,
                verticalRight: .volume
            ),
            for: .three
        )
        let contDecoded = TrackpadGestureConfig.decode(contConfig.encode())
        suite.expect(contDecoded == contConfig, "continuous config round-trips through JSON")

        var contRec = TrackpadGesturesSupport.Recognizer(config: contConfig)
        // Quick flick right: must fire only .begin + .end (no accidental double Tab!)
        _ = contRec.processFrame(fingerCount: 3, center: (0.40, 0.50), spread: 0.12, now: 19.0, secondsSinceLastKeyDown: 1.0)
        let flickBegin = contRec.processFrame(fingerCount: 3, center: (0.46, 0.50), spread: 0.12, now: 19.03, secondsSinceLastKeyDown: 1.0)
        suite.expect(flickBegin.continuousEvents == [.begin(fingers: .three, action: .switcher, initialDirection: 1)],
                     "quick flick begins switcher")
        let flickContinue = contRec.processFrame(fingerCount: 3, center: (0.51, 0.50), spread: 0.12, now: 19.07, secondsSinceLastKeyDown: 1.0)
        suite.expect(flickContinue.continuousEvents.isEmpty,
                     "quick flick does not accidentally trigger a second Tab step")
        let flickLift = contRec.processFrame(fingerCount: 0, center: nil, spread: nil, now: 19.09, secondsSinceLastKeyDown: 1.0)
        suite.expect(flickLift.continuousEvents == [.end(fingers: .three, action: .switcher, commit: true)],
                     "quick flick commits single app switch on lift")

        // Sustained horizontal drag -> Switcher begin, step right, step left, commit cleanly on finger lift (3 -> 2 -> 1 -> 0)
        _ = contRec.processFrame(fingerCount: 3, center: (0.40, 0.50), spread: 0.12, now: 20.0, secondsSinceLastKeyDown: 1.0)
        let swBegin = contRec.processFrame(fingerCount: 3, center: (0.45, 0.50), spread: 0.12, now: 20.05, secondsSinceLastKeyDown: 1.0)
        suite.expect(swBegin.continuousEvents == [.begin(fingers: .three, action: .switcher, initialDirection: 1)],
                     "3-finger horizontal drag begins switcher session")
        let swStepR = contRec.processFrame(fingerCount: 3, center: (0.54, 0.50), spread: 0.12, now: 20.20, secondsSinceLastKeyDown: 1.0)
        suite.expect(swStepR.continuousEvents == [.step(fingers: .three, action: .switcher, delta: 1)],
                     "continuing right steps switcher forward")
        let swStepL = contRec.processFrame(fingerCount: 3, center: (0.48, 0.50), spread: 0.12, now: 20.28, secondsSinceLastKeyDown: 1.0)
        suite.expect(swStepL.continuousEvents == [.step(fingers: .three, action: .switcher, delta: -1)],
                     "reversing left steps switcher backward")
        // Staggered finger lift (3 -> 2 with a large centroid jump) must commit immediately with zero phantom steps
        let swLift2 = contRec.processFrame(fingerCount: 2, center: (0.62, 0.50), spread: 0.08, now: 20.18, secondsSinceLastKeyDown: 1.0)
        suite.expect(swLift2.continuousEvents == [.end(fingers: .three, action: .switcher, commit: true)],
                     "lifting first finger commits switcher immediately without phantom centroid-jump steps")
        let swLift1 = contRec.processFrame(fingerCount: 1, center: (0.75, 0.50), spread: 0.0, now: 20.19, secondsSinceLastKeyDown: 1.0)
        suite.expect(swLift1.continuousEvents.isEmpty && swLift1.fired == nil,
                     "remaining fingers lifting fire nothing")
        let swEnd = contRec.processFrame(fingerCount: 0, center: nil, spread: nil, now: 20.20, secondsSinceLastKeyDown: 1.0)
        suite.expect(swEnd.continuousEvents.isEmpty && swEnd.fired == nil,
                     "pad emptying after commit fires nothing")

        // Left half vertical drag -> Brightness
        _ = contRec.processFrame(fingerCount: 3, center: (0.25, 0.40), spread: 0.12, now: 21.0, secondsSinceLastKeyDown: 1.0)
        let leftBegin = contRec.processFrame(fingerCount: 3, center: (0.25, 0.47), spread: 0.12, now: 21.05, secondsSinceLastKeyDown: 1.0)
        suite.expect(leftBegin.continuousEvents == [.begin(fingers: .three, action: .brightness, initialDirection: 1)],
                     "left-half 3-finger upward drag begins brightness")
        let leftStep = contRec.processFrame(fingerCount: 3, center: (0.25, 0.52), spread: 0.12, now: 21.10, secondsSinceLastKeyDown: 1.0)
        suite.expect(leftStep.continuousEvents == [.step(fingers: .three, action: .brightness, delta: 1)],
                     "left-half upward drag steps brightness up")
        _ = contRec.processFrame(fingerCount: 0, center: nil, spread: nil, now: 21.15, secondsSinceLastKeyDown: 1.0)

        // Right half vertical drag -> Volume
        _ = contRec.processFrame(fingerCount: 3, center: (0.75, 0.60), spread: 0.12, now: 22.0, secondsSinceLastKeyDown: 1.0)
        let rightBegin = contRec.processFrame(fingerCount: 3, center: (0.75, 0.53), spread: 0.12, now: 22.05, secondsSinceLastKeyDown: 1.0)
        suite.expect(rightBegin.continuousEvents == [.begin(fingers: .three, action: .volume, initialDirection: -1)],
                     "right-half 3-finger downward drag begins volume down")
        let rightStep = contRec.processFrame(fingerCount: 3, center: (0.75, 0.48), spread: 0.12, now: 22.10, secondsSinceLastKeyDown: 1.0)
        suite.expect(rightStep.continuousEvents == [.step(fingers: .three, action: .volume, delta: -1)],
                     "right-half downward drag steps volume down")
        _ = contRec.processFrame(fingerCount: 0, center: nil, spread: nil, now: 22.15, secondsSinceLastKeyDown: 1.0)

        // MARK: Palm rejection (accidental edge touch + coherent all-finger motion)
        // 1. Palm resting in bottom-right corner while 2 fingers scroll vertically -> filtered to 2 fingers, never fires volume!
        let palmStart = [
            TrackpadTouchPoint(x: 0.90, y: 0.08), // palm corner
            TrackpadTouchPoint(x: 0.65, y: 0.45),
            TrackpadTouchPoint(x: 0.72, y: 0.45),
        ]
        let palmMoved = [
            TrackpadTouchPoint(x: 0.90, y: 0.08), // stationary palm
            TrackpadTouchPoint(x: 0.65, y: 0.65), // 2 fingers scrolling up
            TrackpadTouchPoint(x: 0.72, y: 0.65),
        ]
        _ = contRec.processFrame(fingerCount: 3, center: nil, spread: nil, points: palmStart, now: 30.0, secondsSinceLastKeyDown: 1.0)
        let palmCornerResult = contRec.processFrame(fingerCount: 3, center: nil, spread: nil, points: palmMoved, now: 30.08, secondsSinceLastKeyDown: 1.0)
        suite.expect(palmCornerResult.continuousEvents.isEmpty && palmCornerResult.fired == nil,
                     "palm in bottom corner + 2 scrolling fingers never triggers 3-finger volume/brightness")
        _ = contRec.processFrame(fingerCount: 0, center: nil, spread: nil, points: [], now: 30.12, secondsSinceLastKeyDown: 1.0)

        // 2. Stationary 3rd touch even *inside* trackpad + 2 fingers moving up -> rejected because all 3 fingers did not move together!
        let stationaryThirdStart = [
            TrackpadTouchPoint(x: 0.60, y: 0.30), // stationary palm/thumb inside pad
            TrackpadTouchPoint(x: 0.70, y: 0.45),
            TrackpadTouchPoint(x: 0.77, y: 0.45),
        ]
        let stationaryThirdMoved = [
            TrackpadTouchPoint(x: 0.60, y: 0.305), // barely moved
            TrackpadTouchPoint(x: 0.70, y: 0.60),  // 2 fingers moved up
            TrackpadTouchPoint(x: 0.77, y: 0.60),
        ]
        _ = contRec.processFrame(fingerCount: 3, center: nil, spread: nil, points: stationaryThirdStart, now: 31.0, secondsSinceLastKeyDown: 1.0)
        let stationaryResult = contRec.processFrame(fingerCount: 3, center: nil, spread: nil, points: stationaryThirdMoved, now: 31.08, secondsSinceLastKeyDown: 1.0)
        suite.expect(stationaryResult.continuousEvents.isEmpty && stationaryResult.fired == nil,
                     "stationary 3rd touch + 2 moving fingers rejected by coherent motion rule")
        _ = contRec.processFrame(fingerCount: 0, center: nil, spread: nil, points: [], now: 31.12, secondsSinceLastKeyDown: 1.0)

        // 3. Genuine 3-finger vertical drag where ALL 3 fingers move up together -> fires volume!
        let realThreeStart = [
            TrackpadTouchPoint(x: 0.62, y: 0.42),
            TrackpadTouchPoint(x: 0.70, y: 0.45),
            TrackpadTouchPoint(x: 0.78, y: 0.43),
        ]
        let realThreeMoved = [
            TrackpadTouchPoint(x: 0.62, y: 0.50),
            TrackpadTouchPoint(x: 0.70, y: 0.53),
            TrackpadTouchPoint(x: 0.78, y: 0.51),
        ]
        _ = contRec.processFrame(fingerCount: 3, center: nil, spread: nil, points: realThreeStart, now: 32.0, secondsSinceLastKeyDown: 1.0)
        let realThreeResult = contRec.processFrame(fingerCount: 3, center: nil, spread: nil, points: realThreeMoved, now: 32.08, secondsSinceLastKeyDown: 1.0)
        suite.expect(realThreeResult.continuousEvents == [.begin(fingers: .three, action: .volume, initialDirection: 1)],
                     "all 3 fingers moving up together on right half triggers volume cleanly")
        _ = contRec.processFrame(fingerCount: 0, center: nil, spread: nil, points: [], now: 32.12, secondsSinceLastKeyDown: 1.0)
    }
}
