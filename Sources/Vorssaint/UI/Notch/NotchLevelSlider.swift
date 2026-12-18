// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// AppKit owns tracking, keyboard input and accessibility; the cell only
/// draws the larger filled track used by the notch's level controls. The same
/// control carries the playback position, so every bar in the panel matches.
/// A vertical one is a fader filling from the bottom; the orientation is set
/// outright because AppKit fixes it from the frame it first sees, which under
/// SwiftUI is empty.
struct NotchLevelSlider: NSViewRepresentable {
    @Binding var value: Double
    let label: String
    var range: ClosedRange<Double> = 0...1
    var tint: Color = .white
    var vertical = false
    /// A slimmer drawing can retain the native control's full hit area.
    var trackThickness: CGFloat?
    /// A value worth a tick on the track, such as unity on a fader that boosts.
    var marker: Double?
    var valueLabel: String?
    /// A level moved from outside, by a key, eases to its new place; the
    /// playback position and a drag follow at once.
    var easesChanges = false
    /// A scroll over the bar moves the level. A swipe is one edit, so the
    /// playback position seeks once, when the fingers lift.
    var scrollable = true
    var onEditingChanged: ((Bool) -> Void)?
    /// A scroll came to rest on `marker`.
    var onSnap: (() -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSSlider, context: Context) -> CGSize? {
        vertical ? CGSize(width: proposal.width ?? 28, height: proposal.height ?? 180)
            : CGSize(width: proposal.width ?? 180, height: proposal.height ?? 28)
    }

    func makeNSView(context: Context) -> NSSlider {
        let slider = NotchLevelControl()
        let cell = NotchLevelCell()
        slider.trackingChanged = { [weak coordinator = context.coordinator] editing in
            coordinator?.trackingChanged(editing)
        }
        cell.trackingChanged = { [weak coordinator = context.coordinator] editing in
            coordinator?.trackingChanged(editing)
        }
        slider.snapped = { [weak coordinator = context.coordinator] in coordinator?.parent.onSnap?() }
        slider.settled = { [weak coordinator = context.coordinator] in coordinator?.syncLevel() }
        slider.cell = cell
        slider.isVertical = vertical
        slider.minValue = 0
        slider.maxValue = 1
        slider.isContinuous = true
        slider.altIncrementValue = 0.01
        slider.target = context.coordinator
        slider.action = #selector(Coordinator.changed(_:))
        slider.setAccessibilityLabel(label)
        context.coordinator.slider = slider
        return slider
    }

    static func dismantleNSView(_ slider: NSSlider, coordinator: Coordinator) {
        (slider as? NotchLevelControl)?.cancelScroll()
        coordinator.stopEasing()
        coordinator.stopFillFade()
    }

    func updateNSView(_ slider: NSSlider, context: Context) {
        context.coordinator.parent = self
        let lower = range.lowerBound
        let upper = max(lower, range.upperBound)
        if slider.minValue != lower { slider.minValue = lower }
        if slider.maxValue != upper { slider.maxValue = upper }
        if slider.isVertical != vertical { slider.isVertical = vertical }
        (slider as? NotchLevelControl)?.scrollable = scrollable
        (slider as? NotchLevelControl)?.reducesMotion = context.environment.accessibilityReduceMotion
        (slider.cell as? NotchLevelCell)?.leavesHoverRoom = scrollable
        context.coordinator.setFill(NSColor(tint),
                                    animated: slider.window?.occlusionState.contains(.visible) == true
                                        && !context.environment.accessibilityReduceMotion)
        (slider.cell as? NotchLevelCell)?.marker = marker
        (slider.cell as? NotchLevelCell)?.trackThickness = trackThickness
        let bounded = value.isFinite ? min(upper, max(lower, value)) : lower
        // A drag owns the bar until it lets go. A level moving meanwhile, as
        // a playing song's position does each frame, would pull the bar back
        // and forth under the pointer.
        if slider.doubleValue != bounded, (slider as? NotchLevelControl)?.isGliding != true,
           (slider.cell as? NotchLevelCell)?.isTracking != true {
            let cell = slider.cell as? NotchLevelCell
            let drawn = cell?.drawnValue ?? slider.doubleValue
            slider.doubleValue = bounded
            // A slider not yet on screen starts at its level rather than
            // filling up from empty each time the page opens.
            if NotchSliderEasing.eases(enabled: easesChanges,
                                       onScreen: slider.window?.occlusionState.contains(.visible) == true,
                                       reduceMotion: context.environment.accessibilityReduceMotion,
                                       tracking: cell?.isTracking != false) {
                context.coordinator.ease(from: drawn, to: bounded)
            } else {
                context.coordinator.stopEasing()
            }
        }
        slider.isEnabled = context.environment.isEnabled
        if !scrollable || !slider.isEnabled { (slider as? NotchLevelControl)?.cancelScroll() }
        (slider as? NotchLevelControl)?.refreshHover()
        let span = upper - lower
        slider.setAccessibilityValueDescription(
            valueLabel ?? "\(Int((span > 0 ? (bounded - lower) / span * 100 : 0).rounded()))%")
        slider.setAccessibilityLabel(label)
    }

    final class Coordinator: NSObject {
        var parent: NotchLevelSlider
        weak var slider: NSSlider?
        private var editing = NotchSliderEditing()
        private var easing: NotchSliderEasing?
        private var timer: Timer?
        private var lastTracked: Double?
        private var fillFade: (from: NSColor, to: NSColor, start: Double)?
        private var fillTimer: Timer?
        init(_ parent: NotchLevelSlider) { self.parent = parent }

        /// A new tint, such as a fader's orange in boost, fades in over the
        /// same short time a level eases, rather than flipping at once.
        func setFill(_ color: NSColor, animated: Bool) {
            guard let slider, let cell = slider.cell as? NotchLevelCell,
                  !Self.same(color, fillFade?.to ?? cell.fill) else { return }
            guard animated else {
                stopFillFade()
                cell.fill = color
                slider.needsDisplay = true
                return
            }
            fillFade = (cell.fill, color, CACurrentMediaTime())
            guard fillTimer == nil else { return }
            let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.fillTick() }
            RunLoop.main.add(timer, forMode: .common)
            fillTimer = timer
        }

        func stopFillFade() {
            fillTimer?.invalidate()
            fillTimer = nil
            if let to = fillFade?.to { (slider?.cell as? NotchLevelCell)?.fill = to }
            fillFade = nil
        }

        private func fillTick() {
            guard let fade = fillFade, let slider, let cell = slider.cell as? NotchLevelCell else { return stopFillFade() }
            let step = NotchSliderEasing(from: 0, to: 1, start: fade.start).value(at: CACurrentMediaTime())
            cell.fill = step.done ? fade.to : fade.from.blended(withFraction: step.value, of: fade.to) ?? fade.to
            slider.needsDisplay = true
            if step.done { stopFillFade() }
        }

        private static func same(_ first: NSColor, _ second: NSColor) -> Bool {
            guard let first = first.usingColorSpace(.sRGB), let second = second.usingColorSpace(.sRGB) else {
                return first == second
            }
            return [first.redComponent - second.redComponent, first.greenComponent - second.greenComponent,
                    first.blueComponent - second.blueComponent, first.alphaComponent - second.alphaComponent]
                .allSatisfy { abs($0) < 0.001 }
        }
        func trackingChanged(_ value: Bool) {
            if value {
                stopEasing()
                lastTracked = nil
            }
            editing.trackingChanged(value, onEditingChanged: parent.onEditingChanged)
        }

        /// Takes up a level that changed while a scroll held it off.
        func syncLevel() {
            guard let slider, parent.value.isFinite else { return }
            let bounded = min(slider.maxValue, max(slider.minValue, parent.value))
            if slider.doubleValue != bounded { slider.doubleValue = bounded }
        }

        func ease(from: Double, to: Double) {
            easing = NotchSliderEasing(from: from, to: to, start: CACurrentMediaTime())
            (slider?.cell as? NotchLevelCell)?.drawnValue = from
            guard timer == nil else { return }
            let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }

        func stopEasing() {
            timer?.invalidate()
            timer = nil
            easing = nil
            guard let slider, let cell = slider.cell as? NotchLevelCell, cell.drawnValue != nil else { return }
            cell.drawnValue = nil
            slider.needsDisplay = true
        }

        private func tick() {
            guard let easing, let slider, let cell = slider.cell as? NotchLevelCell else { return stopEasing() }
            let step = easing.value(at: CACurrentMediaTime())
            guard !step.done else { return stopEasing() }
            cell.drawnValue = step.value
            slider.needsDisplay = true
        }
        /// A drag that reaches the marker clicks, once.
        private func clickAtMarker(_ slider: NSSlider) {
            guard let cell = slider.cell as? NotchLevelCell, cell.isTracking, let marker = parent.marker,
                  // An action can come with no new pointer position.
                  slider.doubleValue != lastTracked else { return }
            if NotchSliderPause.arrived(from: lastTracked, to: slider.doubleValue, stop: marker) { parent.onSnap?() }
            lastTracked = slider.doubleValue
        }

        @objc func changed(_ sender: NSSlider) {
            stopEasing()
            clickAtMarker(sender)
            editing.valueChanged({ parent.value = sender.doubleValue }, onEditingChanged: parent.onEditingChanged)
        }
    }
}

/// A press begun elsewhere, on the island, on another bar or in another app,
/// keeps the pointer's events away from a bar it is dragged onto, and the bar
/// hears nothing on release either until the pointer moves again. So the
/// drags and releases themselves, in the app and outside it, settle every
/// bar's hover. One pair of monitors serves all the bars on screen.
@MainActor private enum NotchLevelHoverWatch {
    private static let controls = NSHashTable<NotchLevelControl>.weakObjects()
    private static var monitors: [Any] = []
    private static let events: NSEvent.EventTypeMask = [.leftMouseDragged, .leftMouseUp,
                                                        .rightMouseDragged, .rightMouseUp,
                                                        .otherMouseDragged, .otherMouseUp]

    /// Whether the monitors are installed, for the bars' contracts.
    static var isWatching: Bool { !monitors.isEmpty }

    static func watches(_ control: NotchLevelControl) -> Bool { controls.contains(control) }

    static func add(_ control: NotchLevelControl) {
        controls.add(control)
        guard monitors.isEmpty else { return }
        if let local = NSEvent.addLocalMonitorForEvents(matching: events, handler: { event in
            refresh()
            return event
        }) { monitors.append(local) }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { _ in
            MainActor.assumeIsolated { refresh() }
        }) { monitors.append(global) }
    }

    static func remove(_ control: NotchLevelControl) {
        controls.remove(control)
        guard controls.allObjects.isEmpty, !monitors.isEmpty else { return }
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }

    private static func refresh() {
        // After the event is handled, so a release has ended any drag first.
        DispatchQueue.main.async {
            controls.allObjects.forEach { $0.refreshHoverFromPointer() }
        }
    }
}

private final class NotchLevelControl: NSSlider, SliderScrollTarget {
    var scrollable = true { didSet { if scrollable != oldValue { syncHoverWatch() } } }
    var acceptsSliderScroll: Bool { scrollable && isEnabled }
    override var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            // A bar disabled mid-drag lets go of a pointer it holds.
            if !isEnabled { (cell as? NotchLevelCell)?.releasePointer() }
            syncHoverWatch()
        }
    }
    var trackingChanged: ((Bool) -> Void)?
    private(set) var trackingMouse = false
    var snapped: (() -> Void)?
    var settled: (() -> Void)?
    var reducesMotion = false
    /// A level from outside waits while the drawn bar follows a scroll.
    var isGliding: Bool { link != nil && CACurrentMediaTime() - lastMove < NotchSliderGlide.hold }
    private var scroll = SliderScroll()
    private var scrolling = false { didSet { refreshHover() } }
    private var hovering = false { didSet { refreshHover() } }
    private var hoverArea: NSTrackingArea?
    private var hoverTarget: CGFloat = 0
    private var hoverLink: CADisplayLink?
    private var hoverFade = NotchSliderGlide(drawn: 0)
    private var lastHoverFrame: CFTimeInterval?
    private var link: CADisplayLink?
    private var glide = NotchSliderGlide(drawn: 0)
    private var lastFrame: CFTimeInterval?
    private var lastMove: CFTimeInterval = 0
    private var lastWrite: CFTimeInterval = 0
    private var writePending = false
    private var pendingScrollEvents: [NSEvent] = []

    func cancelScroll() {
        finishScrollEditing()
        scroll = SliderScroll()
        pendingScrollEvents.removeAll()
        stopGlide()
    }

    private func flushWrite() {
        guard writePending else { return }
        writePending = false
        lastWrite = CACurrentMediaTime()
        sendAction(action, to: target)
    }

    private func finishScrollEditing() {
        flushWrite()
        guard scrolling else { return }
        scrolling = false
        trackingChanged?(false)
    }

    /// The bar shows it will take a scroll while the pointer is on it, and
    /// keeps showing it for a swipe that drifts off. The bar swells in and out.
    func refreshHover() {
        let target: CGFloat = acceptsSliderScroll && (hovering || scrolling) ? 1 : 0
        guard let cell = cell as? NotchLevelCell, hoverTarget != target else { return }
        hoverTarget = target
        guard window != nil, !reducesMotion else {
            stopHoverFade()
            cell.hoverAmount = target
            return
        }
        guard hoverLink == nil else { return }
        hoverFade = NotchSliderGlide(drawn: Double(cell.hoverAmount))
        lastHoverFrame = nil
        let link = displayLink(target: self, selector: #selector(hoverFrame(_:)))
        link.add(to: .main, forMode: .common)
        hoverLink = link
    }

    private func stopHoverFade() {
        hoverLink?.invalidate()
        hoverLink = nil
    }

    @objc private func hoverFrame(_ link: CADisplayLink) {
        let interval = lastHoverFrame.map { link.targetTimestamp - $0 } ?? link.targetTimestamp - link.timestamp
        lastHoverFrame = link.targetTimestamp
        let arrived = hoverFade.advance(toward: Double(hoverTarget), interval: interval, span: 1,
                                        reduceMotion: reducesMotion)
        (cell as? NotchLevelCell)?.hoverAmount = CGFloat(hoverFade.drawn)
        if arrived { stopHoverFade() }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if hoverArea == nil {
            // A pointer that arrives with its button already held, as from
            // a drag begun elsewhere, still shows the bar will take a scroll.
            // A drag begun on another bar keeps its events to itself, so the
            // pointer's next move over this bar settles the hover too.
            let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways,
                                                             .inVisibleRect, .enabledDuringMouseDrag],
                                      owner: self)
            addTrackingArea(area)
            hoverArea = area
        }
        if let window { hovering = bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)) }
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func mouseMoved(with event: NSEvent) {
        hovering = bounds.contains(convert(event.locationInWindow, from: nil))
    }

    /// As the level moves, AppKit marks only strips around the hidden knob
    /// for redrawing. The cell draws the whole bar, fill and swell together,
    /// so a strip redrawn alone left stale blocks of the old bar beside it.
    override func setNeedsDisplay(_ invalidRect: NSRect) {
        super.setNeedsDisplay(bounds)
    }

    private func startGlide(from drawn: Double) {
        lastMove = CACurrentMediaTime()
        guard link == nil, window != nil else { return }
        glide = NotchSliderGlide(drawn: drawn)
        (cell as? NotchLevelCell)?.scrollDrawn = drawn
        lastFrame = nil
        let link = displayLink(target: self, selector: #selector(glideFrame(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func stopGlide() {
        link?.invalidate()
        link = nil
        guard let cell = cell as? NotchLevelCell, cell.scrollDrawn != nil else { return }
        cell.scrollDrawn = nil
        needsDisplay = true
    }

    @objc private func glideFrame(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        // Stepped by when the frame shows, not when this runs, which varies.
        let frame = link.targetTimestamp
        let interval = lastFrame.map { frame - $0 } ?? link.targetTimestamp - link.timestamp
        let arrived = glide.advance(toward: doubleValue, interval: interval, span: maxValue - minValue,
                                    reduceMotion: reducesMotion)
        lastFrame = frame
        (cell as? NotchLevelCell)?.scrollDrawn = glide.drawn
        needsDisplay = true
        if now - lastWrite >= NotchSliderGlide.writeInterval { flushWrite() }
        guard arrived, now - lastMove >= NotchSliderGlide.hold else { return }
        flushWrite()
        stopGlide()
        settled?()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            // A bar taken away mid-drag gets no end to its tracking, so it
            // lets go of a pointer it holds here.
            (cell as? NotchLevelCell)?.releasePointer()
            cancelScroll()
            hovering = false
            stopHoverFade()
        }
        syncHoverWatch()
    }

    override func viewDidHide() {
        super.viewDidHide()
        syncHoverWatch()
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        syncHoverWatch()
    }

    /// Only a bar on screen that can show its hover, one taking scrolls,
    /// joins the drags and releases that settle it. One that stops being
    /// such a bar leaves, and the last to leave takes the monitors with it.
    private func syncHoverWatch() {
        if window != nil, !isHiddenOrHasHiddenAncestor, acceptsSliderScroll {
            NotchLevelHoverWatch.add(self)
        } else {
            NotchLevelHoverWatch.remove(self)
        }
    }

    /// Takes up whether the pointer is over the bar, wherever it now is.
    fileprivate func refreshHoverFromPointer() {
        guard let window, window.isVisible else { return }
        hovering = bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }

    override func mouseDown(with event: NSEvent) {
        cancelScroll()
        guard isEnabled else { return }
        writePending = false
        // AppKit can send its final action after the cell stops tracking.
        // Keep that action inside the same edit as the rest of this click.
        trackingMouse = true
        trackingChanged?(true)
        defer {
            // However the tracking loop ended, the press is over.
            (cell as? NotchLevelCell)?.releasePointer()
            trackingMouse = false
            trackingChanged?(false)
        }
        super.mouseDown(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        guard acceptsSliderScroll, maxValue >= minValue else {
            cancelScroll()
            return SliderScroll.pass(event, from: self)
        }
        if scroll.verticalOnly != isVertical {
            cancelScroll()
            scroll.verticalOnly = isVertical
        }
        if event.phase.contains(.began) {
            finishScrollEditing()
            pendingScrollEvents.removeAll(keepingCapacity: true)
            scrolling = true
            trackingChanged?(true)
        }
        defer {
            if !event.phase.intersection([.ended, .cancelled]).isEmpty
                || !event.momentumPhase.isEmpty || event.phase.isEmpty {
                finishScrollEditing()
            }
        }
        scroll.stop = (cell as? NotchLevelCell)?.marker
        let outcome = scroll.handle(event, current: doubleValue, range: minValue...maxValue)
        if scroll.isChoosingAxis {
            if event.phase.contains(.began) || event.scrollingDeltaX != 0 || event.scrollingDeltaY != 0 {
                pendingScrollEvents.append(event)
            }
            return
        }
        // The strip gets the original begin and small deltas in order, even
        // when the deciding event only moves up.
        let pending = pendingScrollEvents
        pendingScrollEvents.removeAll()
        switch outcome {
        case .pass:
            // A gesture handed to the strip may never come back to end here,
            // and a scroll left open would keep the bar swelled.
            finishScrollEditing()
            SliderScroll.pass(event, from: self, after: pending)
        case .hold: break
        case .move(let value):
            guard value != doubleValue else { return }
            startGlide(from: doubleValue)
            doubleValue = value
            writePending = true
            let snap = scroll.takeSnap()
            if link == nil || snap || CACurrentMediaTime() - lastWrite >= NotchSliderGlide.writeInterval { flushWrite() }
            if snap { snapped?() }
        }
    }
}

private final class NotchLevelCell: NSSliderCell {
    var fill: NSColor = .white
    var marker: Double?
    var trackThickness: CGFloat?
    var trackingChanged: ((Bool) -> Void)?
    /// Where the bar is drawn while it eases to the slider's value.
    var drawnValue: Double?
    /// Where the bar is drawn while it follows a scroll.
    var scrollDrawn: Double?
    /// A bar that takes a scroll keeps room around it to swell into on hover,
    /// so nothing beside it moves when it does.
    var leavesHoverRoom = false
    private static let hoverRoom: CGFloat = 4
    /// How much thicker a hovered bar draws on each side. Only its thickness
    /// grows, so the level under the pointer stays where it was.
    private static let hoverGrowth: CGFloat = 3
    /// How far the bar has swelled for the hover, from 0 to 1.
    var hoverAmount: CGFloat = 0 {
        didSet { if hoverAmount != oldValue { controlView?.needsDisplay = true } }
    }
    private(set) var isTracking = false
    private var pause = NotchSliderPause()
    private var isFader: Bool { isVertical }

    override func barRect(flipped: Bool) -> NSRect {
        let bounds = controlView?.bounds ?? .zero
        let room = leavesHoverRoom ? Self.hoverRoom : 1
        if let trackThickness {
            return isFader
                ? bounds.insetBy(dx: max(room, (bounds.width - trackThickness) / 2), dy: room)
                : bounds.insetBy(dx: room, dy: max(room, (bounds.height - trackThickness) / 2))
        }
        // Proportional so the same control reads as a chunky level bar and as
        // a slim playback position without a second cell.
        return isFader
            ? bounds.insetBy(dx: max(room, bounds.width * 0.11), dy: room)
            : bounds.insetBy(dx: room, dy: max(room, bounds.height * 0.11))
    }

    override func startTracking(at startPoint: NSPoint, in controlView: NSView) -> Bool {
        let started = super.startTracking(at: startPoint, in: controlView)
        if started {
            isTracking = true
            // A drag cut off without its end still holds the pointer.
            releasePointer()
            pause.begin(at: place(of: startPoint, in: controlView))
            if (controlView as? NotchLevelControl)?.trackingMouse != true {
                trackingChanged?(true)
            }
        }
        return started
    }

    override func continueTracking(last lastPoint: NSPoint, current currentPoint: NSPoint,
                                   in controlView: NSView) -> Bool {
        let tracking = super.continueTracking(last: lastPoint, current: currentPoint, in: controlView)
        pauseAtMarker(at: currentPoint, last: lastPoint, in: controlView)
        return tracking
    }

    override func stopTracking(last lastPoint: NSPoint, current stopPoint: NSPoint,
                               in controlView: NSView, mouseIsUp flag: Bool) {
        super.stopTracking(last: lastPoint, current: stopPoint, in: controlView, mouseIsUp: flag)
        isTracking = false
        releasePointer()
        if (controlView as? NotchLevelControl)?.trackingMouse != true {
            trackingChanged?(false)
        }
    }

    /// Lets go of a pointer this bar holds on its marker, once, and forgets
    /// the pause. Every way a drag can end comes through here, so the pointer
    /// is never left stuck: its end, a new drag, the bar leaving its window
    /// and the bar being disabled.
    func releasePointer() {
        if pause.holding { NotchPointer.current.release(nil) }
        pause = NotchSliderPause()
    }

    /// Where a point lies along the bar, in points rising with the level.
    private func place(of point: NSPoint, in view: NSView) -> Double {
        let track = barRect(flipped: view.isFlipped)
        if isFader { return Double(view.isFlipped ? track.maxY - point.y : point.y - track.minY) }
        return Double(point.x - track.minX)
    }

    /// The point at a place along the bar, across the bar where `across` is.
    private func point(at place: Double, across: NSPoint, in view: NSView) -> NSPoint {
        let track = barRect(flipped: view.isFlipped)
        if isFader {
            return NSPoint(x: across.x, y: view.isFlipped ? track.maxY - place : track.minY + place)
        }
        return NSPoint(x: track.minX + place, y: across.y)
    }

    /// The same point in global display coordinates, which put the origin at
    /// the top left of the main display.
    private func displayPoint(_ point: NSPoint, in view: NSView) -> CGPoint? {
        guard let window = view.window, let main = NSScreen.screens.first else { return nil }
        let screen = window.convertPoint(toScreen: view.convert(point, to: nil))
        return CGPoint(x: screen.x, y: main.frame.maxY - screen.y)
    }

    /// While dragged across its marker, the level stops there with the pointer
    /// held on it, for a few points of the hand's travel.
    private func pauseAtMarker(at current: NSPoint, last: NSPoint, in view: NSView) {
        let span = maxValue - minValue
        guard let marker, span > 0, marker > minValue, marker < maxValue else { return }
        let track = barRect(flipped: view.isFlipped)
        let length = Double(isFader ? track.height : track.width)
        guard length > 0 else { return }
        let stop = length * (marker - minValue) / span
        let pointer = NotchPointer.current
        let moved: Double
        if pause.holding, pointer.freezes, let event = NSApp.currentEvent {
            // A held pointer stays put; the hand's movement is in the event,
            // whose rise is downward on screen.
            moved = Double(isFader ? -event.deltaY : event.deltaX)
        } else {
            moved = place(of: current, in: view) - place(of: last, in: view)
        }
        let wasHolding = pause.holding
        switch pause.step(to: place(of: current, in: view), moved: moved, stop: stop) {
        case .follow:
            break
        case .hold:
            doubleValue = marker
            if !wasHolding, let held = displayPoint(point(at: stop, across: current, in: view), in: view) {
                pointer.hold(held)
            }
        case .release(let place):
            doubleValue = min(maxValue, max(minValue, minValue + place / length * span))
            pointer.release(displayPoint(point(at: place, across: current, in: view), in: view))
        case .stay(let place):
            doubleValue = min(maxValue, max(minValue, minValue + place / length * span))
        }
    }

    override func drawBar(inside rect: NSRect, flipped: Bool) {
        let grow = Self.hoverGrowth * hoverAmount
        let track = barRect(flipped: flipped).insetBy(dx: isFader ? -grow : 0, dy: isFader ? 0 : -grow)
        guard track.width > 0, track.height > 0 else { return }
        let radius = min(track.width, track.height) / 2
        let outline = NSBezierPath(roundedRect: track, xRadius: radius, yRadius: radius)
        NSGraphicsContext.saveGraphicsState()
        outline.addClip()
        NSColor.white.withAlphaComponent(0.14 + 0.08 * hoverAmount).setFill()
        track.fill()
        let span = maxValue - minValue
        let fraction = span > 0 ? min(1, max(0, ((scrollDrawn ?? drawnValue ?? doubleValue) - minValue) / span)) : 0
        fill.withAlphaComponent(isEnabled ? 0.92 + 0.08 * hoverAmount : 0.3).setFill()
        if isFader {
            let height = track.height * fraction
            NSRect(x: track.minX, y: flipped ? track.maxY - height : track.minY, width: track.width, height: height).fill()
        } else {
            NSRect(x: track.minX, y: track.minY, width: track.width * fraction, height: track.height).fill()
        }
        if let marker, span > 0, marker > minValue, marker < maxValue {
            let position = (marker - minValue) / span
            NSColor.white.withAlphaComponent(0.45).setFill()
            if isFader {
                let y = flipped ? track.maxY - track.height * position : track.minY + track.height * position
                NSRect(x: track.minX, y: y - 0.5, width: track.width, height: 1).fill()
            } else {
                NSRect(x: track.minX + track.width * position - 0.5, y: track.minY, width: 1, height: track.height).fill()
            }
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    override func drawKnob(_ knobRect: NSRect) {}

    /// The knob is never drawn, so it has no length either. AppKit then maps
    /// the pointer across the whole track, as the fill is drawn, rather than
    /// along a run shortened by half a hidden knob at each end, which left the
    /// fill behind the pointer near the start and ahead of it near the end.
    override func knobRect(flipped: Bool) -> NSRect {
        let knob = super.knobRect(flipped: flipped)
        return isFader ? NSRect(x: knob.minX, y: knob.midY, width: knob.width, height: 0)
            : NSRect(x: knob.midX, y: knob.minY, width: 0, height: knob.height)
    }
}
