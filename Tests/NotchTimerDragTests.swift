// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

enum NotchTimerDragTests {
    static func run(_ suite: TestSuite) {
        MainActor.assumeIsolated {
            _ = NSApplication.shared
            let ruler = NotchTimerRulerControl(frame: NSRect(x: 0, y: 0, width: 300, height: 80))
            ruler.minValue = 1
            ruler.maxValue = 180
            ruler.synchronize(minutes: 25)
            let window = NSWindow(contentRect: ruler.bounds, styleMask: [.borderless], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.contentView = ruler
            defer {
                window.contentView = nil
                window.close()
            }
            func event(_ type: NSEvent.EventType, x: CGFloat = 150) -> NSEvent? {
                NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: 40), modifierFlags: [], timestamp: 0,
                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                   clickCount: 1, pressure: 0)
            }
            guard let down = event(.leftMouseDown), let drag = event(.leftMouseDragged, x: 164),
                  let up = event(.leftMouseUp) else {
                suite.expect(false, "can create hidden window mouse events for the timer ruler")
                return
            }

            var changes: [Bool] = []
            ruler.onPointerInteraction = { _, active in changes.append(active) }
            ruler.mouseDown(with: down)
            ruler.mouseDragged(with: drag)
            suite.expect(ruler.integerValue == 24, "the native timer drag updates the duration")
            ruler.synchronize(minutes: ruler.integerValue)
            suite.expect(changes == [true], "a timer binding echo preserves the active pointer interaction")
            ruler.mouseUp(with: up)
            suite.expect(changes == [true, false], "the ruler ends the interaction once on release")

            changes.removeAll()
            ruler.mouseDown(with: down)
            ruler.synchronize(minutes: 40)
            suite.expect(changes == [true, false], "a replacement duration cancels the pointer interaction")
            ruler.mouseUp(with: up)
            suite.expect(changes == [true, false], "mouse up after an external replacement does not release twice")

            changes.removeAll()
            ruler.mouseDown(with: down)
            ruler.isEnabled = false
            suite.expect(changes == [true, false], "disabling the ruler releases the pointer interaction")

            changes.removeAll()
            ruler.isEnabled = true
            ruler.mouseDown(with: down)
            window.contentView = nil
            suite.expect(changes == [true, false], "removing the ruler releases the pointer interaction")
            ruler.mouseUp(with: up)
            suite.expect(changes == [true, false], "mouse up after removal does not release twice")
        }
    }
}
