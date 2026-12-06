// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import QuartzCore
import SwiftUI

/// A native duration ruler, including mouse dragging on desktop.
struct NotchTimerRuler: NSViewRepresentable {
    @Binding var minutes: Int
    let label: String
    let locale: Locale

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NotchTimerRulerControl, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 300, height: proposal.height ?? NotchLayout.timerRulerHeight)
    }

    func makeNSView(context: Context) -> NotchTimerRulerControl {
        let control = NotchTimerRulerControl()
        control.focusRingType = .none
        control.minValue = 1
        control.maxValue = 180
        control.altIncrementValue = 1
        control.target = context.coordinator
        control.action = #selector(Coordinator.changed(_:))
        return control
    }

    func updateNSView(_ control: NotchTimerRulerControl, context: Context) {
        context.coordinator.parent = self
        control.durationLocale = locale
        control.synchronize(minutes: minutes)
        control.isEnabled = context.environment.isEnabled
        control.reduceMotion = context.environment.accessibilityReduceMotion
        control.increasedContrast = context.environment.colorSchemeContrast == .increased
        control.setAccessibilityLabel(label)
        control.setAccessibilityValueDescription(NotchTimerSupport.compactText(Double(minutes) * 60, locale: locale))
        control.needsDisplay = true
    }

    final class Coordinator: NSObject {
        var parent: NotchTimerRuler
        init(_ parent: NotchTimerRuler) { self.parent = parent }
        @objc func changed(_ sender: NSSlider) {
            guard parent.minutes != sender.integerValue else { return }
            parent.minutes = sender.integerValue
            NotchService.shared.provideHapticFeedback()
        }
    }
}

final class NotchTimerRulerControl: NSSlider {
    var increasedContrast = false
    var durationLocale = Locale.current
    var reduceMotion = false {
        didSet {
            if reduceMotion && !oldValue {
                clearFlick()
                settleImmediately()
            }
        }
    }
    override var isEnabled: Bool {
        didSet { if !isEnabled { resetPresentation() } }
    }
    private var drag: (x: CGFloat, value: Double)?
    private var didDrag = false
    private var showsKeyboardFocus = false
    private var visualPosition: Double?
    private var scrollEnd: DispatchWorkItem?
    private var flick = NotchTimerRulerFlick()
    private var coast: NotchTimerRulerFlick.Coast?
    private var ignoresLateMomentum = false
    private var easing: NotchSliderEasing?
    private var spring: NotchTimerRulerSpring?
    private var coasting = false
    private lazy var frameClock = NotchDecorativeClock { [weak self] time in
        self?.animate(at: time)
    }
    private var easingTimer: Timer?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { isEnabled }

    var position: Double { NotchTimerRulerScale.moving(drawingPosition, by: 0) }
    private var drawingPosition: Double { visualPosition ?? doubleValue }

    private var selectionX: CGFloat {
        bounds.minX + CGFloat(NotchTimerRulerScale.selectionX(position: position, width: Double(bounds.width)))
    }

    func tickX(_ minute: Int) -> CGFloat {
        selectionX + CGFloat(NotchTimerRulerScale.offset(of: minute, position: drawingPosition))
    }

    func synchronize(minutes: Int) {
        let bounded = NotchTimerRulerScale.minute(Double(minutes))
        guard integerValue != bounded else { return }
        integerValue = bounded
        resetPresentation()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { resetPresentation() }
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        window?.makeFirstResponder(self)
        showsKeyboardFocus = false
        needsDisplay = true
        stopEasing()
        scrollEnd?.cancel(); scrollEnd = nil
        clearFlick()
        drag = (convert(event.locationInWindow, from: nil).x, position)
        didDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard isEnabled, let previous = drag else { return }
        let x = convert(event.locationInWindow, from: nil).x
        let value = NotchTimerRulerScale.moving(previous.value, by: Double(x - previous.x))
        drag = (x, value)
        didDrag = true
        present(value)
    }

    override func mouseUp(with event: NSEvent) {
        guard isEnabled, drag != nil else { drag = nil; return }
        drag = nil
        if didDrag {
            settle()
        } else {
            let offset = convert(event.locationInWindow, from: nil).x - selectionX
            selectAndSettle(NotchTimerRulerScale.moving(drawingPosition, by: -Double(offset)))
        }
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
            ? event.scrollingDeltaX : event.scrollingDeltaY
        scroll(by: Double(delta), precise: event.hasPreciseScrollingDeltas,
               phase: event.phase, momentum: event.momentumPhase, timestamp: event.timestamp)
    }

    func scroll(by delta: Double, precise: Bool, phase: NSEvent.Phase, momentum: NSEvent.Phase,
                timestamp: TimeInterval = CACurrentMediaTime()) {
        guard isEnabled, drag == nil, !phase.contains(.mayBegin),
              delta != 0 || !phase.isEmpty || !momentum.isEmpty else { return }
        let nativeMomentum = !momentum.isEmpty
        if nativeMomentum && ignoresLateMomentum {
            if !momentum.intersection([.ended, .cancelled]).isEmpty { ignoresLateMomentum = false }
            return
        }
        scrollEnd?.cancel(); scrollEnd = nil
        guard precise || nativeMomentum else {
            selectAndSettle(NotchTimerRulerScale.moving(doubleValue, by: delta * NotchTimerRulerScale.spacing))
            return
        }

        if phase.contains(.began) {
            clearFlick()
        }
        stopEasing()
        if phase.contains(.cancelled) || momentum.contains(.cancelled) {
            clearFlick()
            settle()
            return
        }
        if !nativeMomentum {
            ignoresLateMomentum = false
            coast = nil
        }
        flick.record(points: delta, at: timestamp)
        let previous = drawingPosition
        present(reduceMotion ? NotchTimerRulerScale.moving(previous, by: delta)
                : NotchTimerRulerScale.stretching(previous, by: delta))

        if nativeMomentum {
            if (position - drawingPosition) * delta > 0 {
                // The edge owns the rest of this flick. Continuing to feed
                // outward momentum would hold the ruler at full stretch.
                let sampledSpeed = abs(flick.speed(at: timestamp))
                let speed = -copysign(max(sampledSpeed, abs(delta) * 60), delta)
                clearFlick()
                springBack(velocity: speed / NotchTimerRulerScale.spacing)
                ignoresLateMomentum = !momentum.contains(.ended)
                return
            }
            if coast?.reverses(by: drawingPosition - previous) == true { coast = nil }
            if momentum.contains(.ended) { finishScroll(at: timestamp) }
            else { scheduleScrollEnd(after: coast == nil ? 0.18 : 0.10, timestamp: timestamp) }
        } else if phase.contains(.ended) || phase.isEmpty {
            coast = flick.coast(from: drawingPosition, at: timestamp)
            // The system gets the first part of the glide. If it is missing
            // or incomplete, finish only the distance still left.
            scheduleScrollEnd(after: phase.contains(.ended) ? 0.04 : 0.08, timestamp: timestamp)
        }
    }

    private func scheduleScrollEnd(after delay: TimeInterval, timestamp: TimeInterval) {
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.finishScroll(at: timestamp)
            // Once the local glide owns the tail, a late native event cannot
            // add a second copy of that movement.
            self.ignoresLateMomentum = self.coasting || self.spring != nil
        }
        scrollEnd = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func finishScroll(at timestamp: TimeInterval) {
        let landing = coast?.remainingLanding(from: drawingPosition)
        let velocity = -flick.speed(at: timestamp) / NotchTimerRulerScale.spacing
        clearFlick()
        if drawingPosition != position { springBack(velocity: velocity) }
        else { settle(coastTo: landing) }
    }

    private func clearFlick() {
        flick = NotchTimerRulerFlick()
        coast = nil
        ignoresLateMomentum = false
    }

    private func present(_ value: Double) {
        drawPosition(value)
        select(value)
    }

    private func drawPosition(_ value: Double?) {
        let previous = drawingPosition
        visualPosition = value
        if drawingPosition != previous { needsDisplay = true }
    }

    private func settle(from startPosition: Double? = nil, coastTo target: Double? = nil) {
        scrollEnd?.cancel(); scrollEnd = nil
        let from = startPosition ?? drawingPosition
        let destination = target ?? doubleValue
        guard !reduceMotion, isEnabled, window != nil, from != destination else {
            settleImmediately()
            return
        }
        drawPosition(from)
        if drawingPosition != position, destination == position {
            springBack(velocity: 0)
            return
        }
        spring = nil
        coasting = target != nil
        let interval = coasting ? 0.27 + min(0.17, abs(destination - from) * 0.025)
            : NotchSliderEasing.duration
        easing = NotchSliderEasing(from: from, to: destination, start: CACurrentMediaTime(), interval: interval)
        startFrameUpdates()
    }

    private func springBack(velocity: Double, at time: TimeInterval = CACurrentMediaTime()) {
        scrollEnd?.cancel(); scrollEnd = nil
        guard !reduceMotion, isEnabled, window != nil else {
            settleImmediately()
            return
        }
        easing = nil
        coasting = false
        let resistance = max(0, 1 - abs(drawingPosition - position) / NotchTimerRulerScale.stretchLimit)
        spring = NotchTimerRulerSpring(from: drawingPosition, velocity: velocity * resistance,
                                      start: time)
        startFrameUpdates()
    }

    private func startFrameUpdates() {
        guard !frameClock.isRunning, easingTimer == nil else { return }
        if let window, window.isVisible {
            let rate = Float(window.screen?.maximumFramesPerSecond ?? 60)
            frameClock.start(in: self, maximumRate: rate > 0 ? rate : 60)
            return
        }
        // An attached view can finish offscreen, where a display link has
        // no display frames to drive it.
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            self.animate(at: CACurrentMediaTime())
        }
        RunLoop.main.add(timer, forMode: .common)
        easingTimer = timer
    }

    private func animate(at time: TimeInterval) {
        if let spring {
            let step = spring.value(at: time)
            if step.done { settleImmediately() }
            else { drawPosition(step.value) }
            return
        }
        guard let easing else { stopEasing(); return }
        let step = easing.value(at: time)
        if coasting {
            if step.value != NotchTimerRulerScale.moving(step.value, by: 0) {
                let advance = (drawingPosition - step.value) * NotchTimerRulerScale.spacing
                present(NotchTimerRulerScale.stretching(drawingPosition, by: advance))
                let earlier = easing.value(at: time - 1.0 / 120).value
                springBack(velocity: (step.value - earlier) * 120, at: time)
                return
            }
            present(step.value)
        } else {
            drawPosition(step.value)
        }
        if step.done { settleImmediately() }
    }

    private func stopEasing() {
        frameClock.stop()
        easingTimer?.invalidate()
        easingTimer = nil
        easing = nil
        spring = nil
        coasting = false
    }

    private func settleImmediately() {
        scrollEnd?.cancel(); scrollEnd = nil
        stopEasing()
        drawPosition(nil)
    }

    private func resetPresentation() {
        clearFlick()
        drag = nil
        settleImmediately()
    }

    override func keyDown(with event: NSEvent) {
        guard isEnabled, event.modifierFlags.intersection([.command, .control]).isEmpty else {
            super.keyDown(with: event); return
        }
        showsKeyboardFocus = true
        needsDisplay = true
        switch event.keyCode {
        case 123, 125: selectAndSettle(doubleValue - 1)
        case 124, 126: selectAndSettle(doubleValue + 1)
        case 115: selectAndSettle(minValue)
        case 119: selectAndSettle(maxValue)
        default:
            settleImmediately()
            super.keyDown(with: event)
        }
    }

    override func setAccessibilityValue(_ value: Any?) {
        guard let number = value as? NSNumber, number.doubleValue.isFinite else { return }
        selectAndSettle(number.doubleValue)
    }

    override func accessibilityPerformIncrement() -> Bool {
        guard isEnabled else { return false }
        selectAndSettle(doubleValue + 1)
        return true
    }

    override func accessibilityPerformDecrement() -> Bool {
        guard isEnabled else { return false }
        selectAndSettle(doubleValue - 1)
        return true
    }

    private func selectAndSettle(_ value: Double) {
        let from = drawingPosition
        clearFlick()
        select(value)
        if !coasting, easing?.to == doubleValue { return }
        settle(from: from)
    }

    private func select(_ value: Double) {
        guard isEnabled else { return }
        let minute = NotchTimerRulerScale.minute(value)
        guard integerValue != minute else { return }
        integerValue = minute
        setAccessibilityValueDescription(NotchTimerSupport.compactText(Double(minute) * 60, locale: durationLocale))
        needsDisplay = true
        sendAction(action, to: target)
    }

    override func draw(_ dirtyRect: NSRect) {
        let edgeFade = max(1, bounds.width * 0.12)
        // Drawn for the full ruler height; a shorter island compresses the
        // ticks and pointer below the labels instead of cutting them off.
        let scale = bounds.height / NotchLayout.timerRulerHeight
        let position = self.position
        let selectionX = self.selectionX
        let firstTickX = tickX(1)
        let spacing = CGFloat(NotchTimerRulerScale.spacing)
        for minute in 1...180 {
            let x = firstTickX + CGFloat(minute - 1) * spacing
            guard x >= bounds.minX - 16, x <= bounds.maxX + 16 else { continue }
            let edgeAlpha = min(1, max(0, min(x - bounds.minX, bounds.maxX - x) / edgeFade))
            let distance = position - Double(minute)
            let fade = max(edgeAlpha, 1 - abs(distance))
            let dimmed = increasedContrast ? 0.65 : 0.35
            let fill = min(1, max(0, 1 + distance))
            let strength = dimmed + (1 - dimmed) * fill * fill * (3 - 2 * fill)
            let color = NSColor.systemOrange.withAlphaComponent(fade * strength * (isEnabled ? 1 : 0.4))
            let labelled = minute.isMultiple(of: 5) || minute == 1
            let top = (labelled ? 26.0 : 30.0) * scale
            let height = 64 * scale - top
            let radius = min(2, height / 2)
            color.setFill()
            NSBezierPath(roundedRect: NSRect(x: x - 2, y: top, width: 4, height: height),
                         xRadius: radius, yRadius: radius).fill()
            if labelled {
                let title = NSAttributedString(string: NotchTimerRulerScale.label(for: minute), attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 14, weight: .medium), .foregroundColor: color
                ])
                title.draw(at: NSPoint(x: x - title.size().width / 2, y: 0))
            }
        }
        if let context = NSGraphicsContext.current?.cgContext {
            let corner = min(1.6, 1.6 * scale)
            let left = CGPoint(x: selectionX - 6, y: 80 * scale)
            let tip = CGPoint(x: selectionX, y: 70 * scale)
            let right = CGPoint(x: selectionX + 6, y: 80 * scale)
            let pointer = CGMutablePath()
            pointer.move(to: CGPoint(x: selectionX, y: left.y))
            pointer.addArc(tangent1End: left, tangent2End: tip, radius: corner)
            pointer.addArc(tangent1End: tip, tangent2End: right, radius: corner)
            pointer.addArc(tangent1End: right, tangent2End: left, radius: corner)
            pointer.closeSubpath()
            NSColor.systemOrange.withAlphaComponent(isEnabled ? 1 : 0.4).setFill()
            context.addPath(pointer)
            context.fillPath()
        }
        if window?.firstResponder === self, showsKeyboardFocus {
            NSColor.systemOrange.setStroke()
            let focus = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 7, yRadius: 7)
            focus.lineWidth = 1
            focus.stroke()
        }
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        showsKeyboardFocus = accepted
        needsDisplay = true
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        needsDisplay = true
        return accepted
    }
}
