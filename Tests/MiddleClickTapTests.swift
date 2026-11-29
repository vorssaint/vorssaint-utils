// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// Runs the production middle click handler without installing a tap or
/// posting events. Only the state it reads and the app exceptions are fixtures.
enum MiddleClickTapTests {
    final class Exceptions {
        static let shared = Exceptions()
        func excludesPointerTarget(_ scope: MouseExceptionScope, at point: CGPoint) -> Bool { false }
    }

    final class Service {
        typealias MouseAppExceptions = Exceptions
        let stateLock = NSLock()
        let tapStateLock = NSLock()
        var tap: CFMachPort?
        var middleClickOn = true
        var threeFingerOn = true
        var keyClickKeys = MiddleClickKey.fn.flag
        var middleButtonSource: CGMouseButton?
        var middleButtonKeys: CGEventFlags = []
        var middleButtonFingerPress = false
        var suppressedButtons: Set<CGMouseButton> = []
        var middleButtonTargetPID: pid_t?
        var middleButtonHeldSince: TimeInterval = 0
        var lastTransformEnd: TimeInterval?
        var fingerCount = 0
        var lastFrameUptime: TimeInterval = 0
        var fingerCountSince: TimeInterval = 0
        var radialMenuTapFingers = 0
        var tapStartUptime: TimeInterval?
        var tapSawButton = false
        /// Middle-button events the recovery release and the light tap would
        /// have posted.
        var posted: [CGEvent] = []
        func dragGestureEnabled(now: TimeInterval) -> Bool { false }
        func stop() {}
        func syncWithPreferences() {}
        func record(_ event: CGEvent?, to pid: pid_t?) {
            if let event { posted.append(event) }
        }
    }

    static func run(_ suite: TestSuite) {
        let fn = MiddleClickKey.fn.flag
        func describe(_ event: CGEvent?) -> String {
            guard let event else { return "dropped" }
            var name: String
            switch event.type {
            case .leftMouseDown: name = "left down"
            case .leftMouseDragged: name = "left drag"
            case .leftMouseUp: name = "left up"
            case .rightMouseDown: name = "right down"
            case .rightMouseDragged: name = "right drag"
            case .rightMouseUp: name = "right up"
            case .otherMouseDown: name = "middle down"
            case .otherMouseDragged: name = "middle drag"
            case .otherMouseUp: name = "middle up"
            default: name = "event \(event.type.rawValue)"
            }
            let button = event.getIntegerValueField(.mouseEventButtonNumber)
            if name.hasPrefix("middle"), button != 2 { name += " on button \(button)" }
            if event.flags.contains(.maskSecondaryFn) { name += " + fn" }
            return name
        }
        func send(_ type: CGEventType, to service: Service, flags: CGEventFlags = []) -> String {
            let right: [CGEventType] = [.rightMouseDown, .rightMouseDragged, .rightMouseUp]
            let input = CGEvent(mouseEventSource: nil, mouseType: type,
                                mouseCursorPosition: CGPoint(x: 10, y: 20),
                                mouseButton: right.contains(type) ? .right : .left)!
            input.flags = flags
            return withExtendedLifetime(input) {
                describe(service.handle(type: type, event: input)?.takeUnretainedValue())
            }
        }
        /// Fresh contact frames from fingers that settled a second ago.
        func touch(_ service: Service, fingers: Int) {
            service.fingerCount = fingers
            service.lastFrameUptime = ProcessInfo.processInfo.systemUptime
            service.fingerCountSince = service.lastFrameUptime - 1
        }

        let leftFirst = Service()
        let leftFirstEvents = [
            send(.leftMouseDown, to: leftFirst, flags: fn),
            send(.rightMouseDown, to: leftFirst, flags: fn),
            send(.leftMouseDragged, to: leftFirst, flags: fn),
            send(.rightMouseDragged, to: leftFirst, flags: fn),
            send(.leftMouseUp, to: leftFirst, flags: fn),
            send(.rightMouseDragged, to: leftFirst, flags: fn),
            send(.rightMouseUp, to: leftFirst, flags: fn),
        ]
        suite.expect(leftFirstEvents == ["middle down", "right down + fn", "middle drag", "right drag + fn",
                                         "middle up", "right drag + fn", "right up + fn"],
                     "a right click during a key + click passes through with its own drag, and releasing the left "
                        + "button first ends the middle click right away: \(leftFirstEvents)")

        let rightFirst = Service()
        let rightFirstEvents = [
            send(.leftMouseDown, to: rightFirst, flags: fn),
            send(.rightMouseDown, to: rightFirst, flags: fn),
            send(.rightMouseDragged, to: rightFirst, flags: fn),
            send(.rightMouseUp, to: rightFirst, flags: fn),
            send(.leftMouseDragged, to: rightFirst, flags: fn),
            send(.leftMouseUp, to: rightFirst, flags: fn),
        ]
        suite.expect(rightFirstEvents == ["middle down", "right down + fn", "right drag + fn", "right up + fn",
                                          "middle drag", "middle up"],
                     "releasing the right button first completes its own click and drag and keeps the middle "
                        + "click held: \(rightFirstEvents)")

        let rightHeld = Service()
        let rightHeldEvents = [
            send(.rightMouseDown, to: rightHeld),
            send(.leftMouseDown, to: rightHeld, flags: fn),
            send(.rightMouseDragged, to: rightHeld),
            send(.rightMouseUp, to: rightHeld),
            send(.leftMouseUp, to: rightHeld, flags: fn),
        ]
        suite.expect(rightHeldEvents == ["right down", "middle down", "right drag", "right up", "middle up"],
                     "a right button held before the key + click drags and releases as itself, not as the middle "
                        + "button: \(rightHeldEvents)")

        let duplicate = Service()
        let duplicateEvents = [
            send(.leftMouseDown, to: duplicate, flags: fn),
            send(.leftMouseDown, to: duplicate, flags: fn),
            send(.leftMouseUp, to: duplicate, flags: fn),
            send(.leftMouseUp, to: duplicate, flags: fn),
        ]
        suite.expect(duplicateEvents == ["middle down", "dropped", "dropped", "middle up"],
                     "a duplicate press of the held button is still dropped whole: \(duplicateEvents)")

        for leftReleasedFirst in [true, false] {
            let fingers = Service()
            touch(fingers, fingers: 3)
            var events = [send(.leftMouseDown, to: fingers)]
            touch(fingers, fingers: 3)
            events += [send(.rightMouseDown, to: fingers),
                       send(.leftMouseDragged, to: fingers),
                       send(.rightMouseDragged, to: fingers)]
            let releases: [CGEventType] = leftReleasedFirst ? [.leftMouseUp, .rightMouseDragged, .rightMouseUp]
                                                            : [.rightMouseUp, .leftMouseDragged, .leftMouseUp]
            events += releases.map { send($0, to: fingers) }
            let expected = leftReleasedFirst
                ? ["middle down", "dropped", "middle drag", "middle drag", "middle up", "dropped", "dropped"]
                : ["middle down", "dropped", "middle drag", "middle drag", "dropped", "middle drag", "middle up"]
            suite.expect(events == expected,
                         "a second button during a three-finger press is still dropped, its movement still drags "
                            + "the middle button, and the middle click ends on its own button's release with "
                            + "\(leftReleasedFirst ? "left" : "right") released first: \(events)")
        }

        let chorded = Service()
        touch(chorded, fingers: 3)
        var chordedEvents = [send(.leftMouseDown, to: chorded, flags: fn)]
        touch(chorded, fingers: 3)
        chordedEvents += [send(.rightMouseDown, to: chorded, flags: fn),
                          send(.rightMouseDragged, to: chorded, flags: fn),
                          send(.rightMouseUp, to: chorded, flags: fn),
                          send(.leftMouseUp, to: chorded, flags: fn)]
        suite.expect(chordedEvents == ["middle down", "dropped", "middle drag", "dropped", "middle up"],
                     "holding the chord through a three-finger press keeps the trackpad's duplicate handling: "
                        + "\(chordedEvents)")

        let palm = Service()
        touch(palm, fingers: 1)
        let palmEvents = [send(.leftMouseDown, to: palm, flags: fn),
                          send(.rightMouseDown, to: palm, flags: fn),
                          send(.rightMouseUp, to: palm, flags: fn),
                          send(.leftMouseUp, to: palm, flags: fn)]
        suite.expect(palmEvents == ["middle down", "right down + fn", "right up + fn", "middle up"],
                     "a palm resting on the trackpad leaves a mouse's right click its own: \(palmEvents)")

        let afterKeyClick = Service()
        _ = send(.leftMouseDown, to: afterKeyClick, flags: fn)
        _ = send(.leftMouseUp, to: afterKeyClick, flags: fn)
        touch(afterKeyClick, fingers: 3)
        let pressRightAfter = send(.leftMouseDown, to: afterKeyClick)
        suite.expect(pressRightAfter == "middle down",
                     "a key + click from a mouse arms no bounce guard against the three-finger press after it")

        let lostKeyClick = Service()
        _ = send(.leftMouseDown, to: lostKeyClick, flags: fn)
        lostKeyClick.middleButtonHeldSince -= 11
        var afterLoss = [send(.leftMouseDown, to: lostKeyClick), send(.leftMouseUp, to: lostKeyClick)]
        touch(lostKeyClick, fingers: 3)
        afterLoss.append(send(.leftMouseDown, to: lostKeyClick))
        suite.expect(afterLoss == ["left down", "left up", "middle down"]
                        && lostKeyClick.posted.map(\.type) == [.otherMouseUp],
                     "closing a lost key + click release arms no bounce guard against the press right behind it: "
                        + "\(afterLoss)")

        let longHold = Service()
        _ = send(.leftMouseDown, to: longHold, flags: fn)
        longHold.middleButtonHeldSince -= 11
        let longHoldRightClick = [send(.rightMouseDown, to: longHold, flags: fn),
                                  send(.rightMouseUp, to: longHold, flags: fn)]
        suite.expect(longHoldRightClick == ["right down + fn", "right up + fn"]
                        && longHold.posted.isEmpty && longHold.middleButtonSource == .left,
                     "a right click never cuts short a long key + click hold, such as a middle-drag pan")
        let regained = send(.leftMouseDown, to: longHold, flags: fn)
        suite.expect(regained == "middle down" && longHold.posted.count == 1
                        && longHold.posted.first?.type == .otherMouseUp,
                     "a new press of the held button after a lost release still sends the missing middle up first")

        let tapDuringHold = Service()
        tapDuringHold.tap = CFMachPortCreate(nil, { _, _, _, _ in }, nil, nil)
        func lightTap() {
            tapDuringHold.postMiddleTap()
            var queueDrained = false
            DispatchQueue.main.async { queueDrained = true }
            let deadline = Date().addingTimeInterval(3)
            while !queueDrained && Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.01))
            }
        }
        _ = send(.leftMouseDown, to: tapDuringHold, flags: fn)
        lightTap()
        let postedDuringHold = tapDuringHold.posted.count
        _ = send(.leftMouseUp, to: tapDuringHold, flags: fn)
        lightTap()
        suite.expect(postedDuringHold == 0
                        && tapDuringHold.posted.map(\.type) == [.otherMouseDown, .otherMouseUp],
                     "a light tap posts no second middle click while a key + click holds the button, and taps "
                        + "again once it ends")
    }
}
