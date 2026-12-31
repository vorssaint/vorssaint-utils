// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Real controls receive drag, wheel and release events one by one.
enum DragSelectionWheelTests {
    private final class Panel: NSPanel {
        var routesWheel = true
        // A posted drag moves the simulated pointer, not the user's cursor.
        var pointer = NSPoint.zero
        override var mouseLocationOutsideOfEventStream: NSPoint { pointer }
        /// Wheel events dispatched while the button was still down.
        var wheelsDuringPress = 0
        private var pressing = false
        override var canBecomeKey: Bool { true }
        override func sendEvent(_ event: NSEvent) {
            if event.type == .scrollWheel, pressing { wheelsDuringPress += 1 }
            if event.type == .leftMouseDown { pressing = true }
            defer { if event.type == .leftMouseDown { pressing = false } }
            guard routesWheel else { return super.sendEvent(event) }
            DragSelectionWheel.sendEvent(event, in: self) { super.sendEvent(event) }
        }
        override func nextEvent(matching mask: NSEvent.EventTypeMask, until expiration: Date?,
                                inMode mode: RunLoop.Mode, dequeue deqFlag: Bool) -> NSEvent? {
            guard routesWheel else {
                return super.nextEvent(matching: mask, until: expiration, inMode: mode, dequeue: deqFlag)
            }
            return DragSelectionWheel.nextEvent(matching: mask, dequeue: deqFlag, in: self, next: {
                super.nextEvent(matching: $0, until: expiration, inMode: mode, dequeue: deqFlag)
            }, scroll: { ($0.window ?? self).sendEvent($0) })
        }
    }

    /// A tracking loop with an explicit event mask, independent of the OS version.
    private final class SynchronousTextView: NSTextView {
        var trackingMask: NSEvent.EventTypeMask = []
        var releasedAfterDrag = false
        var receivedWheels = 0
        /// Wheels dispatched to the view rather than returned to the loop.
        var dispatchedWheels = 0

        override func scrollWheel(with event: NSEvent) {
            dispatchedWheels += 1
            super.scrollWheel(with: event)
        }

        override func mouseDown(with event: NSEvent) {
            var dragged = false
            let deadline = Date(timeIntervalSinceNow: 2)
            while let next = window?.nextEvent(matching: trackingMask, until: deadline,
                                               inMode: .eventTracking, dequeue: true) {
                switch next.type {
                case .leftMouseUp:
                    releasedAfterDrag = dragged
                    return
                case .leftMouseDragged:
                    dragged = true
                case .scrollWheel:
                    receivedWheels += 1
                    window?.sendEvent(next)
                default:
                    break
                }
            }
        }
    }

    /// Tracks a drag the way the Scratchpad's resize border does.
    private final class ResizeHandle: NSView {
        var drags = 0
        override func mouseDown(with event: NSEvent) {
            while let next = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]),
                  next.type != .leftMouseUp { drags += 1 }
        }
    }

    /// Posts one event per tick while a tracking loop runs, and notes the
    /// state the loop reached just before the release goes out.
    @MainActor private final class Feeder: NSObject {
        var events: [NSEvent]
        let beforeRelease: () -> Void
        init(events: [NSEvent], beforeRelease: @escaping () -> Void) {
            self.events = events
            self.beforeRelease = beforeRelease
        }
        func next() -> NSEvent {
            let event = events.removeFirst()
            if event.type == .leftMouseDragged {
                (event.window as? Panel)?.pointer = event.locationInWindow
            }
            if event.type == .leftMouseUp { beforeRelease() }
            return event
        }
        @objc func post(_ timer: Timer) {
            guard !events.isEmpty else { timer.invalidate(); return }
            NSApp.postEvent(next(), atStart: false)
        }
    }

    /// How far a drag scrolled while the button was still down, and what it
    /// selected once released.
    private struct Drag: CustomStringConvertible {
        var scrolled: CGFloat = 0
        var finalScroll: CGFloat = 0
        var selection = NSRange(location: 0, length: 0)
        /// Whether the selection ends at the text under the pointer.
        var reachesPointer = false
        var releasedAfterDrag = false
        var receivedWheels = 0
        var resizeDrags = 0
        var wheelsDuringPress = 0
        var description: String {
            "scrolled \(scrolled) before release, \(finalScroll) after, selection \(selection), at the pointer \(reachesPointer), resize drags \(resizeDrags), wheels \(wheelsDuringPress), wheels returned to the loop \(receivedWheels)"
        }
    }

    private static let textPress = NSPoint(x: 10, y: 200)
    private static let sliderPress = NSPoint(x: 300, y: 280)
    private static let resizePress = NSPoint(x: 200, y: 10)

    static func run(_ suite: TestSuite) {
        MainActor.assumeIsolated {
            _ = NSApplication.shared
            let previousPolicy = NSApp.activationPolicy()
            NSApp.setActivationPolicy(.prohibited)
            defer { NSApp.setActivationPolicy(previousPolicy) }
            // The presses below are only events; no real button is down.
            let realButtons = DragSelectionWheel.pressedMouseButtons
            DragSelectionWheel.pressedMouseButtons = { 1 }
            defer { DragSelectionWheel.pressedMouseButtons = realButtons }
            let stock = drag(from: textPress, routesWheel: false, wheels: 0)
            suite.expect(stock.selection.length > 0 && stock.scrolled == 0 && stock.finalScroll == 0,
                         "a native text drag without wheel input selects text without scrolling (\(stock))")
            let plain = drag(from: textPress, routesWheel: true, wheels: 0)
            suite.expect(plain.selection == stock.selection && plain.scrolled == 0 && plain.finalScroll == 0,
                         "routing preserves the native selection without wheel input (native \(stock), routed \(plain))")
            let routed = drag(from: textPress, routesWheel: true)
            suite.expect(routed.scrolled > 0 && routed.selection.length > plain.selection.length,
                         "the wheel scrolls the text while it is being selected, and the selection follows (\(routed))")
            let smooth = drag(from: textPress, routesWheel: true, points: -40)
            suite.expect(smooth.scrolled > 0 && smooth.reachesPointer,
                         "a wheel that reports its distance in points scrolls it too, and the selection keeps up with the pointer (\(smooth))")
            let dragEvents: NSEvent.EventTypeMask = [.leftMouseDragged, .leftMouseUp]
            let synchronous = drag(from: textPress, routesWheel: true, trackingMask: dragEvents)
            suite.expect(synchronous.releasedAfterDrag && synchronous.wheelsDuringPress == 3 && synchronous.scrolled > 0,
                         "a synchronous text drag receives all three wheels before release (\(synchronous))")
            let unrouted = drag(from: textPress, routesWheel: false, trackingMask: dragEvents)
            suite.expect(unrouted.releasedAfterDrag && unrouted.wheelsDuringPress == 0 && unrouted.scrolled == 0,
                         "the same synchronous drag defers all wheels without routing (\(unrouted))")
            let wheelAware = drag(from: textPress, routesWheel: true, trackingMask: dragEvents.union(.scrollWheel))
            suite.expect(wheelAware.releasedAfterDrag && wheelAware.receivedWheels == 3
                            && wheelAware.wheelsDuringPress == 3 && wheelAware.scrolled > 0,
                         "a loop that requests the wheel receives and dispatches each event once (\(wheelAware))")
            let resize = drag(from: resizePress, routesWheel: true)
            suite.expect(resize.resizeDrags > 0 && resize.wheelsDuringPress == 0 && resize.scrolled == 0,
                         "a resize drag keeps the wheel waiting for the release (\(resize))")
            pressRequests(suite)
            heldPresses(suite)
            heldSwipes(suite)
            passThrough(suite)
        }
    }

    /// What a tracking loop inside a press may receive. AppKit's own slider
    /// does not track posted drags, so its press is checked at the request.
    @MainActor private static func pressRequests(_ suite: TestSuite) {
        let (window, _, _) = makeWindow(routesWheel: true)
        defer { window.close() }
        for (press, widens, label) in [(textPress, true, "text"), (sliderPress, false, "a slider"),
                                       (resizePress, false, "a resize border")] {
            guard let down = NSEvent.mouseEvent(with: .leftMouseDown, location: press, modifierFlags: [],
                                                timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                eventNumber: 0, clickCount: 1, pressure: 1) else {
                suite.expect(false, "created a press on \(label)")
                continue
            }
            var asked: NSEvent.EventTypeMask = []
            DragSelectionWheel.sendEvent(down, in: window) {
                _ = DragSelectionWheel.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], dequeue: true,
                                                 in: window, next: { asked = $0; return nil }, scroll: { _ in })
            }
            suite.expect(asked.contains(.scrollWheel) == widens,
                         "a press on \(label) \(widens ? "takes" : "leaves") the wheel during its drag")
            if widens { checkDragEvents(suite, down: down, in: window) }
        }
    }

    /// A text view can update its selection on mouse-up even if a drag was
    /// lost. Check both AppKit delivery paths independently of the final range.
    @MainActor private static func checkDragEvents(_ suite: TestSuite, down: NSEvent, in window: Panel) {
        let types: [NSEvent.EventType] = [.leftMouseDragged, .leftMouseUp]
        let events = types.enumerated().compactMap { index, type in
            NSEvent.mouseEvent(with: type, location: NSPoint(x: 150, y: 150), modifierFlags: [],
                               timestamp: Double(index + 1), windowNumber: window.windowNumber, context: nil,
                               eventNumber: index + 1, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)
        }
        var dispatched: [NSEvent.EventType] = []
        for event in [down] + events {
            DragSelectionWheel.sendEvent(event, in: window) { dispatched.append(event.type) }
        }
        suite.expect(dispatched == [.leftMouseDown, .leftMouseDragged, .leftMouseUp],
                     "asynchronous tracking delivers each event once in order")

        var pending = events[...]
        var scrolls = 0
        DragSelectionWheel.sendEvent(down, in: window) {
            for event in events {
                let received = DragSelectionWheel.nextEvent(
                    matching: [.leftMouseDragged, .leftMouseUp], dequeue: true, in: window,
                    next: { _ in pending.popFirst() }, scroll: { _ in scrolls += 1 })
                suite.expect(received === event, "synchronous tracking preserves the original event in order")
            }
        }
        suite.expect(events.count == 2 && pending.isEmpty && scrolls == 0,
                     "the tracking loop finishes the drag without dispatching a scroll")
    }

    /// macOS 27.0 returns from the mouse-down at once, and its window then drops
    /// the wheel until the release. A dispatch that only counts stands in for
    /// that window, so these checks do not depend on the system running them.
    @MainActor private static func heldPresses(_ suite: TestSuite) {
        for (press, delivers, label) in [(textPress, true, "text"), (sliderPress, false, "a slider"),
                                         (resizePress, false, "a resize border")] {
            let (window, scroll, _) = makeWindow(routesWheel: true, trackingMask: [])
            defer { window.close() }
            func mouse(_ type: NSEvent.EventType) -> NSEvent? {
                NSEvent.mouseEvent(with: type, location: press, modifierFlags: [], timestamp: 0,
                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                   clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)
            }
            guard let text = scroll.documentView as? SynchronousTextView, let down = mouse(.leftMouseDown),
                  let up = mouse(.leftMouseUp), let notch = wheel(over: NSPoint(x: 150, y: 150)) else {
                suite.expect(false, "created a held press on \(label)")
                continue
            }
            /// Where a wheel goes: to the text itself or to the window's own dispatch.
            func turnWheel() -> (text: Int, window: Int) {
                let before = text.dispatchedWheels
                var left = 0
                DragSelectionWheel.sendEvent(notch, in: window) { left += 1 }
                return (text.dispatchedWheels - before, left)
            }
            suite.expect(turnWheel() == (0, 1), "the window dispatches the wheel before a press on \(label)")
            DragSelectionWheel.sendEvent(down, in: window) {}
            suite.expect(turnWheel() == (delivers ? (1, 0) : (0, 1)),
                         "a held press on \(label) \(delivers ? "hands the wheel to the text" : "leaves the wheel to the window")")
            DragSelectionWheel.sendEvent(up, in: window) {}
            suite.expect(turnWheel() == (0, 1), "the window dispatches the wheel after a press on \(label) is released")
            DragSelectionWheel.sendEvent(down, in: window) {
                _ = DragSelectionWheel.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], dequeue: true,
                                                 in: window, next: { _ in up }, scroll: { _ in })
            }
            suite.expect(turnWheel() == (0, 1),
                         "the window dispatches the wheel after a loop takes the release of a press on \(label)")
        }
    }

    /// A scroll view that handles a swipe cancels the held press on macOS 27.0,
    /// so the text must move without the view ever receiving the event.
    @MainActor private static func heldSwipes(_ suite: TestSuite) {
        let (window, scroll, _) = makeWindow(routesWheel: true, trackingMask: [])
        defer { window.close() }
        guard let text = scroll.documentView as? SynchronousTextView,
              let down = NSEvent.mouseEvent(with: .leftMouseDown, location: textPress, modifierFlags: [], timestamp: 0,
                                            windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                            clickCount: 1, pressure: 1) else {
            suite.expect(false, "created a held press for a swipe")
            return
        }
        fill(text, in: window)
        let clip = scroll.contentView
        let bottom = text.frame.height - clip.bounds.height
        DragSelectionWheel.sendEvent(down, in: window) {}
        var left = 0
        // A finger reports phases; a smooth wheel sends the same points without them.
        for (points, phase, expected) in [(-40, 1, 40), (-25, 2, 65), (-10, 0, 75), (30, 0, 45), (90, 2, 0),
                                          (-90_000, 2, bottom)] as [(Int32, Int64, CGFloat)] {
            guard let swipe = wheel(over: NSPoint(x: 150, y: 150), points: points, phase: phase) else {
                suite.expect(false, "created a swipe of \(points) points")
                continue
            }
            DragSelectionWheel.sendEvent(swipe, in: window) { left += 1 }
            suite.expect(abs(clip.bounds.origin.y - expected) < 1 && text.dispatchedWheels == 0 && left == 0,
                         "a swipe of \(points) points in phase \(phase) moves the held text to \(expected), not through the view (\(clip.bounds.origin.y), \(text.dispatchedWheels) to the view, \(left) to the window)")
        }
        DragSelectionWheel.pressedMouseButtons = { 0 }
        defer { DragSelectionWheel.pressedMouseButtons = { 1 } }
        let settled = (clip.bounds.origin.y, text.dispatchedWheels)
        for points in [nil, 40] as [Int32?] {
            guard let turn = wheel(over: NSPoint(x: 150, y: 150), points: points) else {
                suite.expect(false, "created a wheel event after a lost release")
                continue
            }
            left = 0
            DragSelectionWheel.sendEvent(turn, in: window) { left += 1 }
            suite.expect(left == 1 && (clip.bounds.origin.y, text.dispatchedWheels) == settled,
                         "once the button is up the window dispatches the wheel, even if dropped text took the release")
        }
    }

    /// Requests that are not a text selection loop's are left exactly as asked.
    @MainActor private static func passThrough(_ suite: TestSuite) {
        let window = NSWindow()
        for (mask, dequeue) in [(NSEvent.EventTypeMask.any, true),
                                ([.leftMouseUp, .leftMouseDragged], false),
                                ([.leftMouseUp, .leftMouseDragged], true),
                                ([.leftMouseDragged, .scrollWheel], true)] {
            var asked: [NSEvent.EventTypeMask] = []
            _ = DragSelectionWheel.nextEvent(matching: mask, dequeue: dequeue, in: window,
                                             next: { asked.append($0); return nil }, scroll: { _ in })
            suite.expect(asked == [mask], "a request for 0x\(String(mask.rawValue, radix: 16)) passes through unchanged")
        }
    }

    /// Text filling the panel, a slider along its top and a resize border
    /// along its bottom.
    @MainActor private static func makeWindow(routesWheel: Bool, trackingMask: NSEvent.EventTypeMask? = nil) -> (Panel, NSScrollView, ResizeHandle) {
        let window = Panel(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
                           styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.routesWheel = routesWheel
        // An event built without a window keeps its screen location, which
        // matches the window's own coordinates at the screen origin.
        window.setFrameOrigin(.zero)
        let scroll = NSTextView.scrollableTextView()
        scroll.frame = window.contentView?.bounds ?? .zero
        if let trackingMask {
            let textView = SynchronousTextView(frame: scroll.bounds)
            textView.trackingMask = trackingMask
            textView.isVerticallyResizable = true
            textView.textContainer?.widthTracksTextView = true
            scroll.documentView = textView
        }
        window.contentView?.addSubview(scroll)
        let slider = NSSlider(value: 0.75, minValue: 0, maxValue: 1, target: nil, action: nil)
        slider.frame = NSRect(x: 0, y: 260, width: 400, height: 40)
        window.contentView?.addSubview(slider)
        let resize = ResizeHandle(frame: NSRect(x: 0, y: 0, width: 400, height: 20))
        window.contentView?.addSubview(resize)
        return (window, scroll, resize)
    }

    /// Three hundred numbered lines, laid out and scrolled to the top.
    @MainActor private static func fill(_ textView: NSTextView, in window: NSWindow) {
        textView.string = (1...300).map { "line \($0)" }.joined(separator: "\n")
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        window.contentView?.layoutSubtreeIfNeeded()
        if let layout = textView.textLayoutManager {
            layout.ensureLayout(for: layout.documentRange)
        } else if let container = textView.textContainer {
            textView.layoutManager?.ensureLayout(for: container)
        }
        textView.scroll(.zero)
    }

    /// One wheel notch down over `point`, or a swipe of `points`. An event built
    /// without a window keeps its screen location, which is why the panel sits
    /// at the screen origin.
    @MainActor private static func wheel(over point: NSPoint, points: Int32? = nil, phase: Int64 = 0) -> NSEvent? {
        guard let event = CGEvent(scrollWheelEvent2Source: nil, units: points == nil ? .line : .pixel, wheelCount: 1,
                                  wheel1: points ?? -5, wheel2: 0, wheel3: 0) else { return nil }
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        event.location = CGPoint(x: point.x, y: (NSScreen.screens.first?.frame.height ?? 0) - point.y)
        return NSEvent(cgEvent: event)
    }

    /// Presses at `press`, drags to the text, turns the wheel over it
    /// `wheels` times and releases. A wheel turned by `points` is followed by
    /// another drag, which a selection that lost its press would miss.
    @MainActor private static func drag(from press: NSPoint, routesWheel: Bool, wheels: Int = 3, points: Int32? = nil,
                                        trackingMask: NSEvent.EventTypeMask? = nil) -> Drag {
        let (window, scroll, resize) = makeWindow(routesWheel: routesWheel, trackingMask: trackingMask)
        // Mouse events reach only an ordered-in window; a clear one is never seen.
        window.alphaValue = 0
        window.orderFrontRegardless()
        // A press on a panel that is not yet key only makes it key.
        window.makeKey()
        defer { window.close() }
        guard let textView = scroll.documentView as? NSTextView else { return Drag() }
        fill(textView, in: window)
        let top = scroll.contentView.bounds.origin.y

        let point = NSPoint(x: 150, y: 150)
        var eventNumber = 0
        func mouse(_ type: NSEvent.EventType, _ location: NSPoint) -> NSEvent? {
            eventNumber += 1
            return NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
                                      timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                      context: nil, eventNumber: eventNumber, clickCount: 1,
                                      pressure: type == .leftMouseUp ? 0 : 1)
        }
        var result = Drag()
        window.pointer = press
        guard let down = mouse(.leftMouseDown, press) else { return Drag() }
        let end = points == nil ? point : NSPoint(x: 150, y: 90)
        let events = [mouse(.leftMouseDragged, point)] + (0..<wheels).map { _ in wheel(over: point, points: points) }
            + (points == nil ? [] : [mouse(.leftMouseDragged, end)]) + [mouse(.leftMouseUp, end)]
        let feeder = Feeder(events: events.compactMap { $0 }) {
            result = Drag(scrolled: scroll.contentView.bounds.origin.y - top,
                          resizeDrags: resize.drags, wheelsDuringPress: window.wheelsDuringPress)
        }
        guard feeder.events.count == events.count else { return Drag() }
        let timer = Timer(timeInterval: 0.02, target: feeder, selector: #selector(Feeder.post(_:)),
                          userInfo: nil, repeats: true)
        RunLoop.current.add(timer, forMode: .common)
        defer { timer.invalidate() }
        window.sendEvent(down)
        // Synchronous controls return after mouse-up. Newer NSTextViews return on
        // mouse-down and handle the remaining gesture through normal event dispatch.
        if wheels == 0 && feeder.events.count == 2 {
            // Dispatch both no-wheel gestures without a timer gap where AppKit
            // can sample a different pointer position during autoscroll.
            timer.invalidate()
            NSApp.sendEvent(feeder.next())
            NSApp.sendEvent(feeder.next())
        } else if !feeder.events.isEmpty {
            let deadline = Date(timeIntervalSinceNow: 2)
            var released = false
            while let event = NSApp.nextEvent(matching: [.leftMouseDragged, .scrollWheel, .leftMouseUp],
                                              until: deadline, inMode: .default, dequeue: true) {
                if event.type == .scrollWheel && event.window == nil {
                    window.sendEvent(event)
                } else {
                    NSApp.sendEvent(event)
                }
                if event.type == .leftMouseUp && event.window === window {
                    released = true
                    break
                }
            }
            guard released else { return Drag() }
        }
        if let trackingView = textView as? SynchronousTextView {
            result.releasedAfterDrag = trackingView.releasedAfterDrag
            result.receivedWheels = trackingView.receivedWheels
        }
        result.selection = textView.selectedRange()
        let under = textView.characterIndexForInsertion(at: textView.convert(end, from: nil))
        result.reachesPointer = abs(NSMaxRange(result.selection) - under) <= 1
        result.finalScroll = scroll.contentView.bounds.origin.y - top
        // Drop whatever the loop left in the queue for the next check.
        while NSApp.nextEvent(matching: .any, until: nil, inMode: .default, dequeue: true) != nil {}
        return result
    }
}
