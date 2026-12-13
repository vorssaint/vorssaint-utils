// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import Combine
import CoreAudio
import CoreGraphics
import Darwin
import Foundation
import ImageIO
import IOKit
import VMStatisticsCompat

enum PointerInputFeatureTests {
    private static func checkFilePanelNavigation(_ suite: TestSuite, layout: (String) -> Data?) {
        typealias Panel = MouseNavigationSupport.FilePanel
        typealias Route = MouseNavigationSupport.Route
        let sheet = NSObject()
        guard let open = Panel(pid: 11, windowID: 20, identifier: "open-panel", element: sheet),
              let save = Panel(pid: 11, windowID: 20, identifier: "save-panel", element: sheet)
        else { return suite.expect(false, "both file panel identifiers must be routable") }
        func press(_ panel: Panel?, native: Bool = true, excluded: Bool = false,
                   front: pid_t? = 11, receiver: UInt32? = 20, owner: pid_t? = 11) -> Route {
            Route.press(native: native, excluded: excluded, frontPID: front,
                        panel: panel, receiver: receiver, owner: owner)
        }
        suite.expect(press(nil) == .native && press(nil, native: false) == .menu,
                     "ordinary windows and unreadable focus keep the app's usual route")
        suite.expect(Panel(pid: 11, windowID: nil, identifier: "open-panel", element: sheet) == nil
                     && Panel(pid: 0, windowID: 20, identifier: "open-panel", element: sheet) == nil,
                     "a panel needs a known window and process")
        for native in [true, false] {
            for target in [open, save] {
                let route = press(target, native: native)
                suite.expect(route == .panel(target)
                             && route.stillTargets(target, frontPID: 11, receiver: 20, owner: 11),
                             "the same focused panel receives the command on either app route")
                suite.expect(press(target, native: native, excluded: true) == .native
                             && press(target, native: native, owner: 12) == .native
                             && press(target, native: native, receiver: 21) == .native
                             && press(target, native: native, front: 12) == .native
                             && press(target, native: native, owner: nil) == .native,
                             "exceptions and an unverified receiver keep the original Down")
                let reopened = Panel(pid: 11, windowID: 20, identifier: target.identifier, element: NSObject())
                suite.expect(!route.stillTargets(reopened, frontPID: 11, receiver: 20, owner: 11)
                             && !route.stillTargets(nil, frontPID: 11, receiver: 20, owner: 11)
                             && !route.stillTargets(target, frontPID: 12, receiver: 20, owner: 11)
                             && !route.stillTargets(target, frontPID: 11, receiver: 21, owner: 11)
                             && !route.stillTargets(target, frontPID: 11, receiver: 20, owner: 12),
                             "a closed, replaced or unreadable sheet and changes of window or PID cancel the command")
            }
        }
        suite.expect(!press(open).stillTargets(save, frontPID: 11, receiver: 20, owner: 11)
                     && !press(nil, native: false).stillTargets(open, frontPID: 11, receiver: 20, owner: 11),
                     "a new panel cannot inherit a pending press")
        for (consumed, raw) in [(Int64(3), Int64(4)), (4, 3)] {
            var gestures = MouseNavigationSupport.Gestures()
            gestures.begin(consumed, route: press(open))
            gestures.begin(raw, route: press(nil))
            suite.expect(gestures.consumes(consumed, released: false)
                         && !gestures.consumes(raw, released: false)
                         && !gestures.consumes(raw, released: true)
                         && gestures.consumes(consumed, released: true)
                         && !gestures.consumes(consumed, released: true),
                         "each drag and release follows its own Down even when both buttons are held")
        }
        guard let commandMap = layout("com.apple.keylayout.DVORAK-QWERTYCMD"),
              let german = layout("com.apple.keylayout.German") else {
            return suite.expect(false, "file panel keyboard fixtures must be available")
        }
        func code(_ character: String, _ data: Data, modifiers: UInt32 = 0) -> CGKeyCode? {
            MouseNavigationKeys.commandStroke(for: .init(character: character, menuModifiers: modifiers),
                                               layout: data)?.keyCode
        }
        suite.expect(code("[", commandMap) == CGKeyCode(kVK_ANSI_LeftBracket)
                     && code("]", commandMap) == CGKeyCode(kVK_ANSI_RightBracket),
                     "both directions use the Command map when it differs from the typing layout")
        suite.expect(code("ö", german) == CGKeyCode(kVK_ANSI_Semicolon)
                     && code("ö", german, modifiers: 8) == nil,
                     "a localized command uses its actual key and never drops a modifier")
    }

    static func run(_ suite: TestSuite) {
        func expectFormat(_ format: String, _ expected: [String], _ label: String,
                          file: StaticString = #filePath, line: UInt = #line) {
            let actual = TestFormat.parse(format)?.conversions ?? ["invalid format"]
            suite.expect(actual == expected, "\(label): got \(actual), expected \(expected)",
                         file: file, line: line)
        }
        let layoutDictionary = [kTISPropertyInputSourceType: kTISTypeKeyboardLayout] as CFDictionary
        let layoutSources = (TISCreateInputSourceList(layoutDictionary, true)?.takeRetainedValue()
            as? [TISInputSource]) ?? []
        func testLayoutData(for idString: String) -> Data? {
            guard let source = layoutSources.first(where: {
                guard let identifier = TISGetInputSourceProperty($0, kTISPropertyInputSourceID)
                else { return false }
                return Unmanaged<CFString>.fromOpaque(identifier).takeUnretainedValue() as String
                    == idString
            }), let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
            else { return nil }
            return Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        }

        // MARK: Keyboard debounce

        var debounceState = KeyboardDebounceState()
        let debounceConfig = KeyboardDebounceConfig(enabled: true,
                                                    globalWindowMs: 50,
                                                    keyWindows: [:])
        func debounceDown(_ keyCode: Int64,
                          at time: TimeInterval,
                          repeat isAutoRepeat: Bool = false,
                          config: KeyboardDebounceConfig) -> Bool {
            debounceState.shouldSuppress(keyCode: keyCode,
                                         isAutoRepeat: isAutoRepeat,
                                         event: .keyDown,
                                         time: time,
                                         config: config)
        }
        func debounceUp(_ keyCode: Int64,
                        at time: TimeInterval,
                        config: KeyboardDebounceConfig) -> Bool {
            debounceState.shouldSuppress(keyCode: keyCode,
                                         isAutoRepeat: false,
                                         event: .keyUp,
                                         time: time,
                                         config: config)
        }
        suite.expect(!debounceDown(37, at: 10.00, config: debounceConfig),
               "debounce accepts the first key press")
        suite.expect(!debounceUp(37, at: 10.01, config: debounceConfig),
               "debounce accepts key release")
        suite.expect(debounceDown(37, at: 10.03, config: debounceConfig),
               "debounce suppresses same-key bounce after release")
        suite.expect(!debounceDown(37, at: 10.06, config: debounceConfig),
               "debounce accepts same-key press after the release window")
        suite.expect(!debounceDown(37, at: 10.07, repeat: true, config: debounceConfig),
               "debounce leaves key auto-repeat alone")
        let fastConfig = KeyboardDebounceConfig(enabled: true,
                                                globalWindowMs: 10,
                                                keyWindows: [:])
        debounceState.reset()
        suite.expect(!debounceDown(0, at: 40.000, config: fastConfig),
               "debounce 10 ms accepts the first fast key press")
        _ = debounceUp(0, at: 40.004, config: fastConfig)
        suite.expect(debounceDown(0, at: 40.009, config: fastConfig),
               "debounce 10 ms suppresses same-key bounce inside the release window")
        suite.expect(!debounceDown(0, at: 40.014, config: fastConfig),
               "debounce 10 ms accepts the same key at the release boundary")
        let defaultDebounceConfig = KeyboardDebounceConfig(enabled: true,
                                                           globalWindowMs: Defaults.defaultKeyboardDebounceWindowMs,
                                                           keyWindows: [:])
        debounceState.reset()
        suite.expect(!debounceDown(0, at: 45.000, config: defaultDebounceConfig),
               "debounce 5 ms default accepts the first fast key press")
        _ = debounceUp(0, at: 45.001, config: defaultDebounceConfig)
        suite.expect(debounceDown(0, at: 45.005, config: defaultDebounceConfig),
               "debounce 5 ms default suppresses same-key bounce inside the release window")
        suite.expect(!debounceDown(0, at: 45.006, config: defaultDebounceConfig),
               "debounce 5 ms default accepts the same key at the release boundary")
        debounceState.reset()
        suite.expect(!debounceDown(37, at: 50.000, config: fastConfig),
               "debounce accepts normal phrase first letter")
        _ = debounceUp(37, at: 50.020, config: fastConfig)
        suite.expect(!debounceDown(14, at: 50.025, config: fastConfig),
               "debounce accepts normal phrase next letter")
        _ = debounceUp(14, at: 50.045, config: fastConfig)
        suite.expect(!debounceDown(17, at: 50.050, config: fastConfig),
               "debounce accepts normal phrase repeated-letter first press")
        _ = debounceUp(17, at: 50.070, config: fastConfig)
        suite.expect(!debounceDown(17, at: 50.110, config: fastConfig),
               "debounce accepts normal phrase repeated-letter second press")
        debounceState.reset()
        suite.expect(!debounceDown(0, at: 60.000, config: fastConfig),
               "debounce accepts the first key in an alternating pattern")
        _ = debounceUp(0, at: 60.004, config: fastConfig)
        suite.expect(!debounceDown(11, at: 60.006, config: fastConfig),
               "debounce accepts a different key inside another key's window")
        _ = debounceUp(11, at: 60.009, config: fastConfig)
        suite.expect(!debounceDown(0, at: 60.011, config: fastConfig),
               "debounce accepts a same-key press after another key was accepted")
        debounceState.reset()
        suite.expect(!debounceDown(0, at: 70.000, config: fastConfig),
               "debounce accepts the first key before duplicate down")
        suite.expect(debounceDown(0, at: 70.004, config: fastConfig),
               "debounce suppresses non-repeat duplicate down while the key is still down")
        suite.expect(!debounceUp(0, at: 70.020, config: fastConfig),
               "debounce still passes the release after a duplicate down")
        debounceState.reset()
        suite.expect(!debounceDown(0, at: 75.000, config: fastConfig),
               "debounce accepts a key before a missing release")
        suite.expect(!debounceDown(0, at: 75.020, config: fastConfig),
               "debounce accepts a same-key press after the window even if release was missed")
        debounceState.reset()
        suite.expect(!debounceDown(0, at: 80.000, config: fastConfig),
               "debounce accepts the first key before an out-of-order event")
        _ = debounceUp(0, at: 80.010, config: fastConfig)
        suite.expect(!debounceDown(0, at: 79.990, config: fastConfig),
               "debounce resets same-key state when event timestamps move backward")
        let perKeyConfig = KeyboardDebounceConfig(enabled: true,
                                                  globalWindowMs: 20,
                                                  keyWindows: [37: 100, 40: 0])
        debounceState.reset()
        _ = debounceDown(37, at: 20.00, config: perKeyConfig)
        _ = debounceUp(37, at: 20.01, config: perKeyConfig)
        suite.expect(debounceDown(37, at: 20.06, config: perKeyConfig),
               "debounce per-key window overrides the global window")
        _ = debounceDown(40, at: 30.00, config: perKeyConfig)
        _ = debounceUp(40, at: 30.005, config: perKeyConfig)
        suite.expect(!debounceDown(40, at: 30.006, config: perKeyConfig),
               "debounce per-key zero disables filtering for that key")
        let encodedKeyWindows = KeyboardDebounceConfig.encodeKeyWindows([37: 100, 40: 0])
        suite.expect(encodedKeyWindows == "37:100,40:0",
               "debounce key windows encode in stable key order")
        suite.expect(KeyboardDebounceConfig.decodeKeyWindows("37:100,bad,40:0,99:999")
               == [37: 100, 40: 0, 99: Defaults.defaultKeyboardDebounceWindowMs],
               "debounce key windows decode and sanitize stored values")
        let preciseConfig = KeyboardDebounceConfig(enabled: true,
                                                   globalWindowMs: 1,
                                                   keyWindows: [:])
        debounceState.reset()
        suite.expect(!debounceDown(0, at: 90.0000, config: preciseConfig),
               "a 1 ms keyboard window accepts the first press")
        _ = debounceUp(0, at: 90.0005, config: preciseConfig)
        suite.expect(debounceDown(0, at: 90.0010, config: preciseConfig),
               "a 1 ms keyboard window still filters a same-key bounce")
        suite.expect(!debounceDown(11, at: 90.0012, config: preciseConfig),
               "different keys pressed within 5 ms are never filtered")
        _ = debounceUp(11, at: 90.0014, config: preciseConfig)
        suite.expect(!debounceDown(0, at: 90.0015, config: preciseConfig),
               "the first key is accepted again after another key")

        // MARK: Mouse click debounce

        let clickConfig = MouseClickDebounceConfig(enabled: true, windowMilliseconds: 25)
        var clickState = MouseClickDebounceState()
        func click(_ button: Int64,
                   _ event: MouseClickDebounceEvent,
                   at milliseconds: UInt64,
                   config: MouseClickDebounceConfig = clickConfig) -> Bool {
            clickState.shouldSuppress(button: button,
                                      event: event,
                                      timestampNanoseconds: milliseconds * 1_000_000,
                                      config: config)
        }
        suite.expect(MouseClickDebounceInput.resolve(type: .leftMouseDown, buttonNumber: 0)
                == MouseClickDebounceInput(button: 0, event: .down)
                && MouseClickDebounceInput.resolve(type: .rightMouseUp, buttonNumber: 1)
                    == MouseClickDebounceInput(button: 1, event: .up)
                && MouseClickDebounceInput.resolve(type: .otherMouseDown, buttonNumber: 2)
                    == MouseClickDebounceInput(button: 2, event: .down)
                && MouseClickDebounceInput.resolve(type: .otherMouseDown, buttonNumber: 3) == nil
                && MouseClickDebounceInput.resolve(type: .leftMouseDragged, buttonNumber: 0)
                    == MouseClickDebounceInput(button: 0, event: .dragged)
                && MouseClickDebounceInput.resolve(type: .otherMouseDragged, buttonNumber: 3) == nil,
               "click debounce owns only primary, secondary and middle button events")
        suite.expect(!click(0, .down, at: 100)
                && !click(0, .dragged, at: 103)
                && !click(0, .up, at: 105),
               "a healthy click passes Down, drag and its final Up without delay")
        suite.expect(click(0, .down, at: 120)
                && click(0, .dragged, at: 122)
                && click(0, .up, at: 125),
               "a bounce click suppresses its Down, drag and matching Up")
        suite.expect(!click(0, .down, at: 130),
               "a click on the filter boundary starts a new accepted press")
        suite.expect(click(0, .down, at: 132),
               "a duplicate Down cannot create a second accepted press")
        suite.expect(!click(0, .up, at: 140),
               "the Up after a duplicate Down still releases the accepted press")
        suite.expect(!click(1, .down, at: 145) && !click(1, .up, at: 150),
               "each standard mouse button owns independent debounce state")
        suite.expect(click(1, .down, at: 160),
               "a second button click inside its own release window is filtered")
        clickState.reset()
        suite.expect(!click(1, .up, at: 165),
               "reset passes an unmatched final Up instead of leaving a button stuck")
        suite.expect(!click(0, .down, at: 200) && !click(0, .up, at: 205),
               "a fresh click is accepted before an out-of-order event")
        suite.expect(!click(0, .down, at: 190),
               "a timestamp moving backwards resets stale button ownership")
        let disabledClickConfig = MouseClickDebounceConfig(enabled: false, windowMilliseconds: 25)
        clickState.reset()
        suite.expect(!click(2, .down, at: 250)
                && !click(2, .up, at: 255)
                && click(2, .down, at: 265)
                && !click(2, .up, at: 266, config: disabledClickConfig),
               "turning the filter off preserves the final release of a suppressed click")
        clickState.reset()
        suite.expect(!click(0, .down, at: 300, config: disabledClickConfig)
                && !click(0, .up, at: 301, config: disabledClickConfig)
                && !click(0, .down, at: 302, config: disabledClickConfig),
               "disabled click debounce is a complete pass-through")
        let preciseClickConfig = MouseClickDebounceConfig(enabled: true, windowMilliseconds: 6)
        clickState.reset()
        suite.expect(!click(0, .down, at: 400, config: preciseClickConfig)
                && !click(0, .up, at: 401, config: preciseClickConfig)
                && !click(0, .down, at: 407, config: preciseClickConfig)
                && !click(0, .up, at: 408, config: preciseClickConfig)
                && click(0, .down, at: 413, config: preciseClickConfig),
               "a 6 ms window keeps a click 6 ms after release and filters one 5 ms after")
        suite.expect(Defaults.sanitizedMouseClickDebounceWindow(5) == 5
                && Defaults.sanitizedMouseClickDebounceWindow(6) == 6
                && Defaults.sanitizedMouseClickDebounceWindow(100) == 100
                && Defaults.sanitizedMouseClickDebounceWindow(4)
                    == Defaults.defaultMouseClickDebounceWindowMs
                && Defaults.sanitizedMouseClickDebounceWindow(0)
                    == Defaults.defaultMouseClickDebounceWindowMs,
               "mouse click debounce accepts any millisecond window from 5 to 100 ms")
        let clickDebounceServiceSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/Services/MouseClickDebounce/MouseClickDebounceService.swift",
            encoding: .utf8)) ?? ""
        let clickDebounceServiceCode = clickDebounceServiceSource.components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        suite.expect(clickDebounceServiceCode.contains("SessionActivity.shared.onChange")
                && clickDebounceServiceCode.contains("willSleepNotification")
                && clickDebounceServiceCode.contains("didWakeNotification"),
               "click debounce wires session, sleep and tap teardown lifecycle hooks")
        let clickDebounceStop = clickDebounceServiceCode.components(separatedBy: "private func stop()")
            .dropFirst().first?.components(separatedBy: "private func runEventTap").first ?? ""
        suite.expect(clickDebounceStop.contains("state.reset()")
                && clickDebounceStop.contains("CFMachPortInvalidate")
                && !clickDebounceStop.contains("tapThread = nil"),
               "click debounce resets ownership without erasing a newer tap thread")
        let clickDebounceFinish = clickDebounceServiceCode.components(
            separatedBy: "private func finishEventTapThread"
        ).dropFirst().first?.components(separatedBy: "private func clearEventTapThread").first ?? ""
        suite.expect(clickDebounceFinish.contains("DispatchQueue.main.async")
                && clickDebounceFinish.contains("restart.generation == self.lifecycleGeneration")
                && clickDebounceFinish.contains("self.syncWithPreferences()")
                && !clickDebounceFinish.contains("start("),
               "click debounce serializes current restarts on main and drops stale ones")
        let clickDebounceRearm = clickDebounceServiceCode.components(separatedBy: "tapDisabledByTimeout")
            .dropFirst().first?.components(separatedBy: "return").first ?? ""
        suite.expect(clickDebounceRearm.contains("state.reset()")
                && clickDebounceRearm.contains("SessionActivity.shared.isActive"),
               "click debounce resets before any safe tap re-arm")
        // Its own stop switches the tap off, which the callback hears like a
        // disable by the system; recovering from that undid suspend().
        suite.expect(!clickDebounceRearm.contains("} else {"),
               "click debounce leaves alone a tap its own stop switched off")
        suite.expect(clickDebounceServiceCode.contains(
            "recoveryGeneration == self.lifecycleGeneration"
        ), "click debounce drops disabled-tap recovery after a newer lifecycle change")
        suite.expect(!clickDebounceServiceCode.contains("Timer(")
                && !clickDebounceServiceCode.contains("asyncAfter"),
               "legacy click filtering adds no timer or delayed release to healthy clicks")
        let featureRuntimeSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/App/FeatureRuntime.swift",
            encoding: .utf8)) ?? ""
        suite.expect(featureRuntimeSource.contains(
            ".mouseClickDebounce: { MouseClickDebounceService.shared.syncWithPreferences() }"
        ), "the Features hub owns the click debounce runtime lifecycle")

        suite.expect(ScrollWheelSupport.isMouseWheel(
            ScrollWheelEventTraits(isContinuous: false, momentumPhase: 0, scrollPhase: 0, scrollCount: 0),
            secondsSinceLastGesturePhase: nil
        ), "classic mouse wheel ticks classify as a wheel")
        suite.expect(ScrollWheelSupport.isMouseWheel(
            ScrollWheelEventTraits(isContinuous: true, momentumPhase: 0, scrollPhase: 0, scrollCount: 0),
            secondsSinceLastGesturePhase: nil
        ), "phase-less continuous wheel events classify as a wheel")
        suite.expect(!ScrollWheelSupport.isMouseWheel(
            ScrollWheelEventTraits(isContinuous: true, momentumPhase: 0, scrollPhase: 2, scrollCount: 0),
            secondsSinceLastGesturePhase: nil
        ), "touch scrolling phases classify as touch")
        suite.expect(!ScrollWheelSupport.isMouseWheel(
            ScrollWheelEventTraits(isContinuous: true, momentumPhase: 3, scrollPhase: 0, scrollCount: 1),
            secondsSinceLastGesturePhase: 0.1
        ), "momentum scrolling classifies as touch")
        suite.expect(!ScrollWheelSupport.isMouseWheel(
            ScrollWheelEventTraits(isContinuous: true, momentumPhase: 0, scrollPhase: 0, scrollCount: 2),
            secondsSinceLastGesturePhase: 0.05
        ), "touch transition events (phaseless, counted, right after a phased event) classify as touch")
        suite.expect(ScrollWheelSupport.isMouseWheel(
            ScrollWheelEventTraits(isContinuous: true, momentumPhase: 0, scrollPhase: 0, scrollCount: 2),
            secondsSinceLastGesturePhase: 5.0
        ), "counted wheel events long after any gesture classify as a wheel")
        suite.expect(ScrollWheelSupport.isMouseWheel(
            ScrollWheelEventTraits(isContinuous: true, momentumPhase: 0, scrollPhase: 0, scrollCount: 2),
            secondsSinceLastGesturePhase: nil
        ), "counted wheel events classify as a wheel when no gesture was ever seen")
        suite.expect(ScrollWheelSupport.inversionPlan(
            hasVerticalMovement: true, hasHorizontalMovement: false, shiftRedirectsVertical: false,
            invertVertical: true, invertHorizontal: false
        ) == ScrollWheelInversionPlan(vertical: true, horizontal: false),
        "vertical wheel movement follows only the vertical direction setting")
        suite.expect(ScrollWheelSupport.inversionPlan(
            hasVerticalMovement: false, hasHorizontalMovement: true, shiftRedirectsVertical: false,
            invertVertical: true, invertHorizontal: false
        ) == ScrollWheelInversionPlan(vertical: false, horizontal: false),
        "a horizontal wheel stays unchanged when only vertical inversion is on")
        suite.expect(ScrollWheelSupport.inversionPlan(
            hasVerticalMovement: true, hasHorizontalMovement: false, shiftRedirectsVertical: true,
            invertVertical: true, invertHorizontal: false
        ) == ScrollWheelInversionPlan(vertical: false, horizontal: false),
        "Shift-directed wheel movement follows the horizontal setting")
        suite.expect(ScrollWheelSupport.inversionPlan(
            hasVerticalMovement: true, hasHorizontalMovement: false, shiftRedirectsVertical: true,
            invertVertical: false, invertHorizontal: true
        ) == ScrollWheelInversionPlan(vertical: true, horizontal: false),
        "horizontal inversion flips the vertical source tick while Shift redirects it")
        suite.expect(ScrollWheelSupport.inversionPlan(
            hasVerticalMovement: true, hasHorizontalMovement: true, shiftRedirectsVertical: true,
            invertVertical: true, invertHorizontal: false
        ) == ScrollWheelInversionPlan(vertical: true, horizontal: false),
        "a genuine two-axis event keeps each axis independent even with Shift held")
        suite.expect(ScrollWheelSupport.inversionPlan(
            hasVerticalMovement: true, hasHorizontalMovement: false, shiftRedirectsVertical: false,
            invertVertical: false, invertHorizontal: true
        ) == ScrollWheelInversionPlan(vertical: false, horizontal: false),
        "a continuous wheel stays vertical because Shift does not redirect that event type")

        // A modifying tap belongs in the chain only while this login session is
        // the one on screen: fast user switching leaves the process running
        // behind another account, where the tap still takes every scroll event
        // and stalls it (issue #1075).
        suite.expect(SessionActivitySupport.tapShouldRun(featureWanted: true,
                                                   accessibilityGranted: true,
                                                   sessionIsActive: true),
               "a wanted modifying tap runs in the session on screen")
        suite.expect(!SessionActivitySupport.tapShouldRun(featureWanted: true,
                                                    accessibilityGranted: true,
                                                    sessionIsActive: false),
               "a wanted modifying tap is handed back while its session is switched away")
        suite.expect(!SessionActivitySupport.tapShouldRun(featureWanted: false,
                                                    accessibilityGranted: true,
                                                    sessionIsActive: true),
               "an unwanted modifying tap stays off in the session on screen")
        suite.expect(!SessionActivitySupport.tapShouldRun(featureWanted: true,
                                                    accessibilityGranted: false,
                                                    sessionIsActive: true),
               "a modifying tap needs Accessibility even in the session on screen")

        // Switching a tap off is reported to its callback like a disable by
        // the system. Cleaning Mode suspends the middle click that way, and
        // the notice used to sync it back from preferences under the hand
        // wiping the trackpad.
        suite.expect(SessionActivitySupport.disabledTapRecovery(tapHeld: false, tapShouldRun: true)
                        == .leaveStopped,
               "a tap suspended on purpose stays stopped although its feature is still wanted")
        suite.expect(SessionActivitySupport.disabledTapRecovery(tapHeld: false, tapShouldRun: false)
                        == .leaveStopped,
               "a tap already given up has nothing left to tear down")
        suite.expect(SessionActivitySupport.disabledTapRecovery(tapHeld: true, tapShouldRun: true)
                        == .rearm,
               "a tap the system disabled is switched back on while it should still run")
        suite.expect(SessionActivitySupport.disabledTapRecovery(tapHeld: true, tapShouldRun: false)
                        == .tearDown,
               "a disabled tap that may no longer run is torn down instead of re-armed")

        // Launching into a session that is already switched away is announced
        // before the tap owners exist to hear it, so the state is read rather
        // than assumed. Anything unreadable counts as on screen because a
        // wrong off state would never be corrected.
        let onConsoleKey = kCGSessionOnConsoleKey as String
        suite.expect(SessionActivitySupport.isOnConsole([onConsoleKey: true]),
               "a session dictionary saying it holds the console reads as on screen")
        suite.expect(!SessionActivitySupport.isOnConsole([onConsoleKey: false]),
               "a session dictionary saying it does not hold the console reads as off screen")
        suite.expect(SessionActivitySupport.isOnConsole([onConsoleKey: NSNumber(value: 1)]),
               "the console flag is read when it arrives as a number")
        suite.expect(SessionActivitySupport.isOnConsole(nil),
               "an unreadable session reads as on screen because a wrong off would never be corrected")
        suite.expect(SessionActivitySupport.isOnConsole([:]),
               "a session without the console flag reads as on screen because a wrong off would never be corrected")
        suite.expect(SessionActivitySupport.isOnConsole([onConsoleKey: "unexpected"]),
               "an unexpected console flag reads as on screen because a wrong off would never be corrected")

        let privateCenter = NotificationCenter()
        let activity = SessionActivity(center: privateCenter, initialIsActive: { true })
        var observedTransitions: [Bool] = []
        activity.onChange { observedTransitions.append($0) }
        suite.expect(activity.isActive, "session activity starts with the injected initial state")
        privateCenter.post(name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        suite.expect(!activity.isActive, "session activity transitions to inactive on resign")
        privateCenter.post(name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        privateCenter.post(name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        suite.expect(activity.isActive, "session activity transitions to active on become-active")
        suite.expect(observedTransitions == [false, true],
               "the session activity handler records each state change and ignores duplicate notifications")

        suite.expect(MouseNavigationSupport.direction(
            forButtonNumber: MouseNavigationSupport.backButtonNumber) == .back,
               "the first standard mouse side button maps to Back")
        suite.expect(MouseNavigationSupport.direction(
            forButtonNumber: MouseNavigationSupport.forwardButtonNumber) == .forward,
               "the second standard mouse side button maps to Forward")
        suite.expect(MouseNavigationSupport.direction(forButtonNumber: 2) == nil,
               "the middle mouse button is never consumed as navigation")
        suite.expect(MouseNavigationSupport.direction(forButtonNumber: 9) == nil,
               "unrelated extra mouse buttons pass through")
        suite.expect(MouseNavigationSupport.commandCharacter(for: .back) == "[",
               "Back uses the standard Command left bracket menu command")
        suite.expect(MouseNavigationSupport.commandCharacter(for: .forward) == "]",
               "Forward uses the standard Command right bracket menu command")
        checkFilePanelNavigation(suite, layout: testLayoutData)
        suite.expect(MouseNavigationSupport.isFilePanel(identifier: "open-panel")
                        && MouseNavigationSupport.isFilePanel(identifier: "save-panel"),
               "open and save dialogs take the side buttons as their own Back and Forward (#4635)")
        suite.expect(!MouseNavigationSupport.isFilePanel(identifier: nil)
                        && !MouseNavigationSupport.isFilePanel(identifier: "")
                        && !MouseNavigationSupport.isFilePanel(identifier: "DocumentWindow?UUID=1")
                        && !MouseNavigationSupport.isFilePanel(identifier: "Open-Panel"),
               "ordinary windows and look-alike identifiers keep the usual side button path")
        suite.expect(MouseNavigationSupport.sanitizedCommandCharacter("ö") == "ö",
               "a key equivalent the system moved the command to is taken as it is")
        suite.expect(MouseNavigationSupport.sanitizedCommandCharacter("[") == "[",
               "a keyboard that types brackets keeps the declared command")
        suite.expect(MouseNavigationSupport.sanitizedCommandCharacter("") == nil,
               "an empty key equivalent means no answer came back")
        suite.expect(MouseNavigationSupport.sanitizedCommandCharacter("ab") == nil,
               "a key equivalent is a single key, never a string of them")
        suite.expect(MouseNavigationSupport.sanitizedCommandCharacter(" ") == nil,
               "a blank key equivalent is not something to look for in a menu")
        suite.expect(MouseNavigationDirection.allCases.count == 2,
               "the side buttons navigate in exactly two directions")
        suite.expect(MouseNavigationSupport.sanitizedCommandCharacter("\t") == nil,
               "a control character is never a key to look for in a menu")
        // Menus spell their shortcut key in upper case whatever the app wrote,
        // and an upper case letter carries Shift on its own: both measured on
        // a real menu, and both decide whether the command is found at all.
        suite.expect(MouseNavigationSupport.matchesCommand(menuCharacter: "Ö", menuModifiers: 0,
                                                     character: "ö", modifiers: 0),
               "a command the system moved onto a letter is found despite the menu's upper case")
        suite.expect(MouseNavigationSupport.matchesCommand(menuCharacter: "[", menuModifiers: 0,
                                                     character: "[", modifiers: 0),
               "the declared bracket keeps being found where the keyboard types it")
        suite.expect(!MouseNavigationSupport.matchesCommand(menuCharacter: "Ö", menuModifiers: 1,
                                                      character: "ö", modifiers: 0),
               "the same key with another modifier is a different command")
        suite.expect(!MouseNavigationSupport.matchesCommand(menuCharacter: "Ä", menuModifiers: 0,
                                                      character: "ö", modifiers: 0),
               "a different key is never the command being looked for")
        suite.expect(!MouseNavigationSupport.matchesCommand(menuCharacter: nil, menuModifiers: 0,
                                                      character: "[", modifiers: 0),
               "a menu item with no shortcut at all is never a match")
        suite.expect(MouseNavigationSupport.menuModifiers(shift: false, option: false, control: false,
                                                    command: true, character: "ö") == 0,
               "Command with a lower case key is the plain shortcut a menu reports as zero")
        suite.expect(MouseNavigationSupport.menuModifiers(shift: false, option: false, control: false,
                                                    command: true, character: "Ö") == 1,
               "an upper case key carries Shift even when nobody asked for it")
        suite.expect(MouseNavigationSupport.menuModifiers(shift: true, option: false, control: false,
                                                    command: true, character: "f") == 1,
               "Shift asked for reads the same as Shift implied by the key")
        suite.expect(MouseNavigationSupport.menuModifiers(shift: false, option: true, control: true,
                                                    command: false, character: "[") == 14,
               "Option, Control and no Command each add their own bit")
        suite.expect(MouseNavigationSupport.shouldPassThrough(bundleIdentifier: "org.mozilla.firefox"),
               "the pass-through browser family keeps the raw side button events")
        suite.expect(MouseNavigationSupport.shouldPassThrough(
            bundleIdentifier: "org.mozilla.firefoxdeveloperedition"),
               "every channel of the browser family passes through via the prefix rule")
        let registeredWebHandlers: Set<String> = ["com.example.browser", "com.apple.WebViewer"]
        suite.expect(MouseNavigationSupport.nativeWebHandlers(
            urlHandlers: ["com.example.browser", "com.example.linkOnly"],
            documentHandlers: ["com.example.browser", "com.example.documentOnly"]
        ) == ["com.example.browser"],
               "only apps registered for web URLs and web documents are treated as browsers")
        suite.expect(MouseNavigationSupport.shouldRefreshWebHandlers(
            isApplicationActivation: false, activatedPID: nil, ownPID: 41),
               "launch, termination and mounted-volume changes refresh registered web handlers")
        suite.expect(MouseNavigationSupport.shouldRefreshWebHandlers(
            isApplicationActivation: true, activatedPID: 41, ownPID: 41),
               "activating Vorssaint refreshes registered web handlers")
        suite.expect(!MouseNavigationSupport.shouldRefreshWebHandlers(
            isApplicationActivation: true, activatedPID: 42, ownPID: 41),
               "activating another app does not repeat the handler lookup")
        suite.expect(!MouseNavigationSupport.shouldRefreshWebHandlers(
            isApplicationActivation: true, activatedPID: nil, ownPID: 41),
               "an activation without an app does not repeat the handler lookup")
        suite.expect(MouseNavigationSupport.shouldPassThrough(
            bundleIdentifier: "com.example.browser", webURLHandlers: registeredWebHandlers),
               "a third-party web handler keeps its native side button events")
        suite.expect(!MouseNavigationSupport.shouldPassThrough(
            bundleIdentifier: "com.apple.WebViewer", webURLHandlers: registeredWebHandlers),
               "a system web handler stays on the menu-command navigation path")
        suite.expect(MouseNavigationSupport.shouldPassThrough(
            bundleIdentifier: "com.parallels.desktop.console"),
               "virtual machines keep the raw side buttons for the guest system")
        suite.expect(!MouseNavigationSupport.shouldPassThrough(bundleIdentifier: "com.apple.finder"),
               "Finder stays on the menu-command navigation path")
        suite.expect(!MouseNavigationSupport.shouldPassThrough(bundleIdentifier: "org.mozillafoundation.x"),
               "prefix matching stops at the org.mozilla. namespace boundary")
        suite.expect(!MouseNavigationSupport.shouldPassThrough(bundleIdentifier: nil),
               "an unknown frontmost app keeps the navigation behavior")
        // Right after Forward, Finder and Safari still report Back as disabled
        // for up to about a second; a quick change of direction must press it.
        suite.expect(MouseNavigationSupport.itemToPress(enabled: [nil, nil] as [String?],
                                                        disabled: [["Back"], []], searchedInFull: true)?.item == "Back",
               "a Back that still reads disabled is pressed, so a quick change of direction goes through")
        suite.expect(MouseNavigationSupport.itemToPress(enabled: [nil] as [String?],
                                                        disabled: [["Back"]],
                                                        searchedInFull: true)?.readEnabled == false,
               "a press on an item that read disabled is marked, so its refusal posts no shortcut")
        suite.expect(MouseNavigationSupport.itemToPress(enabled: ["Back"], disabled: [["Indent"]],
                                                        searchedInFull: true)?.item == "Back",
               "an item that reads enabled wins over one that reads disabled")
        // The Go menu can keep a key from another keyboard that carries
        // another command in the app in front, which shows the declared one.
        suite.expect(MouseNavigationSupport.itemToPress(enabled: [nil, "Back"], disabled: [["Forward"], []],
                                                        searchedInFull: true)
                        .map { $0.item == "Back" && $0.shortcut == 1 } == true,
               "an enabled item under the declared bracket wins over a disabled one under the Go menu's key")
        suite.expect(MouseNavigationSupport.itemToPress(enabled: [nil, nil] as [String?],
                                                        disabled: [["Forward"], ["Back"]], searchedInFull: true) == nil,
               "items that read disabled under both shortcuts are left alone, since either may be really available")
        suite.expect(MouseNavigationSupport.itemToPress(enabled: [nil, nil] as [String?],
                                                        disabled: [["Indent", "Back"], []],
                                                        searchedInFull: true) == nil,
               "two items that read disabled under one shortcut are left alone, since an editing command can share it")
        suite.expect(MouseNavigationSupport.itemToPress(enabled: [nil, nil] as [String?],
                                                        disabled: [[], ["Back"]], searchedInFull: true)?.shortcut == 1,
               "a Back that reads disabled under the declared bracket alone is pressed")
        suite.expect(MouseNavigationSupport.itemToPress(enabled: [nil, nil] as [String?],
                                                        disabled: [["Back"], []], searchedInFull: false) == nil,
               "an item that reads disabled is left alone after a search cut short, which may have missed another")
        suite.expect(MouseNavigationSupport.itemToPress(enabled: ["Back", nil], disabled: [[], []],
                                                        searchedInFull: false)?.item == "Back",
               "an item that reads enabled is pressed even when the search was cut short")
        suite.expect(MouseNavigationSupport.itemToPress(enabled: ["Back", "Indent"], disabled: [[], []],
                                                        searchedInFull: true)?.shortcut == 0,
               "between enabled items the most likely shortcut wins")
        suite.expect(MouseNavigationSupport.itemToPress(enabled: [nil, "Back"], disabled: [[], []],
                                                        searchedInFull: true)?.readEnabled == true,
               "an item that reads enabled keeps its shortcut fallback")
        suite.expect(MouseNavigationSupport.itemToPress(enabled: [nil, nil] as [String?], disabled: [[], []],
                                                        searchedInFull: true) == nil,
               "with no item carrying a shortcut there is nothing to press")
        suite.expect(MouseNavigationSupport.miss(sawDisabledItem: true, answeredInFull: true) == .disabled,
               "items that read disabled keep the click even when none of them was pressed")
        suite.expect(MouseNavigationSupport.miss(sawDisabledItem: false, answeredInFull: true) == .absent,
               "menus read in full without any of the shortcuts count as having no command")
        suite.expect(MouseNavigationSupport.miss(sawDisabledItem: false, answeredInFull: false) == .unanswered,
               "menus not read in full may still hold a shortcut")
        suite.expect(MouseNavigationSupport.returnsClick(miss: .absent, appStillInFront: true,
                                                        pressedOverApp: true, pointerOverApp: true),
               "an app with neither shortcut gets its side click back")
        suite.expect(!MouseNavigationSupport.returnsClick(miss: .disabled, appStillInFront: true,
                                                         pressedOverApp: true, pointerOverApp: true),
               "a Back or Forward that refused its press keeps the click")
        suite.expect(!MouseNavigationSupport.returnsClick(miss: .unanswered, appStillInFront: true,
                                                         pressedOverApp: true, pointerOverApp: true),
               "menus that did not answer in full keep the click")
        suite.expect(!MouseNavigationSupport.returnsClick(miss: .absent, appStillInFront: false,
                                                         pressedOverApp: true, pointerOverApp: true),
               "a click is not handed back once another app came to the front during the search")
        suite.expect(!MouseNavigationSupport.returnsClick(miss: .absent, appStillInFront: true,
                                                         pressedOverApp: true, pointerOverApp: false),
               "a click is not handed back once the pointer moved onto another app's window")
        suite.expect(!MouseNavigationSupport.returnsClick(miss: .absent, appStillInFront: true,
                                                         pressedOverApp: false, pointerOverApp: true),
               "a click pressed over another app's window is not handed back after the pointer moved onto this one")

        // MARK: Event timestamps at the HID tap (issue #1689)

        // Apple Silicon ticks mach absolute time every 125/3 ns. At the HID
        // stage hardware events carry those ticks, posted events nanoseconds.
        let appleSilicon = EventTimestamp.Timebase(numer: 125, denom: 3)
        let intel = EventTimestamp.Timebase(numer: 1, denom: 1)
        func ticks(atMilliseconds milliseconds: UInt64) -> UInt64 {
            milliseconds * 1_000_000 * 3 / 125
        }
        let nowTicks = ticks(atMilliseconds: 3_600_000)
        suite.expect(EventTimestamp.nanoseconds(raw: ticks(atMilliseconds: 3_599_998),
                                                nowTicks: nowTicks, timebase: appleSilicon)
                == 3_599_998 * 1_000_000,
               "a hardware event stamped in mach ticks reads as nanoseconds of uptime")
        suite.expect(EventTimestamp.nanoseconds(raw: 3_599_999 * 1_000_000,
                                                nowTicks: nowTicks, timebase: appleSilicon)
                == 3_599_999 * 1_000_000,
               "a posted event already stamped in nanoseconds keeps its value")
        suite.expect(EventTimestamp.nanoseconds(raw: 3_599_999 * 1_000_000,
                                                nowTicks: 3_600_000 * 1_000_000, timebase: intel)
                == 3_599_999 * 1_000_000,
               "a timebase of one nanosecond per tick passes timestamps through")
        suite.expect(EventTimestamp.nanoseconds(ticks: 3_253_805_719_584, timebase: appleSilicon)
                == 135_575_238_316_000
                && EventTimestamp.nanoseconds(ticks: 3_251_232_217_924, timebase: appleSilicon)
                == 135_468_009_080_166,
               "tick conversion rounds down like the timestamps a session tap reports")
        suite.expect(EventTimestamp.nanoseconds(ticks: .max, timebase: appleSilicon) == .max
                && EventTimestamp.nanoseconds(raw: .max, nowTicks: nowTicks,
                                              timebase: appleSilicon) == .max,
               "a nonsense timestamp saturates instead of trapping inside an event tap")
        let liveEvent = CGEvent(source: nil)
        let liveTicks = mach_absolute_time()
        liveEvent?.timestamp = liveTicks
        let liveFromTicks = liveEvent.map(EventTimestamp.nanoseconds(of:))
        let liveNanoseconds = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        liveEvent?.timestamp = liveNanoseconds
        let liveFromNanoseconds = liveEvent.map(EventTimestamp.nanoseconds(of:))
        suite.expect(liveFromTicks.map { $0 <= liveNanoseconds && liveNanoseconds - $0 < 1_000_000_000 }
                == true
                && liveFromNanoseconds == liveNanoseconds,
               "events stamped with this Mac's mach clock or uptime nanoseconds share one clock")

        // A 50 ms window measured in raw ticks would last about 2.1 s here.
        let hidDebounceConfig = KeyboardDebounceConfig(enabled: true,
                                                       globalWindowMs: 50,
                                                       keyWindows: [:])
        func hidKey(_ event: KeyboardDebounceState.EventKind, atMilliseconds milliseconds: UInt64) -> Bool {
            debounceState.shouldSuppress(
                keyCode: 0,
                isAutoRepeat: false,
                event: event,
                timestampNanoseconds: EventTimestamp.nanoseconds(
                    raw: ticks(atMilliseconds: milliseconds), nowTicks: nowTicks, timebase: appleSilicon),
                config: hidDebounceConfig)
        }
        debounceState.reset()
        suite.expect(!hidKey(.keyDown, atMilliseconds: 3_500_000)
                && !hidKey(.keyUp, atMilliseconds: 3_500_060)
                && hidKey(.keyDown, atMilliseconds: 3_500_080)
                && !hidKey(.keyDown, atMilliseconds: 3_500_120)
                && !hidKey(.keyUp, atMilliseconds: 3_500_180)
                && !hidKey(.keyDown, atMilliseconds: 3_500_240),
               "keyboard debounce on HID ticks drops a 20 ms bounce and accepts a press 60 ms after release")
        clickState.reset()
        func hidClick(_ event: MouseClickDebounceEvent, atMilliseconds milliseconds: UInt64) -> Bool {
            clickState.shouldSuppress(
                button: 0,
                event: event,
                timestampNanoseconds: EventTimestamp.nanoseconds(
                    raw: ticks(atMilliseconds: milliseconds), nowTicks: nowTicks, timebase: appleSilicon),
                config: clickConfig)
        }
        suite.expect(!hidClick(.down, atMilliseconds: 3_500_000)
                && !hidClick(.up, atMilliseconds: 3_500_080)
                && hidClick(.down, atMilliseconds: 3_500_090)
                && hidClick(.up, atMilliseconds: 3_500_095)
                && !hidClick(.down, atMilliseconds: 3_500_200)
                && !hidClick(.up, atMilliseconds: 3_500_280),
               "click debounce on HID ticks drops a 10 ms bounce and accepts a click 120 ms later")

        // Keys this app posts are recognised on the event itself. Quit
        // Protection confirms a press by posting a copy of the hardware key
        // down, which keeps both the hardware timestamp and its source process
        // id of 0. KeyboardDebounceTapTests feeds these through the tap handler.
        let ownProcessID = Int64(getpid())
        let hardwareKeyDown = CGEvent(keyboardEventSource: nil, virtualKey: 13, keyDown: true)
        hardwareKeyDown?.setIntegerValueField(.eventSourceUnixProcessID, value: 0)
        hardwareKeyDown?.timestamp = ticks(atMilliseconds: 3_599_990)
        let quitProtectionCopy = hardwareKeyDown?.copy()
        quitProtectionCopy?.setIntegerValueField(.eventSourceUserData, value: OwnKeyEvent.quitProtectionMarker)
        suite.expect(hardwareKeyDown.map(OwnKeyEvent.isPosted) == false,
               "a hardware key press still goes through key debounce")
        suite.expect(quitProtectionCopy?.getIntegerValueField(.eventSourceUnixProcessID) == 0
                && quitProtectionCopy?.timestamp == hardwareKeyDown?.timestamp
                && quitProtectionCopy.map(OwnKeyEvent.isPosted) == true,
               "the Quit Protection copy of a held key is recognised although it keeps the hardware pid and time")
        let snippetSource = CGEventSource(stateID: .hidSystemState)
        snippetSource?.userData = OwnKeyEvent.textSnippetMarker
        let snippetKey = CGEvent(keyboardEventSource: snippetSource, virtualKey: 49, keyDown: true)
        snippetKey?.setIntegerValueField(.eventSourceUnixProcessID, value: 0)
        suite.expect(snippetKey.map(OwnKeyEvent.isPosted) == true,
               "text a snippet retypes is recognised by its source marker alone")
        suite.expect(OwnKeyEvent.isPosted(sourceProcessID: ownProcessID, userData: 0, ownProcessID: ownProcessID)
                && !OwnKeyEvent.isPosted(sourceProcessID: 1, userData: 0, ownProcessID: ownProcessID)
                && !OwnKeyEvent.isPosted(sourceProcessID: 0, userData: 0x564F, ownProcessID: ownProcessID),
               "keys posted by this process skip debounce while other apps' posted keys do not")

        // MARK: Smooth scrolling

        suite.expect(SmoothScrollSupport.ticks(line: 1, fixedPoint: 1.0) == 1.0,
               "a classic wheel tick reads the same from either delta field")
        suite.expect(SmoothScrollSupport.ticks(line: 0, fixedPoint: 0.25) == 0.25,
               "high-resolution wheels keep their fractional ticks when the integer field truncates to zero")
        suite.expect(SmoothScrollSupport.ticks(line: -2, fixedPoint: 0) == -2,
               "a zero fixed-point field falls back to the integer line delta")

        // MARK: Linear scrolling

        suite.expect(ScrollWheelSupport.linesPerNotchRange.contains(ScrollWheelSupport.defaultLinesPerNotch)
                && ScrollWheelSupport.sanitizedLinesPerNotch(0) == ScrollWheelSupport.defaultLinesPerNotch
                && ScrollWheelSupport.sanitizedLinesPerNotch(-4)
                    == ScrollWheelSupport.linesPerNotchRange.lowerBound
                && ScrollWheelSupport.sanitizedLinesPerNotch(500)
                    == ScrollWheelSupport.linesPerNotchRange.upperBound,
               "lines per notch clamps to its range and an unset value means the default")
        suite.expect(ScrollWheelSupport.linearLines(ticks: 1, linesPerNotch: 3) == 3
                && ScrollWheelSupport.linearLines(ticks: 5, linesPerNotch: 3) == 3
                && ScrollWheelSupport.linearLines(ticks: -4, linesPerNotch: 3) == -3,
               "an accelerated wheel event is capped at one notch, whichever way it turns")
        suite.expect(ScrollWheelSupport.linearLines(ticks: 0.25, linesPerNotch: 4) == 1
                && ScrollWheelSupport.linearLines(ticks: 0, linesPerNotch: 3) == 0
                && ScrollWheelSupport.linearLines(ticks: .nan, linesPerNotch: 3) == 0,
               "a high-resolution fraction of a notch keeps its share and nothing invents movement")
        suite.expect(ScrollWheelSupport.continuousTicks(fixedPointDelta: 2, pointDelta: 30) == 3
                && ScrollWheelSupport.continuousTicks(fixedPointDelta: 2, pointDelta: 0) == 2,
               "a continuous wheel's notch count reads from the points apps see, then the fixed-point lines")
        let fastNotch = ScrollWheelSupport.linearDelta(
            ScrollWheelAxisDelta(line: 3, point: 30, fixedPoint: 3),
            isContinuous: false, linesPerNotch: 3, carry: 0)
        // A slow notch as a plain Bluetooth wheel sends it: macOS has shrunk it
        // to a tenth of a line and one point, while its line count reads one.
        let slowNotch = ScrollWheelSupport.linearDelta(
            ScrollWheelAxisDelta(line: -1, point: -1, fixedPoint: -0.1),
            isContinuous: false, linesPerNotch: 3, carry: 0)
        suite.expect(fastNotch.delta.line == 3 && fastNotch.carry == 0 && slowNotch.delta.line == -3,
               "a fast discrete notch and a slow one are written back as the same lines")
        suite.expect(ScrollWheelSupport.discreteTicks(line: 1, fixedPoint: 0.1, point: 1) == 1
                && ScrollWheelSupport.discreteTicks(line: -7, fixedPoint: -7.3, point: -73) == -1
                && ScrollWheelSupport.discreteTicks(line: 0, fixedPoint: 0.25, point: 2) == 0.25
                && ScrollWheelSupport.discreteTicks(line: 0, fixedPoint: 0, point: 10) == 1
                && ScrollWheelSupport.discreteTicks(line: 0, fixedPoint: .nan, point: 0) == 0,
               "a notch uses its line count, then its fraction, then points when the driver leaves both empty")
        let pointOnlyNotch = ScrollWheelSupport.linearDelta(
            ScrollWheelAxisDelta(line: 0, point: 10, fixedPoint: 0),
            isContinuous: false, linesPerNotch: 3, carry: 0)
        suite.expect(pointOnlyNotch.delta.line == 3 && pointOnlyNotch.carry == 0,
                     "a discrete point-only wheel event is not discarded")
        var fractionCarry = 0.0
        var fractionLines: Int64 = 0
        for _ in 0..<4 {
            let part = ScrollWheelSupport.linearDelta(
                ScrollWheelAxisDelta(line: 0, point: 0, fixedPoint: 0.25),
                isContinuous: false, linesPerNotch: 3, carry: fractionCarry)
            fractionCarry = part.carry
            fractionLines += part.delta.line
        }
        suite.expect(fractionLines == 3 && fractionCarry == 0,
               "four quarter-notch events from a high-resolution wheel add up to exactly one notch")
        let reversedNotch = ScrollWheelSupport.linearDelta(
            ScrollWheelAxisDelta(line: -1, point: 0, fixedPoint: -1),
            isContinuous: false, linesPerNotch: 3, carry: 0.75)
        suite.expect(reversedNotch.delta.line == -3 && reversedNotch.carry == 0,
               "a reversal drops the fraction the other direction left behind")
        let continuousNotch = ScrollWheelSupport.linearDelta(
            ScrollWheelAxisDelta(line: 0, point: 40, fixedPoint: 4),
            isContinuous: true, linesPerNotch: 3, carry: 0)
        suite.expect(continuousNotch.delta == ScrollWheelAxisDelta(line: 3, point: 30, fixedPoint: 3)
                && continuousNotch.carry == 0,
               "a continuous wheel event gets all three fields, measured in whole points")
        suite.expect(SmoothScrollSupport.linearContinuousDistance(
                fixedPointDelta: 4, pointDelta: 40,
                step: Double(SmoothScrollSupport.defaultStep), linesPerNotch: 3)
                == SmoothScrollSupport.continuousDistance(
                    fixedPointDelta: 3, pointDelta: 0, step: Double(SmoothScrollSupport.defaultStep)),
               "the glide measures a linear notch as its lines, not the driver's accelerated points")
        let uninstalledInverter = ScrollDirectionPreferences(isAvailable: { $0 != .scrollInverter },
                                                             boolFor: { _ in true },
                                                             stringFor: { _ in nil })
        suite.expect(!uninstalledInverter.invertVertical && !uninstalledInverter.invertHorizontal,
               "an uninstalled inverter flips nothing even with its switches left on")
        let linearName = "com.vorssaint.tests.linear-lines.\(UUID().uuidString)"
        let linearDefaults = UserDefaults(suiteName: linearName)!
        defer { linearDefaults.removePersistentDomain(forName: linearName) }
        var exceptionChecks = 0
        let excepted = { () -> Bool in exceptionChecks += 1; return true }
        let allowed = { () -> Bool in exceptionChecks += 1; return false }
        linearDefaults.set(false, forKey: DefaultsKey.linearScrollEnabled)
        suite.expect(ScrollWheelSupport.linearLinesPerNotch(defaults: linearDefaults, isAvailable: true,
                                                           isExcepted: excepted) == nil
                        && exceptionChecks == 0,
               "linear scrolling switched off never asks the exception list")
        linearDefaults.set(true, forKey: DefaultsKey.linearScrollEnabled)
        linearDefaults.set(5, forKey: DefaultsKey.linearScrollLines)
        suite.expect(ScrollWheelSupport.linearLinesPerNotch(defaults: linearDefaults, isAvailable: false,
                                                           isExcepted: allowed) == nil,
               "an uninstalled feature caps nothing even with its switch left on")
        suite.expect(ScrollWheelSupport.linearLinesPerNotch(defaults: linearDefaults, isAvailable: true,
                                                           isExcepted: excepted) == nil,
               "an app on linear scrolling's own list is left out of the cap")
        suite.expect(ScrollWheelSupport.linearLinesPerNotch(defaults: linearDefaults, isAvailable: true,
                                                           isExcepted: allowed) == 5,
               "both wheel taps read the same lines per notch while linear scrolling applies")
        var smoothEngine = SmoothScrollSupport.Engine()
        smoothEngine.add(vertical: 40, horizontal: 0)
        suite.expect(smoothEngine.remainingVertical == 40,
               "one wheel tick queues one step of glide")
        var scrollTarget = SmoothScrollSupport.TargetLatch()
        let firstScrollTarget = SmoothScrollSupport.Target(
            point: CGPoint(x: 120, y: 240), processID: 41, windowNumber: 100)
        let nextScrollTarget = SmoothScrollSupport.Target(
            point: CGPoint(x: 900, y: 600), processID: 42, windowNumber: 200)
        suite.expect(scrollTarget.update(firstScrollTarget)
                && !scrollTarget.update(firstScrollTarget) && scrollTarget.target == firstScrollTarget,
               "wheel input at the same target can extend the existing glide")
        suite.expect(scrollTarget.update(nextScrollTarget) && scrollTarget.target == nextScrollTarget,
               "fresh wheel input elsewhere replaces the old glide target immediately")
        scrollTarget.reset()
        suite.expect(scrollTarget.target == nil,
               "a finished or cancelled glide releases its target")
        smoothEngine.add(vertical: 80, horizontal: 20)
        suite.expect(smoothEngine.remainingVertical == 120 && smoothEngine.remainingHorizontal == 20,
               "same-direction input adds to what is left on each axis")
        smoothEngine.add(vertical: -40, horizontal: 0)
        suite.expect(smoothEngine.remainingVertical == -40 && smoothEngine.remainingHorizontal == 20,
               "reversing one axis abandons only that axis's old tail")
        let reversedFrame = smoothEngine.advance(
            elapsed: SmoothScrollSupport.frameInterval,
            response: SmoothScrollSupport.defaultResponse
        )
        suite.expect(reversedFrame.vertical < 0 && reversedFrame.horizontal > 0,
               "the first frame after a reversal moves in the new direction immediately")
        // Measured against a scroll view: a one-line tick with Shift moves the
        // content the same way a horizontal delta of the SAME sign does, so
        // the redirect must not flip the tick.
        suite.expect(SmoothScrollSupport.axes(vertical: 2, horizontal: 0, shiftPressed: true)
               == SmoothScrollSupport.Axes(vertical: 0, horizontal: 2),
               "Shift routes a vertical wheel tick sideways keeping its sign")
        suite.expect(SmoothScrollSupport.axes(vertical: -2, horizontal: 0, shiftPressed: true)
               == SmoothScrollSupport.Axes(vertical: 0, horizontal: -2),
               "the Shift redirect keeps the sign in the other direction too")
        suite.expect(SmoothScrollSupport.axes(vertical: 2, horizontal: 0, shiftPressed: false)
               == SmoothScrollSupport.Axes(vertical: 2, horizontal: 0),
               "a wheel tick without Shift keeps its vertical axis")
        suite.expect(SmoothScrollSupport.axes(vertical: 2, horizontal: -1, shiftPressed: true)
               == SmoothScrollSupport.Axes(vertical: 2, horizontal: -1),
               "Shift preserves a wheel event that already carries horizontal movement")
        let defaultFrameDelta = SmoothScrollSupport.frameDelta(
            remaining: 100,
            elapsed: SmoothScrollSupport.frameInterval,
            response: SmoothScrollSupport.defaultResponse
        )
        suite.expect(abs(defaultFrameDelta - 18) < 0.5,
               "the registered response keeps the former default's initial movement")
        suite.expect(SmoothScrollSupport.frameDelta(
            remaining: -100,
            elapsed: SmoothScrollSupport.frameInterval,
            response: SmoothScrollSupport.defaultResponse
        ) < 0,
               "negative glides emit negative frames")
        suite.expect(SmoothScrollSupport.frameDelta(
            remaining: 0.8,
            elapsed: SmoothScrollSupport.frameInterval,
            response: SmoothScrollSupport.defaultResponse
        ) == 0.8,
               "small leftovers flush in one final frame")
        suite.expect(SmoothScrollSupport.frameDelta(
            remaining: 3,
            elapsed: SmoothScrollSupport.frameInterval,
            response: SmoothScrollSupport.defaultResponse
        ) == 1
                && SmoothScrollSupport.frameDelta(
                    remaining: 3,
                    elapsed: SmoothScrollSupport.frameInterval / 2,
                    response: SmoothScrollSupport.defaultResponse
                ) == 0.5,
               "the time-based tail keeps moving at the former default cadence")
        suite.expect(SmoothScrollSupport.frameDelta(
            remaining: 100,
            elapsed: SmoothScrollSupport.frameInterval,
            response: SmoothScrollSupport.responseRange.upperBound
        ) > defaultFrameDelta
                && SmoothScrollSupport.frameDelta(
                    remaining: 100,
                    elapsed: SmoothScrollSupport.frameInterval,
                    response: SmoothScrollSupport.responseRange.lowerBound
                ) < defaultFrameDelta,
               "response changes how quickly the glide follows the wheel")
        suite.expect(SmoothScrollSupport.frameDelta(
            remaining: 100,
            elapsed: 1,
            response: SmoothScrollSupport.defaultResponse
        ) == SmoothScrollSupport.frameDelta(
            remaining: 100,
            elapsed: SmoothScrollSupport.maximumFrameInterval,
            response: SmoothScrollSupport.defaultResponse
        ),
               "a stalled run loop cannot dump the entire tail in one frame")
        suite.expect(SmoothScrollSupport.frameDelta(
            remaining: 0,
            elapsed: SmoothScrollSupport.frameInterval,
            response: SmoothScrollSupport.defaultResponse
        ) == 0,
               "no remaining distance emits nothing")
        suite.expect(SmoothScrollSupport.frameDelta(
            remaining: 40,
            elapsed: .nan,
            response: SmoothScrollSupport.defaultResponse
        ) == 0,
               "an invalid elapsed time cannot corrupt the glide")
        suite.expect(SmoothScrollSupport.sanitizedStep(0) == 40,
               "an unset step falls back to the default")
        suite.expect(SmoothScrollSupport.sanitizedStep(500) == 100,
               "the step clamps to its range")
        suite.expect(SmoothScrollSupport.sanitizedResponse(-1) == SmoothScrollSupport.responseRange.lowerBound
                && SmoothScrollSupport.sanitizedResponse(500) == SmoothScrollSupport.responseRange.upperBound,
               "response clamps damaged preferences to its range")
        suite.expect(SmoothScrollSupport.defaultCoast == 0,
               "coast ships off so every upgrade keeps the exact shipped curve")
        suite.expect(SmoothScrollSupport.sanitizedCoast(-1) == SmoothScrollSupport.coastRange.lowerBound
                && SmoothScrollSupport.sanitizedCoast(500) == SmoothScrollSupport.coastRange.upperBound,
               "coast clamps damaged preferences to its range")
        suite.expect(SmoothScrollSupport.frameDelta(
            remaining: 100,
            elapsed: SmoothScrollSupport.frameInterval,
            response: SmoothScrollSupport.defaultResponse,
            coast: SmoothScrollSupport.defaultCoast
        ) == defaultFrameDelta,
               "zero coast emits exactly the shipped first frame")
        // Coast must slow only the landing. A notch glided at zero coast has
        // to match the shipped engine frame for frame, and at full coast the
        // first frame must stay the shipped one while the glide lasts longer.
        func notchFrames(coast: Int?) -> [Double] {
            var engine = SmoothScrollSupport.Engine()
            engine.add(vertical: 40, horizontal: 0)
            var frames: [Double] = []
            while engine.isActive && frames.count < 600 {
                let frame = coast.map {
                    engine.advance(elapsed: SmoothScrollSupport.frameInterval,
                                   response: SmoothScrollSupport.defaultResponse, coast: $0)
                } ?? engine.advance(elapsed: SmoothScrollSupport.frameInterval,
                                    response: SmoothScrollSupport.defaultResponse)
                frames.append(frame.vertical)
            }
            return frames
        }
        let shippedNotch = notchFrames(coast: nil)
        let fullCoastNotch = notchFrames(coast: SmoothScrollSupport.coastRange.upperBound)
        suite.expect(notchFrames(coast: SmoothScrollSupport.defaultCoast) == shippedNotch,
               "zero coast glides a notch exactly like the shipped engine")
        suite.expect(fullCoastNotch.first == shippedNotch.first
                && fullCoastNotch.count >= shippedNotch.count * 3 / 2
                && abs(fullCoastNotch.reduce(0, +) - 40) < 0.000001,
               "full coast keeps the first frame and lands the same notch later")
        // The landing slows gradually rather than dropping to a flat crawl.
        suite.expect(zip(fullCoastNotch.dropLast(), fullCoastNotch.dropFirst().dropLast())
                .allSatisfy { $0 >= $1 - 0.000001 },
               "full coast never speeds back up before the glide lands")
        var reboundEngine = SmoothScrollSupport.Engine()
        reboundEngine.add(vertical: 40, horizontal: 0)
        for _ in 0..<10 {
            _ = reboundEngine.advance(elapsed: SmoothScrollSupport.frameInterval,
                                      response: SmoothScrollSupport.defaultResponse,
                                      coast: SmoothScrollSupport.coastRange.upperBound)
        }
        let remainingBeforeTick = reboundEngine.remainingVertical
        reboundEngine.add(vertical: 40, horizontal: 0)
        let freshTick = reboundEngine.advance(elapsed: SmoothScrollSupport.frameInterval,
                                              response: SmoothScrollSupport.defaultResponse,
                                              coast: SmoothScrollSupport.coastRange.upperBound)
        suite.expect(abs(freshTick.vertical - SmoothScrollSupport.frameDelta(
                    remaining: remainingBeforeTick + 40,
                    elapsed: SmoothScrollSupport.frameInterval,
                    response: SmoothScrollSupport.defaultResponse)) < 0.000001,
               "a tick during a coasting landing answers at the shipped pace again")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.smoothScrollEnabled] as? Bool == false,
               "smooth scrolling ships off by default")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.scrollInverterHorizontalEnabled] as? Bool == false,
               "horizontal scroll inversion ships off by default")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.scrollInverterHorizontalEnabled),
               "horizontal scroll direction follows settings backups")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.smoothScrollStep] as? Int == 40,
               "smooth scrolling step registers its default")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.smoothScrollResponse] as? Int
                == SmoothScrollSupport.defaultResponse
                && SettingsBackupSupport.exportKeys().contains(DefaultsKey.smoothScrollResponse),
               "smooth scrolling response registers its default and follows settings backups")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.smoothScrollCoast] as? Int
                == SmoothScrollSupport.defaultCoast
                && SettingsBackupSupport.exportKeys().contains(DefaultsKey.smoothScrollCoast),
               "smooth scrolling coast registers its default and follows settings backups")

        var sixtyHertzEngine = SmoothScrollSupport.Engine()
        var oneTwentyHertzEngine = SmoothScrollSupport.Engine()
        sixtyHertzEngine.add(vertical: 80, horizontal: -80)
        oneTwentyHertzEngine.add(vertical: 80, horizontal: -80)
        var sixtyHertzDistance = SmoothScrollSupport.Axes(vertical: 0, horizontal: 0)
        var oneTwentyHertzDistance = SmoothScrollSupport.Axes(vertical: 0, horizontal: 0)
        for _ in 0..<12 {
            let frame = sixtyHertzEngine.advance(
                elapsed: 1.0 / 60.0,
                response: SmoothScrollSupport.defaultResponse
            )
            sixtyHertzDistance = SmoothScrollSupport.Axes(
                vertical: sixtyHertzDistance.vertical + frame.vertical,
                horizontal: sixtyHertzDistance.horizontal + frame.horizontal
            )
        }
        for _ in 0..<24 {
            let frame = oneTwentyHertzEngine.advance(
                elapsed: 1.0 / 120.0,
                response: SmoothScrollSupport.defaultResponse
            )
            oneTwentyHertzDistance = SmoothScrollSupport.Axes(
                vertical: oneTwentyHertzDistance.vertical + frame.vertical,
                horizontal: oneTwentyHertzDistance.horizontal + frame.horizontal
            )
        }
        suite.expect(abs(sixtyHertzDistance.vertical - oneTwentyHertzDistance.vertical) < 0.000001
                && abs(sixtyHertzDistance.horizontal - oneTwentyHertzDistance.horizontal) < 0.000001
                && abs(sixtyHertzEngine.remainingVertical - oneTwentyHertzEngine.remainingVertical) < 0.000001
                && abs(sixtyHertzEngine.remainingHorizontal - oneTwentyHertzEngine.remainingHorizontal) < 0.000001,
               "equal elapsed time produces the same glide at 60 and 120 Hz")

        // Full coast still travels every pixel the wheel asked for, on either
        // cadence: the curve only stretches the response time.
        var coastSixtyHertzEngine = SmoothScrollSupport.Engine()
        var coastOneTwentyHertzEngine = SmoothScrollSupport.Engine()
        coastSixtyHertzEngine.add(vertical: 80, horizontal: -80)
        coastOneTwentyHertzEngine.add(vertical: 80, horizontal: -80)
        var coastSixtyHertzTravelled = SmoothScrollSupport.Axes(vertical: 0, horizontal: 0)
        var coastOneTwentyHertzTravelled = SmoothScrollSupport.Axes(vertical: 0, horizontal: 0)
        for _ in 0..<600 {
            let frame = coastSixtyHertzEngine.advance(
                elapsed: 1.0 / 60.0,
                response: SmoothScrollSupport.defaultResponse,
                coast: SmoothScrollSupport.coastRange.upperBound
            )
            coastSixtyHertzTravelled = SmoothScrollSupport.Axes(
                vertical: coastSixtyHertzTravelled.vertical + frame.vertical,
                horizontal: coastSixtyHertzTravelled.horizontal + frame.horizontal
            )
            if frame.finished { break }
        }
        for _ in 0..<1200 {
            let frame = coastOneTwentyHertzEngine.advance(
                elapsed: 1.0 / 120.0,
                response: SmoothScrollSupport.defaultResponse,
                coast: SmoothScrollSupport.coastRange.upperBound
            )
            coastOneTwentyHertzTravelled = SmoothScrollSupport.Axes(
                vertical: coastOneTwentyHertzTravelled.vertical + frame.vertical,
                horizontal: coastOneTwentyHertzTravelled.horizontal + frame.horizontal
            )
            if frame.finished { break }
        }
        suite.expect(!coastSixtyHertzEngine.isActive && !coastOneTwentyHertzEngine.isActive
                && abs(coastSixtyHertzTravelled.vertical - 80) < 0.001
                && abs(coastSixtyHertzTravelled.horizontal + 80) < 0.001
                && abs(coastOneTwentyHertzTravelled.vertical - 80) < 0.001
                && abs(coastOneTwentyHertzTravelled.horizontal + 80) < 0.001,
               "a full-coast glide lands on the full wheel distance at 60 and 120 Hz")

        suite.expect(FocusFollowsMouseSupport.sanitizedDelay(0)
                == FocusFollowsMouseSupport.delayRange.lowerBound
                && FocusFollowsMouseSupport.sanitizedDelay(4_000)
                == FocusFollowsMouseSupport.delayRange.upperBound,
               "focus follows mouse clamps a damaged delay preference")
        for delay in [100, 250, 1_000, 2_000, 2_500, 3_000] {
            suite.expect(FocusFollowsMouseSupport.sanitizedDelay(delay) == delay,
                   "focus follows mouse preserves a supported delay of \(delay) ms")
        }
        suite.expect(!FocusFollowsMouseSupport.shouldActivate(
            targetWindowID: 42, focusedWindowID: nil, focusedWindowBlocksTarget: false,
            focusedWindowSharesRoot: false, targetAppIsFrontmost: true),
               "hover leaves the active app alone when its focused window cannot be read")
        suite.expect(FocusFollowsMouseSupport.shouldActivate(
            targetWindowID: 42, focusedWindowID: nil, focusedWindowBlocksTarget: false,
            focusedWindowSharesRoot: false, targetAppIsFrontmost: true, focusIsOnDesktop: true),
               "hover leaves the desktop for a Finder window")
        suite.expect(!FocusFollowsMouseSupport.shouldActivate(
            targetWindowID: 42, focusedWindowID: nil, focusedWindowBlocksTarget: false,
            focusedWindowSharesRoot: false, targetAppIsFrontmost: false, focusIsOnDesktop: true),
               "a stale desktop reading cannot bring Finder back to the front")
        suite.expect(!FocusFollowsMouseSupport.shouldActivate(
            targetWindowID: 42, focusedWindowID: 43, focusedWindowBlocksTarget: false,
            focusedWindowSharesRoot: false, targetAppIsFrontmost: true, focusIsOnDesktop: true),
               "a different focused window invalidates the desktop reading")
        suite.expect(!FocusFollowsMouseSupport.shouldActivate(
            targetWindowID: 42, focusedWindowID: 42, focusedWindowBlocksTarget: false,
            focusedWindowSharesRoot: false, targetAppIsFrontmost: true, focusIsOnDesktop: true),
               "hover does not reactivate Finder's focused window")
        suite.expect(!FocusFollowsMouseSupport.shouldActivate(
            targetWindowID: 42, focusedWindowID: 43, focusedWindowBlocksTarget: true,
            focusedWindowSharesRoot: false, targetAppIsFrontmost: true, focusIsOnDesktop: true),
               "desktop focus never overrides a dialog that blocks the hovered window")
        suite.expect(FocusFollowsMouseSupport.focusedWindowIsDesktop(.success, role: "AXScrollArea"),
               "Finder reports its desktop as a focused scroll area")
        for role in ["AXSheet", "AXWindow", "AXUnknown"] {
            suite.expect(!FocusFollowsMouseSupport.focusedWindowIsDesktop(.success, role: role),
                   "a focused \(role) without a window id is not desktop focus")
        }
        suite.expect(!FocusFollowsMouseSupport.focusedWindowIsDesktop(.success, role: nil),
               "a focused element whose role cannot be read is not desktop focus")
        for failure: AXError in [.noValue, .failure, .cannotComplete, .apiDisabled, .attributeUnsupported,
                                 .invalidUIElement, .notImplemented] {
            suite.expect(!FocusFollowsMouseSupport.focusedWindowIsDesktop(failure, role: nil)
                         && !FocusFollowsMouseSupport.focusedWindowIsDesktop(failure, role: "AXScrollArea"),
                   "a failed or empty focused-window read is not desktop focus: \(failure.rawValue)")
        }
        suite.expect(!FocusFollowsMouseSupport.desktopKeepsFocus(.noValue, role: nil),
               "a missing focused window alone cannot prove that the desktop kept focus")
        suite.expect(FocusFollowsMouseSupport.desktopKeepsFocus(.noValue, role: nil, sameGroup: true)
                     && FocusFollowsMouseSupport.desktopKeepsFocus(.success, role: "AXScrollArea", sameGroup: true)
                     && !FocusFollowsMouseSupport.desktopKeepsFocus(.success, role: "AXScrollArea", sameGroup: false),
               "Finder may release its window only while the original desktop group remains focused")
        for role in ["AXWindow", "AXSheet"] {
            suite.expect(!FocusFollowsMouseSupport.desktopKeepsFocus(.success, role: role, sameGroup: true),
                   "a canceled desktop handoff leaves focus on a \(role) the user focused")
        }
        for failure: AXError in [.failure, .cannotComplete, .apiDisabled, .invalidUIElement] {
            suite.expect(!FocusFollowsMouseSupport.desktopKeepsFocus(failure, role: nil, sameGroup: true),
                   "a canceled desktop handoff restores nothing when focus cannot be read: \(failure.rawValue)")
        }
        func desktopSurface(_ id: CGWindowID, pid: pid_t = 20, x: Int = 0,
                            layer: Int = Int(CGWindowLevelForKey(.desktopIconWindow)), alpha: Double = 1) -> [String: Any] {
            [kCGWindowNumber as String: id, kCGWindowOwnerPID as String: pid,
             kCGWindowLayer as String: layer, kCGWindowAlpha as String: alpha,
             kCGWindowBounds as String: ["X": x, "Y": 0, "Width": 100, "Height": 100]]
        }
        let invalidDesktops = [desktopSurface(8, pid: 30), desktopSurface(9, layer: 0),
                               desktopSurface(10, alpha: 0), desktopSurface(0), desktopSurface(11, x: -100)]
        let desktopPoint = CGPoint(x: 20, y: 30)
        suite.expect(FocusFollowsMouseSupport.desktopWindow(in: invalidDesktops, at: desktopPoint, ownerPID: 20) == nil
                     && FocusFollowsMouseSupport.desktopWindow(in: invalidDesktops + [desktopSurface(58)],
                                                               at: desktopPoint, ownerPID: 20) == 58,
               "only Finder's visible desktop surface on the pointer display can receive the loss record")
        suite.expect(!FocusFollowsMouseSupport.shouldActivate(
            targetWindowID: 42, focusedWindowID: 42, focusedWindowBlocksTarget: false,
            focusedWindowSharesRoot: false, targetAppIsFrontmost: true),
               "hover does not reactivate the app's focused window")
        suite.expect(FocusFollowsMouseSupport.shouldActivate(
            targetWindowID: 42, focusedWindowID: 43, focusedWindowBlocksTarget: false,
            focusedWindowSharesRoot: false, targetAppIsFrontmost: true),
               "hover can still switch to another window within the active app")
        suite.expect(!FocusFollowsMouseSupport.shouldActivate(
            targetWindowID: 42, focusedWindowID: 43, focusedWindowBlocksTarget: true,
            focusedWindowSharesRoot: false, targetAppIsFrontmost: true),
               "hover leaves focus on a sheet or modal window that blocks the hovered window")
        suite.expect(!FocusFollowsMouseSupport.shouldActivate(
            targetWindowID: 42, focusedWindowID: 43, focusedWindowBlocksTarget: false,
            focusedWindowSharesRoot: true, targetAppIsFrontmost: true),
               "hover keeps focus within a window and the suggestion list or popover it holds")
        for focusedWindowID: CGWindowID? in [nil, 42, 43] {
            for focusedWindowBlocksTarget in [false, true] {
                for focusedWindowSharesRoot in [false, true] {
                    suite.expect(FocusFollowsMouseSupport.shouldActivate(
                        targetWindowID: 42, focusedWindowID: focusedWindowID,
                        focusedWindowBlocksTarget: focusedWindowBlocksTarget,
                        focusedWindowSharesRoot: focusedWindowSharesRoot, targetAppIsFrontmost: false),
                           "hover can activate a background app regardless of its last focused window")
                }
            }
        }
        // Issue #4939: a window that was just closed still fades out under
        // the pointer, and only its app's window list already leaves it out.
        var listLookups = 0
        let appLists = { (listed: Bool) in { () -> Bool in listLookups += 1; return listed } }
        suite.expect(!FocusFollowsMouseSupport.followsWindow(
            targetWindowID: 42, focusedWindowID: 43, appListsTarget: appLists(false)),
               "hover leaves alone a window its app no longer lists, such as one that was just closed")
        suite.expect(!FocusFollowsMouseSupport.followsWindow(
            targetWindowID: 42, focusedWindowID: nil, appListsTarget: appLists(false)),
               "hover leaves an unlisted window alone when the app names no focused window either")
        suite.expect(FocusFollowsMouseSupport.followsWindow(
            targetWindowID: 42, focusedWindowID: 43, appListsTarget: appLists(true)) && listLookups == 3,
               "hover follows a window its app lists, and asks for the list whenever another window has focus")
        suite.expect(FocusFollowsMouseSupport.followsWindow(
            targetWindowID: 42, focusedWindowID: 42, appListsTarget: appLists(false)) && listLookups == 3,
               "the app's own focused window is followed without reading the window list")
        // Chrome in full screen: browser 1, toolbar overlay 2 attached to it,
        // address bar suggestions 3 attached to the overlay, find bar 4
        // attached to the browser; window 5 is a second browser window.
        let parentWindows: [CGWindowID: CGWindowID] = [2: 1, 3: 2, 4: 1, 7: 8, 8: 7]
        let rootWindowID = { (windowID: CGWindowID) in
            FocusFollowsMouseSupport.rootWindowID(of: windowID) { parentWindows[$0] }
        }
        suite.expect(rootWindowID(3) == 1 && rootWindowID(2) == 1 && rootWindowID(4) == 1 && rootWindowID(1) == 1,
               "child windows lead back to the window they hang from, through an overlay in between")
        suite.expect(rootWindowID(5) == 5 && rootWindowID(5) != rootWindowID(3),
               "another top-level window of the same app keeps a root of its own")
        suite.expect([7, 8].contains(rootWindowID(7)),
               "a cycle in reported parents ends the walk instead of hanging hover")
        suite.expect(FocusFollowsMouseSupport.rootWindowID(of: 9) { _ in kCGNullWindowID } == 9,
               "a null parent means the window is attached to nothing")
        suite.expect(FocusFollowsMouseSupport.shouldRestoreFocus(
            to: 42, reportedFocusedWindowID: 42, appIsFrontmost: true),
               "a canceled handoff gives focus back to the window that still holds it")
        suite.expect(!FocusFollowsMouseSupport.shouldRestoreFocus(
            to: 42, reportedFocusedWindowID: nil, appIsFrontmost: true),
               "a canceled handoff restores nothing when the focused window cannot be read")
        suite.expect(!FocusFollowsMouseSupport.shouldRestoreFocus(
            to: 42, reportedFocusedWindowID: 43, appIsFrontmost: true),
               "a canceled handoff leaves focus on a window the user clicked")
        suite.expect(!FocusFollowsMouseSupport.shouldRestoreFocus(
            to: 42, reportedFocusedWindowID: 42, appIsFrontmost: false),
               "a canceled handoff leaves focus alone once another app is in front")
        var focusFollowsMouseState = FocusFollowsMouseState()
        suite.expect(!focusFollowsMouseState.hasPendingEvaluation,
               "focus follows mouse starts without work to poll")
        focusFollowsMouseState.recordMovement(to: CGPoint(x: 40, y: 70), at: 10)
        suite.expect(focusFollowsMouseState.nextEvaluation(at: 10.20, delayMilliseconds: 250) == nil
                && focusFollowsMouseState.hasPendingEvaluation,
               "focus follows mouse waits for the pointer to settle")
        let settledFocus = focusFollowsMouseState.nextEvaluation(at: 10.25, delayMilliseconds: 250)
        suite.expect(settledFocus?.point == CGPoint(x: 40, y: 70)
                && settledFocus.map(focusFollowsMouseState.isCurrent) == true,
               "focus follows mouse evaluates the settled pointer once")
        suite.expect(focusFollowsMouseState.nextEvaluation(at: 11, delayMilliseconds: 250) == nil,
               "focus follows mouse does not refocus without new movement")
        suite.expect(!focusFollowsMouseState.hasPendingEvaluation,
               "a consumed focus evaluation leaves no work to poll while its lookup finishes")
        focusFollowsMouseState.recordMovement(to: CGPoint(x: 90, y: 20), at: 12)
        suite.expect(settledFocus.map(focusFollowsMouseState.isCurrent) == false
                && focusFollowsMouseState.hasPendingEvaluation,
               "a stale window lookup cannot focus after the pointer moves")
        focusFollowsMouseState.recordMovement(to: CGPoint(x: 100, y: 20), at: 12.2)
        suite.expect(focusFollowsMouseState.nextEvaluation(at: 12.25, delayMilliseconds: 250) == nil
                && focusFollowsMouseState.hasPendingEvaluation,
               "new movement restarts the settling delay without dropping pending work")
        suite.expect(focusFollowsMouseState.nextEvaluation(at: 13, delayMilliseconds: 250)?.point
                == CGPoint(x: 100, y: 20),
               "a deferred focus check can consume the settled target after input protections lift")
        focusFollowsMouseState.recordMovement(to: CGPoint(x: 110, y: 20), at: 14)
        focusFollowsMouseState.reset()
        suite.expect(focusFollowsMouseState.point == nil && !focusFollowsMouseState.hasPendingEvaluation,
               "space and wake resets discard the old pointer target")
        var dwellState = FocusFollowsMouseState()
        dwellState.recordMovement(to: CGPoint(x: 10, y: 10), at: 20, windowID: 1)
        dwellState.recordMovement(to: CGPoint(x: 30, y: 10), at: 20.2, windowID: 1)
        let dwellFocus = dwellState.nextEvaluation(at: 20.25, delayMilliseconds: 250)
        suite.expect(dwellFocus?.point == CGPoint(x: 30, y: 10),
               "without a raise, moving within a window does not restart the delay")
        dwellState.recordMovement(to: CGPoint(x: 50, y: 10), at: 20.3, windowID: 1)
        suite.expect(!dwellState.hasPendingEvaluation && dwellFocus.map(dwellState.isCurrent) == true,
               "without a raise, moving within a window neither asks again nor cancels the lookup")
        if let dwellFocus { dwellState.finishEvaluation(dwellFocus, succeeded: true) }
        dwellState.recordMovement(to: CGPoint(x: 60, y: 10), at: 20.35, windowID: 1)
        suite.expect(!dwellState.hasPendingEvaluation
                && dwellState.nextEvaluation(at: 20.38, delayMilliseconds: 250) == nil,
               "a completed focus needs no further lookup while the pointer stays in its window")
        dwellState.recordMovement(to: CGPoint(x: 70, y: 10), at: 20.4, windowID: 2)
        suite.expect(dwellState.nextEvaluation(at: 20.6, delayMilliseconds: 250) == nil
                && dwellState.nextEvaluation(at: 20.65, delayMilliseconds: 250)?.point
                    == CGPoint(x: 70, y: 10),
               "without a raise, entering another window restarts the delay")

        var cancelledFocusState = FocusFollowsMouseState()
        cancelledFocusState.recordMovement(to: CGPoint(x: 10, y: 10), at: 30, windowID: 1)
        let cancelledFocus = cancelledFocusState.nextEvaluation(at: 30.3, delayMilliseconds: 250)
        if let cancelledFocus { cancelledFocusState.finishEvaluation(cancelledFocus, succeeded: false) }
        suite.expect(cancelledFocus != nil && !cancelledFocusState.hasPendingEvaluation
                && cancelledFocusState.nextEvaluation(at: 31, delayMilliseconds: 250) == nil,
               "a failed lookup or canceled handoff does not poll again without movement")
        cancelledFocusState.recordMovement(to: CGPoint(x: 20, y: 10), at: 31, windowID: 1)
        suite.expect(cancelledFocusState.hasPendingEvaluation
                && cancelledFocusState.nextEvaluation(at: 31.1, delayMilliseconds: 250) == nil,
               "movement in the same window rearms a canceled focus with a fresh delay")
        let retriedFocus = cancelledFocusState.nextEvaluation(at: 31.3, delayMilliseconds: 250)
        suite.expect(retriedFocus?.point == CGPoint(x: 20, y: 10)
                && cancelledFocus.map(cancelledFocusState.isCurrent) == false
                && retriedFocus.map(cancelledFocusState.isCurrent) == true,
               "retrying a canceled focus uses the latest pointer and rejects the old attempt")

        var movingFocusState = FocusFollowsMouseState()
        movingFocusState.recordMovement(to: CGPoint(x: 10, y: 10), at: 40, windowID: 1)
        let movingFocus = movingFocusState.nextEvaluation(at: 40.3, delayMilliseconds: 250)
        movingFocusState.recordMovement(to: CGPoint(x: 20, y: 10), at: 40.4, windowID: 1)
        movingFocusState.recordMovement(to: CGPoint(x: 30, y: 10), at: 40.5, windowID: 1)
        suite.expect(movingFocusState.nextEvaluation(at: 40.6, delayMilliseconds: 250) == nil,
               "movement during a focus lookup never launches another lookup alongside it")
        if let movingFocus { movingFocusState.finishEvaluation(movingFocus, succeeded: false) }
        suite.expect(movingFocusState.hasPendingEvaluation
                && movingFocusState.nextEvaluation(at: 40.7, delayMilliseconds: 250) == nil,
               "canceling a lookup preserves movement that arrived while it was running")
        let movedRetry = movingFocusState.nextEvaluation(at: 40.8, delayMilliseconds: 250)
        suite.expect(movedRetry?.point == CGPoint(x: 30, y: 10)
                && movedRetry.map(movingFocusState.isCurrent) == true,
               "movement during a canceled handoff retries with the latest position after its delay")
        let retryInFlight = movingFocusState
        if let movingFocus {
            movingFocusState.finishEvaluation(movingFocus, succeeded: true)
            movingFocusState.finishEvaluation(movingFocus, succeeded: false)
        }
        suite.expect(movingFocusState == retryInFlight,
               "late completion from an older focus attempt cannot finish or cancel its replacement")

        movingFocusState.recordMovement(to: CGPoint(x: 70, y: 10), at: 41, windowID: 2)
        let nextWindowState = movingFocusState
        if let movedRetry { movingFocusState.finishEvaluation(movedRetry, succeeded: false) }
        suite.expect(movingFocusState == nextWindowState && movingFocusState.hasPendingEvaluation,
               "canceling an old window lookup leaves the new window's delay intact")
        let beforeStop = movingFocusState.nextEvaluation(at: 41.3, delayMilliseconds: 250)
        movingFocusState.reset()
        if let beforeStop { movingFocusState.finishEvaluation(beforeStop, succeeded: false) }
        suite.expect(beforeStop != nil && movingFocusState.point == nil
                && !movingFocusState.hasPendingEvaluation,
               "a canceled handoff after stop or reset cannot rearm focus work")
        var longDelayFocusState = FocusFollowsMouseState()
        longDelayFocusState.recordMovement(to: CGPoint(x: 40, y: 70), at: 20)
        suite.expect(longDelayFocusState.nextEvaluation(at: 21, delayMilliseconds: 3_000) == nil
                && longDelayFocusState.nextEvaluation(at: 22.99, delayMilliseconds: 3_000) == nil
                && longDelayFocusState.hasPendingEvaluation,
               "a three-second focus delay does not activate the window early")
        suite.expect(longDelayFocusState.nextEvaluation(at: 23, delayMilliseconds: 3_000)?.point
                == CGPoint(x: 40, y: 70),
               "a three-second focus delay evaluates the window once the full delay passes")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.focusFollowsMouseEnabled] as? Bool == false
                && Defaults.registeredDefaults[DefaultsKey.focusFollowsMouseDelay] as? Int
                    == FocusFollowsMouseSupport.defaultDelayMilliseconds,
               "focus follows mouse ships off with a safe delay")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.focusFollowsMouseDelay),
               "focus follows mouse preferences follow settings backups")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.focusFollowsMouseRaise] as? Bool == true
                && Defaults.registeredDefaults[DefaultsKey.focusFollowsMouseWaitForStop] as? Bool == true
                && SettingsBackupSupport.exportKeys().contains(DefaultsKey.focusFollowsMouseRaise)
                && SettingsBackupSupport.exportKeys().contains(DefaultsKey.focusFollowsMouseWaitForStop),
               "focus follows mouse keeps raising and waiting for the pointer to stop by default, and backs up both")
        let focusFollowsMouseServiceSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/Services/FocusFollowsMouse/FocusFollowsMouseService.swift",
            encoding: .utf8)) ?? ""
        suite.expect(focusFollowsMouseServiceSource.contains(".leftMouseDragged")
                && focusFollowsMouseServiceSource.contains(".rightMouseDragged")
                && focusFollowsMouseServiceSource.contains(".otherMouseDragged")
                && focusFollowsMouseServiceSource.contains("NSEvent.pressedMouseButtons == 0"),
               "focus follows mouse tracks drags and checks every held mouse button")
        suite.expect(focusFollowsMouseServiceSource.contains("excludesPointerTarget(")
                && focusFollowsMouseServiceSource.contains(
                    ".focusFollowsMouse, at: evaluation.point"),
               "focus follows mouse leaves selected apps alone before querying Accessibility")
        suite.expect(focusFollowsMouseServiceSource.contains("SessionActivity.shared.onChange")
                && focusFollowsMouseServiceSource.contains(
                    "sessionIsActive: SessionActivity.shared.isActive")
                && focusFollowsMouseServiceSource.contains("AXIsProcessTrusted()"),
               "focus follows mouse owns no monitor or timer in a switched-away or untrusted session")
        suite.expect(!focusFollowsMouseServiceSource.isEmpty
                && !focusFollowsMouseServiceSource.contains("AXUIElementCreateSystemWide"),
               "focus follows mouse cannot re-enter its own Accessibility tree through a global hit test")
        suite.expect(focusFollowsMouseServiceSource.contains(
                "!SpaceWindowBridge.isParkedOnHiddenSpace(target.windowID)"),
               "focus follows mouse never hands a window on a hidden Space to the activator, which would travel")
        suite.expect(focusFollowsMouseServiceSource.contains(
                "WindowActivator.supersedePendingActivations(for: target.processID)"),
               "focus without raise stops the passes a switcher jump left pending, as the raising path does")
        suite.expect(focusFollowsMouseServiceSource.contains("guard FocusFollowsMouseSupport.followsWindow(")
                && focusFollowsMouseServiceSource.contains(
                    "targetWindowID: windowID, focusedWindowID: focusedWindowID,")
                && focusFollowsMouseServiceSource.contains(
                    "appListsTarget: { AXWindowResolver.element(for: windowID, in: application) != nil })"),
               "hover asks the app's window list for the hovered window before it names a target")
        // Issue #3231: the hovered window and the focused one are compared by
        // the window each hangs from, as the window server reports it.
        suite.expect(focusFollowsMouseServiceSource.contains(
                "focusedWindowSharesRoot: target.focusedWindowSharesRoot,")
                && focusFollowsMouseServiceSource.contains(
                    "$0 != windowID && Self.rootWindowID(of: $0) == Self.rootWindowID(of: windowID)")
                && focusFollowsMouseServiceSource.contains(
                    "parentWindowID: SpaceWindowBridge.parentWindowID(of:)"),
               "hover asks the window server whether the hovered and focused windows hang from the same window")

        // A wheel that reports continuously already measures in points, and
        // that field is the one to trust; the line field only fills in for a
        // movement too small to register as a whole point.
        suite.expect(ScrollWheelSupport.pointsPerLine == 10,
               "one scroll line spans ten points")
        suite.expect(SmoothScrollSupport.continuousDistance(
            fixedPointDelta: 4.0, pointDelta: 40, step: 40) == 40,
               "the default step travels the same distance the event asked for")
        suite.expect(SmoothScrollSupport.continuousDistance(
            fixedPointDelta: 4.0, pointDelta: 12, step: 40) == 12,
               "the point field wins, so no assumption about points per line is made")
        suite.expect(SmoothScrollSupport.continuousDistance(
            fixedPointDelta: 4.0, pointDelta: 40, step: 20) == 20,
               "a shorter step halves the distance of a continuous wheel")
        suite.expect(SmoothScrollSupport.continuousDistance(
            fixedPointDelta: 4.0, pointDelta: 40, step: 100) == 100,
               "a longer step stretches the distance of a continuous wheel")
        suite.expect(SmoothScrollSupport.continuousDistance(
            fixedPointDelta: -0.5, pointDelta: -5, step: 40) == -5,
               "direction survives the conversion")
        suite.expect(SmoothScrollSupport.continuousDistance(
            fixedPointDelta: 0.35, pointDelta: 0, step: 40) == 3.5,
               "a movement below one whole point still glides")
        suite.expect(SmoothScrollSupport.continuousDistance(
            fixedPointDelta: 0, pointDelta: 12, step: 40) == 12,
               "a driver that fills in only whole points still glides")
        suite.expect(SmoothScrollSupport.continuousDistance(
            fixedPointDelta: 0, pointDelta: 0, step: 40) == 0,
               "an empty event asks for no distance")
        suite.expect(SmoothScrollSupport.continuousDistance(
            fixedPointDelta: .nan, pointDelta: 0, step: 40) == 0,
               "a nonsense delta asks for no distance")

        // The continuous path scales by the step itself and then hands the
        // budget a step of one. Scaling in both places would square the
        // setting, so pin that the budget equals the distance.
        for continuousStep in [20.0, 40.0, 100.0] {
            let distance = SmoothScrollSupport.continuousDistance(
                fixedPointDelta: 4.0, pointDelta: 40, step: continuousStep)
            var engine = SmoothScrollSupport.Engine()
            engine.add(vertical: distance, horizontal: 0)
            suite.expect(engine.remainingVertical == distance,
                   "the step scales a continuous wheel exactly once")
        }

        var exactDistanceEngine = SmoothScrollSupport.Engine()
        exactDistanceEngine.add(vertical: 40.4, horizontal: -17.3)
        var exactVertical = 0.0
        var exactHorizontal = 0.0
        for _ in 0..<600 {
            if !exactDistanceEngine.isActive { break }
            let frame = exactDistanceEngine.advance(
                elapsed: 1.0 / 120.0,
                response: SmoothScrollSupport.responseRange.lowerBound
            )
            exactVertical += frame.vertical
            exactHorizontal += frame.horizontal
        }
        suite.expect(!exactDistanceEngine.isActive
                && abs(exactVertical - 40.4) < 0.000001
                && abs(exactHorizontal + 17.3) < 0.000001,
               "the engine spends the exact distance on both axes")

        // Fractions are carried instead of rounded away, so the glide
        // delivers the whole distance it was given.
        var carriedTotal: Double = 0
        var carry: Double = 0
        for _ in 0..<10 {
            let frame = SmoothScrollSupport.wholePixels(0.6, carry: carry)
            carriedTotal += frame.pixels
            carry = frame.carry
        }
        suite.expect(abs(carriedTotal + carry - 6) < 0.000001,
               "ten six-tenths of a pixel are all still there, posted or waiting")
        suite.expect(carriedTotal >= 5,
               "never more than one pixel is left waiting")
        suite.expect(SmoothScrollSupport.wholePixels(0.4, carry: 0).pixels == 0,
               "a fraction alone posts nothing yet")
        suite.expect(SmoothScrollSupport.wholePixels(0.4, carry: 0).carry == 0.4,
               "the fraction is kept for the next frame")
        suite.expect(SmoothScrollSupport.wholePixels(-1.5, carry: 0).pixels == -1,
               "negative frames keep their whole pixels")
        suite.expect(SmoothScrollSupport.wholePixels(-1.5, carry: 0).carry == -0.5,
               "negative frames carry their fraction")
        suite.expect(SmoothScrollSupport.wholePixels(.infinity, carry: 0).pixels == 0,
               "an impossible frame posts nothing")
        suite.expect(SmoothScrollSupport.finalPixels(0.4, carry: 0.3) == 1,
               "the landing frame spends the leftover instead of dropping it")
        suite.expect(SmoothScrollSupport.finalPixels(-0.4, carry: -0.3) == -1,
               "the landing frame spends it in either direction")
        suite.expect(SmoothScrollSupport.finalPixels(0.2, carry: 0) == 0,
               "a landing frame with almost nothing left posts nothing")
        suite.expect(SmoothScrollSupport.finalPixels(.infinity, carry: 0) == 0,
               "an impossible landing frame posts nothing")
        suite.expect(SmoothScrollSupport.carry(0.6, continuing: 5) == 0.6,
               "leftovers survive while the direction holds")
        suite.expect(SmoothScrollSupport.carry(0.6, continuing: -5) == 0,
               "reversing direction drops the leftovers")
        suite.expect(SmoothScrollSupport.carry(0.6, continuing: 0) == 0.6,
               "an empty event leaves the leftovers alone")
        var roundedEngine = SmoothScrollSupport.Engine()
        roundedEngine.add(vertical: 40.4, horizontal: 0)
        var roundedCarry = 0.0
        var roundedDistance = 0.0
        for _ in 0..<600 {
            if !roundedEngine.isActive { break }
            let frame = roundedEngine.advance(
                elapsed: 1.0 / 120.0,
                response: SmoothScrollSupport.defaultResponse
            )
            if frame.finished {
                roundedDistance += SmoothScrollSupport.finalPixels(frame.vertical, carry: roundedCarry)
                roundedCarry = 0
            } else {
                let output = SmoothScrollSupport.wholePixels(frame.vertical, carry: roundedCarry)
                roundedDistance += output.pixels
                roundedCarry = output.carry
            }
        }
        suite.expect(abs(roundedDistance - 40.4) <= 0.5,
               "posted whole-point frames land within half a point of the requested distance")

        // MARK: Window move and resize gestures

        suite.expect(WindowGestureSupport.modifiers(from: nil) == [.control, .command],
               "window gestures fall back to control-command")
        suite.expect(WindowGestureSupport.modifiers(from: "option+shift") == [.option],
               "shift stays reserved for trackpad resizing")
        suite.expect(WindowGestureSupport.modifiers(from: "shift") == [.control, .command],
               "shift alone never takes over ordinary system dragging")
        suite.expect(WindowGestureSupport.modifiers(from: "invalid") == [.control, .command],
               "corrupt window gesture modifiers fall back safely")
        suite.expect(WindowGestureSupport.storageValue(for: [.command, .control]) == "control+command",
               "window gesture modifiers serialize in stable order")
        suite.expect(WindowGestureSupport.modifiersMatch(eventFlags: [.maskControl, .maskCommand],
                                                   expected: [.control, .command]),
               "window gestures match their exact modifier chord")
        suite.expect(!WindowGestureSupport.modifiersMatch(eventFlags: [.maskControl, .maskCommand, .maskShift],
                                                    expected: [.control, .command]),
               "the resize chord does not trigger window movement")
        let resizeModifiers = WindowGestureSupport.resizeModifiers(from: [.control, .command])
        suite.expect(resizeModifiers == [.control, .shift, .command],
               "trackpad resizing adds shift to the chosen move chord")
        suite.expect(WindowGestureSupport.modifiersMatch(eventFlags: [.maskControl, .maskCommand, .maskShift],
                                                   expected: resizeModifiers),
               "trackpad resizing matches its exact primary-drag chord")
        suite.expect(!WindowGestureSupport.modifiersMatch(eventFlags: [.maskControl, .maskCommand, .maskShift, .maskAlternate],
                                                    expected: resizeModifiers),
               "unexpected extra modifiers do not trigger trackpad resizing")
        suite.expect(WindowGestureSupport.movedOrigin(from: CGPoint(x: 100, y: 80),
                                                pointerStart: CGPoint(x: 300, y: 200),
                                                pointerNow: CGPoint(x: 345, y: 175))
               == CGPoint(x: 145, y: 55),
               "window movement follows the full pointer delta")
        let gestureFrame = CGRect(x: 100, y: 80, width: 600, height: 420)
        suite.expect(WindowGestureSupport.resizeEdges(at: CGPoint(x: 110, y: 90), in: gestureFrame)
               == [.left, .top],
               "a top-left press resizes from both matching edges")
        suite.expect(WindowGestureSupport.resizeEdges(at: CGPoint(x: 400, y: 90), in: gestureFrame)
               == [.top],
               "a top-center press resizes only the top edge")
        suite.expect(!WindowGestureSupport.resizeEdges(at: CGPoint(x: 400, y: 290), in: gestureFrame).isEmpty,
               "the center region always chooses a usable nearest edge")
        suite.expect(WindowGestureSupport.resizedFrame(from: gestureFrame,
                                                 pointerStart: CGPoint(x: 110, y: 90),
                                                 pointerNow: CGPoint(x: 160, y: 120),
                                                 edges: [.left, .top])
               == CGRect(x: 150, y: 110, width: 550, height: 390),
               "top-left resizing keeps the opposite corner anchored")
        suite.expect(WindowGestureSupport.resizedFrame(from: gestureFrame,
                                                 pointerStart: CGPoint(x: 690, y: 490),
                                                 pointerNow: CGPoint(x: 760, y: 540),
                                                 edges: [.right, .bottom])
               == CGRect(x: 100, y: 80, width: 670, height: 470),
               "bottom-right resizing grows in both axes")
        suite.expect(WindowGestureSupport.resizedFrame(from: gestureFrame,
                                                 pointerStart: CGPoint(x: 100, y: 80),
                                                 pointerNow: CGPoint(x: 900, y: 700),
                                                 edges: [.left, .top])
               == CGRect(x: 580, y: 420, width: 120, height: 80),
               "gesture minimum size keeps the far corner fixed")
        suite.expect(WindowGestureSupport.anchoredOrigin(original: gestureFrame,
                                                   requestedOrigin: CGPoint(x: 580, y: 420),
                                                   acceptedSize: CGSize(width: 260, height: 180),
                                                   edges: [.left, .top])
               == CGPoint(x: 440, y: 320),
               "an app-specific minimum size keeps the opposite corner anchored")
        suite.expect(WindowGestureSupport.anchoredOrigin(original: gestureFrame,
                                                   requestedOrigin: gestureFrame.origin,
                                                   acceptedSize: CGSize(width: 760, height: 540),
                                                   edges: [.right, .bottom])
               == gestureFrame.origin,
               "right and bottom resizing keep the original window origin")
        suite.expect(WindowGestureSupport.anchoredOriginIfNeeded(original: gestureFrame,
                                                           requestedOrigin: gestureFrame.origin,
                                                           acceptedSize: CGSize(width: 760, height: 540),
                                                           edges: [.right, .bottom]) == nil,
               "right and bottom resizing never adds a redundant position mutation")
        suite.expect(WindowGestureSupport.anchoredOriginIfNeeded(original: gestureFrame,
                                                           requestedOrigin: CGPoint(x: 580, y: 420),
                                                           acceptedSize: CGSize(width: 260, height: 180),
                                                           edges: [.left, .top])
               == CGPoint(x: 440, y: 320),
               "left and top resizing reanchors only after the accepted size is known")

        // MARK: Click versus drag custody (issue #321)

        let slopOrigin = CGPoint(x: 100, y: 80)
        suite.expect(!WindowGestureSupport.exceedsDragSlop(from: slopOrigin, to: slopOrigin),
               "a press that never moves stays a click")
        suite.expect(!WindowGestureSupport.exceedsDragSlop(from: slopOrigin, to: CGPoint(x: 106, y: 80)),
               "movement exactly at the slop still counts as a click")
        suite.expect(WindowGestureSupport.exceedsDragSlop(from: slopOrigin, to: CGPoint(x: 106.1, y: 80)),
               "movement past the slop becomes a window gesture")
        suite.expect(!WindowGestureSupport.exceedsDragSlop(from: slopOrigin, to: CGPoint(x: 94, y: 80)),
               "the slop is symmetric in both directions")
        suite.expect(WindowGestureSupport.exceedsDragSlop(from: slopOrigin, to: CGPoint(x: 105, y: 85)),
               "diagonal movement is measured as a distance, not per axis")
        suite.expect(!WindowGestureSupport.exceedsDragSlop(from: slopOrigin, to: CGPoint(x: 95, y: 77)),
               "hand jitter under the slop keeps the click")

        suite.expect(WindowGestureSupport.decide(state: .idle,
                                           input: .buttonDown(sameButton: false, chordMatched: false)) == .passThrough,
               "a press without the chord is never touched")
        suite.expect(WindowGestureSupport.decide(state: .idle,
                                           input: .buttonDown(sameButton: false, chordMatched: true)) == .arm,
               "a press with the chord is only held, not taken")
        suite.expect(WindowGestureSupport.decide(state: .idle,
                                           input: .buttonDragged(tracked: false, pastSlop: true)) == .passThrough,
               "movement with nothing held is never touched")
        suite.expect(WindowGestureSupport.decide(state: .idle, input: .buttonUp(tracked: false)) == .passThrough,
               "a release with nothing held is never touched")
        suite.expect(WindowGestureSupport.decide(state: .idle,
                                           input: .tapDisabled(buttonStillDown: false)) == .passThrough,
               "an idle tap has nothing to give back when it is switched off")

        suite.expect(WindowGestureSupport.decide(state: .pending,
                                           input: .buttonDragged(tracked: true, pastSlop: false)) == .hold,
               "jitter under the slop keeps the press held")
        suite.expect(WindowGestureSupport.decide(state: .pending,
                                           input: .buttonDragged(tracked: true, pastSlop: true)) == .promote,
               "movement past the slop turns the held press into a gesture")
        suite.expect(WindowGestureSupport.decide(state: .pending,
                                           input: .buttonDragged(tracked: false, pastSlop: true)) == .flushThenPass,
               "movement of another button gives the held press back")
        suite.expect(WindowGestureSupport.decide(state: .pending, input: .buttonUp(tracked: true)) == .replayThenPass,
               "a release without movement gives the whole click back to the app")
        suite.expect(WindowGestureSupport.decide(state: .pending, input: .buttonUp(tracked: false)) == .flushThenPass,
               "a release of another button gives the held press back")
        suite.expect(WindowGestureSupport.decide(state: .pending,
                                           input: .buttonDown(sameButton: true, chordMatched: true)) == .restartAsIdle,
               "the same button pressing again replaces a held press whose release went missing")
        suite.expect(WindowGestureSupport.decide(state: .pending,
                                           input: .buttonDown(sameButton: true, chordMatched: false)) == .restartAsIdle,
               "a stale held press is cleared even when the new press has no chord")
        suite.expect(WindowGestureSupport.decide(state: .pending,
                                           input: .buttonDown(sameButton: false, chordMatched: true)) == .flushThenRestart,
               "a second button gives the first press back instead of eating it")
        suite.expect(WindowGestureSupport.decide(state: .pending,
                                           input: .buttonDown(sameButton: false, chordMatched: false)) == .flushThenRestart,
               "a second button without the chord also gives the first press back")
        suite.expect(WindowGestureSupport.decide(state: .pending, input: .otherEvent) == .flushThenPass,
               "anything unexpected gives the held press back")
        suite.expect(WindowGestureSupport.decide(state: .pending,
                                           input: .tapDisabled(buttonStillDown: true)) == .flushThenPass,
               "a tap switched off while the button is still down gives the click back")
        suite.expect(WindowGestureSupport.decide(state: .pending,
                                           input: .tapDisabled(buttonStillDown: false)) == .dropState,
               "a press whose release already reached the app is never handed back pressed")
        suite.expect(WindowGestureSupport.decide(state: .pending, input: .accessibilityLost) == .flushThenPass,
               "losing Accessibility mid press still gives the click back")

        suite.expect(WindowGestureSupport.decide(state: .active,
                                           input: .buttonDragged(tracked: true, pastSlop: false)) == .applyMove,
               "a running gesture keeps following the pointer")
        suite.expect(WindowGestureSupport.decide(state: .active, input: .buttonUp(tracked: true)) == .applyFinish,
               "releasing ends a running gesture")
        suite.expect(WindowGestureSupport.decide(state: .active, input: .buttonUp(tracked: false)) == .passThrough,
               "another button is never swallowed by a running gesture")
        suite.expect(WindowGestureSupport.decide(state: .active, input: .otherEvent) == .passThrough,
               "a running gesture never swallows unrelated events")
        suite.expect(WindowGestureSupport.decide(state: .active,
                                           input: .tapDisabled(buttonStillDown: true)) == .dropState,
               "a gesture that already took the press has nothing to give back")
        suite.expect(WindowGestureSupport.decide(state: .active, input: .accessibilityLost) == .dropState,
               "losing Accessibility mid gesture drops it without a phantom click")

        // No path may invent a release, and every held press is given back
        // exactly once: only these decisions replay, and none of them can be
        // reached twice for the same press.
        let allInputs: [WindowGestureInput] = [
            .buttonDown(sameButton: true, chordMatched: true),
            .buttonDown(sameButton: true, chordMatched: false),
            .buttonDown(sameButton: false, chordMatched: true),
            .buttonDown(sameButton: false, chordMatched: false),
            .buttonDragged(tracked: true, pastSlop: true),
            .buttonDragged(tracked: true, pastSlop: false),
            .buttonDragged(tracked: false, pastSlop: true),
            .buttonDragged(tracked: false, pastSlop: false),
            .buttonUp(tracked: true), .buttonUp(tracked: false),
            .otherEvent, .tapDisabled(buttonStillDown: true),
            .tapDisabled(buttonStillDown: false), .accessibilityLost,
        ]
        var pendingExits = 0
        var pendingReplays = 0
        for input in allInputs {
            let decision = WindowGestureSupport.decide(state: .pending, input: input)
            if decision != .hold {
                pendingExits += 1
                if decision == .replayThenPass || decision == .flushThenPass
                    || decision == .flushThenRestart { pendingReplays += 1 }
            }
            let replaying: [WindowGestureDecision] = [.replayThenPass, .flushThenPass, .flushThenRestart]
            suite.expect(!replaying.contains(WindowGestureSupport.decide(state: .idle, input: input)),
                   "nothing is ever replayed while no press is held")
            suite.expect(!replaying.contains(WindowGestureSupport.decide(state: .active, input: input)),
                   "a press already spent on a gesture is never replayed")
        }
        suite.expect(pendingExits == 13 && pendingReplays == 9,
               "every way out of a held press either promotes it, replaces it or gives it back")

        // MARK: Directional pointer layout

        let dirOrigin = CGPoint(x: 200, y: 200)
        suite.expect(WindowDirectionalGestureSupport.action(from: dirOrigin, to: dirOrigin) == nil,
               "stationary pointer does not trigger directional layout")
        suite.expect(WindowDirectionalGestureSupport.action(from: dirOrigin, to: CGPoint(x: 220, y: 200)) == nil,
               "pointer movement below activation distance produces no action")
        suite.expect(WindowDirectionalGestureSupport.action(from: dirOrigin, to: CGPoint(x: 240, y: 200)) == .rightHalf,
               "moving right triggers right half")
        suite.expect(WindowDirectionalGestureSupport.action(from: dirOrigin, to: CGPoint(x: 350, y: 200)) == .rightHalf,
               "fast long flick right triggers right half reliably")
        suite.expect(WindowDirectionalGestureSupport.action(from: dirOrigin, to: CGPoint(x: 160, y: 200)) == .leftHalf,
               "moving left triggers left half")
        suite.expect(WindowDirectionalGestureSupport.action(from: dirOrigin, to: CGPoint(x: 200, y: 240)) == .topHalf,
               "moving up triggers top half")
        suite.expect(WindowDirectionalGestureSupport.action(from: dirOrigin, to: CGPoint(x: 200, y: 350)) == .topHalf,
               "fast long flick up triggers top half reliably")
        suite.expect(WindowDirectionalGestureSupport.action(from: dirOrigin, to: CGPoint(x: 200, y: 160)) == .bottomHalf,
               "moving down triggers bottom half")
        suite.expect(WindowDirectionalGestureSupport.action(from: dirOrigin, to: CGPoint(x: 200, y: 50)) == .bottomHalf,
               "fast long flick down triggers bottom half without accidental minimize")
        suite.expect(WindowDirectionalGestureSupport.action(from: dirOrigin, to: CGPoint(x: 240, y: 240)) == .topRight,
               "moving up-right triggers top right")
        suite.expect(WindowDirectionalGestureSupport.action(from: dirOrigin, to: CGPoint(x: 160, y: 240)) == .topLeft,
               "moving up-left triggers top left")
        suite.expect(WindowDirectionalGestureSupport.action(from: dirOrigin, to: CGPoint(x: 240, y: 160)) == .bottomRight,
               "moving down-right triggers bottom right")
        suite.expect(WindowDirectionalGestureSupport.action(from: dirOrigin, to: CGPoint(x: 160, y: 160)) == .bottomLeft,
               "moving down-left triggers bottom left")
        suite.expect(!WindowDirectionalGestureSupport.shouldApplyKeyboardManualOverride(isAutorepeat: true),
               "auto-repeat never forces a manual maximize/minimize override")
        suite.expect(WindowDirectionalGestureSupport.shouldApplyKeyboardManualOverride(isAutorepeat: false),
               "a distinct Space, Return, or Up tap still maximizes while the ring is open")

        MiddleClickTrackpadContract.run(suite)

        // MARK: Magic Mouse tap to click (issue #653)

        // Frames shaped like the ones a Magic Mouse 2 reported: a left tap
        // lands at x 0.23 and lifts after about 0.08 s without moving.
        func magicMouseTouch(_ frames: [(count: Int, position: (x: Float, y: Float)?, at: TimeInterval)])
            -> MagicMouseTouch? {
            var tracker = MagicMouseTapTracker()
            var finished: MagicMouseTouch?
            for frame in frames {
                if let touch = tracker.frame(count: frame.count, position: frame.position, now: frame.at) {
                    finished = touch
                }
            }
            return finished
        }
        let leftTap = magicMouseTouch([(1, (0.23, 0.67), 10.00), (1, (0.231, 0.668), 10.04),
                                       (1, (0.232, 0.669), 10.07), (0, nil, 10.09)])
        suite.expect(leftTap.map { $0.x == 0.23 && abs($0.duration - 0.09) < 0.0001 && $0.maxMovement < 0.003 } == true,
                     "a one-finger touch is handed back with where it landed, how long it lasted and how far it moved")
        suite.expect(magicMouseTouch([(1, (0.30, 0.60), 1.0), (1, (0.30, 0.66), 1.05), (0, nil, 1.12)])
                        .map { abs($0.maxMovement - 0.06) < 0.0001 } == true,
                     "vertical travel counts as movement, so a short scroll stroke is not a still tap")
        suite.expect(magicMouseTouch([(1, (0.26, 0.76), 2.0), (2, (0.26, 0.76), 2.01), (1, (0.26, 0.76), 2.05),
                                      (0, nil, 2.09)]) == nil,
                     "a second finger landing during the touch means a grip, not a tap")
        suite.expect(magicMouseTouch([(2, (0.49, 0.69), 3.0), (1, (0.49, 0.69), 3.05), (0, nil, 3.1)]) == nil,
                     "a touch that starts with two fingers never becomes a tap when one lifts")
        suite.expect(magicMouseTouch([(1, (0.23, 0.67), 4.0), (1, nil, 4.03), (0, nil, 4.06)]) == nil,
                     "an unreadable contact record drops the touch instead of guessing a side")
        var reused = MagicMouseTapTracker()
        _ = reused.frame(count: 2, position: (0.5, 0.5), now: 5.0)
        _ = reused.frame(count: 0, position: nil, now: 5.1)
        _ = reused.frame(count: 1, position: (0.75, 0.74), now: 6.0)
        suite.expect(reused.frame(count: 0, position: nil, now: 6.08)?.x == 0.75,
                     "an emptied surface starts the next touch fresh after a rejected one")

        let rightTap = MagicMouseTouch(duration: 0.08, maxMovement: 0.006, x: 0.75)
        let left = MagicMouseTouch(duration: 0.08, maxMovement: 0.006, x: 0.23)
        func tapButton(_ touch: MagicMouseTouch, pressed: Bool = false, travel: CGFloat = 0,
                    mode: MagicMouseButtonMode = .twoButton) -> MagicMouseTapButton? {
            MagicMouseTapSupport.button(for: touch, pressedDuring: pressed, pointerTravel: travel, mode: mode)
        }
        suite.expect(tapButton(left) == .primary && tapButton(rightTap) == .secondary,
                     "a tap clicks the side it lands on, as pressing that side would")
        suite.expect(tapButton(left, mode: .twoButtonSwapped) == .secondary
                        && tapButton(rightTap, mode: .twoButtonSwapped) == .primary,
                     "a left-handed mouse setting swaps the sides for taps as it does for presses")
        suite.expect(tapButton(left, mode: .oneButton) == .primary && tapButton(rightTap, mode: .oneButton) == .primary,
                     "with Secondary click off, both sides make a primary click")
        suite.expect(MagicMouseButtonMode(preference: "TwoButtonSwapped") == .twoButtonSwapped
                        && MagicMouseButtonMode(preference: "OneButton") == .oneButton
                        && MagicMouseButtonMode(preference: "TwoButton") == .twoButton
                        && MagicMouseButtonMode(preference: nil) == .twoButton,
                     "the System Settings value maps to its mode, with two buttons when none was saved")
        suite.expect(tapButton(left, pressed: true) == nil,
                     "a physical press inside the touch is that press, never an extra tap click")
        suite.expect(tapButton(MagicMouseTouch(duration: 0.72, maxMovement: 0.02, x: 0.78)) == nil
                        && tapButton(MagicMouseTouch(duration: 0.26, maxMovement: 0, x: 0.2)) == nil,
                     "a finger kept down longer than a tap rests or presses instead of clicking")
        suite.expect(tapButton(MagicMouseTouch(duration: 0.12, maxMovement: 0.05, x: 0.3)) == nil,
                     "a short scroll stroke moves too far to count as a tap")
        suite.expect(tapButton(left, travel: 7) == nil && tapButton(left, travel: 6) == .primary,
                     "the pointer moving during the touch means the mouse was picked up or slid")
        suite.expect(tapButton(MagicMouseTouch(duration: 0, maxMovement: 0, x: 0.2)) == nil,
                     "a touch without duration is no tap")
        suite.expect(MagicMouseTapSupport.pressedDuring(touchDuration: 0.1, secondsSinceLastPress: 0.05)
                        && !MagicMouseTapSupport.pressedDuring(touchDuration: 0.1, secondsSinceLastPress: 0.4),
                     "only a press that began after the finger landed belongs to the touch")
        suite.expect(MagicMouseTapSupport.familyIDs.contains(112),
                     "the family a Magic Mouse 2 reports is recognized")

        let origin = CGPoint(x: 400, y: 300)
        let first = MagicMouseClickRecord(button: .primary, uptime: 20, location: origin, clickState: 1)
        func tapClickState(_ button: MagicMouseTapButton, at uptime: TimeInterval, _ location: CGPoint,
                        after previous: MagicMouseClickRecord?) -> Int64 {
            MagicMouseTapSupport.clickState(button: button, uptime: uptime, location: location,
                                            previous: previous, doubleClickInterval: 0.5)
        }
        suite.expect(tapClickState(.primary, at: 20.3, CGPoint(x: 402, y: 301), after: first) == 2
                        && tapClickState(.primary, at: 20.5, origin,
                                      after: MagicMouseClickRecord(button: .primary, uptime: 20.2,
                                                                   location: origin, clickState: 2)) == 3,
                     "taps in quick succession at one spot make a double and a triple click")
        suite.expect(tapClickState(.primary, at: 20.6, origin, after: first) == 1
                        && tapClickState(.primary, at: 20.3, CGPoint(x: 410, y: 300), after: first) == 1
                        && tapClickState(.secondary, at: 20.3, origin, after: first) == 1
                        && tapClickState(.primary, at: 20.3, origin, after: nil) == 1,
                     "a slow tap, a tap elsewhere or with the other button starts a new click")

        // The run of tap clicks as the service keeps it: each tap's own press
        // comes back through the event tap with the tap marker, and every
        // other press comes back without it.
        let elsewhere = CGPoint(x: 900, y: 650)
        func tapRun(_ steps: [(tap: Bool, at: TimeInterval, location: CGPoint)]) -> [Int64] {
            var run = MagicMouseClickSequence()
            var states: [Int64] = []
            for step in steps {
                if step.tap {
                    let state = run.tap(button: .primary, uptime: step.at, location: step.location,
                                        doubleClickInterval: 0.5)
                    run.pressSeen(userData: MagicMouseTapSupport.tapClickMarker)
                    states.append(state)
                } else {
                    run.pressSeen(userData: 0)
                }
            }
            return states
        }
        suite.expect(tapRun([(true, 30.0, origin), (true, 30.2, origin)]) == [1, 2],
                     "two taps in a row still make a double click, since a tap's own press does not end the run")
        suite.expect(tapRun([(true, 30.0, origin), (false, 30.1, elsewhere), (true, 30.2, origin)]) == [1, 1],
                     "a physical click between two taps ends the run, so the second tap is a single click")
        suite.expect(tapRun([(true, 30.0, origin), (false, 30.1, elsewhere), (true, 30.2, origin),
                             (true, 30.4, origin)]) == [1, 1, 2],
                     "after a physical click, the next two taps make a double click of their own")
        suite.expect(MagicMouseTapSupport.isTapClick(userData: MagicMouseTapSupport.tapClickMarker)
                        && !MagicMouseTapSupport.isTapClick(userData: 0)
                        && !MagicMouseTapSupport.isTapClick(userData: 0x564F5253),
                     "only the tap marker identifies a tap click, not another feature's synthetic marker")

        // MARK: Middle click tap (issue #161)

        suite.expect(Defaults.sanitizedMiddleClickTapFingers(3) == 3
                   && Defaults.sanitizedMiddleClickTapFingers(4) == 4,
               "tap to middle click accepts three or four fingers")
        suite.expect(Defaults.sanitizedMiddleClickTapFingers(0) == 0
                   && Defaults.sanitizedMiddleClickTapFingers(2) == 0
                   && Defaults.sanitizedMiddleClickTapFingers(-1) == 0,
               "any other tap finger count means off")
        suite.expect(MiddleClickSupport.tapShouldFire(duration: 0.15, maxMovement: 0.01, maxSpreadChange: 0.01,
                                                exceededFingerCount: false, buttonPressedDuring: false,
                                                positionUnavailable: false, systemDragGestureEnabled: false,
                                                tapFingers: 3),
               "a quick still three-finger tap fires")
        suite.expect(!MiddleClickSupport.tapShouldFire(duration: 0.15, maxMovement: 0.01, maxSpreadChange: 0.01,
                                                 exceededFingerCount: false, buttonPressedDuring: false,
                                                 positionUnavailable: false, systemDragGestureEnabled: false,
                                                 tapFingers: 3, secondsSinceLastKeyDown: 0.1),
               "stray trackpad contact while typing never fires a middle click")
        suite.expect(MiddleClickSupport.tapShouldFire(duration: 0.15, maxMovement: 0.01, maxSpreadChange: 0.01,
                                                exceededFingerCount: false, buttonPressedDuring: false,
                                                positionUnavailable: false, systemDragGestureEnabled: false,
                                                tapFingers: 3, secondsSinceLastKeyDown: 1.0),
               "tap to middle click resumes after keyboard activity settles")
        suite.expect(!MiddleClickSupport.tapShouldFire(duration: 0.15, maxMovement: 0.2, maxSpreadChange: 0.01,
                                                 exceededFingerCount: false, buttonPressedDuring: false,
                                                 positionUnavailable: false, systemDragGestureEnabled: false,
                                                 tapFingers: 3),
               "a swipe never fires the tap")
        suite.expect(!MiddleClickSupport.tapShouldFire(duration: 0.8, maxMovement: 0.01, maxSpreadChange: 0.01,
                                                 exceededFingerCount: false, buttonPressedDuring: false,
                                                 positionUnavailable: false, systemDragGestureEnabled: false,
                                                 tapFingers: 3),
               "resting fingers never fire the tap")
        suite.expect(!MiddleClickSupport.tapShouldFire(duration: 0.15, maxMovement: 0.01, maxSpreadChange: 0.01,
                                                 exceededFingerCount: false, buttonPressedDuring: true,
                                                 positionUnavailable: false, systemDragGestureEnabled: false,
                                                 tapFingers: 3),
               "a physical click during the touch belongs to the press path")
        suite.expect(!MiddleClickSupport.tapShouldFire(duration: 0.15, maxMovement: 0.01, maxSpreadChange: 0.01,
                                                 exceededFingerCount: true, buttonPressedDuring: false,
                                                 positionUnavailable: false, systemDragGestureEnabled: false,
                                                 tapFingers: 3),
               "extra fingers cancel the tap")
        suite.expect(!MiddleClickSupport.tapShouldFire(duration: 0.15, maxMovement: 0.01, maxSpreadChange: 0.01,
                                                 exceededFingerCount: false, buttonPressedDuring: false,
                                                 positionUnavailable: true, systemDragGestureEnabled: false,
                                                 tapFingers: 3),
               "unreadable touch positions stand the tap down")
        suite.expect(!MiddleClickSupport.tapShouldFire(duration: 0.15, maxMovement: 0.01, maxSpreadChange: 0.01,
                                                 exceededFingerCount: false, buttonPressedDuring: false,
                                                 positionUnavailable: false, systemDragGestureEnabled: true,
                                                 tapFingers: 3),
               "three-finger tap stands down while the system drag gesture owns it")
        suite.expect(MiddleClickSupport.radialMenuTapFingers(radialMenuWantsTap: true, middleClickTapFingers: 0) == 4
                && MiddleClickSupport.radialMenuTapFingers(radialMenuWantsTap: true, middleClickTapFingers: 3) == 4
                && MiddleClickSupport.radialMenuTapFingers(radialMenuWantsTap: false, middleClickTapFingers: 0) == 0,
               "a radial menu wheel that asks for the tap gets four fingers, beside a three-finger middle click")
        suite.expect(MiddleClickSupport.radialMenuTapFingers(radialMenuWantsTap: true, middleClickTapFingers: 4) == 0,
               "a middle click already on four fingers keeps them")
        let tapWheel = RadialMenuProfile(name: "Tap", trackpadTap: true)
        let legacyWheel = Data(#"[{"name":"Old","shortcut":"","mouseButton":"off","items":[]}]"#.utf8)
        suite.expect(RadialMenuSupport.decodeProfiles(RadialMenuSupport.encodeProfiles([tapWheel])).first?.trackpadTap == true
                && RadialMenuSupport.decodeProfiles(legacyWheel).first?.trackpadTap == false,
               "the trackpad tap is saved with its wheel and off for wheels saved before it")
        suite.expect(RadialMenuSupport.needsAccessibility([tapWheel]),
               "a wheel opened by the trackpad tap needs the event tap's Accessibility permission")
        let shortcutTapWheel = RadialMenuProfile(
            name: "Tap", shortcut: "cmd+shift+space",
            items: [RadialMenuItem(kind: .app, payload: "/System/Library/CoreServices/Finder.app")],
            trackpadTap: true)
        let copiedWheel = shortcutTapWheel.duplicate(named: "Tap 2")
        suite.expect(copiedWheel.id != shortcutTapWheel.id && copiedWheel.name == "Tap 2"
                && copiedWheel.items == shortcutTapWheel.items
                && copiedWheel.shortcut.isEmpty && !copiedWheel.trackpadTap,
               "a duplicated wheel keeps the actions but leaves the shortcut and the trackpad tap to the original")
        // #2614: a wheel picked in Settings opens only from its own triggers.
        suite.expect(RadialMenuSupport.hasTrigger(shortcutTapWheel)
                && RadialMenuSupport.hasTrigger(RadialMenuProfile(shortcut: GlobalShortcut.radialMenuDefault.storageValue))
                && RadialMenuSupport.hasTrigger(RadialMenuProfile(mouseButton: RadialMenuMouseTrigger.button(4).rawValue))
                && RadialMenuSupport.hasTrigger(tapWheel),
               "a shortcut, a mouse button or the trackpad tap each open a wheel")
        suite.expect(!RadialMenuSupport.hasTrigger(copiedWheel)
                && !RadialMenuSupport.hasTrigger(RadialMenuProfile(shortcut: "not a shortcut",
                                                                   mouseButton: RadialMenuMouseTrigger.off.rawValue)),
               "a wheel without a shortcut, a mouse button or the tap has nothing that opens it")
        // A button opens only the first wheel that has it, so a second wheel
        // on the same button would hide the caption and still never open.
        let forwardWheel = RadialMenuProfile(name: "Forward", mouseButton: RadialMenuMouseTrigger.forward.rawValue)
        let copiedForwardWheel = forwardWheel.duplicate(named: "Forward 2")
        suite.expect(RadialMenuMouseTrigger.sanitized(copiedForwardWheel.mouseButton) == .off
                && !RadialMenuSupport.hasTrigger(copiedForwardWheel),
               "a duplicated wheel leaves the mouse button to the original, the only wheel it opens")
        let movedButton = RadialMenuSupport.assigning(mouseButton: RadialMenuMouseTrigger.forward.rawValue,
                                                      to: copiedWheel.id, in: [forwardWheel, copiedWheel])
        suite.expect(movedButton.map(\.mouseButton)
                == [RadialMenuMouseTrigger.off.rawValue, RadialMenuMouseTrigger.forward.rawValue],
               "giving a wheel a mouse button takes it off the wheel that opened with it")
        let otherButton = RadialMenuSupport.assigning(mouseButton: RadialMenuMouseTrigger.button(5).rawValue,
                                                      to: copiedWheel.id, in: [forwardWheel, copiedWheel])
        suite.expect(otherButton.map(\.mouseButton)
                == [RadialMenuMouseTrigger.forward.rawValue, RadialMenuMouseTrigger.button(5).rawValue],
               "a different button leaves the other wheels as they are")
        var savedCopy = forwardWheel
        savedCopy.id = UUID()
        suite.expect(RadialMenuSupport.sanitizedProfiles([forwardWheel, savedCopy]).map(\.mouseButton)
                == [RadialMenuMouseTrigger.forward.rawValue, RadialMenuMouseTrigger.off.rawValue],
               "a button saved on two wheels stays on the first, the only one it ever opened")
        suite.expect(MiddleClickSupport.tapShouldFire(duration: 0.15, maxMovement: 0.01, maxSpreadChange: 0.01,
                                                exceededFingerCount: false, buttonPressedDuring: false,
                                                positionUnavailable: false, systemDragGestureEnabled: true,
                                                tapFingers: 4),
               "four-finger tap stays available alongside the system drag gesture")
        suite.expect(!MiddleClickSupport.tapShouldFire(duration: 0.15, maxMovement: 0.01, maxSpreadChange: 0.2,
                                                 exceededFingerCount: false, buttonPressedDuring: false,
                                                 positionUnavailable: false, systemDragGestureEnabled: false,
                                                 tapFingers: 4),
               "a pinch or spread never fires the tap even with a still centroid")

        // MARK: Cut and paste move progress (issue #168)

        suite.expect(!CutPasteProgressSupport.isCrossVolume(source: NSNumber(value: 1),
                                                      destination: NSNumber(value: 1)),
               "a move inside one volume never shows progress")
        suite.expect(CutPasteProgressSupport.isCrossVolume(source: NSNumber(value: 1),
                                                     destination: NSNumber(value: 2)),
               "a move between volumes is recognized as a real copy")
        suite.expect(!CutPasteProgressSupport.isCrossVolume(source: nil,
                                                      destination: NSNumber(value: 2)),
               "unknown volume identities fall back to the silent same-volume path")
        suite.expect(CutPasteProgressSupport.fraction(finishedBytes: 0, currentBytes: 0, totalBytes: 0) == nil,
               "an unknown byte total yields an indeterminate bar, not a broken fraction")
        suite.expect(CutPasteProgressSupport.fraction(finishedBytes: 50, currentBytes: 25, totalBytes: 150) == 0.5,
               "progress combines finished files with the growing destination")
        suite.expect(CutPasteProgressSupport.fraction(finishedBytes: 100, currentBytes: 200, totalBytes: 150) == 1.0,
               "progress clamps at full when the destination briefly over-reports")
        suite.expect(CutPasteProgressSupport.fraction(finishedBytes: -5, currentBytes: -5, totalBytes: 100) == 0.0,
               "negative byte readings clamp to an empty bar")
        suite.expect(CutPasteProgressSupport.displayPosition(completed: 1, total: 5) == 2,
               "the counter shows the item currently moving, one past the finished count")
        suite.expect(CutPasteProgressSupport.displayPosition(completed: 5, total: 5) == 5,
               "the counter never runs past the batch size")

        suite.expect(CutPastePrivilegeSupport.needsPrivileges(
            NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError)),
               "a destination the account cannot write is worth handing to Finder")
        suite.expect(CutPastePrivilegeSupport.needsPrivileges(
            NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))),
               "a POSIX permission refusal reaches the same retry")
        suite.expect(CutPastePrivilegeSupport.needsPrivileges(
            NSError(domain: NSCocoaErrorDomain, code: NSFileWriteFileExistsError,
                    userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain,
                                                             code: Int(EPERM))])),
               "the refusal is found in the underlying error too")
        suite.expect(!CutPastePrivilegeSupport.needsPrivileges(
            NSError(domain: NSCocoaErrorDomain, code: NSFileWriteOutOfSpaceError)),
               "a full disk fails the same way for Finder, so it never asks")
        suite.expect(!CutPastePrivilegeSupport.needsPrivileges(
            NSError(domain: NSCocoaErrorDomain, code: NSFileWriteVolumeReadOnlyError)),
               "a read-only volume never raises a dialog it cannot use")
        suite.expect(!CutPastePrivilegeSupport.needsPrivileges(
            NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotWriteToFile)),
               "an unrelated error domain stays a plain failure")

        // Finder Cut & Paste follows the keyboard layout (issue #4683).
        typealias CutPasteKeys = FinderCutPasteKeySupport
        if let dvorak = testLayoutData(for: "com.apple.keylayout.Dvorak"),
           let dvorakCommand = testLayoutData(for: "com.apple.keylayout.DVORAK-QWERTYCMD"),
           let us = testLayoutData(for: "com.apple.keylayout.US"),
           let russian = testLayoutData(for: "com.apple.keylayout.Russian") {
            defer { GlobalShortcut.refreshLayoutLabels() }
            func commands(_ layout: Data) -> [CutPasteKeys.Command?] {
                GlobalShortcut.refreshLayoutLabels(layoutData: layout)
                return [kVK_ANSI_X, kVK_ANSI_C, kVK_ANSI_V].map { CutPasteKeys.command(forKeyCode: Int64($0)) }
            }

            GlobalShortcut.refreshLayoutLabels(layoutData: dvorak)
            suite.expect(CutPasteKeys.command(forKeyCode: Int64(kVK_ANSI_B)) == .cut
                         && CutPasteKeys.command(forKeyCode: Int64(kVK_ANSI_I)) == .copy
                         && CutPasteKeys.command(forKeyCode: Int64(kVK_ANSI_Period)) == .paste,
                         "on Dvorak, the keys that type X, C and V are cut, copy and paste")
            suite.expect(commands(dvorak) == [nil, nil, nil],
                         "on Dvorak, the QWERTY X, C and V keys (⌘Q, ⌘J, ⌘K) are left to Finder")
            GlobalShortcut.refreshLayoutLabels(layoutData: dvorak)
            suite.expect(CutPasteKeys.keyCode(for: .paste) == Int64(kVK_ANSI_Period),
                         "the synthetic paste on Dvorak presses the key Finder reads as ⌘V")

            suite.expect(commands(dvorakCommand) == [.cut, .copy, .paste]
                         && CutPasteKeys.keyCode(for: .paste) == Int64(kVK_ANSI_V),
                         "Dvorak – QWERTY ⌘ keeps the QWERTY keys under Command")
            suite.expect(commands(us) == [.cut, .copy, .paste]
                         && CutPasteKeys.keyCode(for: .paste) == Int64(kVK_ANSI_V),
                         "US keeps the QWERTY keys")
            suite.expect(commands(russian) == [.cut, .copy, .paste]
                         && CutPasteKeys.keyCode(for: .paste) == Int64(kVK_ANSI_V),
                         "Russian answers ⌘X, ⌘C and ⌘V on the Latin keys, like its menus")
        } else {
            suite.expect(false, "keyboard layout fixtures for Finder Cut & Paste are unavailable")
        }
        suite.expect(CutPasteKeys.command(forKeyCode: Int64(kVK_ANSI_V), label: { _ in nil }) == .paste
                     && CutPasteKeys.command(forKeyCode: Int64(kVK_ANSI_B), label: { _ in nil }) == nil
                     && CutPasteKeys.keyCode(for: .paste, label: { _ in nil }) == Int64(kVK_ANSI_V),
                     "before the layout is known, the QWERTY keys stand in")
        suite.expect(CutPasteKeys.command(forKeyCode: Int64(kVK_ANSI_X), label: { _ in "Ж" }) == .cut,
                     "a key with no Latin letter under Command keeps its QWERTY meaning")
        // The QWERTY position stands in only on a layout with no key for the
        // letter. Where another key types it, the QWERTY key is whatever it
        // types there, a letter or not.
        if let dvorakRight = testLayoutData(for: "com.apple.keylayout.Dvorak-Right"),
           let turkish = testLayoutData(for: "com.apple.keylayout.Turkish") {
            defer { GlobalShortcut.refreshLayoutLabels() }
            GlobalShortcut.refreshLayoutLabels(layoutData: dvorakRight)
            suite.expect(CutPasteKeys.command(forKeyCode: Int64(kVK_ANSI_X)) == nil
                         && CutPasteKeys.command(forKeyCode: Int64(kVK_ANSI_V)) == nil,
                         "on right-handed Dvorak, the QWERTY X and V keys (⌘0 and ⌘,) are left to Finder")
            suite.expect(CutPasteKeys.command(forKeyCode: Int64(kVK_ANSI_C)) == .cut
                         && CutPasteKeys.command(forKeyCode: Int64(kVK_ANSI_L)) == .copy
                         && CutPasteKeys.command(forKeyCode: Int64(kVK_ANSI_Comma)) == .paste
                         && CutPasteKeys.keyCode(for: .paste) == Int64(kVK_ANSI_Comma),
                         "on right-handed Dvorak, the keys that type X, C and V are cut, copy and paste")
            GlobalShortcut.refreshLayoutLabels(layoutData: turkish)
            suite.expect(CutPasteKeys.command(forKeyCode: Int64(kVK_ANSI_X)) == nil,
                         "on Turkish F, the QWERTY X key (⌘Ö) is left to Finder")
            suite.expect(CutPasteKeys.command(forKeyCode: Int64(kVK_ANSI_Minus)) == .cut
                         && CutPasteKeys.command(forKeyCode: Int64(kVK_ANSI_V)) == .copy
                         && CutPasteKeys.command(forKeyCode: Int64(kVK_ANSI_C)) == .paste
                         && CutPasteKeys.keyCode(for: .paste) == Int64(kVK_ANSI_C),
                         "on Turkish F, the keys that type X, C and V are cut, copy and paste")
        } else {
            suite.expect(false, "right-handed Dvorak and Turkish F layout fixtures are unavailable")
        }
        do {
            let fm = FileManager.default
            let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let destination = root.appendingPathComponent("destination")
            try fm.createDirectory(at: destination, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: root) }
            let first = root.appendingPathComponent("first")
            let second = root.appendingPathComponent("second")
            try Data([1]).write(to: first)
            try Data([2]).write(to: second)
            let canceled = CutPastePrivilegeSupport.reconcile(
                [first, second], into: destination, canceled: true, fm: fm)
            suite.expect(canceled.moved == 0 && canceled.failed == 0
                && canceled.stillCut == [first, second],
                   "canceling before a move keeps the whole selection")
            try fm.moveItem(at: first, to: destination.appendingPathComponent("first"))
            let partial = CutPastePrivilegeSupport.reconcile(
                [first, second], into: destination, canceled: true, fm: fm)
            suite.expect(partial.moved == 1 && partial.failed == 0 && partial.stillCut == [second],
                   "canceling after a partial move retains only the unmoved file")
            let failure = CutPastePrivilegeSupport.reconcile(
                [first, second], into: destination, canceled: false, fm: fm)
            suite.expect(failure.moved == 1 && failure.failed == 1 && failure.stillCut.isEmpty,
                   "a partial failure reports the files that actually landed")
            try fm.removeItem(at: second)
            let vanished = CutPastePrivilegeSupport.reconcile(
                [second], into: destination, canceled: false, fm: fm)
            suite.expect(vanished.moved == 0 && vanished.failed == 1,
                   "a missing source without a destination is not a successful move")
            try Data([2]).write(to: destination.appendingPathComponent("second"))
            let success = CutPastePrivilegeSupport.reconcile(
                [first, second], into: destination, canceled: false, fm: fm)
            suite.expect(success.moved == 2 && success.failed == 0 && success.stillCut.isEmpty,
                   "a completed batch clears every cut mark")
        } catch {
            suite.expect(false, "protected-folder move fixtures: \(error)")
        }

        // MARK: Paste copied image as file (issue #429)

        suite.expect(FinderPasteImageSupport.preferredImageType(in: ["public.utf8-plain-text"]) == nil,
               "text never replaces Finder's normal paste")
        suite.expect(FinderPasteImageSupport.preferredImageType(in: ["public.tiff", "public.png"])
                == "public.png",
               "PNG wins when the pasteboard offers several image representations")
        suite.expect(FinderPasteImageSupport.preferredImageType(
            in: ["public.file-url", "public.png"]
        ) == nil, "a copied image file stays a normal Finder file paste")
        suite.expect(FinderPasteImageSupport.preferredImageType(in: ["public.jpeg"])
                == "public.jpeg",
               "a non-PNG image representation can be converted")
        suite.expect(FinderPasteImageSupport.fileName(
            for: Date(timeIntervalSince1970: 0),
            timeZone: TimeZone(secondsFromGMT: 0)!
        ) == "Pasted_Image_19700101_000000.png",
               "pasted images receive the stable timestamped PNG name")

        // MARK: Mouse button shortcuts (issue #282)

        suite.expect(Defaults.registeredDefaults[DefaultsKey.mouseButtonShortcutsEnabled] as? Bool == false,
               "mouse button shortcuts ship off by default")
        suite.expect((Defaults.registeredDefaults[DefaultsKey.mouseButtonShortcuts] as? [String: String])?.isEmpty == true,
               "the mapping dictionary registers empty so it travels with backups")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.panelControlMouseButtonShortcuts] as? Bool == true,
               "the mouse button shortcuts panel row ships visible like its siblings")
        suite.expect(AppFeature.mouseButtonShortcuts.enabledKeys == [DefaultsKey.mouseButtonShortcutsEnabled,
                                                              DefaultsKey.mouseSpacesGestureEnabled]
                && AppFeature.mouseButtonShortcuts.permissions == [.accessibility]
                && AppFeature.mouseButtonShortcuts.group == .mouseKeyboard,
               "the hub knows the feature's switch, permission and group")

        suite.expect(MouseButtonShortcutSupport.canMap(3) && MouseButtonShortcutSupport.canMap(31)
                && MouseButtonShortcutSupport.canMap(MouseButtonShortcutSupport.sideWheelLeftInput)
                && MouseButtonShortcutSupport.canMap(MouseButtonShortcutSupport.sideWheelRightInput)
                && !MouseButtonShortcutSupport.canMap(0) && !MouseButtonShortcutSupport.canMap(1)
                && !MouseButtonShortcutSupport.canMap(2) && !MouseButtonShortcutSupport.canMap(32)
                && !MouseButtonShortcutSupport.canMap(-3),
               "only extra buttons and both side-wheel directions can carry a shortcut")
        suite.expect(MouseButtonShortcutSupport.backButtonNumber == MouseNavigationSupport.backButtonNumber
                && MouseButtonShortcutSupport.forwardButtonNumber == MouseNavigationSupport.forwardButtonNumber,
               "button shortcuts and mouse navigation agree on which button is which")
        let pressedExtraButtons = (1 << 3) | (1 << 31)
        suite.expect(MouseButtonShortcutSupport.isPressed(3, pressedButtons: pressedExtraButtons)
                && MouseButtonShortcutSupport.isPressed(31, pressedButtons: pressedExtraButtons)
                && !MouseButtonShortcutSupport.isPressed(4, pressedButtons: pressedExtraButtons)
                && !MouseButtonShortcutSupport.isPressed(-1, pressedButtons: pressedExtraButtons)
                && !MouseButtonShortcutSupport.isPressed(Int64(Int.bitWidth),
                                                         pressedButtons: pressedExtraButtons),
               "tap recovery keeps custody only for extra buttons still physically held")

        let buttonCombo = GlobalShortcut(keyCode: 0, modifiers: [.command, .shift])
        let decodedButtons = MouseButtonShortcutSupport.decode([
            "3": buttonCombo.storageValue,
            "4": "command:11",
            String(MouseButtonShortcutSupport.sideWheelLeftInput): "command:11",
            "2": "command:11",
            "40": "command:11",
            "junk": "command:11",
            "5": "garbage",
            "6": ":48",
        ])
        suite.expect(decodedButtons.count == 3 && decodedButtons[3] == buttonCombo && decodedButtons[4] != nil
                && decodedButtons[MouseButtonShortcutSupport.sideWheelLeftInput] != nil,
               "decoding keeps valid button and side-wheel mappings and drops everything else")
        suite.expect(MouseButtonShortcutSupport.decode(MouseButtonShortcutSupport.encode(decodedButtons))
                == decodedButtons,
               "mappings round-trip through their stored form")
        suite.expect(MouseButtonShortcutSupport.decode(nil).isEmpty,
               "no stored mappings decode to none")
        suite.expect(MouseButtonShortcutSupport.sortedButtons([
            5: buttonCombo,
            MouseButtonShortcutSupport.sideWheelRightInput: buttonCombo,
            MouseButtonShortcutSupport.sideWheelLeftInput: buttonCombo,
            3: buttonCombo,
            12: buttonCombo,
        ]) == [MouseButtonShortcutSupport.sideWheelLeftInput,
               MouseButtonShortcutSupport.sideWheelRightInput, 3, 5, 12],
               "settings rows keep side-wheel directions together before numbered buttons")
        suite.expect(MouseButtonShortcutSupport.sideWheelInput(isContinuous: false,
                                                         vertical: (0, 0, 0),
                                                         horizontal: (1, 0, 0))
                == MouseButtonShortcutSupport.sideWheelLeftInput
                && MouseButtonShortcutSupport.sideWheelInput(isContinuous: false,
                                                             vertical: (0, 0, 0),
                                                             horizontal: (0, -0.25, 0))
                == MouseButtonShortcutSupport.sideWheelRightInput
                && MouseButtonShortcutSupport.sideWheelInput(isContinuous: true,
                                                             vertical: (0, 0, 0),
                                                             horizontal: (0, 0, 3))
                == MouseButtonShortcutSupport.sideWheelLeftInput
                && MouseButtonShortcutSupport.sideWheelInput(isContinuous: true,
                                                             vertical: (0, 0, 0),
                                                             horizontal: (0, 0, 0)) == nil,
               "side-wheel directions follow AppKit's horizontal sign for discrete and continuous mice")
        suite.expect(MouseButtonShortcutSupport.sideWheelInput(isContinuous: false,
                                                         vertical: (2, 2, 20),
                                                         horizontal: (1, 1, 10)) == nil
                && MouseButtonShortcutSupport.sideWheelInput(isContinuous: false,
                                                             vertical: (1, 1, 10),
                                                             horizontal: (1, 1, 10)) == nil
                && MouseButtonShortcutSupport.sideWheelInput(isContinuous: true,
                                                             vertical: (0, 0, 3),
                                                             horizontal: (0, 0, 4))
                == MouseButtonShortcutSupport.sideWheelLeftInput,
               "vertical and diagonal scrolling cannot leak into a side-wheel shortcut")

        var sideWheelGesture = MouseButtonShortcutSupport.SideWheelGestureGate()
        let wheelLeft = MouseButtonShortcutSupport.sideWheelLeftInput
        let wheelRight = MouseButtonShortcutSupport.sideWheelRightInput
        suite.expect(sideWheelGesture.shouldFire(wheelLeft, at: 0)
                && !sideWheelGesture.shouldFire(wheelLeft, at: 10_000_000)
                && sideWheelGesture.shouldFire(wheelRight, at: 20_000_000)
                && !sideWheelGesture.shouldFire(wheelLeft, at: 30_000_000)
                && !sideWheelGesture.shouldFire(wheelRight, at: 40_000_000),
               "one wheel burst fires each deliberate direction exactly once")
        suite.expect(sideWheelGesture.shouldFire(wheelLeft, at: 300_000_001),
               "a quiet gap arms the next side-wheel gesture")
        sideWheelGesture.reset()
        suite.expect(sideWheelGesture.shouldFire(wheelRight, at: 1),
               "stopping the tap clears the side-wheel gesture state")

        suite.expect(MouseButtonShortcutSupport.firesShortcut(for: 3, isAvailable: true, isEnabled: true,
                                                        mappings: [3: buttonCombo],
                                                        claimedByWheel: { _ in false }) == buttonCombo,
               "an available, enabled mapping fires its combination")
        suite.expect(MouseButtonShortcutSupport.firesShortcut(for: 3, isAvailable: true, isEnabled: true,
                                                        mappings: [3: buttonCombo],
                                                        claimedByWheel: { $0 == 3 }) == nil,
               "the radial menu's summoner button never doubles as a shortcut")
        suite.expect(MouseButtonShortcutSupport.firesShortcut(for: 3, isAvailable: false, isEnabled: true,
                                                        mappings: [3: buttonCombo],
                                                        claimedByWheel: { _ in false }) == nil
                && MouseButtonShortcutSupport.firesShortcut(for: 3, isAvailable: true, isEnabled: false,
                                                            mappings: [3: buttonCombo],
                                                            claimedByWheel: { _ in false }) == nil
                && MouseButtonShortcutSupport.firesShortcut(for: 4, isAvailable: true, isEnabled: true,
                                                            mappings: [3: buttonCombo],
                                                            claimedByWheel: { _ in false }) == nil,
               "hub-off, switch-off and unmapped buttons all stay inert")
        suite.expect(!MouseButtonShortcutSupport.claimsButton(3) && !MouseButtonShortcutSupport.claimsButton(4),
               "with the feature off no button is claimed away from navigation")
        suite.expect(MouseButtonShortcutSupport.buttonName(for: 3, strings: .enUS)
                == MouseButtonFeatureStrings.enUS.backButtonName
                && MouseButtonShortcutSupport.buttonName(for: 4, strings: .enUS)
                == MouseButtonFeatureStrings.enUS.forwardButtonName
                && MouseButtonShortcutSupport.buttonName(
                    for: MouseButtonShortcutSupport.sideWheelLeftInput, strings: .enUS) == "Side wheel left"
                && MouseButtonShortcutSupport.buttonName(
                    for: MouseButtonShortcutSupport.sideWheelRightInput, strings: .enUS) == "Side wheel right"
                && MouseButtonShortcutSupport.buttonName(for: 5, strings: .enUS) == "Button 6",
               "buttons and side-wheel directions have clear names")

        // MARK: Spaces and Mission Control drag (issue #1012)

        let spaceStep = MouseSpacesGestureSupport.spaceStep
        let overviewStep = MouseSpacesGestureSupport.overviewStep
        let spaceCooldown = MouseSpacesGestureSupport.spaceRepeatCooldown

        var dragRight = MouseSpacesGestureSupport.Tracker(origin: .zero)
        suite.expect(dragRight.advance(to: CGPoint(x: spaceStep - 1, y: 0), now: 0) == nil
                && dragRight.advance(to: CGPoint(x: spaceStep, y: 0), now: 0.1) == .spaceRight,
               "one whole step to the right moves one Space to the right, and not a pixel sooner")
        var dragLeft = MouseSpacesGestureSupport.Tracker(origin: .zero)
        suite.expect(dragLeft.advance(to: CGPoint(x: -spaceStep, y: 0), now: 0) == .spaceLeft,
               "the same step to the left moves the other way")
        var dragUp = MouseSpacesGestureSupport.Tracker(origin: .zero)
        suite.expect(dragUp.advance(to: CGPoint(x: 0, y: -overviewStep + 1), now: 0) == nil
                && dragUp.advance(to: CGPoint(x: 0, y: -overviewStep), now: 0.1) == .missionControl,
               "dragging up opens Mission Control once the vertical step is behind it")
        var dragDown = MouseSpacesGestureSupport.Tracker(origin: .zero)
        suite.expect(dragDown.advance(to: CGPoint(x: 0, y: overviewStep), now: 0) == .appExpose,
               "dragging down opens App Exposé, the way the trackpad swipe does")

        var nudge = MouseSpacesGestureSupport.Tracker(origin: .zero)
        let nudged = (1...12).compactMap {
            nudge.advance(to: CGPoint(x: CGFloat($0) * 5, y: CGFloat($0) * 3), now: Double($0) * 0.02)
        }
        suite.expect(nudged.isEmpty && !nudge.didFire && nudge.axis == nil,
               "a drag that stays under both steps does nothing, so the press is still a plain click")

        var wildPointer = MouseSpacesGestureSupport.Tracker(origin: .zero)
        suite.expect(wildPointer.advance(to: CGPoint(x: CGFloat.nan, y: CGFloat.infinity), now: 0) == nil
                && !wildPointer.didFire,
               "a pointer position that is not a number moves nothing")

        var heldDrag = MouseSpacesGestureSupport.Tracker(origin: .zero)
        suite.expect(heldDrag.advance(to: CGPoint(x: spaceStep, y: 0), now: 0) == .spaceRight
                && heldDrag.advance(to: CGPoint(x: spaceStep * 2, y: 0), now: spaceCooldown / 2) == nil
                && heldDrag.advance(to: CGPoint(x: spaceStep * 2 + 1, y: 0),
                                    now: spaceCooldown + 0.01) == .spaceRight,
               "a held drag repeats one Space per step, never faster than the slide animation")

        var flick = MouseSpacesGestureSupport.Tracker(origin: .zero)
        _ = flick.advance(to: CGPoint(x: spaceStep, y: 0), now: 0)
        _ = flick.advance(to: CGPoint(x: spaceStep * 6, y: 0), now: spaceCooldown / 2)
        suite.expect(flick.advance(to: CGPoint(x: spaceStep * 6, y: 0),
                             now: spaceCooldown + 0.01) == .spaceRight
                && flick.advance(to: CGPoint(x: spaceStep * 6, y: 0),
                                 now: spaceCooldown * 2 + 0.02) == nil,
               "a fast flick banks one further Space change, not a burst that outlives the hand")

        var diagonal = MouseSpacesGestureSupport.Tracker(origin: .zero)
        suite.expect(diagonal.advance(to: CGPoint(x: spaceStep, y: 0), now: 0) == .spaceRight
                && diagonal.advance(to: CGPoint(x: spaceStep, y: -overviewStep * 3),
                                    now: spaceCooldown + 0.01) == nil
                && diagonal.axis == .horizontal,
               "a press that started switching Spaces never throws up Mission Control halfway through")

        var overviewPress = MouseSpacesGestureSupport.Tracker(origin: .zero)
        suite.expect(overviewPress.advance(to: CGPoint(x: 0, y: -overviewStep), now: 0) == .missionControl
                && overviewPress.advance(to: CGPoint(x: 0, y: -overviewStep * 4), now: 1) == nil
                && overviewPress.didFire,
               "an overview is a toggle, so one press opens it exactly once")

        var bothAxes = MouseSpacesGestureSupport.Tracker(origin: .zero)
        suite.expect(bothAxes.advance(to: CGPoint(x: spaceStep, y: overviewStep * 2), now: 0) == .appExpose,
               "a step past both thresholds is read as the axis that went furthest past its own")

        suite.expect(MouseSpacesGestureSupport.resolved(.spaceRight, followsDrag: true) == .spaceLeft
                && MouseSpacesGestureSupport.resolved(.spaceLeft, followsDrag: true) == .spaceRight
                && MouseSpacesGestureSupport.resolved(.missionControl, followsDrag: true) == .missionControl
                && MouseSpacesGestureSupport.resolved(.appExpose, followsDrag: true) == .appExpose
                && MouseSpacesGestureSupport.resolved(.spaceRight, followsDrag: false) == .spaceRight
                && MouseSpacesGestureSupport.resolved(.spaceLeft, followsDrag: false) == .spaceLeft,
               "the Space can follow the hand instead of the pointer, and the overviews never swap")

        suite.expect(MouseSpacesGestureSupport.canBind(2) && MouseSpacesGestureSupport.canBind(3)
                && MouseSpacesGestureSupport.canBind(31) && !MouseSpacesGestureSupport.canBind(32)
                && !MouseSpacesGestureSupport.canBind(0) && !MouseSpacesGestureSupport.canBind(1)
                && !MouseSpacesGestureSupport.canBind(MouseButtonShortcutSupport.sideWheelLeftInput)
                && !MouseSpacesGestureSupport.canBind(MouseButtonShortcutSupport.sideWheelRightInput),
               "the drag accepts middle and extra buttons, leaving primary buttons and side-wheel ticks alone")

        for language in AppLanguage.allCases {
            let strings = FeatureStrings.mouseButtons(language)
            suite.expect(!strings.middleButtonName.isEmpty
                    && MouseButtonShortcutSupport.buttonName(for: 2, strings: strings) == strings.middleButtonName,
                   "the middle button has a clear name in \(language.rawValue)")
        }

        suite.expect(MouseSpacesGestureSupport.boundButton(isAvailable: true, isEnabled: true, button: 4,
                                                     hasShortcut: { _ in false },
                                                     claimedByWheel: { _ in false }) == 4,
               "an available, enabled and unclaimed button drives the drag")
        suite.expect(MouseSpacesGestureSupport.boundButton(isAvailable: true, isEnabled: true, button: 4,
                                                     hasShortcut: { $0 == 4 },
                                                     claimedByWheel: { _ in false }) == nil
                && MouseSpacesGestureSupport.boundButton(isAvailable: true, isEnabled: true, button: 4,
                                                         hasShortcut: { _ in false },
                                                         claimedByWheel: { $0 == 4 }) == nil
                && MouseSpacesGestureSupport.boundButton(isAvailable: false, isEnabled: true, button: 4,
                                                         hasShortcut: { _ in false },
                                                         claimedByWheel: { _ in false }) == nil
                && MouseSpacesGestureSupport.boundButton(isAvailable: true, isEnabled: false, button: 4,
                                                         hasShortcut: { _ in false },
                                                         claimedByWheel: { _ in false }) == nil
                && MouseSpacesGestureSupport.boundButton(isAvailable: true, isEnabled: true, button: 0,
                                                         hasShortcut: { _ in false },
                                                         claimedByWheel: { _ in false }) == nil,
               "the drag never takes a button from a shortcut, from the wheel, or from a switched-off hub")
        suite.expect(MouseButtonShortcutSupport.spacesGestureButton() == nil,
               "with nothing configured the drag claims no button away from navigation")

        let spacesServiceCode = ((try? String(
            contentsOfFile: "Sources/Vorssaint/Services/MouseButtons/MouseButtonShortcutService.swift",
            encoding: .utf8)) ?? "")
            .components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        suite.expect(spacesServiceCode.contains("if button == spacesButton {")
                && spacesServiceCode.contains("return armSpacesGesture(event, button: button)"),
               "the bound button's press is held back by the tap that already receives its drags")
        suite.expect(spacesServiceCode.contains("guard gesture.tracker.didFire else {")
                && spacesServiceCode.contains(
                    "replaySpacesPress(gesture.down, proxy: proxy, at: event.location)"),
               "a press that never fired goes back, so a tap on that button keeps its ordinary click")
        suite.expect(spacesServiceCode.contains("SpaceWindowBridge.spaceShortcut(.left)")
                && spacesServiceCode.contains("SpaceWindowBridge.overviewShortcut(.missionControl)")
                && !spacesServiceCode.contains("DockSwipe"),
               "the drag asks with the system's own registered combinations, never a simulated gesture")

        let spaceBridgeCode = ((try? String(
            contentsOfFile: "Sources/Vorssaint/Services/Switcher/SpaceWindowBridge.swift",
            encoding: .utf8)) ?? "")
            .components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        suite.expect(spaceBridgeCode.contains("self == .left ? 79 : 81")
                && spaceBridgeCode.contains("self == .missionControl ? 32 : 33")
                && spaceBridgeCode.contains("CGSIsSymbolicHotKeyEnabled"),
               "the Space steps and the overviews keep their system symbolic hotkey ids")

        // The drag alone keeps the tap alive with the shortcut switch off, so
        // the down path must read that switch itself and hand the click back
        // whole: a mapping left behind is inert and its button is the app's.
        let spacesServiceLines = ((try? String(
            contentsOfFile: "Sources/Vorssaint/Services/MouseButtons/MouseButtonShortcutService.swift",
            encoding: .utf8)) ?? "").components(separatedBy: "\n")
        let isCodeLine: (String) -> Bool = {
            !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//")
        }

        let commandBarCatalogLines = ((try? String(
            contentsOfFile: "Sources/Vorssaint/Services/CommandBar/CommandBarCatalog.swift",
            encoding: .utf8)) ?? "").components(separatedBy: "\n")
        for (constructor, eligibility) in [
            ("killProcessEntries", "false"),
            ("windowEntries", "false"),
            ("quitEntries", "app.bundleIdentifier != nil"),
        ] {
            let constructorCode = commandBarCatalogLines.firstIndex {
                isCodeLine($0) && $0.contains("static func \(constructor)(")
            }.map {
                commandBarCatalogLines[($0 + 1)...]
                    .prefix { !$0.contains("static func ") }
                    .filter(isCodeLine).joined(separator: "\n")
            } ?? ""
            suite.expect(constructorCode.contains("countsUsage: \(eligibility)"),
                   "\(constructor) excludes recycled process and window IDs from learning")
        }
        let mouseButtonToggleCode = commandBarCatalogLines.firstIndex {
            isCodeLine($0) && $0.contains("if feature == .mouseButtonShortcuts {")
        }.map {
            commandBarCatalogLines[$0...].prefix(18).filter(isCodeLine).joined(separator: "\n")
        } ?? ""
        let mouseButtonToggleID = "toggle.\(AppFeature.mouseButtonShortcuts.rawValue)"
        suite.expect(mouseButtonToggleCode.contains("DefaultsKey.mouseButtonShortcutsEnabled")
                && mouseButtonToggleCode.contains("feature.hubTitle(s, hub: hub, language: language)")
                && mouseButtonToggleCode.contains("id: \"\(mouseButtonToggleID)\""),
               "the Command Bar keeps the mouse-button shortcut row's key, title and stable id")
        suite.expect(mouseButtonToggleCode.contains("FeatureStrings.mouseButtons(language)")
                && mouseButtonToggleCode.contains("DefaultsKey.mouseSpacesGestureEnabled")
                && mouseButtonToggleCode.contains("spacesEnableLabel")
                && mouseButtonToggleCode.contains("id: \"\(mouseButtonToggleID).spacesGesture\""),
               "the Command Bar exposes the Spaces gesture as its own localized toggle row")

        let restartAppCode = commandBarCatalogLines.firstIndex {
            isCodeLine($0) && $0.contains("id: \"action.restartApp\"")
        }.map {
            commandBarCatalogLines[$0...].prefix(8).filter(isCodeLine).joined(separator: "\n")
        } ?? ""
        suite.expect(restartAppCode.contains("bar.restartAppFormat")
                && restartAppCode.contains("AppInfo.name")
                && restartAppCode.contains("FeatureRuntime.shared.relaunchApp()"),
               "the Command Bar exposes its own localized relaunch action")

        func appStorageProperty(_ key: String, in lines: [String]) -> String? {
            guard let line = lines.first(where: {
                isCodeLine($0) && $0.contains("@AppStorage(\(key))")
            }), let declaration = line.range(of: "private var ") else { return nil }
            return line[declaration.upperBound...].split(whereSeparator: { $0.isWhitespace || $0 == "=" }).first
                .map(String.init)
        }

        let mouseSettingsViewLines = ((try? String(
            contentsOfFile: "Sources/Vorssaint/UI/Settings/MouseSettings.swift",
            encoding: .utf8)) ?? "").components(separatedBy: "\n")
        let menuPanelLines = ((try? String(
            contentsOfFile: "Sources/Vorssaint/UI/MenuPanel/MenuPanelView.swift",
            encoding: .utf8)) ?? "").components(separatedBy: "\n")
        let shortcutKey = "DefaultsKey.mouseButtonShortcutsEnabled"
        let spacesKey = "DefaultsKey.mouseSpacesGestureEnabled"
        let settingsShortcutProperty = appStorageProperty(shortcutKey, in: mouseSettingsViewLines) ?? ""
        let settingsSpacesProperty = appStorageProperty(spacesKey, in: mouseSettingsViewLines) ?? ""
        let settingsCode = mouseSettingsViewLines.filter(isCodeLine).joined()
            .filter { !$0.isWhitespace }
        suite.expect(!settingsShortcutProperty.isEmpty && !settingsSpacesProperty.isEmpty
                && settingsCode.contains("(\(settingsShortcutProperty)||\(settingsSpacesProperty))"
                    + "&&AppFeature.mouseButtonShortcuts.isAvailable"),
               "the Mouse permission section treats either mouse-button switch as engaged")

        let panelShortcutProperty = appStorageProperty(shortcutKey, in: menuPanelLines) ?? ""
        let panelSpacesProperty = appStorageProperty(spacesKey, in: menuPanelLines) ?? ""
        let menuPanelCode = menuPanelLines.filter(isCodeLine).joined()
            .filter { !$0.isWhitespace }
        suite.expect(!panelShortcutProperty.isEmpty && !panelSpacesProperty.isEmpty
                && menuPanelCode.contains("case.mouseButtonShortcuts:return\(panelShortcutProperty)"
                    + "||\(panelSpacesProperty)"),
               "the panel category count treats either mouse-button switch as engaged")
        // The defect this pins is not the operator, it is three arguments on
        // one row disagreeing: widening `needsAttention` alone leaves the row
        // asking for a grant while `permissionAction` returns nil and the
        // caption stays silent. So assert the three read ONE name, and that
        // the name is defined from both switches -- naming the expression is
        // what makes disagreeing impossible, and pinning the spelling of
        // `a || b` here would go red on a rename that broke nothing.
        let panelButtonRow = menuPanelLines.firstIndex {
            isCodeLine($0) && $0.contains("PanelToggleRow(title: buttonStrings.pageTitle,")
        }.map {
            menuPanelLines[$0...].prefix(24).filter(isCodeLine).joined().filter { !$0.isWhitespace }
        } ?? ""
        let engagedName = panelButtonRow.range(of: "needsAttention:").map {
            String(panelButtonRow[$0.upperBound...].prefix { $0.isLetter || $0.isNumber || $0 == "_" })
        } ?? ""
        let engagedDefinition = menuPanelLines.first {
            isCodeLine($0) && !engagedName.isEmpty && $0.contains("let \(engagedName)")
        } ?? ""
        suite.expect(!engagedName.isEmpty
                && panelButtonRow.contains("needsAccessibility:\(engagedName)")
                && panelButtonRow.contains("permissionAction:accessibilityPermissionAction(\(engagedName))")
                && panelButtonRow.contains("accessoryTitle:\(engagedName)?")
                && !panelShortcutProperty.isEmpty && !panelSpacesProperty.isEmpty
                && engagedDefinition.contains(panelShortcutProperty)
                && engagedDefinition.contains(panelSpacesProperty),
               "the panel mouse-button row's caption, attention state, grant button and "
                   + "Manage link all read one engaged flag built from both switches")

        // Issue #2896: the panel Super key link names the mapping only while
        // the key is on with Accessibility. Without the grant nothing is
        // mapped, so it keeps Set up… beside the warning, and a switched-off
        // row shows no link, like the rows above. The link is the key and its
        // key caps alone, because the sentence gets cut in a mini button at
        // the panel width; the sentence stays the caption and tooltip.
        let panelSuperKeyCase = menuPanelLines.firstIndex {
            $0.trimmingCharacters(in: .whitespaces) == "case .superKey:"
        }.map { start in
            menuPanelLines[(start + 1)...]
                .prefix { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("case .") }
                .filter(isCodeLine)
        } ?? []
        let panelSuperKeyCode = panelSuperKeyCase.joined().filter { !$0.isWhitespace }
        let superKeyLinkName = panelSuperKeyCode.range(
            of: "accessoryTitle:superKeyEnabled?(permissions.accessibility?").map {
            String(panelSuperKeyCode[$0.upperBound...].prefix { $0.isLetter || $0.isNumber || $0 == "_" })
        } ?? ""
        suite.expect(!superKeyLinkName.isEmpty
                && panelSuperKeyCode.contains("accessoryTitle:superKeyEnabled?(permissions.accessibility"
                    + "?\(superKeyLinkName):superKeyStrings.manageButton):nil,"),
               "the panel Super key row shows its mapping link only while the key is on with "
                   + "Accessibility, keeps Set up… without it, and shows no link while it is off")
        let superKeyLinkDefinition = panelSuperKeyCase.first {
            !superKeyLinkName.isEmpty && $0.contains("let \(superKeyLinkName) =")
        }?.trimmingCharacters(in: .whitespaces) ?? ""
        suite.expect(superKeyLinkDefinition
                == "let \(superKeyLinkName) = \"\\(superKeyStrings.sourceLabel(superKeySource)) \\(keyCaps)\""
                && panelSuperKeyCode.contains(
                    "letkeyCaps=SuperKeySupport.modifiers(from:superKeyModifierStorage).keyCaps.joined()")
                && panelSuperKeyCode.contains("letmodifierCaption=String(format:superKeyStrings.panelCaptionFormat,"
                    + "superKeyStrings.sourceLabel(superKeySource),keyCaps)")
                && panelSuperKeyCode.contains("caption:caption(modifierCaption,needsAccessibility:superKeyEnabled)"),
               "the panel Super key link reads the key and its key caps without the verb, and the "
                   + "row caption keeps the full mapping sentence: \(superKeyLinkDefinition)")

        // Per call site, not the last one seen: a second one added later must
        // read the switch too, and a file that lost the call entirely has to
        // fail rather than pass on an empty search.
        var shortcutCallSites = 0
        var callSitesMissingShortcutSwitch: [String] = []
        for (index, line) in spacesServiceLines.enumerated()
        where isCodeLine(line)
            && line.contains("guard let shortcut = MouseButtonShortcutSupport.firesShortcut(") {
            shortcutCallSites += 1
            let window = spacesServiceLines[index...].prefix(7)
            let readsSwitch = window.contains {
                isCodeLine($0) && $0.contains(
                    "isEnabled: UserDefaults.standard.bool(forKey: DefaultsKey.mouseButtonShortcutsEnabled)")
            }
            let passesPressOn = window.contains {
                isCodeLine($0) && $0.contains("else { return Unmanaged.passUnretained(event) }")
            }
            if !readsSwitch || !passesPressOn {
                callSitesMissingShortcutSwitch.append("MouseButtonShortcutService.swift:\(index + 1)")
            }
        }
        suite.expect(shortcutCallSites > 0 && callSitesMissingShortcutSwitch.isEmpty,
               "a tap kept up for the drag alone never fires a mapping the shortcut switch turned "
                   + "off, and that button's click passes through whole: \(callSitesMissingShortcutSwitch)")
        suite.expect(spacesServiceLines.contains {
            isCodeLine($0) && $0.contains(
                "let wanted = (enabled && !mappings.isEmpty) || isCapturing || spacesButton != nil")
        }, "a capture holds the tap up by itself: the press asked for may be the drag's, "
            + "whose switch is not the shortcut switch")

        let mouseSettingsLines = ((try? String(
            contentsOfFile: "Sources/Vorssaint/UI/Settings/MouseButtonSettings.swift",
            encoding: .utf8)) ?? "").components(separatedBy: "\n")
        // Matched as the whole line, indentation included: at Section-child
        // depth no outer `if enabled` can quietly re-gate the list behind the
        // shortcut switch alone.
        var exceptionsListCoversBothSwitches = false
        for (index, line) in mouseSettingsLines.enumerated()
        where line == "            if enabled || spacesEnabled {" {
            var cursor = index + 1
            while cursor < mouseSettingsLines.count, !isCodeLine(mouseSettingsLines[cursor]) {
                cursor += 1
            }
            exceptionsListCoversBothSwitches = cursor < mouseSettingsLines.count
                && mouseSettingsLines[cursor].contains("MouseExceptionsList(scope: .buttonShortcuts)")
        }
        suite.expect(exceptionsListCoversBothSwitches,
               "the exception list the tap consults for the drag stays on screen while either switch is on")
        var spacesSwitchOffDropsBinding = false
        for (index, line) in mouseSettingsLines.enumerated()
        where isCodeLine(line) && line.contains(".onChange(of: spacesEnabled)") {
            let window = mouseSettingsLines[index...].prefix(12)
            let stop = window.firstIndex {
                $0.trimmingCharacters(in: .whitespaces) == "stopSpacesCapture()"
            }
            let clear = window.firstIndex {
                $0.trimmingCharacters(in: .whitespaces) == "spacesButton = 0"
            }
            if let stop, let clear, stop < clear { spacesSwitchOffDropsBinding = true }
        }
        suite.expect(spacesSwitchOffDropsBinding,
               "the drag's own OFF branch drops its binding, so no hidden button ever refuses a shortcut")
        // The drag capture speaks its own strings: the shortcut capture's
        // prompt invites the side wheel the drag refuses, and its refusals
        // point at a list that is off screen with the shortcut switch off.
        var spacesPromptIsOwn = false
        for (index, line) in mouseSettingsLines.enumerated()
        where isCodeLine(line) && line.contains("private var spacesRow: some View {") {
            let window = mouseSettingsLines[index...].prefix(10)
            spacesPromptIsOwn = window.contains {
                isCodeLine($0) && $0.contains("Text(text.spacesCaptureWaiting)")
            } && !window.contains {
                isCodeLine($0) && $0.contains("text.captureWaiting")
            }
        }
        suite.expect(spacesPromptIsOwn,
               "the drag capture's waiting prompt never invites the side wheel the drag refuses")
        var spacesRefusalsAreOwn = false
        for (index, line) in mouseSettingsLines.enumerated()
        where isCodeLine(line) && line.contains("private func handleSpacesCapture") {
            let window = mouseSettingsLines[index...].prefix(16)
            spacesRefusalsAreOwn = window.contains {
                isCodeLine($0) && $0.contains("text.spacesCaptureUnsupported")
            } && window.contains {
                isCodeLine($0) && $0.contains("text.spacesCaptureExists")
            } && !window.contains {
                isCodeLine($0) && ($0.contains("text.captureUnsupported") || $0.contains("text.captureExists"))
            }
        }
        suite.expect(spacesRefusalsAreOwn,
               "the drag capture's refusals recommend only what the drag accepts and point at no list")
        // A button half-way through becoming a shortcut is still spoken for.
        // startSpacesCapture() calls stopCapture(), which clears `capturing`
        // and the feedback but leaves `pendingButton` and its row standing, so
        // without this clause the drag takes a button the shortcut flow is
        // still holding — and finishing that shortcut then drives the binding
        // to nil while the drag's row goes on naming the button.
        var spacesCaptureRefusesPending = false
        for (index, line) in mouseSettingsLines.enumerated()
        where isCodeLine(line) && line.contains("private func handleSpacesCapture") {
            let window = mouseSettingsLines[index...].prefix(16)
            spacesCaptureRefusesPending = window.contains {
                isCodeLine($0) && $0.contains("pendingButton == seen")
            }
        }
        suite.expect(spacesCaptureRefusesPending,
               "the drag capture refuses a button that is mid-way through becoming a shortcut")

        // A synthesized press has to carry the same flags a finger produces,
        // or the system matches it against no shortcut of its own (issue #401).
        suite.expect(GlobalShortcut(keyCode: Int64(kVK_ANSI_N), modifiers: [.command, .shift])
                .syntheticEventFlags == [.maskCommand, .maskShift],
               "an ordinary key goes out with its modifiers and nothing else")
        suite.expect(GlobalShortcut(keyCode: Int64(kVK_RightArrow), modifiers: [.control, .command])
                .syntheticEventFlags == [.maskControl, .maskCommand, .maskSecondaryFn, .maskNumericPad],
               "an arrow goes out as a function key of the numeric pad, the way it arrives")
        suite.expect(GlobalShortcut(keyCode: Int64(kVK_F13), modifiers: [.control, .option, .command])
                .syntheticEventFlags
                == [.maskControl, .maskAlternate, .maskCommand, .maskSecondaryFn],
               "an F key goes out as a function key")
        suite.expect(GlobalShortcut(keyCode: Int64(kVK_PageDown), modifiers: [.command])
                .syntheticEventFlags == [.maskCommand, .maskSecondaryFn]
                && GlobalShortcut(keyCode: Int64(kVK_ForwardDelete), modifiers: [.command])
                .syntheticEventFlags == [.maskCommand, .maskSecondaryFn],
               "the navigation block counts as function keys too")
        suite.expect(GlobalShortcut(keyCode: Int64(kVK_ANSI_Keypad5), modifiers: [.control])
                .syntheticEventFlags == [.maskControl, .maskNumericPad],
               "a keypad key goes out as part of the keypad, without the function flag")
        suite.expect(GlobalShortcut(keyCode: Int64(kVK_Delete), modifiers: [.command])
                .syntheticEventFlags == [.maskCommand]
                && GlobalShortcut(keyCode: Int64(kVK_Escape), modifiers: [.command])
                .syntheticEventFlags == [.maskCommand]
                && GlobalShortcut(keyCode: Int64(kVK_Return), modifiers: [.control, .option])
                .syntheticEventFlags == [.maskControl, .maskAlternate],
               "the keys beside them are ordinary and stay ordinary")

        // MARK: Super key (issue #330)

        suite.expect(Defaults.registeredDefaults[DefaultsKey.superKeyEnabled] as? Bool == false,
               "the super key ships off by default")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.superKeySource] as? String
                == SuperKeySource.capsLock.rawValue,
               "the super key keeps Caps Lock as its default source")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.superKeyModifiers] as? String
                == SuperKeySupport.defaultModifierStorageValue,
               "the super key starts with all four modifiers")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.superKeySoloAction] as? String
                == SuperKeySoloAction.none.rawValue,
               "a tap on its own does nothing until the user picks something")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.panelControlSuperKey] as? Bool == true,
               "the super key panel row ships visible like its siblings")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.superKeyMappingApplied] == nil
                && Defaults.registeredDefaults[DefaultsKey.superKeyMappedSource] == nil,
               "mapping recovery state is never registered or backed up")
        suite.expect(!SettingsBackupSupport.exportKeys().contains(DefaultsKey.superKeyMappingApplied)
                && !SettingsBackupSupport.exportKeys().contains(DefaultsKey.superKeyMappedSource)
                && SettingsBackupSupport.exportKeys().contains(DefaultsKey.superKeyEnabled)
                && SettingsBackupSupport.exportKeys().contains(DefaultsKey.superKeySource)
                && SettingsBackupSupport.exportKeys().contains(DefaultsKey.superKeyModifiers)
                && SettingsBackupSupport.exportKeys().contains(DefaultsKey.superKeySoloAction),
               "the Super key preferences travel in a backup, the mapping state stays behind")
        suite.expect(AppFeature.superKey.enabledKeys == [DefaultsKey.superKeyEnabled]
                && AppFeature.superKey.permissions == [.accessibility]
                && AppFeature.superKey.group == .mouseKeyboard
                && AppFeature.superKey.energyProfile == .inputs,
               "the hub knows the super key's switch and native input switching needs no Automation")
        suite.expect(FeatureVisibilitySupport.features(for: .superKey) == [.superKey]
                && !FeatureVisibilitySupport.isPageVisible(.superKey, isAvailable: { _ in false }),
               "the page leaves the sidebar when the feature is off in the hub")
        suite.expect(SuperKeySoloAction.sanitized("escape") == .escape
                && SuperKeySoloAction.sanitized("capsLock") == .capsLock
                && SuperKeySoloAction.sanitized("inputSource") == .inputSource
                && SuperKeySoloAction.sanitized("nonsense") == SuperKeySoloAction.none
                && SuperKeySoloAction.sanitized(nil) == SuperKeySoloAction.none,
               "a stored solo action is trusted only when the app still knows it")
        suite.expect(SuperKeySource.sanitized("rightCommand") == .rightCommand
                && SuperKeySource.sanitized("nonsense") == .capsLock
                && SuperKeySource.sanitized(nil) == .capsLock
                && SuperKeySource.capsLock.usage == 0x700000039
                && SuperKeySource.rightControl.usage == 0x7000000E4
                && SuperKeySource.rightShift.usage == 0x7000000E5
                && SuperKeySource.rightOption.usage == 0x7000000E6
                && SuperKeySource.rightCommand.usage == 0x7000000E7
                && Set(SuperKeySource.allCases.map(\.usage)).count == SuperKeySource.allCases.count
                && Set(SuperKeySource.allCases.map(\.keyCode)).count == SuperKeySource.allCases.count,
               "stored sources are validated and each supported key has distinct HID data")
        suite.expect(SuperKeySource.capsLock.systemImage == "capslock"
                && SuperKeySource.rightCommand.systemImage == "command"
                && SuperKeySource.rightOption.systemImage == "option"
                && SuperKeySource.rightControl.systemImage == "control"
                && SuperKeySource.rightShift.systemImage == "shift",
               "each super key source has a matching system image")
        suite.expect(SuperKeySupport.modifiers(from: "control+option+command")
                == [.control, .option, .command]
                && SuperKeySupport.modifiers(from: "shift") == .validMask
                && SuperKeySupport.modifiers(from: "control+") == .validMask
                && SuperKeySupport.modifiers(from: "") == .validMask
                && SuperKeySupport.modifiers(from: "invalid") == .validMask
                && SuperKeySupport.modifiers(from: nil) == .validMask,
               "stored Super key modifiers require a shortcut modifier or use the default")
        suite.expect(SuperKeySupport.storageValue(for: [.control, .option, .command])
                == "control+option+command"
                && SuperKeySupport.storageValue(for: [])
                    == SuperKeySupport.defaultModifierStorageValue,
               "Super key modifiers keep stable storage and never save an empty combination")
        suite.expect(SuperKeySupport.soloEffect(action: .none,
                                          longHold: false,
                                          repeated: false) == .none
                && SuperKeySupport.soloEffect(action: .escape,
                                              longHold: false,
                                              repeated: false) == .escape
                && SuperKeySupport.soloEffect(action: .escape,
                                              longHold: true,
                                              repeated: true) == .none
                && SuperKeySupport.soloEffect(action: .capsLock,
                                              longHold: true,
                                              repeated: false) == .capsLock
                && SuperKeySupport.soloEffect(action: .capsLock,
                                              longHold: false,
                                              repeated: true) == .none,
               "existing solo actions keep their tap, hold and repeat behavior")
        suite.expect(SuperKeySupport.soloEffect(action: .inputSource,
                                          longHold: false,
                                          repeated: false) == .inputSource
                && SuperKeySupport.soloEffect(action: .inputSource,
                                              longHold: false,
                                              repeated: true) == .inputSource
                && SuperKeySupport.soloEffect(action: .inputSource,
                                              longHold: true,
                                              repeated: false) == .capsLock
                && SuperKeySupport.soloEffect(action: .inputSource,
                                              longHold: true,
                                              repeated: true) == .capsLock,
               "the input-source action switches on a quick press and reserves a hold for Caps Lock")
        suite.expect(SuperKeySupport.hasNativeCapsLock(in: nil)
                && SuperKeySupport.hasNativeCapsLock(in: [])
                && SuperKeySupport.hasNativeCapsLock(in: [["HIDKeyboardModifierMappingSrc": NSNumber(value: SuperKeySource.rightCommand.usage)]])
                && !SuperKeySupport.hasNativeCapsLock(in: [["HIDKeyboardModifierMappingSrc": NSNumber(value: SuperKeySource.capsLock.usage)]])
                && !SuperKeySupport.hasNativeCapsLock(in: [["unrecognized": 1]])
                && !SuperKeySupport.hasNativeCapsLock(in: "unrecognized"),
               "a keyboard must have a native Caps Lock before its lock is cleared during repair")
        suite.expect(SuperKeySupport.nextInputSourceID(currentID: "abc",
                                                 enabledIDs: ["abc", "pinyin", "kana"]) == "pinyin"
                && SuperKeySupport.nextInputSourceID(currentID: "kana",
                                                     enabledIDs: ["abc", "pinyin", "kana"]) == "abc"
                && SuperKeySupport.nextInputSourceID(currentID: "missing",
                                                     enabledIDs: ["abc", "pinyin"]) == "abc"
                && SuperKeySupport.nextInputSourceID(currentID: nil,
                                                     enabledIDs: ["abc"]) == nil,
               "input sources cycle through the enabled system list without a hard-coded shortcut")

        let capsMapping = SuperKeyMapping(source: SuperKeySource.capsLock.usage,
                                          destination: SuperKeySupport.triggerUsage)
        let rightCommandMapping = SuperKeyMapping(source: SuperKeySource.rightCommand.usage,
                                                  destination: SuperKeySupport.triggerUsage)
        let foreignMapping = SuperKeyMapping(source: 0x700000064, destination: 0x700000035)
        suite.expect(SuperKeySupport.mappings(enablingSuperKey: true, existing: []) == [capsMapping],
               "turning the key on maps caps lock to the key it arrives as")
        suite.expect(SuperKeySupport.mappings(enablingSuperKey: true, existing: [foreignMapping])
                == [capsMapping, foreignMapping],
               "a mapping the user set up elsewhere survives turning the feature on")
        suite.expect(SuperKeySupport.mappings(enablingSuperKey: true,
                                        existing: [capsMapping, foreignMapping],
                                        source: .rightCommand,
                                        ownedSource: .capsLock)
                == [rightCommandMapping, foreignMapping],
               "changing sources removes the old owned mapping before adding the new one")
        suite.expect(SuperKeySupport.mappings(enablingSuperKey: false,
                                        existing: [capsMapping, foreignMapping],
                                        ownedSource: .capsLock)
                == [foreignMapping],
               "turning it off removes only the entry this feature owns")
        let foreignCapsMapping = SuperKeyMapping(source: SuperKeySource.capsLock.usage,
                                                 destination: 0x700000029)
        let foreignRightCommandMapping = SuperKeyMapping(source: SuperKeySource.rightCommand.usage,
                                                         destination: 0x700000029)
        suite.expect(SuperKeySupport.hasMappingConflict(in: [foreignCapsMapping])
                && SuperKeySupport.mappings(enablingSuperKey: true,
                                            existing: [foreignCapsMapping]) == [foreignCapsMapping]
                && SuperKeySupport.mappings(enablingSuperKey: false,
                                            existing: [foreignCapsMapping]) == [foreignCapsMapping],
               "an existing Caps Lock mapping is refused and preserved in both directions")
        suite.expect(SuperKeySupport.hasMappingConflict(in: [foreignRightCommandMapping],
                                                  source: .rightCommand),
               "an existing mapping on a selected right-side source blocks activation")
        suite.expect(SuperKeySupport.hasMappingConflict(in: [capsMapping])
                && !SuperKeySupport.hasMappingConflict(in: [capsMapping],
                                                       ownedSource: .capsLock)
                && !SuperKeySupport.hasMappingConflict(
                    in: [SuperKeyMapping(source: 0x70000003E,
                                         destination: SuperKeySupport.triggerUsage)],
                    ownedSource: .capsLock
                )
                && !SuperKeySupport.hasMappingConflict(
                    in: [capsMapping],
                    source: .rightCommand,
                    ownedSource: .capsLock
                )
                && SuperKeySupport.mappings(enablingSuperKey: true,
                                            existing: [capsMapping]) == [capsMapping],
               "an identical external Caps Lock mapping is not claimed without ownership proof, another key mapped onto F18 is no conflict, and owned source transitions stay clear")
        suite.expect(SuperKeySupport.mappingArgument([capsMapping])
                == "{\"UserKeyMapping\":[{\"HIDKeyboardModifierMappingSrc\":30064771129,\"HIDKeyboardModifierMappingDst\":30064771181}]}",
               "the mapping table goes out in the form the system takes")
        suite.expect(SuperKeySupport.mappingArgument([]) == "{\"UserKeyMapping\":[]}",
               "an empty table clears the mapping")
        suite.expect(SuperKeySupport.parseMappings(property: nil) == []
                && SuperKeySupport.parseMappings(property: SuperKeySupport.mappingProperty([foreignMapping]))
                    == [foreignMapping]
                && SuperKeySupport.parseMappings(property: ["invalid"]) == nil,
               "per-device UserKeyMapping properties parse nil, arrays and reject malformed tables")
        let perKeyboard = SuperKeySupport.planPerKeyboardMappings(
            tables: [[], [foreignMapping]],
            enabled: true,
            source: .capsLock
        )
        suite.expect(perKeyboard == .apply([
            SuperKeySupport.KeyboardMappingPlan(existing: [], wanted: [capsMapping]),
            SuperKeySupport.KeyboardMappingPlan(existing: [foreignMapping], wanted: [capsMapping, foreignMapping]),
        ]), "per-keyboard planning merges Super Key independently onto each keyboard without copying foreign rules")
        let secondTrigger = SuperKeyMapping(source: 0x70000003E, destination: SuperKeySupport.triggerUsage)
        suite.expect(SuperKeySupport.planPerKeyboardMappings(
            tables: [[], [secondTrigger]],
            enabled: true,
            source: .capsLock
        ) == .apply([
            SuperKeySupport.KeyboardMappingPlan(existing: [], wanted: [capsMapping]),
            SuperKeySupport.KeyboardMappingPlan(existing: [secondTrigger], wanted: [capsMapping, secondTrigger]),
        ]) && SuperKeySupport.planPerKeyboardMappings(
            tables: [[], [SuperKeyMapping(source: SuperKeySource.capsLock.usage, destination: 0x700000029)]],
            enabled: true,
            source: .capsLock
        ) == .foreignMapping,
        "another key mapped onto F18 keeps working, and the selected key mapped elsewhere on any keyboard refuses activation")
        let clearingPlans = SuperKeySupport.planPerKeyboardMappings(
            tables: [[capsMapping], [foreignMapping, capsMapping], [foreignMapping], []],
            enabled: false,
            source: .capsLock,
            ownedSource: .capsLock
        )
        var clearingWrites: [Bool] = []
        if case .apply(let plans) = clearingPlans { clearingWrites = plans.map(\.needsWrite) }
        suite.expect(clearingPlans == .apply([
            SuperKeySupport.KeyboardMappingPlan(existing: [capsMapping], wanted: []),
            SuperKeySupport.KeyboardMappingPlan(existing: [foreignMapping, capsMapping], wanted: [foreignMapping]),
            SuperKeySupport.KeyboardMappingPlan(existing: [foreignMapping], wanted: [foreignMapping]),
            SuperKeySupport.KeyboardMappingPlan(existing: [], wanted: []),
        ]) && clearingWrites == [true, true, false, false]
                && SuperKeySupport.planPerKeyboardMappings(tables: [], enabled: false) == .noKeyboard,
               "clearing takes only the owned entry out of each keyboard and writes no keyboard that never had it")
        let twoPlanned: [UInt64: [SuperKeyMapping]] = [1: [capsMapping], 2: [capsMapping, foreignMapping]]
        suite.expect(SuperKeySupport.perKeyboardReadback(
            planned: twoPlanned, actual: [2: [foreignMapping, capsMapping], 1: [capsMapping]]) == .confirmed
                && SuperKeySupport.perKeyboardReadback(
                    planned: twoPlanned, actual: [1: [capsMapping], 3: []]) == .confirmed
                && SuperKeySupport.perKeyboardReadback(planned: twoPlanned, actual: [3: []]) == .noKeyboard
                && SuperKeySupport.perKeyboardReadback(planned: twoPlanned, actual: [:]) == .noKeyboard
                && SuperKeySupport.perKeyboardReadback(
                    planned: twoPlanned, actual: [1: [capsMapping], 2: [capsMapping]]) == .mismatch
                && SuperKeySupport.perKeyboardReadback(
                    planned: twoPlanned, actual: [1: [capsMapping, foreignMapping], 2: [capsMapping]]) == .mismatch
                && SuperKeySupport.perKeyboardReadback(
                    planned: twoPlanned, actual: [1: nil, 2: [capsMapping, foreignMapping]]) == .mismatch,
               "the readback is matched by registry ID: a keyboard that left or arrived is no refusal, a wrong or unreadable table is")

        // The crash guard clears keyboard by keyboard too. It runs here on
        // simulated keyboards, through the same code the real services get.
        final class GuardKeyboard {
            var table: [SuperKeyMapping]
            var readable = true
            var keepsItsTable = false
            var writes = 0
            init(_ table: [SuperKeyMapping]) { self.table = table }
        }
        func guardAccess(_ list: @escaping () -> [GuardKeyboard]?)
            -> SuperKeyMappingGuard.KeyboardAccess<GuardKeyboard> {
            SuperKeyMappingGuard.KeyboardAccess(
                keyboards: {
                    list()?.map { keyboard in
                        (keyboard: keyboard,
                         id: UInt64(UInt(bitPattern: ObjectIdentifier(keyboard).hashValue)))
                    }
                },
                table: { $0.readable ? $0.table : nil },
                write: { keyboard, mappings in
                    keyboard.writes += 1
                    if !keyboard.keepsItsTable { keyboard.table = mappings }
                }
            )
        }
        let remoteOnly = SuperKeyMapping(source: 0x70000003E, destination: 0)
        let guardBuiltIn = GuardKeyboard([capsMapping])
        let guardRemote = GuardKeyboard([capsMapping, remoteOnly, foreignMapping])
        let guardOtherSource = GuardKeyboard([rightCommandMapping, capsMapping])
        let guardForeignOnly = GuardKeyboard([remoteOnly])
        let guardEmpty = GuardKeyboard([])
        let guardBoards = [guardBuiltIn, guardRemote, guardOtherSource, guardForeignOnly, guardEmpty]
        suite.expect(SuperKeyMappingGuard.clearPerKeyboard(source: .capsLock,
                                                           using: guardAccess { guardBoards }) == true
                && guardBuiltIn.table.isEmpty
                && SuperKeySupport.mappingsMatch(guardRemote.table, [remoteOnly, foreignMapping])
                && guardOtherSource.table == [rightCommandMapping]
                && guardForeignOnly.table == [remoteOnly] && guardForeignOnly.writes == 0
                && guardEmpty.writes == 0
                && guardBoards.map(\.writes) == [1, 1, 1, 0, 0],
               "after a crash each keyboard loses only the entry for the guarded key, and a keyboard without it is not written")
        suite.expect(SuperKeyMappingGuard.clearPerKeyboard(source: .capsLock,
                                                           using: guardAccess { guardBoards }) == true
                && guardBoards.map(\.writes) == [1, 1, 1, 0, 0],
               "a second cleanup finds nothing to clear and writes nothing")
        let guardStays = GuardKeyboard([capsMapping, remoteOnly])
        let guardLeaves = GuardKeyboard([capsMapping])
        let guardArrives = GuardKeyboard([capsMapping])
        var guardListings = 0
        let shifting = guardAccess {
            guardListings += 1
            return guardListings == 1 ? [guardLeaves, guardStays] : [guardArrives, guardStays]
        }
        suite.expect(SuperKeyMappingGuard.clearPerKeyboard(source: .capsLock, using: shifting) == true
                && guardStays.table == [remoteOnly] && guardArrives.writes == 0,
               "a keyboard that leaves or arrives during the cleanup does not fail it")
        let guardStubborn = GuardKeyboard([capsMapping])
        guardStubborn.keepsItsTable = true
        let guardBesideStubborn = GuardKeyboard([capsMapping])
        suite.expect(SuperKeyMappingGuard.clearPerKeyboard(
            source: .capsLock, using: guardAccess { [guardStubborn, guardBesideStubborn] }) == false
                && guardBesideStubborn.table.isEmpty,
               "a keyboard that keeps the entry fails the cleanup, and the others are cleared all the same")
        let guardUnreadable = GuardKeyboard([capsMapping])
        guardUnreadable.readable = false
        let guardBesideUnreadable = GuardKeyboard([capsMapping])
        suite.expect(SuperKeyMappingGuard.clearPerKeyboard(
            source: .capsLock, using: guardAccess { [guardBesideUnreadable, guardUnreadable] }) == false
                && guardBesideUnreadable.writes == 0 && guardUnreadable.writes == 0
                && SuperKeyMappingGuard.clearPerKeyboard(source: .capsLock, using: guardAccess { nil }) == nil
                && SuperKeyMappingGuard.clearPerKeyboard(source: .capsLock, using: guardAccess { [] }) == true,
               "a table that cannot be read stops the cleanup before any write, and an unreadable list leaves it to the shared table")
        suite.expect(SuperKeySupport.mappingsMatch([capsMapping, foreignMapping],
                                             [foreignMapping, capsMapping])
                && !SuperKeySupport.mappingsMatch([capsMapping], [foreignMapping]),
               "mapping readback compares the complete table without depending on its order")
        suite.expect(SuperKeySupport.mappingMarkerAfterClear(previous: true,
                                                       readbackConfirmed: false)
                && !SuperKeySupport.mappingMarkerAfterClear(previous: true,
                                                            readbackConfirmed: true)
                && !SuperKeySupport.mappingMarkerAfterClear(previous: false,
                                                            readbackConfirmed: false),
               "only confirmed clear readback removes the write-ahead mapping marker")
        suite.expect(SuperKeySupport.mappingRequestIsAuthorized(
            requestGeneration: 4,
            currentGeneration: 4,
            tapIsCurrent: true,
            stopping: false
        )
                && !SuperKeySupport.mappingRequestIsAuthorized(
                    requestGeneration: 4,
                    currentGeneration: 5,
                    tapIsCurrent: true,
                    stopping: false
                )
                && !SuperKeySupport.mappingRequestIsAuthorized(
                    requestGeneration: 4,
                    currentGeneration: 4,
                    tapIsCurrent: false,
                    stopping: false
                ),
               "a stop or replaced event tap invalidates a queued Super key mapping")
        suite.expect(SuperKeyMappingGuard.cleanupSource(in: [
            "Vorssaint", SuperKeyMappingGuard.cleanupArgument, "capsLock",
        ]) == .capsLock
                && SuperKeyMappingGuard.cleanupSource(in: [
                    "Vorssaint", SuperKeyMappingGuard.cleanupArgument, "rightCommand",
                ]) == .rightCommand
                && SuperKeyMappingGuard.cleanupSource(in: [
                    "Vorssaint", SuperKeyMappingGuard.cleanupArgument, "invalid",
                ]) == nil,
               "the crash guard accepts only a real Super key source")

        let mappingReport = """
        RegistryID  Key                   Value
        100000a84   UserKeyMapping   (
                {
                HIDKeyboardModifierMappingDst = 30064771181;
                HIDKeyboardModifierMappingSrc = 30064771129;
            }
        )
        100000a85   UserKeyMapping   (
                {
                HIDKeyboardModifierMappingDst = 30064771181;
                HIDKeyboardModifierMappingSrc = 30064771129;
            }
        )
        """
        suite.expect(SuperKeySupport.parseMappings(mappingReport) == [capsMapping],
               "the same entry on two keyboards is read once")
        suite.expect(SuperKeySupport.mappingReportConfirms(mappingReport, expected: [capsMapping]),
               "mapping readback confirms the requested table on every keyboard")
        let partiallyMappedReport = mappingReport + """

        100000a86   UserKeyMapping   (
        )
        """
        suite.expect(!SuperKeySupport.mappingReportConfirms(partiallyMappedReport,
                                                      expected: [capsMapping])
                && !SuperKeySupport.mappingReportConfirms("", expected: []),
               "one unmapped keyboard or a missing readback cannot confirm a global write")
        suite.expect(SuperKeySupport.parseMappings("RegistryID  Key  Value\n100000a84 UserKeyMapping (null)").isEmpty
                && SuperKeySupport.parseMappings("").isEmpty,
               "a keyboard with no mapping reads as none")
        let heterogeneousUserMappingReport = """
        RegistryID  Key                   Value
        100000a84   UserKeyMapping   (
                {
                HIDKeyboardModifierMappingDst = 30064771125;
                HIDKeyboardModifierMappingSrc = 30064771172;
            }
        )
        100000a85   UserKeyMapping   (
        )
        """
        suite.expect(SuperKeySupport.consistentMappings(
            heterogeneousUserMappingReport,
            property: SuperKeySupport.userMappingProperty
        ) == nil, "device-specific key mappings are never copied onto every keyboard")
        let ownedDifferenceReport = """
        RegistryID  Key                   Value
        100000a84   UserKeyMapping   (
                {
                HIDKeyboardModifierMappingDst = 30064771181;
                HIDKeyboardModifierMappingSrc = 30064771129;
            }
                {
                HIDKeyboardModifierMappingDst = 30064771125;
                HIDKeyboardModifierMappingSrc = 30064771172;
            }
        )
        100000a85   UserKeyMapping   (
                {
                HIDKeyboardModifierMappingDst = 30064771125;
                HIDKeyboardModifierMappingSrc = 30064771172;
            }
        )
        """
        suite.expect(SuperKeySupport.consistentMappings(
            ownedDifferenceReport,
            property: SuperKeySupport.userMappingProperty,
            ownedSource: .capsLock
        ) == [foreignMapping], "a newly connected keyboard can converge when only the owned mapping differs")
        suite.expect(SuperKeyMappingGuard.mappingsAfterCleanup(
            ownedDifferenceReport,
            source: .capsLock
        ) == [foreignMapping],
               "the crash guard removes only the mapping owned by the Super key")

        suite.expect(SuperKeySupport.readMappings(
            "", property: SuperKeySupport.userMappingProperty
        ) == .noKeyboard
            && SuperKeySupport.readMappings(
                "RegistryID  Key  Value\n", property: SuperKeySupport.userMappingProperty
            ) == .noKeyboard,
            "an empty hidutil report means no keyboard yet, not a foreign mapping")
        suite.expect(SuperKeySupport.readMappings(
            "unexpected output", property: SuperKeySupport.userMappingProperty
        ) == .unreadable, "an unreadable report cannot leave the service waiting for a keyboard")
        suite.expect(SuperKeySupport.readMappings(
            heterogeneousUserMappingReport,
            property: SuperKeySupport.userMappingProperty
        ) == .foreignMapping,
            "keyboards that disagree still read as a foreign mapping")
        suite.expect(SuperKeySupport.readMappings(
            mappingReport, property: SuperKeySupport.userMappingProperty
        ) == .consistent([capsMapping])
            && SuperKeySupport.consistentMappings(
                mappingReport, property: SuperKeySupport.userMappingProperty
            ) == [capsMapping],
            "a consistent report reads as one safe table, and the legacy helper keeps it")

        let noActionReport = """
        HIDKeyboardModifierMappingPairs = {
          HIDKeyboardModifierMappingSrc = 30064771129;
          HIDKeyboardModifierMappingDst = "-1";
        }
        """
        suite.expect(SuperKeySupport.parseMappings(noActionReport)
                == [SuperKeyMapping(source: SuperKeySource.capsLock.usage,
                                    destination: UInt64.max)],
               "hidutil's signed no-action value keeps its unsigned HID meaning")
        // The page is the only place a refused mapping is visible, so the
        // reason has to reach it and be spelled out there.
        let superKeySettingsSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/UI/Settings/SuperKeySettings.swift",
            encoding: .utf8)) ?? ""
        let failureMark = superKeySettingsSource.range(of: "superKey.mappingFailure")
        let runningMark = superKeySettingsSource.range(of: "superKey.isRunning")
        suite.expect(failureMark != nil && runningMark != nil
                && failureMark!.lowerBound < runningMark!.lowerBound
                && superKeySettingsSource.contains("text.mappingFailure(failure)"),
               "the Super key page names a refused mapping ahead of the working state")

        var superKeyState = SuperKeySupport.State()
        suite.expect(superKeyState.decide(.otherKey) == .pass,
               "with the key up, typing is untouched")
        suite.expect(superKeyState.decide(.triggerDown(
            isRepeat: false, hasPrimaryModifiers: false, timestamp: 0
        )) == .swallow,
               "the key itself never reaches an app")
        suite.expect(superKeyState.isHeld
                && superKeyState.decide(.otherKey) == .addModifiers
                && superKeyState.decide(.otherKey) == .addModifiers,
               "every key pressed while it is held carries the configured modifiers")
        suite.expect(superKeyState.decide(.triggerUp(timestamp: 1)) == .swallow && !superKeyState.isHeld,
               "releasing after a combination does nothing on its own")

        // What the watchdog leans on: a press whose release never arrived is
        // let go of, and typing goes back to normal without the key being
        // touched again.
        var lostReleaseState = SuperKeySupport.State()
        _ = lostReleaseState.decide(.triggerDown(
            isRepeat: false, hasPrimaryModifiers: false, timestamp: 0
        ))
        suite.expect(lostReleaseState.decide(.otherKey) == .addModifiers,
               "a press with no release still carries the modifiers while it stands")
        lostReleaseState.reset()
        suite.expect(lostReleaseState.decide(.otherKey) == .pass,
               "letting go of a press whose release was lost gives typing back")
        suite.expect(lostReleaseState.decide(.triggerUp(timestamp: 1)) == .swallow,
               "a release arriving after the press was let go does nothing")

        var soloState = SuperKeySupport.State()
        _ = soloState.decide(.triggerDown(
            isRepeat: false, hasPrimaryModifiers: false, timestamp: 1_000_000_000
        ))
        suite.expect(soloState.decide(.triggerUp(timestamp: 1_499_999_999)) == .soloTap(repeated: false),
               "a quick no-repeat press is the solo tap")
        _ = soloState.decide(.triggerDown(
            isRepeat: false, hasPrimaryModifiers: false, timestamp: 2_000_000_000
        ))
        suite.expect(soloState.decide(.triggerDown(
            isRepeat: true, hasPrimaryModifiers: false, timestamp: 2_100_000_000
        )) == .swallow
                && soloState.decide(.triggerUp(timestamp: 2_500_000_000)) == .soloHold(repeated: true),
               "a repeated press held long enough is a repeated solo hold")
        _ = soloState.decide(.triggerDown(
            isRepeat: false, hasPrimaryModifiers: false, timestamp: 3_000_000_000
        ))
        _ = soloState.decide(.otherModifier)
        suite.expect(soloState.decide(.triggerUp(timestamp: 4_000_000_000)) == .swallow,
               "holding it together with another modifier is not a tap either")

        // Drag chords read their modifiers off the mouse-down, not off any
        // keyboard event (#888), so the service must classify mouse presses
        // like other keys and stamp them from a tap at the HID stage — the
        // one place guaranteed to run before every session tap that reads
        // the flags. The service file is not in this binary; pin the shape.
        let superKeyServiceSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/Services/SuperKey/SuperKeyService.swift",
            encoding: .utf8)) ?? ""
        let superKeyServiceCode = superKeyServiceSource
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        suite.expect(superKeyServiceCode.contains(".leftMouseDown, .rightMouseDown, .otherMouseDown")
               && superKeyServiceCode.contains("mouseDownTypes.reduce(CGEventMask(0))")
               && superKeyServiceCode.contains("mouseDownTypes.contains(type) { return .otherKey }")
               && superKeyServiceCode.range(of: "tap: .cghidEventTap") != nil,
               "every mouse press while the super key is held carries the modifiers, stamped at the HID stage")
        // A connecting keyboard is announced by a manager that is never
        // opened. The notice needs no access to the keyboard, and opening one
        // is what macOS puts behind Input Monitoring.
        suite.expect(superKeyServiceCode.contains(
            "IOHIDManagerRegisterDeviceMatchingCallback(manager, Self.keyboardConnected, context)")
               && !superKeyServiceCode.contains("IOHIDManagerOpen"),
               "the super key hears about a new keyboard without opening any keyboard")
        // The tap is woken by its own port and its thread is already
        // user-interactive, so nothing here asks macOS to keep the whole app
        // out of App Nap for as long as the key is on.
        suite.expect(!superKeyServiceCode.contains("beginActivity"),
               "the super key holds no process-wide activity while it is on")
        // A mouse event carries no keycode of its own: the field reads back as
        // 0 on one, which is the keycode for A. The read lives inside classify,
        // below the line that answers the mouse types, so no caller holds a
        // phantom key it could hand to something that looks keys up.
        let keycodeReads = superKeyServiceCode
            .components(separatedBy: ".keyboardEventKeycode").count - 1
        let mouseAnswer = superKeyServiceCode.range(of: "mouseDownTypes.contains(type)")?.lowerBound
        let keycodeRead = superKeyServiceCode.range(of: ".keyboardEventKeycode")?.lowerBound
        suite.expect(keycodeReads == 1
               && mouseAnswer.flatMap({ answer in keycodeRead.map { answer < $0 } }) == true,
               "a mouse press is answered before the super key ever reads a keycode")
        // A refused mouse tap counts as dead so the health check rebuilds it,
        // but exactly once: the rebuild takes the healthy keyboard tap down
        // with it, and a system that refuses refuses the retry too, so an
        // unbounded flag would hiccup super-key input at whatever rate
        // syncWithPreferences fires. The count has to outlive the teardown its
        // own value asked for, so the only place it is put back to zero is its
        // own declaration — never the tap thread's reset block, which the
        // rebuild runs and which would start the loop over.
        let refusalResets = superKeyServiceCode
            .components(separatedBy: "mouseTapRefusals = 0").count - 1
        suite.expect(superKeyServiceCode.contains("?? (mouseTapRefusals == 1)")
               && superKeyServiceCode.contains(
                   "mouseTapRefusals = mouseTap == nil ? self.mouseTapRefusals + 1 : 0")
               && refusalResets == 1,
               "a refused mouse tap is worth one rebuild, and the count survives it")

        var noRepeatHoldState = SuperKeySupport.State()
        _ = noRepeatHoldState.decide(.triggerDown(
            isRepeat: false, hasPrimaryModifiers: false, timestamp: 6_000_000_000
        ))
        suite.expect(noRepeatHoldState.decide(.triggerUp(timestamp: 6_500_000_000)) == .soloHold(repeated: false),
               "a no-repeat press at the hold threshold is a solo hold")

        var fastRepeatState = SuperKeySupport.State()
        _ = fastRepeatState.decide(.triggerDown(
            isRepeat: false, hasPrimaryModifiers: false, timestamp: 8_000_000_000
        ))
        suite.expect(fastRepeatState.decide(.triggerDown(
            isRepeat: true, hasPrimaryModifiers: false, timestamp: 8_100_000_000
        )) == .swallow
                && fastRepeatState.decide(.triggerUp(timestamp: 8_499_999_999)) == .soloTap(repeated: true),
               "a fast repeat remains a quick press and records the repeat")

        var preheldModifierState = SuperKeySupport.State()
        _ = preheldModifierState.decide(.triggerDown(
            isRepeat: false, hasPrimaryModifiers: true, timestamp: 7_000_000_000
        ))
        suite.expect(preheldModifierState.isHeld
                && !preheldModifierState.isAlone
                && preheldModifierState.decide(.triggerUp(timestamp: 7_500_000_000)) == .swallow,
               "a pre-held modifier cancels solo action while keeping Superkey held")

        var resetSoloState = SuperKeySupport.State()
        _ = resetSoloState.decide(.triggerDown(
            isRepeat: false, hasPrimaryModifiers: false, timestamp: 0
        ))
        _ = resetSoloState.decide(.triggerDown(
            isRepeat: true, hasPrimaryModifiers: false, timestamp: 1
        ))
        resetSoloState.reset()
        _ = resetSoloState.decide(.triggerDown(
            isRepeat: false, hasPrimaryModifiers: false, timestamp: 5_000_000_000
        ))
        suite.expect(resetSoloState.decide(.triggerUp(timestamp: 5_499_999_999)) == .soloTap(repeated: false),
               "reset clears the previous press timestamp and repeat state")

        var lateRepeatState = SuperKeySupport.State()
        _ = lateRepeatState.decide(.triggerDown(
            isRepeat: false, hasPrimaryModifiers: false, timestamp: 0
        ))
        lateRepeatState.reset()
        suite.expect(lateRepeatState.decide(.triggerDown(
            isRepeat: true, hasPrimaryModifiers: false, timestamp: 1_000_000_000
        )) == .swallow
                && !lateRepeatState.isHeld
                && lateRepeatState.decide(.triggerUp(timestamp: 1_500_000_000)) == .swallow,
               "a repeat after reset cannot revive a solo press")

        var strandedState = SuperKeySupport.State()
        _ = strandedState.decide(.triggerDown(
            isRepeat: false, hasPrimaryModifiers: false, timestamp: 0
        ))
        strandedState.reset()
        suite.expect(strandedState.decide(.otherKey) == .pass,
               "a key held while the tap goes away cannot leave typing stuck in modifiers")
        var unmappedKeyboardState = SuperKeySupport.State()
        suite.expect(unmappedKeyboardState.decide(.sourceKey) == .interceptAndRemap,
               "a raw source key is intercepted while that keyboard's mapping is repaired")

        var waitingState = SuperKeySupport.State()
        let f18Down = SuperKeySupport.Event.triggerDown(
            isRepeat: false, hasPrimaryModifiers: false, timestamp: 1)
        let f18Repeat = SuperKeySupport.Event.triggerDown(
            isRepeat: true, hasPrimaryModifiers: false, timestamp: 2)
        let f18Up = SuperKeySupport.Event.triggerUp(timestamp: 3)
        suite.expect(!waitingState.shouldCapture(f18Down, enabled: false),
               "native F18 reaches the app while the mapping is pending")
        waitingState.reset()
        suite.expect(!waitingState.shouldCapture(f18Repeat, enabled: true)
                && !waitingState.shouldCapture(f18Up, enabled: true)
                && waitingState.shouldCapture(f18Down, enabled: true),
               "arming after a forwarded F18 preserves its repeats and release, then captures the next press")
        _ = waitingState.shouldCapture(f18Down, enabled: false)
        suite.expect(waitingState.shouldCapture(f18Down, enabled: true)
                && waitingState.shouldCapture(f18Up, enabled: true),
               "a lost native F18 release cannot prevent capture of a fresh press")

        // Proactive mapping checks skip redundant hidutil writes when every
        // keyboard already carries the expected mapping and the crash guard
        // matches the active source.
        suite.expect(SuperKeySupport.canSkipMappingWrite(
            enabled: true,
            existingReport: mappingReport,
            expected: [capsMapping],
            guardMatchesSource: true
        )
                && !SuperKeySupport.canSkipMappingWrite(
                    enabled: true,
                    existingReport: mappingReport,
                    expected: [capsMapping],
                    guardMatchesSource: false
                )
                && !SuperKeySupport.canSkipMappingWrite(
                    enabled: true,
                    existingReport: partiallyMappedReport,
                    expected: [capsMapping],
                    guardMatchesSource: true
                )
                && !SuperKeySupport.canSkipMappingWrite(
                    enabled: false,
                    existingReport: mappingReport,
                    expected: [capsMapping],
                    guardMatchesSource: true
                ),
               "mapping write is skipped only when enabled, guarded for this source, and confirmed on every keyboard")

        var reapplySchedule = SuperKeySupport.MappingReapplySchedule()
        let firstToken = reapplySchedule.restart(delays: [0, 0.5, 1.5])
        suite.expect(reapplySchedule.nextDelay(for: firstToken) == 0
                && reapplySchedule.nextDelay(for: firstToken) == 0.5,
               "settling schedule delivers each configured delay in order")
        let secondToken = reapplySchedule.restart(delays: [0.25, 1.0])
        suite.expect(!reapplySchedule.isCurrent(firstToken)
                && reapplySchedule.nextDelay(for: firstToken) == nil
                && reapplySchedule.nextDelay(for: secondToken) == 0.25
                && reapplySchedule.nextDelay(for: secondToken) == 1.0
                && reapplySchedule.nextDelay(for: secondToken) == nil,
               "restarting the settling schedule invalidates earlier tokens and terminates cleanly")
        let cancelledToken = reapplySchedule.restart(delays: [0.5])
        reapplySchedule.cancel()
        suite.expect(!reapplySchedule.isCurrent(cancelledToken)
                && reapplySchedule.nextDelay(for: cancelledToken) == nil,
               "cancelling the settling schedule stops pending checks")

        // MARK: Mouse app exceptions (issue #358)

        suite.expect(MouseExceptionScope.allCases.allSatisfy {
                    (Defaults.registeredDefaults[$0.defaultsKey] as? [String])?.isEmpty == true
               },
               "every feature's exception list registers empty, so they all start out working everywhere")
        suite.expect(Set(MouseExceptionScope.allCases.map(\.defaultsKey)).count == MouseExceptionScope.allCases.count,
               "each feature keeps its own list, never a key shared with another")
        suite.expect(MouseExceptionScope.smoothScroll.feature == .smoothScroll
                && MouseExceptionScope.linearScroll.feature == .linearScroll
                && MouseExceptionScope.scrollSpeed.feature == .scrollSpeed
                && MouseExceptionScope.scrollDirection.feature == .scrollInverter
                && MouseExceptionScope.focusFollowsMouse.feature == .focusFollowsMouse
                && MouseExceptionScope.navigation.feature == .mouseNavigation
                && MouseExceptionScope.buttonShortcuts.feature == .mouseButtonShortcuts
                && MouseExceptionScope.middleClick.feature == .middleClick
                && MouseExceptionScope.superKey.feature == .superKey,
               "each list knows the feature that owns it, so it hides with that feature")
        suite.expect(MouseExceptionScope.allCases.allSatisfy { $0.feature.group == .mouseKeyboard },
               "every exception list belongs to a mouse-and-keyboard feature")
        suite.expect(Defaults.sanitizedBundleIdentifierList(["  com.example.a  ", "", "com.example.a", "com.example.b"])
                == ["com.example.a", "com.example.b"],
               "the exception list drops blanks, spaces and repeats")

        let exceptionSet: Set<String> = ["com.example.modeler"]
        suite.expect(MouseAppExceptionSupport.isExcepted("com.example.modeler", exceptions: exceptionSet)
                && !MouseAppExceptionSupport.isExcepted("com.example.other", exceptions: exceptionSet)
                && !MouseAppExceptionSupport.isExcepted(nil, exceptions: exceptionSet)
                && !MouseAppExceptionSupport.isExcepted("com.example.modeler", exceptions: []),
               "an app is excepted only when its identifier is on a list that has entries")
        suite.expect(MouseAppExceptionSupport.isExcepted(["com.example.modeler"],
                                                    exceptions: exceptionSet)
                && MouseAppExceptionSupport.isExcepted(
                    ["com.example.helper", "com.example.modeler"],
                    exceptions: exceptionSet)
                && !MouseAppExceptionSupport.isExcepted(["com.example.other"],
                                                         exceptions: exceptionSet),
               "a source app or one of its bundled helpers can carry an exception")
        // A program started from a launcher — the Java process behind a game
        // is the reported one — has no bundle identifier at all, so the file
        // being run stands in as its identity (issue #1009). An app that has
        // an identifier keeps answering only to that, so nothing already
        // listed changes meaning.
        suite.expect(MouseAppExceptionSupport.identity(bundleID: "com.example.modeler",
                                                 executablePath: "/Applications/Modeler.app/Contents/MacOS/Modeler")
                == "com.example.modeler",
               "an app with a bundle identifier answers to it and not to its executable")
        suite.expect(MouseAppExceptionSupport.identity(bundleID: nil,
                                                 executablePath: "/opt/game/runtime/bin/java")
                == "/opt/game/runtime/bin/java",
               "a program with no bundle identifier answers to the file being run")
        suite.expect(MouseAppExceptionSupport.identity(bundleID: nil, executablePath: nil) == nil
                && MouseAppExceptionSupport.identity(bundleID: nil, executablePath: "java") == nil,
               "a program with nothing to be named by is never excepted by accident")
        suite.expect(MouseAppExceptionSupport.isExecutablePathIdentity("/opt/game/runtime/bin/java")
                && !MouseAppExceptionSupport.isExecutablePathIdentity("com.example.modeler"),
               "a stored path is told from a bundle identifier by its leading slash")
        suite.expect(MouseAppExceptionSupport.isExcepted(
                   MouseAppExceptionSupport.identity(bundleID: nil,
                                                     executablePath: "/opt/game/runtime/bin/java"),
                   exceptions: ["/opt/game/runtime/bin/java"])
                && !MouseAppExceptionSupport.isExcepted(
                    MouseAppExceptionSupport.identity(bundleID: nil,
                                                      executablePath: "/opt/other/bin/java"),
                    exceptions: ["/opt/game/runtime/bin/java"]),
               "a listed program path excepts that program and no other")
        // Java's launcher carries an Info.plist of its own, and a JVM that AWT
        // registers reports its bundle identifier, the same one for every Java
        // program that runtime runs: measured on this Mac, an AWT program on
        // Temurin 25 reports net.java.openjdk.java. A runtime picked by its
        // path is told apart by that path alone, so while a list names a path
        // a program answers to its file as well.
        suite.expect(MouseAppExceptionSupport.identities(bundleID: "net.java.openjdk.java",
                                                         executablePath: "/opt/game/runtime/bin/java",
                                                         readsPath: true)
                == ["net.java.openjdk.java", "/opt/game/runtime/bin/java"],
               "a program that reports a bundle identifier also answers to its file while a list names a path")
        suite.expect(MouseAppExceptionSupport.identities(bundleID: nil,
                                                         executablePath: "/opt/game/runtime/bin/java",
                                                         readsPath: true) == ["/opt/game/runtime/bin/java"]
                && MouseAppExceptionSupport.identities(bundleID: nil, executablePath: "java", readsPath: true).isEmpty
                && MouseAppExceptionSupport.identities(bundleID: nil, executablePath: nil, readsPath: true).isEmpty,
               "a program with no bundle identifier answers to its file, and to nothing without an absolute path")
        var programPathWasRead = false
        suite.expect(MouseAppExceptionSupport.identities(
                    bundleID: "com.example.modeler",
                    executablePath: { programPathWasRead = true; return "/Applications/Modeler.app/Contents/MacOS/Modeler" }(),
                    readsPath: false) == ["com.example.modeler"]
                && MouseAppExceptionSupport.identities(
                    bundleID: nil,
                    executablePath: { programPathWasRead = true; return "/opt/game/runtime/bin/java" }(),
                    readsPath: false).isEmpty
                && !programPathWasRead,
               "a program's path is not even read while no list names a path: this runs under the event taps")
        suite.expect(InstalledApps.name(for: "/opt/game/runtime/bin/java") == "java",
               "a listed program path is shown by its file name, not the whole path")

        // The stored path is the one the file sheet handed back and the
        // matched one is the file the running program reports, and the same
        // file arrives at the two ends under different names as soon as
        // anything on the way is a link — measured on this Mac, the sheet
        // answers /private/tmp/… for a file the running program answers
        // /tmp/… for. Both ends resolve, so they meet.
        let identityRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("vorssaint-identity-\(getpid())", isDirectory: true)
        let runtimeBinary = identityRoot.appendingPathComponent("runtime/bin/launcher")
        try? FileManager.default.createDirectory(at: runtimeBinary.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: runtimeBinary.path, contents: Data())
        let linkedBinary = identityRoot.appendingPathComponent("launcher")
        try? FileManager.default.createSymbolicLink(at: linkedBinary, withDestinationURL: runtimeBinary)
        let pickedThroughLink = MouseAppExceptionSupport.executablePathIdentity(linkedBinary.path)
        let reportedByTheSystem = MouseAppExceptionSupport.identity(bundleID: nil,
                                                                    executablePath: runtimeBinary.path)
        suite.expect(pickedThroughLink != nil
                && pickedThroughLink != linkedBinary.path
                && pickedThroughLink == reportedByTheSystem,
               "a program picked through a link stores the file it links to")
        suite.expect(MouseAppExceptionSupport.isExcepted(reportedByTheSystem,
                                                   exceptions: Set([pickedThroughLink].compactMap { $0 })),
               "the program the system reports matches the entry the picker stored")

        // A file sheet that takes programs can be walked into a bundle, and
        // what is stored has to be what the system will report once the file
        // runs. Measured on this Mac: a bundle's own executable run straight
        // from disk is reported as com.example.withid, while a runtime shipped
        // deeper in that same bundle — the shape issue #1009 is about — is
        // reported with no identifier and stays a path. Filing that runtime
        // under the app above it would break the case this all exists for.
        func makeTestBundle(_ name: String, identifier: String?) -> URL {
            let bundle = identityRoot.appendingPathComponent("\(name).app")
            for file in ["Contents/MacOS/\(name)", "Contents/runtime/bin/java"] {
                let url = bundle.appendingPathComponent(file)
                try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                         withIntermediateDirectories: true)
                FileManager.default.createFile(atPath: url.path, contents: Data())
            }
            var info: [String: Any] = ["CFBundleExecutable": name, "CFBundlePackageType": "APPL"]
            if let identifier { info["CFBundleIdentifier"] = identifier }
            if let plist = try? PropertyListSerialization.data(fromPropertyList: info,
                                                               format: .xml,
                                                               options: 0) {
                try? plist.write(to: bundle.appendingPathComponent("Contents/Info.plist"))
            }
            return bundle
        }
        let namedBundle = makeTestBundle("Modeler", identifier: "com.example.modeler")
        let namelessBundle = makeTestBundle("Bare", identifier: nil)
        suite.expect(MouseAppExceptionSupport.pickedIdentity(for: namedBundle) == "com.example.modeler"
                && MouseAppExceptionSupport.pickedIdentity(
                    for: namedBundle.appendingPathComponent("Contents/MacOS/Modeler"))
                    == "com.example.modeler",
               "an app is stored by its identifier whether its bundle or the binary inside it was picked")
        let bundledRuntime = namedBundle.appendingPathComponent("Contents/runtime/bin/java")
        suite.expect(MouseAppExceptionSupport.pickedIdentity(for: bundledRuntime)
                == MouseAppExceptionSupport.executablePathIdentity(bundledRuntime.path),
               "a runtime shipped inside an app keeps its own path, never the identifier of the app above it")
        suite.expect(MouseAppExceptionSupport.pickedIdentity(for: namelessBundle)
                == MouseAppExceptionSupport.executablePathIdentity(
                    namelessBundle.appendingPathComponent("Contents/MacOS/Bare").path),
               "an app whose Info.plist names no identifier is stored by the binary it runs")
        suite.expect(MouseAppExceptionSupport.pickedIdentity(for: runtimeBinary)
                == MouseAppExceptionSupport.executablePathIdentity(runtimeBinary.path),
               "a program that is not packaged as an app is stored by its own file")
        try? FileManager.default.removeItem(at: identityRoot)

        // The list sanitizer runs over stored entries, and a file name may
        // legally end in a space: trimming a path would look for a spelling
        // the running program never reports, so only an identifier is trimmed.
        suite.expect(Defaults.sanitizedBundleIdentifierList(["/opt/game/bin/java ", " com.example.a "])
                == ["/opt/game/bin/java ", "com.example.a"],
               "a stored path keeps its exact file name while an identifier is trimmed")

        suite.expect(InstalledApps.location(for: "com.example.modeler") == nil,
               "a bundle identifier names its app on its own and carries no location")
        suite.expect(InstalledApps.location(for: NSHomeDirectory() + "/runtimes/zulu-8.jre/bin/java")
                == "~/runtimes/zulu-8.jre/bin",
               "a path identity is located by its directory, spelled from home")
        suite.expect(InstalledApps.location(for: "/opt/game/bin/java") == "/opt/game/bin",
               "a path outside home keeps its absolute directory")

        // Running programs that are not packaged as apps (issue #865): a bare
        // executable run under .regular activation policy (e.g. a game
        // launcher's runtime process) answers to its resolved file path when it
        // has no bundle identifier, while an ordinary .app bundle keeps its
        // bundle row and background/accessory processes stay excluded.
        let runningTestRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("vorssaint-running-\(getpid())", isDirectory: true)
        let runningTargetBinary = runningTestRoot.appendingPathComponent("bin/java")
        let runningSymlinkBinary = runningTestRoot.appendingPathComponent("bin/java_link")
        try? FileManager.default.createDirectory(at: runningTargetBinary.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: runningTargetBinary.path, contents: Data())
        try? FileManager.default.createSymbolicLink(at: runningSymlinkBinary, withDestinationURL: runningTargetBinary)
        let resolvedRunningPath = MouseAppExceptionSupport.executablePathIdentity(runningTargetBinary.path)

        let regularBareApp = InstalledApps.runningApplication(
            activationPolicy: .regular,
            bundleID: nil,
            bundleURL: runningSymlinkBinary,
            executableURL: runningSymlinkBinary,
            localizedName: "java",
            acceptsExecutables: true
        )
        if let regularBareApp, let resolvedRunningPath {
            suite.expect(regularBareApp.identity == resolvedRunningPath
                    && regularBareApp.bundleID == nil
                    && regularBareApp.name == "java"
                    && regularBareApp.url.path == resolvedRunningPath,
                   "a running regular bare executable produces a path row with its resolved path identity")
        } else {
            suite.expect(false, "a running regular bare executable resolves its path row setup")
        }

        let runningWrapper = runningTestRoot.appendingPathComponent("zulu-8.jre", isDirectory: true)
        let runningWrapperBinary = runningWrapper.appendingPathComponent("bin/java")
        try? FileManager.default.createDirectory(at: runningWrapperBinary.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: runningWrapperBinary.path, contents: Data())
        let wrapperBareApp = InstalledApps.runningApplication(
            activationPolicy: .regular,
            bundleID: nil,
            bundleURL: runningWrapper,
            executableURL: runningWrapperBinary,
            localizedName: "java",
            acceptsExecutables: true
        )
        let resolvedWrapperPath = MouseAppExceptionSupport.executablePathIdentity(runningWrapperBinary.path)
        if let wrapperBareApp, let resolvedWrapperPath {
            suite.expect(wrapperBareApp.identity == resolvedWrapperPath
                    && wrapperBareApp.bundleID == nil
                    && wrapperBareApp.url.path == resolvedWrapperPath,
                   "a running executable inside a non-app wrapper produces a path row")
        } else {
            suite.expect(false, "a non-app wrapper executable resolves its path row setup")
        }

        let appBundleURL = URL(fileURLWithPath: "/Applications/TextEdit.app")
        let regularBundleApp = InstalledApps.runningApplication(
            activationPolicy: .regular,
            bundleID: "com.apple.TextEdit",
            bundleURL: appBundleURL,
            executableURL: appBundleURL.appendingPathComponent("Contents/MacOS/TextEdit"),
            localizedName: "TextEdit",
            acceptsExecutables: true
        )
        suite.expect(regularBundleApp != nil
                && regularBundleApp?.identity == "com.apple.TextEdit"
                && regularBundleApp?.bundleID == "com.apple.TextEdit"
                && regularBundleApp?.url == appBundleURL
                && regularBundleApp?.name == "TextEdit",
               "a running regular app bundle produces an unchanged bundle row")

        let accessoryBareApp = InstalledApps.runningApplication(
            activationPolicy: .accessory,
            bundleID: nil,
            bundleURL: nil,
            executableURL: runningTargetBinary,
            localizedName: "java",
            acceptsExecutables: true
        )
        let prohibitedBareApp = InstalledApps.runningApplication(
            activationPolicy: .prohibited,
            bundleID: nil,
            bundleURL: nil,
            executableURL: runningTargetBinary,
            localizedName: "java",
            acceptsExecutables: true
        )
        suite.expect(accessoryBareApp == nil && prohibitedBareApp == nil,
               "an accessory or prohibited bare executable is ignored")

        let embeddedBundleBareApp = InstalledApps.runningApplication(
            activationPolicy: .regular,
            bundleID: "com.example.embedded",
            bundleURL: nil,
            executableURL: runningTargetBinary,
            localizedName: "embedded_tool",
            acceptsExecutables: true
        )
        suite.expect(embeddedBundleBareApp != nil
                && embeddedBundleBareApp?.identity == "com.example.embedded"
                && embeddedBundleBareApp?.bundleID == "com.example.embedded"
                && embeddedBundleBareApp?.identity != runningTargetBinary.path,
               "a bare executable that reports a bundle identifier uses that identifier and not its path")

        let duplicateProcessApp = InstalledApps.runningApplication(
            activationPolicy: .regular,
            bundleID: nil,
            bundleURL: nil,
            executableURL: runningTargetBinary,
            localizedName: "java",
            acceptsExecutables: true
        )
        if let regularBareApp, let duplicateProcessApp, let resolvedRunningPath {
            let deduplicated = InstalledApps.deduplicatedAndFiltered(
                [regularBareApp, duplicateProcessApp],
                excluding: []
            )
            suite.expect(deduplicated.count == 1
                    && deduplicated.first?.identity == resolvedRunningPath,
                   "duplicate processes with the same path identity collapse to one entry")

            let excludedPathApps = InstalledApps.deduplicatedAndFiltered(
                [regularBareApp],
                excluding: [resolvedRunningPath]
            )
            let unexcludedPathApps = InstalledApps.deduplicatedAndFiltered(
                [regularBareApp],
                excluding: ["/other/path/java"]
            )
            suite.expect(excludedPathApps.isEmpty && unexcludedPathApps.count == 1,
                   "an exclusion set containing a path identity drops that program")
        } else {
            suite.expect(false, "running path identities resolve before they are deduplicated or excluded")
        }

        let reverseJavaApps = InstalledApps.deduplicatedAndFiltered([
            InstalledApps.InstalledApp(id: "/runtimes/zulu/bin/java",
                                       name: "java",
                                       bundleID: nil,
                                       url: URL(fileURLWithPath: "/runtimes/zulu/bin/java"),
                                       isSystem: false,
                                       explicitIdentity: "/runtimes/zulu/bin/java"),
            InstalledApps.InstalledApp(id: "/runtimes/temurin/bin/java",
                                       name: "java",
                                       bundleID: nil,
                                       url: URL(fileURLWithPath: "/runtimes/temurin/bin/java"),
                                       isSystem: false,
                                       explicitIdentity: "/runtimes/temurin/bin/java")
        ], excluding: [])
        suite.expect(reverseJavaApps.compactMap(\.identity) == ["/runtimes/temurin/bin/java", "/runtimes/zulu/bin/java"],
               "same-named executable rows sort by identity")

        let unacceptedBareApp = InstalledApps.runningApplication(
            activationPolicy: .regular,
            bundleID: nil,
            bundleURL: nil,
            executableURL: runningTargetBinary,
            localizedName: "java",
            acceptsExecutables: false
        )
        suite.expect(unacceptedBareApp == nil,
               "a bare executable is omitted when the caller does not accept executables")

        let emptyIdentifierBareApp = InstalledApps.runningApplication(
            activationPolicy: .regular,
            bundleID: "",
            bundleURL: runningSymlinkBinary,
            executableURL: runningSymlinkBinary,
            localizedName: "java",
            acceptsExecutables: true
        )
        suite.expect(emptyIdentifierBareApp == nil,
               "an empty bundle identifier is dropped, as the taps would never match it")

        try? FileManager.default.removeItem(at: runningTestRoot)

        // Both ends of that agreement live outside this binary: the picker
        // stores from AppBundleList and the taps match from MouseAppExceptions.
        // An identity resolved at one end and taken raw at the other silently
        // matches nothing (issue #1009), so what each side may hand on is
        // pinned rather than the spelling it happens to use today — a second
        // way into the list, dropping a file onto it among them, has to go
        // through the same resolver as the sheet does.
        let pickerLines = ((try? String(
            contentsOfFile: "Sources/Vorssaint/UI/Settings/AppBundleList.swift",
            encoding: .utf8)) ?? "").components(separatedBy: "\n")
        var resolvedAddSites: [String] = []
        var rawAddSites: [String] = []
        for (index, line) in pickerLines.enumerated()
        where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") && line.contains("onAdd(") {
            let added = (line.components(separatedBy: "onAdd(").last?
                .components(separatedBy: ")").first ?? "").trimmingCharacters(in: .whitespaces)
            let nearbyLines = pickerLines[..<index].suffix(4)
            if nearbyLines.contains(where: {
                $0.contains("let \(added) =") && $0.contains("MouseAppExceptionSupport.")
            }) {
                resolvedAddSites.append("AppBundleList.swift:\(index + 1)")
            } else {
                rawAddSites.append("AppBundleList.swift:\(index + 1) adds \(added)")
            }
        }
        suite.expect(!resolvedAddSites.isEmpty && rawAddSites.isEmpty,
               "every value the picker adds is one the support enum resolved: \(rawAddSites)")

        // A list row's location caption is what tells path identities apart —
        // every bundled runtime displays as "java" (issue #1009) — and sibling
        // runtimes differ only after a long shared directory prefix, so the
        // caption must truncate from the HEAD: cutting the middle or tail
        // would hide the one component that differs. Neither picker is
        // compiled into this binary, so their shapes are pinned here.
        let appPickerLines = ((try? String(
            contentsOfFile: "Sources/Vorssaint/UI/Uninstall/AppPickerView.swift",
            encoding: .utf8)) ?? "").components(separatedBy: "\n")
        let captionPickerLines = ["AppBundleList.swift": pickerLines,
                                  "AppPickerView.swift": appPickerLines]
        var captionFiles: [String] = []
        for (file, lines) in captionPickerLines {
            let sourceLines = lines.filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            if sourceLines.contains(where: { $0.contains("InstalledApps.location(for:") })
                && sourceLines.contains(where: { $0.contains(".truncationMode(") && $0.contains(".head") }) {
                captionFiles.append(file)
            }
        }
        suite.expect(captionFiles.count == captionPickerLines.count,
               "each path identity picker shows where its file sits and truncates from the head: "
                   + "\(captionFiles)")

        var resolvedMatchSites: [String] = []
        var rawMatchSites: [String] = []
        let matcherLines = ((try? String(
            contentsOfFile: "Sources/Vorssaint/Services/MouseExceptions/MouseAppExceptions.swift",
            encoding: .utf8)) ?? "").components(separatedBy: "\n")
        for (index, line) in matcherLines.enumerated()
        where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//")
                && line.contains("executableURL") && line.contains(".path") {
            if line.contains("MouseAppExceptionSupport.identities(")
                || (index > 0 && matcherLines[index - 1].contains("MouseAppExceptionSupport.identities(")) {
                resolvedMatchSites.append("MouseAppExceptions.swift:\(index + 1)")
            } else {
                rawMatchSites.append("MouseAppExceptions.swift:\(index + 1)")
            }
        }
        suite.expect(resolvedMatchSites.count == 1 && rawMatchSites.isEmpty,
               "the taps read an executable path only through the support enum: "
                   + "\(resolvedMatchSites) \(rawMatchSites)")
        let matcherBody = matcherLines
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        suite.expect(!matcherBody.isEmpty && !matcherBody.contains("trimmingCharacters"),
               "the exception list is sanitized through the one sanitizer, never beside it")

        // The leading-slash test IS the rule that tells a stored path from a
        // bundle identifier. A second spelling of it drifts the day the rule
        // learns a new shape — a ~ path, a file URL — so every file that
        // handles an identity asks isExecutablePathIdentity instead of
        // re-testing the prefix.
        var slashRuleSites: [String] = []
        for file in ["Services/MouseExceptions/MouseAppExceptionSupport.swift",
                     "Services/InstalledApps.swift",
                     "Core/Defaults.swift"] {
            let ruleLines = ((try? String(contentsOfFile: "Sources/Vorssaint/\(file)",
                                          encoding: .utf8)) ?? "").components(separatedBy: "\n")
            if ruleLines.count <= 1 { slashRuleSites.append("\(file) unreadable") }
            for (index, line) in ruleLines.enumerated()
            where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//")
                    && line.contains("hasPrefix(\"/\")") {
                slashRuleSites.append("\(file):\(index + 1)")
            }
        }
        suite.expect(slashRuleSites.count == 1
                && slashRuleSites[0].hasPrefix("Services/MouseExceptions/MouseAppExceptionSupport.swift:"),
               "the leading-slash rule is spelled once, inside isExecutablePathIdentity: \(slashRuleSites)")
        suite.expect(MouseAppExceptionSupport.sourceProcessID(42) == 42
                && MouseAppExceptionSupport.sourceProcessID(0) == nil
                && MouseAppExceptionSupport.sourceProcessID(-1) == nil
                && MouseAppExceptionSupport.sourceProcessID(Int64(Int32.max) + 1) == nil,
               "only positive process ids supported by the workspace enter source tracking")

        let pointer = CGPoint(x: 100, y: 100)
        let ownWindow = MouseAppExceptionSupport.Window(
            frame: CGRect(x: 0, y: 0, width: 400, height: 400), layer: 0, processID: 9)
        let systemWindow = MouseAppExceptionSupport.Window(
            frame: CGRect(x: 0, y: 0, width: 400, height: 400), layer: 25, processID: 3)
        let hiddenWindow = MouseAppExceptionSupport.Window(
            frame: CGRect(x: 0, y: 0, width: 400, height: 400), layer: 0, alpha: 0, processID: 4)
        let frontWindow = MouseAppExceptionSupport.Window(
            frame: CGRect(x: 50, y: 50, width: 300, height: 300), layer: 0, processID: 5)
        let panelWindow = MouseAppExceptionSupport.Window(
            frame: CGRect(x: 60, y: 60, width: 100, height: 100), layer: 3, processID: 6)
        let behindWindow = MouseAppExceptionSupport.Window(
            frame: CGRect(x: 0, y: 0, width: 400, height: 400), layer: 0, processID: 7)
        let underlayWindow = MouseAppExceptionSupport.Window(
            frame: CGRect(x: 0, y: 0, width: 400, height: 400), layer: -2_147_483_601, processID: 8)
        suite.expect(MouseAppExceptionSupport.pointerWindow(
                in: [ownWindow, systemWindow, hiddenWindow, frontWindow, behindWindow],
                at: pointer, ownProcessID: 9) == frontWindow,
               "the pointer's window is the frontmost real window under it")
        suite.expect(MouseAppExceptionSupport.pointerWindow(
                in: [underlayWindow], at: pointer, ownProcessID: 9) == nil,
               "a window living below every real one never answers for the pointer")
        suite.expect(MouseAppExceptionSupport.pointerWindow(
                in: [panelWindow, frontWindow], at: pointer, ownProcessID: 9) == panelWindow,
               "an app's floating panel answers for its app")
        suite.expect(MouseAppExceptionSupport.pointerWindow(
                in: [frontWindow], at: CGPoint(x: 380, y: 380), ownProcessID: 9) == nil,
               "a pointer outside every window resolves to nothing")

        // Launchpad is drawn by the Dock above every app window (issue #3135).
        // Only the window server's hit test tells a surface that takes the
        // event from the Dock's screen-wide window, which lets it through.
        let launchpadSurface = MouseAppExceptionSupport.Window(
            frame: CGRect(x: 0, y: 0, width: 400, height: 400), layer: 27, processID: 11, number: 40)
        let coveredWindow = MouseAppExceptionSupport.Window(
            frame: CGRect(x: 0, y: 0, width: 400, height: 400), layer: 0, processID: 5, number: 41)
        let ownSurface = MouseAppExceptionSupport.Window(
            frame: CGRect(x: 0, y: 0, width: 400, height: 400), layer: 25, processID: 9, number: 42)
        suite.expect(MouseAppExceptionSupport.pointerSurface(
                in: [coveredWindow, launchpadSurface], receivingWindowID: 40, ownProcessID: 9) == launchpadSurface,
               "a system surface the window server hands the event to is the pointer's surface")
        suite.expect(MouseAppExceptionSupport.pointerSurface(
                in: [launchpadSurface, coveredWindow], receivingWindowID: 41, ownProcessID: 9) == nil,
               "a surface the event passes through, like the Dock's screen-wide window, is no surface")
        suite.expect(MouseAppExceptionSupport.pointerSurface(
                in: [ownSurface, coveredWindow], receivingWindowID: 42, ownProcessID: 9) == nil
                && MouseAppExceptionSupport.pointerSurface(
                    in: [launchpadSurface], receivingWindowID: nil, ownProcessID: 9) == nil
                && MouseAppExceptionSupport.pointerSurface(
                    in: [MouseAppExceptionSupport.Window(frame: launchpadSurface.frame, layer: 27, processID: 11)],
                    receivingWindowID: 0, ownProcessID: 9) == nil
                && MouseAppExceptionSupport.pointerSurface(
                    in: [launchpadSurface], receivingWindowID: 43, ownProcessID: 9) == nil,
               "this app's own window, no hit, a window without a number and one missing from the list are never a surface")
        suite.expect(MouseAppExceptionSupport.surfaceIdentities(["com.apple.dock"])
                    == ["com.apple.dock", "com.apple.launchpad.launcher"]
                && MouseAppExceptionSupport.surfaceIdentities(["com.apple.notificationcenterui"])
                    == ["com.apple.notificationcenterui"]
                && MouseAppExceptionSupport.surfaceIdentities([]).isEmpty,
               "the Dock's surfaces also answer to Launchpad, which only asks the Dock to draw its grid")
        suite.expect(MouseAppExceptionSupport.windows(from: [[
                    kCGWindowBounds as String: ["X": 0, "Y": 0, "Width": 10, "Height": 10],
                    kCGWindowLayer as String: 20,
                    kCGWindowOwnerPID as String: 11,
                    kCGWindowNumber as String: 77]]).first?.number == 77,
               "a listed window keeps the number the hit test names it by")

        suite.expect(MouseAppExceptionSupport.cacheHolds(region: frontWindow.frame, resolvedPoint: pointer,
                                                   resolvedAt: 10, point: CGPoint(x: 120, y: 120), now: 10.2),
               "a fresh answer keeps serving while the pointer stays inside its window")
        suite.expect(!MouseAppExceptionSupport.cacheHolds(region: frontWindow.frame, resolvedPoint: pointer,
                                                    resolvedAt: 10, point: CGPoint(x: 380, y: 380), now: 10.2),
               "the pointer leaving the window asks the window server again")
        suite.expect(!MouseAppExceptionSupport.cacheHolds(region: frontWindow.frame, resolvedPoint: pointer,
                                                    resolvedAt: 10, point: pointer,
                                                    now: 10 + MouseAppExceptionSupport.resolveLifetime),
               "an answer expires, so a window that opened under a resting pointer is noticed")
        suite.expect(MouseAppExceptionSupport.cacheHolds(region: nil, resolvedPoint: pointer,
                                                   resolvedAt: 10, point: pointer, now: 10.2)
                && !MouseAppExceptionSupport.cacheHolds(region: nil, resolvedPoint: pointer,
                                                        resolvedAt: 10,
                                                        point: CGPoint(x: 101, y: 100), now: 10.2),
               "an answer of nothing only covers the exact spot it was resolved at")
        suite.expect(MouseAppExceptionSupport.cacheNamesWindow(region: frontWindow.frame, point: pointer)
                && !MouseAppExceptionSupport.cacheNamesWindow(region: frontWindow.frame,
                                                              point: CGPoint(x: 380, y: 380))
                && !MouseAppExceptionSupport.cacheNamesWindow(region: nil, point: pointer),
               "an expired answer still names its own window, and no other")

        // Hold the main queue while a real pointer lookup runs elsewhere. A
        // synchronous hop would miss the deadline even with a cold cache.
        // Volatile preferences keep this fixture out of the user's settings.
        do {
            let defaults = UserDefaults.standard
            let savedArguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
            var arguments = savedArguments
            for scope in MouseExceptionScope.allCases {
                arguments[scope.defaultsKey] = ["com.example.mouse-exception-test"]
            }
            defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
            let cacheClock = PointerInputTestClock()
            let exceptions = MouseAppExceptions(uptime: cacheClock.read)
            defer {
                defaults.setVolatileDomain(savedArguments, forName: UserDefaults.argumentDomain)
            }

            func queryWithoutMain(_ label: String) {
                let finished = DispatchGroup()
                finished.enter()
                Thread {
                    for index in 0..<100 {
                        let point = CGPoint(x: -10_000 - index, y: -10_000)
                        for scope in [MouseExceptionScope.middleClick, .scrollDirection] {
                            _ = exceptions.excludesPointerTarget(scope, at: point)
                        }
                    }
                    finished.leave()
                }.start()
                suite.expect(finished.wait(timeout: .now() + 0.5) == .success,
                       "\(label) pointer lookups return while the main queue is held")
                // Drain both the refresh and a failed synchronous lookup so
                // a regression fails an assertion rather than wedging tests.
                var drained = false
                DispatchQueue.main.async { drained = true }
                let deadline = Date().addingTimeInterval(5)
                while (!drained || finished.wait(timeout: .now()) != .success),
                      Date() < deadline {
                    RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01))
                }
                suite.expect(drained && finished.wait(timeout: .now()) == .success,
                       "pointer lookups and the queued refresh finish once main is available")
            }

            /// The verdict a tap gets while the app under the pointer has not
            /// been resolved yet.
            func verdictWithoutMain(_ point: CGPoint) -> Bool {
                var verdict = false
                let answered = DispatchGroup()
                answered.enter()
                Thread {
                    verdict = exceptions.excludesPointerTarget(.middleClick, at: point)
                    answered.leave()
                }.start()
                let deadline = Date().addingTimeInterval(5)
                while answered.wait(timeout: .now()) != .success, Date() < deadline {
                    RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01))
                }
                return verdict
            }

            queryWithoutMain("cold-cache")
            queryWithoutMain("changed-window")
            cacheClock.advance(by: MouseAppExceptionSupport.resolveLifetime)
            queryWithoutMain("expired-cache")
            suite.expect(verdictWithoutMain(CGPoint(x: -20_000, y: -20_000)),
                   "an app that cannot be told apart from a listed one keeps the feature's hands off")
            for scope in MouseExceptionScope.allCases { arguments[scope.defaultsKey] = [String]() }
            defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
            exceptions.reload()
            queryWithoutMain("empty-list")
            suite.expect(!verdictWithoutMain(CGPoint(x: -20_010, y: -20_010)),
                   "an empty list stands nothing down")

            // A listed path is matched against the program running that file
            // whatever bundle identifier it reports: Java's launcher carries an
            // Info.plist of its own, and a JVM that AWT registers reports one
            // that every Java program on that runtime shares (issue #1009). The
            // app in front stands in for that program here, with its own file
            // listed and its identifier on no list.
            if let front = NSWorkspace.shared.frontmostApplication,
               front.bundleIdentifier != nil,
               let frontPath = MouseAppExceptionSupport.executablePathIdentity(front.executableURL?.path) {
                arguments[MouseExceptionScope.navigation.defaultsKey] = [frontPath]
                arguments[MouseExceptionScope.smoothScroll.defaultsKey] = [frontPath]
                arguments[MouseExceptionScope.middleClick.defaultsKey] = ["/opt/game/runtime/bin/java"]
                defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
                exceptions.reload()
                let offScreen = CGPoint(x: -30_000, y: -30_000)
                suite.expect(exceptions.excludesPointerTarget(.navigation, at: offScreen)
                        && exceptions.excludesActionTarget(.navigation, at: offScreen),
                       "an app listed by the path of its file is left alone although it reports a bundle identifier")
                suite.expect(!exceptions.excludesActionTarget(.middleClick, at: offScreen),
                       "a listed path leaves alone only the program running that file")
                exceptions.setSourceTracking(true, for: .smoothScroll)
                suite.expect(exceptions.runningScopes.contains(.smoothScroll),
                       "an app listed by the path of its file is found among the running apps")
                exceptions.setSourceTracking(false, for: .smoothScroll)
            }
        }

        // The same rule through MouseAppExceptions itself, with the window
        // list, the window server's hit test and the running apps stubbed
        // (issue #3135).
        do {
            let defaults = UserDefaults.standard
            let savedArguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
            defer { defaults.setVolatileDomain(savedArguments, forName: UserDefaults.argumentDomain) }
            func setLists(_ list: [String]) {
                var arguments = savedArguments
                for scope in MouseExceptionScope.allCases { arguments[scope.defaultsKey] = list }
                defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
            }
            let point = CGPoint(x: 100, y: 100)
            let screen = CGRect(x: 0, y: 0, width: 400, height: 400)
            let ownProcessID = Int32(getpid())
            // Process 13 stands for the window server, which is no app. This
            // app has an identity, so only the own-window rule keeps it out.
            var owners: [Int32: String] = [11: "com.apple.dock", 5: "com.example.modeler"]
            owners[ownProcessID] = "com.example.vorssaint"
            let identities = owners
            let launchpad = MouseAppExceptionSupport.Window(frame: screen, layer: 27, processID: 11, number: 40)
            let app = MouseAppExceptionSupport.Window(frame: screen, layer: 0, processID: 5, number: 41)
            let dock = MouseAppExceptionSupport.Window(frame: screen, layer: 20, processID: 11, number: 44)
            let menuBar = MouseAppExceptionSupport.Window(frame: screen, layer: 24, processID: 13, number: 45)
            let ownPanel = MouseAppExceptionSupport.Window(frame: screen, layer: 25,
                                                           processID: ownProcessID, number: 46)

            /// A fresh instance per case, so no answer is served from the last one.
            func excluded(_ list: [String], _ windows: [MouseAppExceptionSupport.Window],
                          hit: CGWindowID, action: Bool = false) -> (verdict: Bool, lookups: Int) {
                setLists(list)
                var lookups = 0
                let exceptions = MouseAppExceptions(
                    uptime: PointerInputTestClock().read,
                    onScreenWindows: { lookups += 1; return windows },
                    receivingWindow: { _ in lookups += 1; return hit },
                    identitiesForProcess: { identities[$0].map { [$0] } ?? [] })
                let verdict = action
                    ? exceptions.excludesActionTarget(.buttonShortcuts, at: point)
                    : exceptions.excludesPointerTarget(.smoothScroll, at: point)
                return (verdict, lookups)
            }
            suite.expect(excluded(["com.apple.dock"], [launchpad, app], hit: 40).verdict
                    && excluded(["com.apple.launchpad.launcher"], [launchpad, app], hit: 40).verdict,
                   "a listed Launchpad or Dock leaves the wheel alone over Launchpad with an app window behind it")
            suite.expect(!excluded(["com.example.modeler"], [launchpad, app], hit: 40).verdict,
                   "the app window hidden behind Launchpad gets no wheel, so its entry does not apply there")
            suite.expect(!excluded(["com.example.other"], [launchpad, app], hit: 40).verdict,
                   "a surface nobody listed leaves the feature running")
            suite.expect(excluded(["com.apple.dock"], [launchpad, app], hit: 40, action: true).verdict,
                   "the button shortcuts ask about the same surface")
            suite.expect(!excluded(["com.apple.dock"], [dock, app], hit: 41).verdict
                    && excluded(["com.example.modeler"], [dock, app], hit: 41).verdict,
                   "where the Dock's screen-wide window lets the event through, the app window answers as before")
            suite.expect(excluded(["com.example.modeler"], [menuBar, app], hit: 45).verdict
                    && excluded(["com.example.modeler"], [ownPanel, app], hit: 46).verdict,
                   "a surface no app owns, or one of this app's windows, leaves the usual answer in place")
            let empty = excluded([], [launchpad, app], hit: 40)
            suite.expect(!empty.verdict && empty.lookups == 0,
                   "an empty list stands nothing down and never asks the window server")

            // The Dock's window spans the screen but takes events over the Dock
            // only, so the hit test at its center finds the app window instead.
            setLists(["com.apple.dock"])
            let mainExceptions = MouseAppExceptions(
                uptime: PointerInputTestClock().read,
                onScreenWindows: { [dock, app] },
                receivingWindow: { $0 == point ? 44 : 41 },
                identitiesForProcess: { identities[$0].map { [$0] } ?? [] })
            let overDockOnMain = mainExceptions.excludesPointerTarget(.smoothScroll, at: point)
            suite.expect(overDockOnMain
                    && !mainExceptions.excludesPointerTarget(.smoothScroll, at: CGPoint(x: 101, y: 100)),
                   "the Dock's answer only holds at its spot, since the Dock takes less than its rectangle")

            /// Runs the queries on a thread of their own, as the pointer tap
            /// does, with the main thread held so no refresh lands meanwhile.
            func onPointerThread(_ queries: @escaping () -> [Bool]) -> [Bool] {
                var verdicts: [Bool] = []
                let answered = DispatchGroup()
                answered.enter()
                Thread {
                    verdicts = queries()
                    answered.leave()
                }.start()
                guard answered.wait(timeout: .now() + 2) == .success else { return [] }
                RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05))
                return verdicts
            }

            // The test runner stands in for a listed app, with a different
            // app's window under the pointer. No workspace observation or
            // frontmost application is needed to change the running set.
            let runner = NSRunningApplication.current
            if let path = MouseAppExceptionSupport.executablePathIdentity(runner.executableURL?.path) {
                let receiver = Int64(runner.processIdentifier)
                let other = Int64(app.processID)
                var running = [runner]
                var windowReads = 0
                setLists([path])
                let targeted = MouseAppExceptions(
                    uptime: PointerInputTestClock().read,
                    onScreenWindows: { windowReads += 1; return [app] },
                    receivingWindow: { _ in app.number },
                    identitiesForProcess: { identities[$0].map { [$0] } ?? [] },
                    runningApplications: { running })
                targeted.setSourceTracking(true, for: .smoothScroll)
                func excludes(_ pid: Int64, source: Int64 = 0) -> Bool {
                    targeted.excludesPointerTarget(.smoothScroll, at: point,
                                                   sourceProcessID: source, targetProcessID: pid)
                }
                suite.expect(excludes(receiver) && windowReads == 0,
                       "an annotated receiver listed by path keeps its raw wheel without a window lookup")
                suite.expect(!excludes(other) && windowReads == 1,
                       "an unlisted receiver still checks the app under the pointer")
                suite.expect(onPointerThread {
                    [excludes(receiver), excludes(other), excludes(other, source: receiver)]
                } == [true, false, true] && windowReads == 1,
                       "the pointer thread checks the cached receiver and source while the main thread is held")
                suite.expect(!targeted.excludesPointerTarget(.scrollDirection, at: point, targetProcessID: receiver),
                       "an inactive scope does not borrow the running IDs tracked for smooth scrolling")
                let invalid: [Int64] = [0, -1, Int64(Int32.max) + 1, (1 << 32) + receiver]
                suite.expect(invalid.allSatisfy { !excludes($0) },
                       "an invalid receiver cannot alias a listed process")
                running = []
                targeted.reload()
                suite.expect(!excludes(receiver) && targeted.runningScopes.isEmpty,
                       "a departed app no longer excepts its old process ID")
                setLists(["com.example.modeler"])
                targeted.reload()
                suite.expect(invalid.allSatisfy { excludes($0) } && excludes(other),
                       "a listed window under the pointer still takes precedence over a missing or unlisted receiver")
                running = [runner]
                setLists([path])
                targeted.reload()
                suite.expect(excludes(receiver), "a returning app is covered again")
                targeted.setSourceTracking(false, for: .smoothScroll)
                suite.expect(!excludes(receiver) && targeted.runningScopes.isEmpty,
                       "stopping smooth scrolling clears its tracked receivers")
            } else {
                suite.expect(false, "the test runner must have an executable path")
            }

            // The pointer thread never waits for the main one. With the covered
            // app listed, only the surface's own answer leaves the feature on:
            // the covered app or an unknown answer would both stand it down.
            setLists(["com.example.modeler"])
            let launchpadClock = PointerInputTestClock()
            let overLaunchpad = MouseAppExceptions(
                uptime: launchpadClock.read,
                onScreenWindows: { [launchpad, app] },
                receivingWindow: { _ in 40 },
                identitiesForProcess: { identities[$0].map { [$0] } ?? [] })
            let launchpadOnMain = overLaunchpad.excludesPointerTarget(.scrollDirection, at: point)
            launchpadClock.advance(by: MouseAppExceptionSupport.resolveLifetime)
            suite.expect(!launchpadOnMain && onPointerThread {
                    [point, CGPoint(x: 150, y: 120)].map { overLaunchpad.excludesPointerTarget(.scrollDirection, at: $0) }
                } == [false, false],
                   "the pointer thread keeps serving Launchpad's aged answer anywhere inside it, at rest or moving")
            // Unlisted, only an unknown answer stands the feature down there.
            setLists(["com.example.other"])
            let overDock = MouseAppExceptions(
                uptime: PointerInputTestClock().read,
                onScreenWindows: { [dock, app] },
                receivingWindow: { $0 == point ? 44 : 41 },
                identitiesForProcess: { identities[$0].map { [$0] } ?? [] })
            let dockOnMain = overDock.excludesPointerTarget(.scrollDirection, at: point)
            suite.expect(!dockOnMain && onPointerThread {
                    [overDock.excludesPointerTarget(.scrollDirection, at: CGPoint(x: 150, y: 120))]
                } == [true],
                   "off the Dock the pointer thread keeps hands off until main answers, never handing the app the Dock's answer")
        }

        for language in AppLanguage.allCases {
            let strings = FeatureStrings.mouseExceptions(language)
            suite.expect(Set(MouseExceptionScope.allCases.map { strings.caption(for: $0) }).count
                    == MouseExceptionScope.allCases.count,
                   "each list explains its own feature, never the same line twice (\(language.rawValue))")
        }


        for language in AppLanguage.allCases {
            let strings = FeatureStrings.switcherAppRules(language)
            suite.expect(Set([strings.showWithoutWindows, strings.windowsOnly, strings.hidden]).count == 3,
                   "each per-app switcher choice is distinct for \(language.rawValue)")
        }

        suite.expect(FinderRenameSupport.acceptsFocusedRole("AXOutline")
                && !FinderRenameSupport.acceptsFocusedRole("AXTextField")
                && !FinderRenameSupport.acceptsFocusedRole("AXTextArea")
                && !FinderRenameSupport.acceptsFocusedRole(nil),
               "Finder rename only acts outside editable fields with a known focus")




        // MARK: Precise volume roller

        var volumeGate = PreciseVolumeRollerGate()
        suite.expect(volumeGate.accepts(.up, at: 100.00),
               "precise volume accepts the first wheel step")
        suite.expect(!volumeGate.accepts(.up, at: 100.01),
               "precise volume drops repeats that arrive inside the spacing window")
        suite.expect(volumeGate.accepts(.up, at: 100.05),
               "precise volume accepts a later step in the same direction")

        var reversalGate = PreciseVolumeRollerGate()
        suite.expect(reversalGate.accepts(.up, at: 200.00),
               "precise volume reversal setup accepts the initial direction")
        suite.expect(!reversalGate.accepts(.down, at: 200.08),
               "precise volume ignores the first opposite pulse inside the reversal window")
        suite.expect(!reversalGate.accepts(.down, at: 200.16),
               "precise volume waits for a stable opposite direction")
        suite.expect(reversalGate.accepts(.down, at: 200.24),
               "precise volume accepts the confirmed opposite direction")

        var oldDirectionGate = PreciseVolumeRollerGate()
        suite.expect(oldDirectionGate.accepts(.up, at: 300.00),
               "precise volume accepts first old-direction step")
        suite.expect(oldDirectionGate.accepts(.down, at: 300.40),
               "precise volume accepts an opposite step after the reversal window")
        var fastStreamGate = PreciseVolumeRollerGate()
        let fastAccepted = stride(from: 400.00, through: 400.10, by: 0.02)
            .filter { fastStreamGate.accepts(.up, at: $0) }
        suite.expect(fastAccepted.count == 3,
               "precise volume rate-limits sustained fast input instead of starving it")
        suite.expect(PreciseVolumeMediaKey.volumeUp.rollerDirection == .up
                && PreciseVolumeMediaKey.volumeDown.rollerDirection == .down
                && PreciseVolumeMediaKey.mute.rollerDirection == nil,
               "precise volume only remaps volume up and down media keys")
        var optionPress = PreciseVolumeKeyOwnership()
        suite.expect(optionPress.leavesToSystem(keyCode: 0, isDown: true, isRepeat: false,
                                                option: true, commandOrControl: false)
                && optionPress.leavesToSystem(keyCode: 0, isDown: true, isRepeat: true,
                                              option: false, commandOrControl: false)
                && optionPress.leavesToSystem(keyCode: 0, isDown: false, isRepeat: false,
                                              option: false, commandOrControl: false),
               "precise volume leaves an Option press to the system until its release")
        var commandPress = PreciseVolumeKeyOwnership()
        suite.expect(commandPress.leavesToSystem(keyCode: 1, isDown: true, isRepeat: false,
                                                 option: false, commandOrControl: true),
               "precise volume leaves a Command or Control press to the system")
        var plainPress = PreciseVolumeKeyOwnership()
        suite.expect(!plainPress.leavesToSystem(keyCode: 0, isDown: true, isRepeat: false,
                                                option: false, commandOrControl: false)
                && !plainPress.leavesToSystem(keyCode: 0, isDown: true, isRepeat: true,
                                              option: true, commandOrControl: false)
                && !plainPress.leavesToSystem(keyCode: 0, isDown: false, isRepeat: false,
                                              option: true, commandOrControl: false),
               "precise volume keeps remapping a plain press when Option joins mid-press")
        var unseenPress = PreciseVolumeKeyOwnership()
        suite.expect(unseenPress.leavesToSystem(keyCode: 0, isDown: true, isRepeat: true,
                                                option: true, commandOrControl: false)
                && unseenPress.leavesToSystem(keyCode: 0, isDown: false, isRepeat: false,
                                              option: true, commandOrControl: false),
               "precise volume leaves a press whose key-down it never saw to the system")
        var unseenPlainPress = PreciseVolumeKeyOwnership()
        suite.expect(unseenPlainPress.leavesToSystem(keyCode: 1, isDown: true, isRepeat: true,
                                                     option: false, commandOrControl: false)
                && unseenPlainPress.leavesToSystem(keyCode: 1, isDown: false, isRepeat: false,
                                                   option: false, commandOrControl: false),
               "precise volume leaves unseen plain repeats and releases to the system")
        var lostRelease = PreciseVolumeKeyOwnership()
        _ = lostRelease.leavesToSystem(keyCode: 0, isDown: true, isRepeat: false,
                                       option: true, commandOrControl: false)
        suite.expect(!lostRelease.leavesToSystem(keyCode: 0, isDown: true, isRepeat: false,
                                                 option: false, commandOrControl: false),
               "precise volume remaps a fresh plain press even when the last release was lost")
        let fineStep = PreciseVolumeKeyEvents.fineStep(0)
        suite.expect(fineStep.count == 2 && fineStep.allSatisfy(PreciseVolumeKeyEvents.isPosted),
               "precise volume marks its own fine-step events so its tap never counts them as a press")
        suite.expect(CGEvent(source: nil).map { !PreciseVolumeKeyEvents.isPosted($0) } == true,
               "a physical volume event is not taken for one precise volume posted")

        // MARK: Brightness key base (issue #370)

        let pressed = Date(timeIntervalSince1970: 1_800_000_000)
        suite.expect(BrightnessSupport.trustsRememberedLevel(lastKnownAt: pressed,
                                                       now: pressed.addingTimeInterval(1),
                                                       window: 3),
               "a level written a moment ago is still the running value")
        suite.expect(!BrightnessSupport.trustsRememberedLevel(lastKnownAt: pressed,
                                                        now: pressed.addingTimeInterval(3),
                                                        window: 3),
               "a level older than the window is asked about again")
        suite.expect(!BrightnessSupport.trustsRememberedLevel(lastKnownAt: nil,
                                                        now: pressed, window: 3),
               "a display never written to is asked about")
        suite.expect(!BrightnessSupport.trustsRememberedLevel(lastKnownAt: pressed.addingTimeInterval(60),
                                                        now: pressed, window: 3),
               "a clock that jumped backwards never makes a stale level look fresh")
        // The step itself is unchanged; what changed is the value it starts
        // from, so the arithmetic stays pinned.
        suite.expect(BrightnessSupport.steppedBrightness(0.8, delta: 1 / 16.0) > 0.8
                && BrightnessSupport.steppedBrightness(0.0, delta: 1 / 16.0) > 0,
               "a step still moves in the direction asked for")

        // MARK: Modifying mouse taps are handed back across a session switch
        // The tap owners cannot be reached from this list (they need the event
        // chain), so the wiring is pinned as text: each service follows the
        // session and asks before re-arming a tap the window server disabled.
        // Comments are stripped so prose naming the API cannot answer for it.
        let sessionActivitySource = (try? String(
            contentsOfFile: "Sources/Vorssaint/Services/SessionActivity.swift",
            encoding: .utf8)) ?? ""
        suite.expect(sessionActivitySource.contains("sessionDidResignActiveNotification")
                && sessionActivitySource.contains("sessionDidBecomeActiveNotification"),
               "the session watcher follows both halves of a fast user switch")
        let mouseAccelerationSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/Services/MouseAcceleration/MouseAccelerationService.swift",
            encoding: .utf8)) ?? ""
        suite.expect(mouseAccelerationSource.contains("SessionActivitySupport.isOnConsole("),
               "mouse acceleration shares the safe initial session-state fallback")
        for tapOwner in ["Sources/Vorssaint/Services/ScrollInverter.swift",
                         "Sources/Vorssaint/Services/SmoothScrollService.swift",
                         "Sources/Vorssaint/Services/MouseNavigation/MouseNavigationService.swift",
                         "Sources/Vorssaint/Services/MouseButtons/MouseButtonShortcutService.swift",
                         "Sources/Vorssaint/Services/MiddleClick/MiddleClickService.swift",
                         "Sources/Vorssaint/Services/QuitProtection/QuitProtectionService.swift",
                         "Sources/Vorssaint/Services/RadialMenu/RadialMenuService.swift",
                         "Sources/Vorssaint/Services/WindowLayout/WindowLayoutService.swift",
                         "Sources/Vorssaint/Services/WindowMaximizer.swift",
                         "Sources/Vorssaint/Services/Finder/FinderCutPaste.swift",
                         "Sources/Vorssaint/Services/Finder/FinderRenameService.swift",
                         "Sources/Vorssaint/Services/KeyboardDebounce/KeyboardDebounceService.swift",
                         "Sources/Vorssaint/Services/SuperKey/SuperKeyService.swift",
                         "Sources/Vorssaint/Services/ShortcutRecordingTap.swift",
                         "Sources/Vorssaint/Services/Switcher/AppSwitcher.swift",
                         "Sources/Vorssaint/Services/Snippets/TextSnippetService.swift",
                         "Sources/Vorssaint/Services/Audio/PreciseVolumeRollerService.swift",
                         "Sources/Vorssaint/Services/DockClick/DockClickService.swift",
                         "Sources/Vorssaint/Services/Display/BrightnessService.swift"] {
            let source = (try? String(contentsOfFile: tapOwner, encoding: .utf8)) ?? ""
            suite.expect(!source.isEmpty, "\(tapOwner) reads back for its session-switch check")
            let code = source.components(separatedBy: "\n")
                .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
                .joined(separator: "\n")
            suite.expect(code.contains("SessionActivity.shared.onChange"),
                   "\(tapOwner) rebuilds its tap when the session comes back")
            let timeoutClause = code
                .components(separatedBy: code.contains("= EventTap(") ? "rearm:" : "tapDisabledByTimeout")
                .dropFirst().first ?? ""
            var rearm = ""
            var depth = 0
            for character in timeoutClause {
                if character == "{" { depth += 1 }
                if depth > 0 { rearm.append(character) }
                if character == "}" {
                    depth -= 1
                    if depth == 0 { break }
                }
            }
            let usesSwitcherPolicy = tapOwner.hasSuffix("/AppSwitcher.swift") && rearm.contains("if self.tapIsWanted,")
            let sessionCheck = usesSwitcherPolicy
                ? code.components(separatedBy: "private var tapIsWanted: Bool {").dropFirst().first?
                    .components(separatedBy: "\n    }").first ?? ""
                : rearm
            suite.expect(sessionCheck.contains("SessionActivity.shared.isActive"),
                   "\(tapOwner) does not re-arm a disabled tap into a switched-away session")
            if tapOwner.contains("MouseNavigation")
                || tapOwner.contains("MouseButtonShortcut")
                || tapOwner.contains("MiddleClick")
                || tapOwner.contains("QuitProtection")
                || tapOwner.contains("RadialMenu")
                || tapOwner.contains("ShortcutRecordingTap") {
                suite.expect(rearm.contains("AXIsProcessTrusted()"),
                       "\(tapOwner) does not keep a modifying tap alive after Accessibility is lost")
            }
            // A tap served by its own thread is switched off by the main
            // thread that stops it, and the callback hears that like a
            // disable by the system. Syncing whenever there was no tap to
            // re-arm started these again under Cleaning Mode and under a
            // permission reset, so the sync has to be asked for by a tap
            // still held, never by a bare else.
            if tapOwner.contains("FinderCutPaste")
                || tapOwner.contains("FinderRename")
                || tapOwner.contains("KeyboardDebounce")
                || tapOwner.contains("AppSwitcher")
                || tapOwner.contains("TextSnippet") {
                suite.expect(rearm.contains("syncWithPreferences()") && !rearm.contains("} else {"),
                       "\(tapOwner) leaves alone a tap its own stop switched off")
            }
            // Switching a tap off leaves the process owning it, which is what
            // the window server waits on; teardown must invalidate the port,
            // either here, through the pointer or relay thread that owns the
            // source, or in the shared tap that holds it.
            suite.expect(code.contains("CFMachPortInvalidate")
                    || code.contains("PointerTapRunLoop.remove(")
                    || code.contains("MainHandledTap.retire(")
                    || code.contains("= EventTap("),
                   "\(tapOwner) hands its tap back rather than only disabling it")
        }

        // A migrated owner leaves every disabling notice to the shared tap:
        // the policy answers whether the feature still wants it, and a tap its
        // owner stopped is never re-armed.
        let eventTapSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/Services/EventTap.swift",
            encoding: .utf8)) ?? ""
        suite.expect(eventTapSource.contains("tapDisabledByTimeout")
                && eventTapSource.contains("tapDisabledByUserInput")
                && eventTapSource.contains("MainHandledTap.retire("),
               "the shared tap re-arms on the same notices and hands its port back")

        // The taps that filter ordinary clicks and wheel events are served by
        // a thread of their own. On the main run loop each of those events
        // waits for whatever this app is drawing or asking Accessibility,
        // which is felt as click lag in whatever app is in front.
        let pointerTapSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/Services/PointerTapRunLoop.swift",
            encoding: .utf8)) ?? ""
        suite.expect(pointerTapSource.contains("CFMachPortInvalidate"),
               "the pointer thread hands back the port of every tap it gives up")
        suite.expect(pointerTapSource.contains("qualityOfService = .userInteractive"),
               "the pointer thread is scheduled as input work")
        for pointerTapOwner in ["Sources/Vorssaint/Services/ScrollInverter.swift",
                                "Sources/Vorssaint/Services/MiddleClick/MiddleClickService.swift"] {
            let source = (try? String(contentsOfFile: pointerTapOwner, encoding: .utf8)) ?? ""
            let code = source.components(separatedBy: "\n")
                .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
                .joined(separator: "\n")
            suite.expect(code.contains("PointerTapRunLoop.add("),
                   "\(pointerTapOwner) serves its tap on the pointer thread")
            suite.expect(!code.contains("CFRunLoopGetMain()"),
                   "\(pointerTapOwner) keeps its tap off the main run loop")
        }

        // The taps that filter keys and clicks with a handler on the main
        // thread are served by a relay thread, which waits for that handler
        // only so long. On the main run loop each of them held every key and
        // click in every app for as long as the main thread was busy.
        let relayTapSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/Services/MainHandledTap.swift",
            encoding: .utf8)) ?? ""
        suite.expect(relayTapSource.contains("CFMachPortInvalidate")
                && relayTapSource.contains("CFRunLoopRemoveSource("),
               "the relay thread hands back the port of every tap it gives up")
        suite.expect(relayTapSource.contains("qualityOfService = .userInteractive"),
               "the relay thread is scheduled as input work")
        for relayedTapOwner in ["Sources/Vorssaint/Services/EventTap.swift",
                                "Sources/Vorssaint/Services/ShortcutRecordingTap.swift",
                                "Sources/Vorssaint/Services/SmoothScrollService.swift",
                                "Sources/Vorssaint/Services/WindowMaximizer.swift",
                                "Sources/Vorssaint/Services/Audio/PreciseVolumeRollerService.swift",
                                "Sources/Vorssaint/Services/CleaningMode/CleaningModeManager.swift",
                                "Sources/Vorssaint/Services/Display/BrightnessService.swift",
                                "Sources/Vorssaint/Services/DockClick/DockClickService.swift",
                                "Sources/Vorssaint/Services/DockPreview/DockPreviewService.swift",
                                "Sources/Vorssaint/Services/MouseButtons/MouseButtonShortcutService.swift",
                                "Sources/Vorssaint/Services/RadialMenu/RadialMenuService.swift",
                                "Sources/Vorssaint/Services/WindowLayout/WindowLayoutService.swift"] {
            let source = (try? String(contentsOfFile: relayedTapOwner, encoding: .utf8)) ?? ""
            let code = source.components(separatedBy: "\n")
                .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
                .joined(separator: "\n")
            suite.expect(code.contains("MainHandledTap.create(")
                    && code.contains("MainHandledTap.serve(")
                    && code.contains("MainHandledTap.retire("),
                   "\(relayedTapOwner) serves its filtering tap on the relay thread")
        }
        // A tap thread that asks the main thread for its answer waits for it
        // through the same gate, never for as long as the main thread takes.
        for hoppingTapOwner in ["Sources/Vorssaint/Services/Switcher/AppSwitcher.swift",
                                "Sources/Vorssaint/Services/Finder/FinderCutPaste.swift",
                                "Sources/Vorssaint/Services/Snippets/TextSnippetService.swift",
                                "Sources/Vorssaint/Services/SuperKey/SuperKeyService.swift"] {
            let source = (try? String(contentsOfFile: hoppingTapOwner, encoding: .utf8)) ?? ""
            let code = source.components(separatedBy: "\n")
                .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
                .joined(separator: "\n")
            suite.expect(code.contains("MainThreadGate.mainQueue.run")
                    && !code.contains("DispatchQueue.main.sync"),
                   "\(hoppingTapOwner) waits for the main thread only through the gate")
        }

        let mouseTapAppDelegateSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/App/AppDelegate.swift",
            encoding: .utf8)) ?? ""
        suite.expect(mouseTapAppDelegateSource.contains("MouseButtonShortcutService.shared.suspend()"),
               "normal termination releases mouse-button tap state instead of waiting for a future Up")
        let accessibilitySink = mouseTapAppDelegateSource
            .components(separatedBy: "Permissions.shared.$accessibility")
            .dropFirst().first?.components(separatedBy: "Permissions.shared.$screenRecording").first ?? ""
        suite.expect(accessibilitySink.contains(".quitWindowProtection"),
               "granting Accessibility starts quit protection without a relaunch")
        suite.expect(accessibilitySink.contains(".scrollSpeed"),
               "an Accessibility change re-syncs speed when it is the only installed wheel feature")
        let smoothSchedulerSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/Services/SmoothScrollService.swift",
            encoding: .utf8)) ?? ""
        let smoothSchedulerCode = smoothSchedulerSource.components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        let steppedLoupeBypass = smoothSchedulerCode
            .components(separatedBy: "if ScreenshotSelectionController.steppedLoupeNeedsRawWheel(")
            .dropFirst().first?.components(separatedBy: "return").first ?? ""
        suite.expect(steppedLoupeBypass.contains("stopGlide()"),
               "entering stepped magnifier zoom cancels the fast glide before passing the raw notch")
        let scrollInverterSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/Services/ScrollInverter.swift",
            encoding: .utf8)) ?? ""
        suite.expect(smoothSchedulerCode.contains("ScrollInverter.shared.consumeZoom(event, direction: direction)")
                && smoothSchedulerCode.contains("stopGlide()"),
               "Smooth Scrolling consumes configured zoom before creating a glide")
        suite.expect(scrollInverterSource.contains("pinchZoomLock")
                && scrollInverterSource.contains("zoomState.update(direction.zoom)"),
               "pinch zoom ends under the same lock that guards the tap callback")
        for (name, source) in [("scroll inverter", scrollInverterSource),
                               ("smooth scroll", smoothSchedulerCode)] {
            suite.expect(source.contains("guard !tapCreationRetryUsed")
                    && source.contains("tapCreationRetryWork?.cancel()"),
                   "\(name) retries tap creation once instead of polling forever")
        }
        suite.expect(smoothSchedulerCode.contains("screen.displayLink(")
                && smoothSchedulerCode.contains("displayLink.add(to: .main, forMode: .common)")
                && smoothSchedulerCode.contains("sender.timestamp")
                && smoothSchedulerCode.contains("sender.duration"),
               "smooth scrolling follows the active display's native cadence and elapsed frame time")
        suite.expect(smoothSchedulerCode.contains("displayLink?.invalidate()")
                && smoothSchedulerCode.contains("frameTimer?.invalidate()")
                && smoothSchedulerCode.contains("removeScreenObserver()")
                && smoothSchedulerCode.contains("removeSleepObserver()"),
               "smooth scrolling releases either scheduler and its lifecycle observers on stop")
        suite.expect(smoothSchedulerCode.contains("NSScreen.withMouse")
                && smoothSchedulerCode.contains("didChangeScreenParametersNotification")
                && smoothSchedulerCode.contains("Timer(timeInterval: SmoothScrollSupport.frameInterval"),
               "smooth scrolling follows display changes and keeps a no-screen timer fallback")
        let smoothTapDisabled = smoothSchedulerCode.components(separatedBy: "tapDisabledByTimeout")
            .dropFirst().first?.components(separatedBy: "return").first ?? ""
        suite.expect(smoothTapDisabled.contains("tapDisabledByUserInput")
                && smoothTapDisabled.contains("stopGlide()")
                && smoothTapDisabled.contains("AppFeature.smoothScroll.isAvailable")
                && smoothTapDisabled.contains("DefaultsKey.smoothScrollEnabled")
                && smoothTapDisabled.contains("AXIsProcessTrusted()")
                && smoothTapDisabled.contains("SessionActivity.shared.isActive"),
               "a disabled smooth-scroll tap drops its tail and re-arms only while fully wanted")
        let smoothSleep = smoothSchedulerCode.components(separatedBy: "willSleepNotification")
            .dropFirst().first?.components(separatedBy: "private func removeSleepObserver").first ?? ""
        suite.expect(smoothSleep.contains("stopGlide()"),
               "smooth scrolling cannot carry a pre-sleep glide into the next wake")
        let cleaningModeSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/Services/CleaningMode/CleaningModeManager.swift",
            encoding: .utf8)) ?? ""
        suite.expect(cleaningModeSource.contains("SessionActivity.shared.onChange")
                && cleaningModeSource.contains("deactivate(restoreSuspendedFeatures: false)")
                && cleaningModeSource.contains("SessionActivity.shared.isActive")
                && cleaningModeSource.contains("AXIsProcessTrusted()")
                && cleaningModeSource.contains("MainHandledTap.retire("),
               "Cleaning Mode ends and releases its filter tap when the login session leaves the screen")

        // MARK: Command-Q / Command-W protection
        suite.expect(QuitProtectionSupport.sanitizedHoldDuration(100) == 250,
               "quit protection clamps a too-short hold duration")
        suite.expect(QuitProtectionSupport.sanitizedHoldDuration(3_000) == 2_000,
               "quit protection clamps an overly long hold duration")
        suite.expect(QuitProtectionSupport.sanitizedHoldDuration(.nan)
                == QuitProtectionSupport.defaultHoldDurationMilliseconds
                && QuitProtectionSupport.sanitizedHoldDuration(.infinity)
                    == QuitProtectionSupport.defaultHoldDurationMilliseconds,
               "quit protection replaces non-finite hold durations with its default")
        suite.expect(QuitProtectionSupport.sanitizedDoublePressInterval(100) == 200,
               "quit protection clamps a too-short double-press interval")
        suite.expect(QuitProtectionSupport.sanitizedDoublePressInterval(3_000) == 1_500,
               "quit protection clamps an overly long double-press interval")
        suite.expect(QuitProtectionSupport.sanitizedDoublePressInterval(.nan)
                == QuitProtectionSupport.defaultDoublePressIntervalMilliseconds
                && QuitProtectionSupport.sanitizedDoublePressInterval(-.infinity)
                    == QuitProtectionSupport.defaultDoublePressIntervalMilliseconds,
               "quit protection replaces non-finite double-press intervals with its default")
        suite.expect(!SettingsBackupSupport.valueLooksRight(
                    DefaultsKey.quitProtectionQuitDoubleIntervalMs, Double.nan)
                && !SettingsBackupSupport.valueLooksRight(
                    DefaultsKey.quitProtectionQuitDoubleIntervalMs, Double.infinity),
               "settings backups reject non-finite numeric preferences")
        suite.expect(QuitProtectionSupport.isWithinDoublePressInterval(
            firstTimestamp: 1_000_000_000,
            secondTimestamp: 2_500_000_000,
            intervalMilliseconds: 1_500
        ), "a second press on the interval edge confirms")
        suite.expect(!QuitProtectionSupport.isWithinDoublePressInterval(
            firstTimestamp: 1_000_000_000,
            secondTimestamp: 2_500_000_001,
            intervalMilliseconds: 1_500
        ), "a second press after the interval starts a new confirmation")
        suite.expect(QuitProtectionSupport.usesNativeQuitRequest(for: .quit)
                && !QuitProtectionSupport.usesNativeQuitRequest(for: .close),
               "quit confirmation asks the target app to terminate while close stays a window shortcut")
        suite.expect(!QuitProtectionSupport.usesNativeQuitRequest(
                    for: .quit, bundleIdentifier: "com.valvesoftware.steam"),
               "a compatibility target sends synthetic keystrokes instead of native terminate")
        suite.expect(QuitProtectionSupport.usesNativeQuitRequest(
                    for: .quit, bundleIdentifier: "com.valvesoftware.steam.helper"),
               "an unverified helper keeps using native terminate")
        suite.expect(QuitProtectionSupport.usesNativeQuitRequest(
                    for: .quit, bundleIdentifier: "com.example.steam"),
               "a same-named unrelated app keeps using native terminate")
        suite.expect(QuitProtectionSupport.usesNativeQuitRequest(
                    for: .quit, bundleIdentifier: "com.example.editor"),
               "an ordinary app continues using native terminate requests")
        suite.expect(!QuitProtectionSupport.usesNativeQuitRequest(
                    for: .quit, bundleIdentifier: "com.apple.ScreenSharing")
                && !QuitProtectionSupport.usesNativeQuitRequest(
                    for: .quit, bundleIdentifier: "com.vmware.fusion"),
               "a remote screen or virtual machine gets the confirmed shortcut to pass on instead of quitting itself")
        suite.expect(QuitProtectionSupport.usesNativeQuitRequest(
                    for: .quit, bundleIdentifier: "com.apple.ScreenSharing",
                    confirmedWithExtraModifier: true),
               "a remote screen confirmed with the extra modifier still held quits itself instead of forwarding that modifier")
        let quitProtectionServiceSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/Services/QuitProtection/QuitProtectionService.swift",
            encoding: .utf8)) ?? ""
        suite.expect(quitProtectionServiceSource.contains("confirmedWithExtraModifier: modifier != nil"),
               "the confirmation tells the forwarding rule whether the extra modifier is still held")
        suite.expect(!QuitProtectionSupport.usesNativeQuitRequest(
                    for: .quit, bundleIdentifier: "com.valvesoftware.steam",
                    confirmedWithExtraModifier: true)
                && QuitProtectionSupport.usesNativeQuitRequest(
                    for: .quit, bundleIdentifier: "com.example.editor",
                    confirmedWithExtraModifier: true),
               "an extra modifier leaves Steam and ordinary apps on their usual path")
        suite.expect(!QuitProtectionSupport.usesNativeQuitRequest(
                    for: .close, bundleIdentifier: "com.apple.ScreenSharing"),
               "close stays a window shortcut in a remote screen")

        suite.expect(QuitProtectionSupport.scopeAllows(.all, bundleIdentifier: nil, exceptions: []),
               "all-app scope protects even an app without a bundle identifier")
        suite.expect(QuitProtectionSupport.scopeAllows(.selectedOnly,
                                                 bundleIdentifier: "com.example.editor",
                                                 exceptions: ["com.example.editor"]),
               "selected-only scope protects a selected bundle")
        suite.expect(!QuitProtectionSupport.scopeAllows(.selectedOnly,
                                                  bundleIdentifier: "com.example.other",
                                                  exceptions: ["com.example.editor"]),
               "selected-only scope leaves an unselected bundle alone")
        suite.expect(!QuitProtectionSupport.scopeAllows(.allExceptSelected,
                                                  bundleIdentifier: "com.example.editor",
                                                  exceptions: ["com.example.editor"]),
               "all-except scope leaves a selected bundle alone")
        suite.expect(QuitProtectionSupport.scopeAllows(.allExceptSelected,
                                                 bundleIdentifier: "com.example.other",
                                                 exceptions: ["com.example.editor"]),
               "all-except scope protects an unselected bundle")

        let commandTab = GlobalShortcut(keyCode: 48, modifiers: [.command])
        let commandShiftTab = GlobalShortcut(keyCode: 48, modifiers: [.command, .shift])
        let factorySwitcher = [
            LiveSystemShortcut(id: 1, shortcut: commandTab, enabled: true),
            LiveSystemShortcut(id: 2, shortcut: commandShiftTab, enabled: true),
        ]
        suite.expect(QuitProtectionSupport.opensNativeSwitcher(keyCode: 48, flags: .maskCommand,
                                                               entries: factorySwitcher)
                && QuitProtectionSupport.opensNativeSwitcher(keyCode: 48, flags: [.maskCommand, .maskShift],
                                                             entries: factorySwitcher),
               "⌘Tab and ⌘⇧Tab open macOS's own switcher")
        suite.expect(!QuitProtectionSupport.opensNativeSwitcher(keyCode: 48, flags: .maskCommand, entries: [
                    LiveSystemShortcut(id: 1, shortcut: commandTab, enabled: false),
                ]),
               "⌘Tab with the system row off, as the App Switcher's take-over leaves it, opens Vorssaint's switcher only")
        suite.expect(QuitProtectionSupport.opensNativeSwitcher(keyCode: 50, flags: .maskCommand, entries: [
                    LiveSystemShortcut(id: 1, shortcut: GlobalShortcut(keyCode: 50, modifiers: [.command]),
                                       enabled: true),
                ]) && !QuitProtectionSupport.opensNativeSwitcher(keyCode: 48, flags: .maskCommand, entries: [
                    LiveSystemShortcut(id: 1, shortcut: GlobalShortcut(keyCode: 50, modifiers: [.command]),
                                       enabled: true),
                ]),
               "a remapped system switcher key is followed, and ⌘Tab then is not it")
        suite.expect(!QuitProtectionSupport.opensNativeSwitcher(keyCode: 48, flags: .maskCommand, entries: [
                    LiveSystemShortcut(id: 27, shortcut: commandTab, enabled: true),
                ]),
               "only the app switcher rows count, not another system shortcut on the same keys")
        suite.expect(QuitProtectionSupport.opensNativeSwitcher(keyCode: 48, flags: .maskCommand, entries: nil)
                && !QuitProtectionSupport.opensNativeSwitcher(keyCode: 48, flags: [.maskCommand, .maskAlternate],
                                                              entries: nil),
               "without the system table only the factory ⌘Tab is assumed")

        suite.expect(QuitProtectionSupport.matchesKey(keyCharacter: "\u{439}", keyCode: 12,
                                                commandLabel: "Q", shortcut: .quit),
               "a Cyrillic layout is protected on the key Command-Q quits from, "
               + "which types \u{439} rather than q")
        suite.expect(!QuitProtectionSupport.matchesKey(keyCharacter: "'", keyCode: 12,
                                                 commandLabel: "'", shortcut: .quit),
               "a Dvorak layout leaves the key Command-Q does not quit from alone")
        suite.expect(QuitProtectionSupport.matchesKey(keyCharacter: "q", keyCode: 0,
                                                commandLabel: nil, shortcut: .quit),
               "quit protection falls back to the typed character without a layout")
        suite.expect(QuitProtectionSupport.matchesKey(keyCharacter: nil, keyCode: 13,
                                                commandLabel: nil, shortcut: .close),
               "quit protection falls back to the W key code with neither a character nor a layout")
        suite.expect(QuitProtectionSupport.isBaseShortcut(keyCharacter: "q", keyCode: 12,
                                                    commandLabel: "Q",
                                                    command: true, control: false,
                                                    option: false, shift: false, shortcut: .quit),
               "plain Command-Q is recognized")
        suite.expect(!QuitProtectionSupport.isBaseShortcut(keyCharacter: "q", keyCode: 12,
                                                     commandLabel: "Q",
                                                     command: true, control: false,
                                                     option: false, shift: true, shortcut: .quit),
               "Shift-Command-Q is not mistaken for plain Command-Q")
        suite.expect(QuitProtectionSupport.isExtraShortcut(keyCharacter: "q", keyCode: 12,
                                                     commandLabel: "Q",
                                                     command: true, control: false,
                                                     option: false, shift: true,
                                                     shortcut: .quit, extraModifier: .shift),
               "Shift-Command-Q is recognized as an extra-modifier confirmation")
        suite.expect(QuitProtectionSupport.isExtraShortcut(keyCharacter: "w", keyCode: 13,
                                                     commandLabel: "W",
                                                     command: true, control: true,
                                                     option: false, shift: false,
                                                     shortcut: .close, extraModifier: .control),
               "Control-Command-W is recognized as an extra-modifier confirmation")
        suite.expect(!QuitProtectionSupport.isExtraShortcut(keyCharacter: "q", keyCode: 12,
                                                      commandLabel: "Q",
                                                      command: true, control: false,
                                                      option: true, shift: false,
                                                      shortcut: .quit, extraModifier: .shift),
               "an unrelated modifier combination is not protected")

        // Feeds the matcher what the tap sees for a key on an installed layout:
        // the bare character the event carries and the Command-table label.
        func layoutProtects(_ layoutID: String, _ keyCode: Int64,
                            _ shortcut: QuitProtectionShortcut) -> Bool? {
            guard let data = testLayoutData(for: layoutID) else { return nil }
            GlobalShortcut.refreshLayoutLabels(layoutData: data)
            return QuitProtectionSupport.matchesKey(
                keyCharacter: GlobalShortcut.layoutKeyLabel(for: keyCode, usesCommand: false),
                keyCode: keyCode,
                commandLabel: GlobalShortcut.layoutKeyLabel(for: keyCode, usesCommand: true),
                shortcut: shortcut)
        }
        let usID = "com.apple.keylayout.US"
        if let quit = layoutProtects(usID, 12, .quit), let close = layoutProtects(usID, 13, .close) {
            suite.expect(quit && close, "US layout keeps Command-Q and Command-W on their own keys")
        }
        let russianID = "com.apple.keylayout.Russian"
        if let quit = layoutProtects(russianID, 12, .quit),
           let close = layoutProtects(russianID, 13, .close) {
            suite.expect(quit && close,
                   "a Cyrillic layout still quits and closes from the Latin Q and W keys")
        }
        let greekID = "com.apple.keylayout.Greek"
        if let quit = layoutProtects(greekID, 12, .quit), let close = layoutProtects(greekID, 13, .close) {
            suite.expect(quit && close, "a Greek layout still quits and closes from the Latin Q and W keys")
        }
        let dvorakID = "com.apple.keylayout.Dvorak"
        if let quit = layoutProtects(dvorakID, 7, .quit), let close = layoutProtects(dvorakID, 43, .close),
           let quote = layoutProtects(dvorakID, 12, .quit) {
            suite.expect(quit && close && !quote,
                   "Dvorak moves Command-Q and Command-W to the keys it types q and w on, "
                   + "and leaves the key that types ' alone")
        }
        let dvorakCommandID = "com.apple.keylayout.DVORAK-QWERTYCMD"
        if let quit = layoutProtects(dvorakCommandID, 12, .quit),
           let close = layoutProtects(dvorakCommandID, 13, .close) {
            suite.expect(quit && close, "the Dvorak layout that reverts to QWERTY under Command is followed there")
        }
        let frenchID = "com.apple.keylayout.French"
        if let quit = layoutProtects(frenchID, 0, .quit), let close = layoutProtects(frenchID, 6, .close) {
            suite.expect(quit && close, "French AZERTY moves Command-Q and Command-W to its own q and w keys")
        }
        GlobalShortcut.refreshLayoutLabels()

        let quitProtectionKeys = [
            DefaultsKey.quitProtectionQuitEnabled,
            DefaultsKey.quitProtectionQuitMode,
            DefaultsKey.quitProtectionQuitHoldDurationMs,
            DefaultsKey.quitProtectionQuitDoubleIntervalMs,
            DefaultsKey.quitProtectionQuitExtraModifier,
            DefaultsKey.quitProtectionQuitScope,
            DefaultsKey.quitProtectionQuitExceptions,
            DefaultsKey.quitProtectionQuitShowFeedback,
            DefaultsKey.quitProtectionCloseEnabled,
            DefaultsKey.quitProtectionCloseMode,
            DefaultsKey.quitProtectionCloseHoldDurationMs,
            DefaultsKey.quitProtectionCloseDoubleIntervalMs,
            DefaultsKey.quitProtectionCloseExtraModifier,
            DefaultsKey.quitProtectionCloseScope,
            DefaultsKey.quitProtectionCloseExceptions,
            DefaultsKey.quitProtectionCloseShowFeedback,
        ]
        suite.expect(quitProtectionKeys.allSatisfy { Defaults.registeredDefaults[$0] != nil },
               "quit and close protection settings have registered defaults")
        suite.expect(SettingsBackupSupport.exportKeys().isSuperset(of: Set<String>(quitProtectionKeys)),
               "quit and close protection settings are included in portable backup")

        for language in AppLanguage.allCases {
            let quitProtection = FeatureStrings.quitProtection(language)
            for shortcut in QuitProtectionShortcut.allCases {
                expectFormat(quitProtection.holdHUDFormat(for: shortcut), ["@"],
                             "\(language.rawValue) \(shortcut.rawValue) protection hold HUD format")
                expectFormat(quitProtection.doubleHUDFormat(for: shortcut), ["@"],
                             "\(language.rawValue) \(shortcut.rawValue) protection double HUD format")
                expectFormat(quitProtection.extraHUDFormat(for: shortcut), ["@"],
                             "\(language.rawValue) \(shortcut.rawValue) protection modifier HUD format")
            }
        }

        GlobalShortcut.refreshLayoutLabels()
    }
}

private final class PointerInputTestClock {
    private let lock = NSLock()
    private var value: TimeInterval = 0

    func read() -> TimeInterval {
        lock.withLock { value }
    }

    func advance(by interval: TimeInterval) {
        lock.withLock { value += interval }
    }
}

/// Runs the production lifecycle and notification callbacks with IOKit,
/// MultitouchSupport and the event tap replaced by doubles.
enum MiddleClickTrackpadContract {
    static let middleClickContactCallback = "contact"
    enum Multitouch {
        static var devices: CFArray?
        static var families: [UnsafeMutableRawPointer: Int32] = [:]
        static func deviceList() -> CFArray? { devices }
        static func familyID(_ device: UnsafeMutableRawPointer) -> Int32? { families[device] }
        static func register(_ device: UnsafeMutableRawPointer, _ callback: String?) {}
        static func start(_ device: UnsafeMutableRawPointer) {}
        static func stop(_ device: UnsafeMutableRawPointer) {}
    }
    enum PointerTapRunLoop {
        static func remove(_ source: CFRunLoopSource, invalidating port: Int?) {}
    }
    enum EventTap {
        static func tapEnable(tap: Int, enable: Bool) {}
    }
    enum Workspace {
        static let shared = WorkspaceState()
        struct WorkspaceState { let notificationCenter = NotificationCenter() }
    }
    enum IO {
        struct Registration {
            let notification: String
            let callback: (UnsafeMutableRawPointer?, io_iterator_t) -> Void
            let context: UnsafeMutableRawPointer?
            let iterator: io_iterator_t
        }
        static var registrations: [Registration] = []
        static var armed: Set<io_iterator_t> = []
        static var released: [io_object_t] = []
        static var destroyedPorts = 0
        static var calls = 0
        static var failAt: Int?
        static func reset() {
            registrations = []; armed = []; released = []
            destroyedPorts = 0; calls = 0; failAt = nil
        }
        static func IONotificationPortCreate(_ port: mach_port_t) -> Int? { 1 }
        static func IONotificationPortSetDispatchQueue(_ port: Int, _ queue: DispatchQueue) {}
        static func IOServiceMatching(_ name: String) -> String { name }
        static func IOServiceAddMatchingNotification(
            _ port: Int, _ notification: String, _ matching: String,
            _ callback: @escaping (UnsafeMutableRawPointer?, io_iterator_t) -> Void,
            _ context: UnsafeMutableRawPointer?, _ iterator: inout io_iterator_t
        ) -> kern_return_t {
            calls += 1
            if calls == failAt { return kIOReturnError }
            iterator = io_iterator_t(calls)
            registrations.append(Registration(notification: notification, callback: callback,
                                               context: context, iterator: iterator))
            return KERN_SUCCESS
        }
        static func IOIteratorNext(_ iterator: io_iterator_t) -> io_object_t {
            armed.insert(iterator)
            return 0
        }
        static func IOObjectRelease(_ object: io_object_t) { released.append(object) }
        static func IONotificationPortDestroy(_ port: Int) {
            destroyedPorts += 1
            registrations = []
        }
        static func emit(_ notification: String) {
            for registration in registrations where registration.notification == notification
                && armed.remove(registration.iterator) != nil {
                registration.callback(registration.context, registration.iterator)
            }
        }
    }
    class Fixture {
        typealias CFMachPort = Int
        typealias CGEvent = EventTap
        typealias NSWorkspace = Workspace
        typealias MiddleClickService = Service
        var deviceList: CFArray?
        var touchDeviceMissing = false
        var isRunning = false
        var tap: Int? = 1
        var runLoopSource: CFRunLoopSource?
        var observers: [Any] = []
        var hotplugPort: Int?
        var hotplugIterators: [io_iterator_t] = []
        let tapStateLock = NSLock()
        let stateLock = NSLock()
        var lastTransformEnd: TimeInterval?
        var suppressedButtonSequence = false
        var fingerCount = 0
        var lastFrameUptime: TimeInterval = 0
        var fingerCountSince: TimeInterval = 0
        var magicMouseDevices: Set<UnsafeMutableRawPointer> = []
        var magicMouseTracker = MagicMouseTapTracker()
        var magicMousePointerAtStart: CGPoint?
        func releaseHeldMiddleButton() {}
        func resetTapCandidateLocked() {}
    }

    static func run(_ suite: TestSuite) {
        IO.reset()
        let service = Service()
        Multitouch.devices = nil
        service.startMultitouch()
        service.installHotplugObserver()
        service.installHotplugObserver()
        suite.expect(service.touchDeviceMissing,
                     "a started middle click without a touch device tells Settings the trackpad cannot be read")
        suite.expect(Set(IO.registrations.map(\.notification))
                        == [kIOFirstMatchNotification, kIOTerminatedNotification] && IO.calls == 2,
                     "one observer is armed for arrivals and one for removals, without duplicate registration")
        Multitouch.devices = [NSObject()] as CFArray
        IO.emit(kIOFirstMatchNotification)
        suite.expect(!service.touchDeviceMissing, "a touch device clears the missing trackpad warning")
        IO.emit(kIOTerminatedNotification)
        suite.expect(!service.touchDeviceMissing && service.deviceList != nil,
                     "removing one device keeps the warning off when another trackpad remains")
        Multitouch.devices = nil
        IO.emit(kIOTerminatedNotification)
        suite.expect(service.touchDeviceMissing && service.deviceList == nil,
                     "removing the last trackpad runs the production callback and brings the warning back")
        Multitouch.devices = [NSObject()] as CFArray
        IO.emit(kIOFirstMatchNotification)
        suite.expect(!service.touchDeviceMissing, "reconnecting a trackpad clears the warning again")
        Multitouch.devices = nil
        IO.emit(kIOFirstMatchNotification)
        suite.expect(service.touchDeviceMissing,
                     "an arrival delivered after a removal reads the current device list, not the old event")
        let delayed = IO.registrations.first!
        service.stop()
        delayed.callback(delayed.context, delayed.iterator)
        suite.expect(!service.touchDeviceMissing && service.deviceList == nil,
                     "pausing middle click clears the warning and ignores queued device callbacks")
        suite.expect(IO.released == [1, 2] && IO.destroyedPorts == 1
                        && service.hotplugPort == nil && service.hotplugIterators.isEmpty,
                     "stopping releases both notification iterators and their port")
        for failure in [1, 2] {
            IO.reset()
            IO.failAt = failure
            let unavailable = Service()
            unavailable.installHotplugObserver()
            suite.expect(unavailable.hotplugPort == nil && unavailable.hotplugIterators.isEmpty
                            && IO.destroyedPorts == 1 && IO.released == (failure == 2 ? [1] : []),
                         "a failed notification registration releases every resource already acquired")
            unavailable.stop()
        }
        IO.reset()

        let trackpad = NSObject()
        let magicMouse = NSObject()
        let unknown = NSObject()
        Multitouch.devices = [trackpad, magicMouse, unknown] as CFArray
        Multitouch.families = [
            Unmanaged.passUnretained(trackpad).toOpaque(): 98,
            Unmanaged.passUnretained(magicMouse).toOpaque(): 112,
        ]
        let mixed = Service()
        mixed.startMultitouch()
        suite.expect(mixed.magicMouseDevices == [Unmanaged.passUnretained(magicMouse).toOpaque()],
                     "only a Magic Mouse family feeds the tap to click; a trackpad or an unreadable family never does")
        mixed.stop()
        suite.expect(mixed.magicMouseDevices.isEmpty && !mixed.magicMouseTracker.isTracking,
                     "stopping forgets the Magic Mouse devices and any touch in progress")
        Multitouch.devices = nil
        Multitouch.families = [:]

        let panel = Panel()
        panel.middleClick.touchDeviceMissing = true
        panel.middleClick.systemDragGestureConflict = true
        suite.expect(panel.middleClickCaption == Strings.enUS.middleClickNoTrackpad,
                     "the quick controls row says the trackpad cannot be read, ahead of the drag conflict")
        panel.middleClick.touchDeviceMissing = false
        suite.expect(panel.middleClickCaption == Strings.enUS.middleClickDragConflict,
                     "the quick controls row falls back to the drag conflict once a trackpad is read")
        panel.permissions.accessibility = false
        panel.middleClick.touchDeviceMissing = true
        suite.expect(panel.middleClickCaption.hasPrefix(Strings.enUS.permissionRequired),
                     "a missing Accessibility grant still comes first")
        panel.middleClickEnabled = false
        suite.expect(panel.middleClickCaption == Strings.enUS.middleClickEnableCaption,
                     "a disabled middle click does not show a missing-trackpad warning")
    }

    class PanelFixture {
        struct Localizer { let s = Strings.enUS }
        struct PermissionState { var accessibility = true }
        final class MiddleClickState {
            var touchDeviceMissing = false
            var systemDragGestureConflict = false
        }
        let l10n = Localizer()
        var permissions = PermissionState()
        let middleClick = MiddleClickState()
        var middleClickEnabled = true
    }
}
