// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

enum NotchTimerRulerTests {
    static func run(_ suite: TestSuite) {
        MainActor.assumeIsolated {
            _ = NSApplication.shared
            let ruler = NotchTimerRulerControl(frame: NSRect(x: 0, y: 0, width: 300, height: 80))
            ruler.minValue = 1
            ruler.maxValue = 180
            ruler.synchronize(minutes: 25)
            let initialTick = ruler.tickX(25)
            ruler.scroll(by: 3, precise: true, phase: .began, momentum: [])
            suite.expect(ruler.integerValue == 25 && abs(ruler.tickX(25) - initialTick - 3) < 0.01,
                         "fine scroll moves the drawn tick before changing the duration")
            ruler.synchronize(minutes: 25)
            ruler.scroll(by: 0, precise: true, phase: .ended, momentum: [])
            suite.expect(ruler.position < 25, "an echoed duration and finger lift preserve the same position")
            ruler.scroll(by: 5, precise: true, phase: [], momentum: .began)
            RunLoop.current.run(until: Date().addingTimeInterval(0.12))
            suite.expect(ruler.integerValue == 24 && abs(ruler.tickX(25) - initialTick - 8) < 0.01,
                         "momentum continues from the finger position and cancels the pending settle")
            ruler.scroll(by: 0, precise: true, phase: [], momentum: .ended)
            suite.expect(ruler.position == 24 && ruler.tickX(24) == initialTick,
                         "momentum ending settles on the selected tick")

            ruler.synchronize(minutes: 25)
            ruler.scroll(by: 4, precise: true, phase: .began, momentum: [])
            ruler.scroll(by: 0, precise: true, phase: .ended, momentum: [])
            ruler.scroll(by: 4, precise: true, phase: .began, momentum: [])
            suite.expect(ruler.integerValue == 25 && abs(ruler.tickX(25) - initialTick - 4) < 0.01,
                         "a new gesture does not inherit a previous gesture's fractional movement")

            let window = NSWindow(contentRect: ruler.bounds, styleMask: [.borderless], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.contentView = ruler
            defer {
                window.contentView = nil
                window.close()
            }
            let point = ruler.convert(NSPoint(x: ruler.tickX(27), y: ruler.bounds.midY), to: nil)
            func click(_ type: NSEvent.EventType) -> NSEvent? {
                NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                   clickCount: 1, pressure: 0)
            }
            if let down = click(.leftMouseDown), let up = click(.leftMouseUp) {
                ruler.mouseDown(with: down)
                ruler.mouseUp(with: up)
                suite.expect(ruler.integerValue == 27 && ruler.position == 27,
                             "clicking a tick drawn while the ruler is moving selects that tick and settles")
            } else {
                suite.expect(false, "can create hidden window mouse events for the timer ruler")
            }

            ruler.synchronize(minutes: 1)
            let first = ruler.tickX(1)
            ruler.scroll(by: 200, precise: true, phase: .began, momentum: [])
            ruler.scroll(by: -3, precise: true, phase: .changed, momentum: [])
            suite.expect(ruler.position > 1 && ruler.integerValue == 1 && ruler.tickX(1) == first,
                         "reversing at the minimum immediately moves the pointer and keeps the edge tick in place")
            ruler.synchronize(minutes: 180)
            let last = ruler.tickX(180)
            ruler.scroll(by: -200, precise: true, phase: .began, momentum: [])
            ruler.scroll(by: 3, precise: true, phase: .changed, momentum: [])
            suite.expect(ruler.position < 180 && ruler.integerValue == 180 && abs(ruler.tickX(180) - last) < 0.01,
                         "reversing at the maximum immediately moves the pointer and keeps the edge tick in place")

            ruler.scroll(by: 0, precise: true, phase: .ended, momentum: [])
            ruler.synchronize(minutes: 42)
            RunLoop.current.run(until: Date().addingTimeInterval(0.12))
            suite.expect(ruler.position == 42, "an external duration replaces the presentation before a pending settle")
            ruler.scroll(by: 3, precise: true, phase: .began, momentum: [])
            ruler.scroll(by: 0, precise: true, phase: .ended, momentum: [])
            RunLoop.current.run(until: Date().addingTimeInterval(0.12))
            suite.expect(ruler.position == 42, "finger lift without momentum settles on the duration")
            ruler.scroll(by: 1, precise: false, phase: [], momentum: [])
            suite.expect(ruler.position == 41 && ruler.integerValue == 41, "an ordinary wheel still moves whole ticks")
        }
    }
}
