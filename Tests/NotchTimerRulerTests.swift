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
            suite.expect(ruler.integerValue == 24 && abs(ruler.tickX(25) - initialTick - 8) < 0.01,
                         "a new gesture takes over from the rendered position without a jump")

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
                let beforeClick = ruler.position
                ruler.mouseDown(with: down)
                ruler.mouseUp(with: up)
                suite.expect(ruler.integerValue == 27 && ruler.position == beforeClick,
                             "click selects the drawn tick while motion begins at the visible position")
                RunLoop.current.run(until: Date().addingTimeInterval(0.26))
                suite.expect(ruler.integerValue == 27 && ruler.position == 27,
                             "clicking a tick drawn while the ruler is moving eases to that tick")
            } else {
                suite.expect(false, "can create hidden window mouse events for the timer ruler")
            }

            ruler.synchronize(minutes: 1)
            ruler.scroll(by: 200, precise: true, phase: .began, momentum: [])
            let first = ruler.tickX(1)
            ruler.scroll(by: -3, precise: true, phase: .changed, momentum: [])
            suite.expect(ruler.position == 1 && ruler.integerValue == 1 && abs(ruler.tickX(1) - first + 3) < 0.01,
                         "reversing at the minimum takes up the visible stretch without jumping")
            ruler.synchronize(minutes: 180)
            ruler.scroll(by: -200, precise: true, phase: .began, momentum: [])
            let last = ruler.tickX(180)
            ruler.scroll(by: 3, precise: true, phase: .changed, momentum: [])
            suite.expect(ruler.position == 180 && ruler.integerValue == 180 && abs(ruler.tickX(180) - last - 3) < 0.01,
                         "reversing at the maximum takes up the visible stretch without jumping")

            ruler.scroll(by: 0, precise: true, phase: .ended, momentum: [])
            ruler.synchronize(minutes: 42)
            RunLoop.current.run(until: Date().addingTimeInterval(0.12))
            suite.expect(ruler.position == 42, "an external duration replaces the presentation before a pending settle")
            ruler.scroll(by: 3, precise: true, phase: .began, momentum: [])
            ruler.scroll(by: 0, precise: true, phase: .ended, momentum: [])
            RunLoop.current.run(until: Date().addingTimeInterval(0.36))
            suite.expect(ruler.position == 42, "finger lift without momentum settles on the duration")

            ruler.scroll(by: 1, precise: false, phase: [], momentum: [])
            suite.expect(ruler.position == 42 && ruler.integerValue == 41,
                         "a wheel step selects its duration at once and draws from the current position")
            RunLoop.current.run(until: Date().addingTimeInterval(0.08))
            suite.expect(ruler.position < 42 && ruler.position > 41 && ruler.integerValue == 41,
                         "wheel movement draws intermediate positions without changing the selection")
            let midAnimation = ruler.position
            ruler.scroll(by: 1, precise: false, phase: [], momentum: [])
            suite.expect(ruler.position == midAnimation && ruler.integerValue == 40,
                         "consecutive wheel steps retarget from the drawing and accumulate from the selection")
            RunLoop.current.run(until: Date().addingTimeInterval(0.26))
            suite.expect(ruler.position == 40, "the wheel animation lands exactly on the selected tick")

            ruler.scroll(by: 3, precise: true, phase: .began, momentum: [])
            let finalMomentumPosition = ruler.position
            ruler.scroll(by: 0, precise: true, phase: [], momentum: .ended)
            suite.expect(ruler.position == finalMomentumPosition && ruler.position < 40 && ruler.integerValue == 40,
                         "momentum completion eases from the last position instead of snapping")
            ruler.reduceMotion = true
            suite.expect(ruler.position == 40, "Reduce Motion finishes pending easing")
            ruler.scroll(by: 1, precise: false, phase: [], momentum: [])
            suite.expect(ruler.position == 39 && ruler.integerValue == 39,
                         "with Reduce Motion wheel steps select and draw immediately")

            flickContracts(ruler, suite: suite)
            edgeContracts(ruler, suite: suite)
            ruler.reduceMotion = false
            ruler.synchronize(minutes: 39)
            ruler.scroll(by: 1, precise: false, phase: [], momentum: [])
            window.contentView = nil
            suite.expect(ruler.position == 38 && ruler.integerValue == 38,
                         "removing the ruler cancels visual motion without losing the selected duration")
        }
    }

    @MainActor private static func flickContracts(_ ruler: NotchTimerRulerControl, suite: TestSuite) {
        var slow = NotchTimerRulerFlick()
        slow.record(points: 1, at: 1)
        slow.record(points: 1, at: 1.016)
        suite.expect(slow.coast(from: 30.2, at: 1.02) == nil,
                     "a slow scroll keeps its selected duration")
        var batched = NotchTimerRulerFlick()
        for sample in 0...4 { batched.record(points: -7, at: Double(sample) * 0.002) }
        suite.expect((batched.coast(from: 30.2, at: 0.01)?.landing ?? 30) > 34,
                     "coalesced samples retain enough velocity for a fast coast")

        var fast = NotchTimerRulerFlick()
        fast.record(points: -40, at: 1)
        fast.record(points: -40, at: 1.016)
        suite.expect(fast.coast(from: 30.2, at: 1.02)?.landing == 38
                     && (fast.coast(from: 179.1, at: 1.02)?.landing ?? 180) > 180,
                     "fast motion can plan an elastic excursion beyond the last selectable tick")
        suite.expect(fast.coast(from: 30.2, at: 1.2) == nil,
                     "a pause before finger lift removes the coast")
        fast.record(points: 40, at: 1.032)
        suite.expect(fast.coast(from: 30.2, at: 1.04)?.landing == 22,
                     "a fast reversal coasts in the final direction")

        func lift() {
            ruler.synchronize(minutes: 30)
            ruler.scroll(by: -20, precise: true, phase: .began, momentum: [], timestamp: 1)
            ruler.scroll(by: -20, precise: true, phase: .changed, momentum: [], timestamp: 1.016)
            ruler.scroll(by: 0, precise: true, phase: .ended, momentum: [], timestamp: 1.02)
        }

        ruler.reduceMotion = false
        lift()
        let lifted = ruler.position
        RunLoop.current.run(until: Date().addingTimeInterval(0.58))
        suite.expect(ruler.position > lifted && ruler.integerValue == 40 && ruler.position == ruler.doubleValue,
                     "without native momentum a fast scroll coasts to a whole minute")

        lift()
        ruler.scroll(by: 0, precise: true, phase: [], momentum: .began, timestamp: 1.025)
        ruler.scroll(by: 0, precise: true, phase: [], momentum: .ended, timestamp: 1.03)
        RunLoop.current.run(until: Date().addingTimeInterval(0.48))
        suite.expect(ruler.position == 40 && ruler.integerValue == 40,
                     "an empty native momentum phase still leaves the planned glide")

        lift()
        ruler.scroll(by: -42, precise: true, phase: [], momentum: .began, timestamp: 1.025)
        ruler.scroll(by: 0, precise: true, phase: [], momentum: .ended, timestamp: 1.03)
        RunLoop.current.run(until: Date().addingTimeInterval(0.48))
        suite.expect(ruler.position == 40 && ruler.integerValue == 40,
                     "a short native tail counts toward the same landing")

        lift()
        ruler.scroll(by: -140, precise: true, phase: [], momentum: .began, timestamp: 1.025)
        let nativeLanding = ruler.integerValue
        ruler.scroll(by: 0, precise: true, phase: [], momentum: .ended, timestamp: 1.03)
        RunLoop.current.run(until: Date().addingTimeInterval(0.48))
        suite.expect(nativeLanding > 40 && ruler.position == Double(nativeLanding),
                     "native motion past the planned landing does not receive more travel")

        lift()
        RunLoop.current.run(until: Date().addingTimeInterval(0.16))
        let midCoast = ruler.position
        ruler.scroll(by: -140, precise: true, phase: [], momentum: .began, timestamp: 1.17)
        suite.expect(ruler.position == midCoast && midCoast > lifted && midCoast < 40,
                     "late native momentum cannot jump ahead of a local coast already in progress")
        ruler.scroll(by: 0, precise: true, phase: [], momentum: .ended, timestamp: 1.18)
        RunLoop.current.run(until: Date().addingTimeInterval(0.46))
        suite.expect(ruler.position == 40, "the local coast completes after discarding late momentum")

        ruler.reduceMotion = true
        lift()
        let reducedSelection = ruler.integerValue
        RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        suite.expect(ruler.position == Double(reducedSelection) && ruler.integerValue == reducedSelection,
                     "Reduce Motion keeps the chosen duration without a synthetic coast")
    }

    @MainActor private static func edgeContracts(_ ruler: NotchTimerRulerControl, suite: TestSuite) {
        func lift(from start: Int, by points: Double) {
            ruler.synchronize(minutes: start)
            ruler.scroll(by: points, precise: true, phase: .began, momentum: [], timestamp: 1)
            ruler.scroll(by: points, precise: true, phase: .changed, momentum: [], timestamp: 1.016)
            ruler.scroll(by: 0, precise: true, phase: .ended, momentum: [], timestamp: 1.02)
        }

        ruler.reduceMotion = false
        for (edge, start, points, sign) in [(1, 8, 42.0, 1.0), (180, 173, -42.0, -1.0)] {
            let limit = Double(edge)
            let delta = sign * 48
            let once = NotchTimerRulerScale.stretching(limit, by: delta)
            let half = NotchTimerRulerScale.stretching(limit, by: delta / 2)
            let twice = NotchTimerRulerScale.stretching(half, by: delta / 2)
            suite.expect(abs(once - twice) < 0.001 && abs(once - half) < abs(half - limit),
                         "edge resistance increases continuously and does not depend on packet size")
            let spring = NotchTimerRulerSpring(from: half, velocity: -sign * 24, start: 1)
            suite.expect(spring.value(at: 1).value == half
                         && (spring.value(at: 1.02).value - half) * sign < 0
                         && spring.value(at: 1.7).value == limit && spring.value(at: 1.7).done,
                         "the spring carries the release velocity outward before returning to the bound")

            ruler.synchronize(minutes: start)
            let approachingTick = ruler.tickX(edge)
            ruler.scroll(by: points, precise: true, phase: .began, momentum: [])
            suite.expect((ruler.tickX(edge) - approachingTick) * sign > 15,
                         "ticks keep travelling as the ruler approaches minute \(edge)")

            ruler.synchronize(minutes: edge)
            let restingTick = ruler.tickX(edge)
            ruler.scroll(by: sign, precise: true, phase: .began, momentum: [], timestamp: 1)
            let nudge = (ruler.tickX(edge) - restingTick) * sign
            suite.expect(ruler.integerValue == edge && nudge > 0 && nudge < 1,
                         "a slow nudge meets gentle resistance at the boundary")

            ruler.synchronize(minutes: 90)
            ruler.scroll(by: sign * 1400, precise: true, phase: .began, momentum: [], timestamp: 1)
            suite.expect(ruler.integerValue == edge && (ruler.tickX(edge) - restingTick) * sign > 10,
                         "a single large event crossing the edge still stretches the ruler")

            lift(from: start, by: points)
            RunLoop.current.run(until: Date().addingTimeInterval(0.18))
            let stretch = (ruler.tickX(edge) - restingTick) * sign
            suite.expect(ruler.integerValue == edge && stretch > 10 && stretch < 54,
                         "a fast local coast shows a bounded stretch past minute \(edge)")
            RunLoop.current.run(until: Date().addingTimeInterval(0.61))
            suite.expect(ruler.integerValue == edge && abs(ruler.tickX(edge) - restingTick) < 0.01,
                         "the local coast comes back to the exact edge tick")

            lift(from: start, by: points)
            ruler.scroll(by: points, precise: true, phase: [], momentum: .began, timestamp: 1.025)
            let impact = ruler.tickX(edge)
            suite.expect(ruler.integerValue == edge && (impact - restingTick) * sign > 0,
                         "native momentum can stretch the same bounded ruler")
            ruler.scroll(by: points, precise: true, phase: [], momentum: .changed, timestamp: 1.028)
            suite.expect(ruler.tickX(edge) == impact, "the remaining momentum cannot hold the spring at full stretch")
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            suite.expect((ruler.tickX(edge) - impact) * sign > 5, "the native flick carries into the spring")
            RunLoop.current.run(until: Date().addingTimeInterval(0.65))
            suite.expect(ruler.tickX(edge) == restingTick && ruler.integerValue == edge,
                         "the spring returns even without a final native momentum event")

            lift(from: start, by: points)
            ruler.scroll(by: points, precise: true, phase: [], momentum: .began, timestamp: 1.025)
            let reversing = ruler.tickX(edge)
            ruler.scroll(by: -points / 3, precise: true, phase: .began, momentum: [], timestamp: 1.04)
            suite.expect(ruler.integerValue == edge && abs(ruler.tickX(edge) - reversing + points / 3) < 0.01,
                         "an inward scroll interrupts the spring without teleporting past the edge")
            ruler.scroll(by: -points, precise: true, phase: .changed, momentum: [], timestamp: 1.06)
            suite.expect(ruler.integerValue != edge && (ruler.tickX(edge) - restingTick) * sign < 0,
                         "remaining reverse travel moves back into the ruler")

            lift(from: start, by: points)
            ruler.scroll(by: points, precise: true, phase: [], momentum: .began, timestamp: 1.025)
            ruler.reduceMotion = true
            suite.expect(ruler.integerValue == edge && abs(ruler.tickX(edge) - restingTick) < 0.01,
                         "Reduce Motion clears an excursion even while native events are in progress")
            ruler.scroll(by: points, precise: true, phase: [], momentum: .ended, timestamp: 1.03)
            suite.expect(ruler.integerValue == edge && abs(ruler.tickX(edge) - restingTick) < 0.01,
                         "native momentum still clamps exactly with Reduce Motion enabled")
            ruler.reduceMotion = false

            ruler.scroll(by: sign * 20, precise: true, phase: .began, momentum: [], timestamp: 1)
            ruler.scroll(by: sign * 14, precise: true, phase: .changed, momentum: [], timestamp: 1.016)
            ruler.scroll(by: 0, precise: true, phase: .ended, momentum: [], timestamp: 1.02)
            ruler.scroll(by: 0, precise: true, phase: [], momentum: .began, timestamp: 1.023)
            let released = ruler.tickX(edge)
            ruler.scroll(by: 0, precise: true, phase: [], momentum: .ended, timestamp: 1.025)
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            let peak = ruler.tickX(edge)
            suite.expect((peak - released) * sign > 3,
                         "empty native momentum markers preserve the outward release speed")
            ruler.scroll(by: -sign * 4, precise: false, phase: [], momentum: [])
            suite.expect(ruler.integerValue == edge + Int(sign) * 4 && ruler.tickX(edge) == peak,
                         "a wheel step can take over from a spring without jumping")
            RunLoop.current.run(until: Date().addingTimeInterval(0.16))
            suite.expect((ruler.tickX(edge) - restingTick) * sign < -20,
                         "an inward wheel step crosses the edge without waiting for a separate rebound")
        }
    }
}
