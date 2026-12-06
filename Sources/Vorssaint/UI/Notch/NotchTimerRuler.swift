// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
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
    private var drag: (x: CGFloat, value: Double)?
    private var didDrag = false
    private var showsKeyboardFocus = false
    private var visualPosition: Double?
    private var scrollEnd: DispatchWorkItem?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { isEnabled }

    var position: Double { visualPosition ?? doubleValue }

    private var selectionX: CGFloat {
        bounds.minX + CGFloat(NotchTimerRulerScale.selectionX(position: position, width: Double(bounds.width)))
    }

    func tickX(_ minute: Int) -> CGFloat {
        selectionX + CGFloat(NotchTimerRulerScale.offset(of: minute, position: position))
    }

    func synchronize(minutes: Int) {
        let bounded = NotchTimerRulerScale.minute(Double(minutes))
        guard integerValue != bounded else { return }
        integerValue = bounded
        drag = nil
        settle()
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        window?.makeFirstResponder(self)
        showsKeyboardFocus = false
        needsDisplay = true
        drag = (convert(event.locationInWindow, from: nil).x, position)
        scrollEnd?.cancel(); scrollEnd = nil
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
        if !didDrag {
            let offset = convert(event.locationInWindow, from: nil).x - selectionX
            select(NotchTimerRulerScale.moving(position, by: -Double(offset)))
        }
        drag = nil
        settle()
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
            ? event.scrollingDeltaX : event.scrollingDeltaY
        scroll(by: Double(delta), precise: event.hasPreciseScrollingDeltas,
               phase: event.phase, momentum: event.momentumPhase)
    }

    func scroll(by delta: Double, precise: Bool, phase: NSEvent.Phase, momentum: NSEvent.Phase) {
        guard isEnabled, drag == nil, !phase.contains(.mayBegin) else { return }
        if phase.contains(.began) { settle() }
        scrollEnd?.cancel(); scrollEnd = nil
        guard precise else {
            settle()
            select(NotchTimerRulerScale.moving(doubleValue, by: delta * NotchTimerRulerScale.spacing))
            return
        }

        if phase.contains(.cancelled) || momentum.contains(.cancelled) {
            settle()
            return
        }
        present(NotchTimerRulerScale.moving(position, by: delta))
        if momentum.contains(.ended) {
            settle()
        } else if phase.contains(.ended) || (phase.isEmpty && momentum.isEmpty) {
            // Finger lift precedes the first momentum event. Keep the fraction
            // during that handoff; only a scroll without momentum settles here.
            let work = DispatchWorkItem { [weak self] in self?.settle() }
            scrollEnd = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: work)
        }
    }

    private func present(_ value: Double) {
        if position != value { needsDisplay = true }
        visualPosition = value
        select(value)
    }

    private func settle() {
        scrollEnd?.cancel(); scrollEnd = nil
        if position != doubleValue { needsDisplay = true }
        visualPosition = nil
    }

    override func keyDown(with event: NSEvent) {
        guard isEnabled, event.modifierFlags.intersection([.command, .control]).isEmpty else {
            super.keyDown(with: event); return
        }
        settle()
        showsKeyboardFocus = true
        needsDisplay = true
        switch event.keyCode {
        case 123, 125: select(doubleValue - 1)
        case 124, 126: select(doubleValue + 1)
        case 115: select(minValue)
        case 119: select(maxValue)
        default: super.keyDown(with: event)
        }
    }

    override func setAccessibilityValue(_ value: Any?) {
        guard let number = value as? NSNumber, number.doubleValue.isFinite else { return }
        settle()
        select(number.doubleValue)
    }

    override func accessibilityPerformIncrement() -> Bool {
        guard isEnabled else { return false }
        settle()
        select(doubleValue + 1)
        return true
    }

    override func accessibilityPerformDecrement() -> Bool {
        guard isEnabled else { return false }
        settle()
        select(doubleValue - 1)
        return true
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
        let selectionX = self.selectionX
        let firstTickX = tickX(1)
        let spacing = CGFloat(NotchTimerRulerScale.spacing)
        for minute in 1...180 {
            let x = firstTickX + CGFloat(minute - 1) * spacing
            guard x >= bounds.minX - 16, x <= bounds.maxX + 16 else { continue }
            let fade = minute == integerValue ? 1 : min(1, max(0, min(x - bounds.minX, bounds.maxX - x) / edgeFade))
            let strength = minute <= integerValue ? 1.0 : increasedContrast ? 0.65 : 0.35
            let color = NSColor.systemOrange.withAlphaComponent(fade * strength * (isEnabled ? 1 : 0.4))
            color.setFill()
            NSBezierPath(roundedRect: NSRect(x: x - 2, y: 26 * scale, width: 4, height: 38 * scale), xRadius: 2, yRadius: 2).fill()
            if minute.isMultiple(of: 5) || minute == 1 {
                let title = NSAttributedString(string: NotchTimerRulerScale.label(for: minute), attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 14, weight: .medium), .foregroundColor: color
                ])
                title.draw(at: NSPoint(x: x - title.size().width / 2, y: 0))
            }
        }
        let pointer = NSBezierPath()
        pointer.move(to: NSPoint(x: selectionX, y: 70 * scale))
        pointer.line(to: NSPoint(x: selectionX + 6, y: 80 * scale))
        pointer.line(to: NSPoint(x: selectionX - 6, y: 80 * scale))
        pointer.close()
        NSColor.systemOrange.withAlphaComponent(isEnabled ? 1 : 0.4).setFill()
        pointer.fill()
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
