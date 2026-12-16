// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import CoreGraphics
import QuartzCore

/// Autoscroll while the middle button is held (issue #4222): moving away from
/// the press leaves an anchor there, and the pointer's distance from it sets
/// the direction and the speed until the button is released. With its option
/// on, a click on plain content starts it too, until the next click.
///
/// The press is held back until it moves or ends. Any other one released in
/// place goes to the app as the click it was, so opening links in new tabs
/// keeps working, and so does one over anything Accessibility does not know
/// to scroll. The tap for the other buttons and Escape, the frames and the
/// anchor exist only while scrolling; nothing at all exists while the feature
/// is off. Requires Accessibility.
///
/// Main thread only, except for the Accessibility reads on `inspectionQueue`.
final class MiddleClickAutoscrollService {
    static let shared = MiddleClickAutoscrollService()

    private typealias Support = MiddleClickAutoscrollSupport

    /// Marks the events handed back to the system, the same way the button
    /// shortcuts mark theirs, so neither tap takes them again.
    private static let replayMarker: Int64 = ScrollWheelSupport.syntheticTag
    /// Marks the empty wheel event that asks the window server for a route.
    private static let routeMarker: Int64 = 0x564F5241
    private static let ownProcessID = getpid()
    private static let escapeKeyCode: Int64 = 53
    private static let focusCheckInterval: TimeInterval = 0.25

    private let inspectionQueue = DispatchQueue(label: "com.vorssaint.middle-click-autoscroll",
                                                qos: .userInteractive)
    private let panel = MiddleClickAutoscrollPanel()
    private var pressTap: EventTap?
    private var session = Support.Session()

    /// What a press has to learn before it can scroll.
    private struct Inspection {
        let id: UInt
        let down: CGEvent
        let anchor: CGPoint
        /// Where the held button has been dragged to.
        var pointer: CGPoint
        let processID: pid_t
        /// False for a press the hardware never reported, such as a trackpad
        /// tap turned into a click; its release cannot be looked up.
        let isPhysical: Bool
        var surface: Support.Surface?
        var route: CGEvent?
    }
    private var inspection: Inspection?
    private var inspectionID: UInt = 0
    private var routeTap: EventTap?

    private var inputTap: EventTap?
    private var displayLink: CADisplayLink?
    private var lastFrameTimestamp: TimeInterval?
    private var carry: (vertical: Double, horizontal: Double) = (0, 0)
    private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []
    private var nextFocusCheck: TimeInterval = 0
    private var focusedWindowID: CGWindowID?

    private init() {
        SessionActivity.shared.onChange { [weak self] _ in
            self?.syncWithPreferences()
        }
    }

    private static func shouldRun() -> Bool {
        SessionActivitySupport.tapShouldRun(
            featureWanted: AppFeature.middleClickAutoscroll.isAvailable
                && UserDefaults.standard.bool(forKey: DefaultsKey.middleClickAutoscrollEnabled),
            accessibilityGranted: AXIsProcessTrusted(),
            sessionIsActive: SessionActivity.shared.isActive)
    }

    func syncWithPreferences() {
        guard Self.shouldRun() else {
            stop()
            return
        }
        guard pressTap?.isActive != true else { return }
        stop()
        let tap = makeTap([.otherMouseDown, .otherMouseUp, .otherMouseDragged]) { [weak self] in
            guard let self else { return Unmanaged.passUnretained($1) }
            return self.handlePress(type: $0, event: $1)
        }
        if tap.install() { pressTap = tap }
    }

    func suspend() { stop() }

    private func stop() {
        let action = session.cancel()
        if let action { perform(action) }
        session.reset()
        endInspection()
        inputTap?.stop()
        inputTap = nil
        pressTap?.stop()
        pressTap = nil
    }

    private func makeTap(_ types: [CGEventType],
                         location: CGEventTapLocation = .cgSessionEventTap,
                         handler: @escaping EventTap.Handler) -> EventTap {
        EventTap(location: location,
                 mask: types.reduce(0) { $0 | (CGEventMask(1) << $1.rawValue) },
                 onRearmRefused: { [weak self] _ in
                     self?.stop()
                     self?.syncWithPreferences()
                 },
                 handler: handler,
                 rearm: Self.shouldRun)
    }

    // MARK: - The middle button

    private func handlePress(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        guard event.getIntegerValueField(.mouseEventButtonNumber) == Support.button else { return pass }
        if event.getIntegerValueField(.eventSourceUserData) == Self.replayMarker {
            if type == .otherMouseDown { session.replayedPressArrived() }
            return pass
        }
        let response: Support.Session.Response
        switch type {
        case .otherMouseDown:
            if session.isLatched {
                response = session.end(by: .button(Support.button))
                break
            }
            // A quick second click: the first one goes to the app ahead of it.
            if session.isClicked { cancel() }
            if session.isScrolling { stopScrolling() }
            guard let candidate = candidate(for: event) else {
                session.reset()
                endInspection()
                return pass
            }
            inspection = candidate
            response = session.press(
                clickStarts: UserDefaults.standard.bool(forKey: DefaultsKey.middleClickAutoscrollClickStarts))
        case .otherMouseDragged:
            inspection?.pointer = event.location
            response = session.drag(leftDeadZone: inspection.map {
                !Support.isInDeadZone(Self.offset(of: $0.pointer, from: $0.anchor))
            } ?? false)
            if let action = response.action { perform(action) }
            // Dropping a drag would leave the system's pointer behind the
            // hand, so the app sees it move with no button down.
            if response.swallow { event.type = .mouseMoved }
            return pass
        case .otherMouseUp:
            response = session.release()
        default:
            return pass
        }
        if let action = response.action { perform(action, release: event) }
        return response.swallow ? nil : pass
    }

    /// A press autoscroll may take, or nil when it is someone else's.
    private func candidate(for event: CGEvent) -> Inspection? {
        let point = event.location
        guard !MouseButtonShortcutService.isCaptureActive,
              Support.isPlainPress(event.flags),
              !Support.buttonIsTaken(),
              !MouseAppExceptions.shared.excludesPointerTarget(.middleClickAutoscroll, at: point),
              let windowID = WindowServerSupport.receivingWindow(at: point),
              let processID = WindowServerSupport.ownerProcessID(ofWindowID: windowID),
              processID != Self.ownProcessID,
              let down = event.copy() else { return nil }
        inspectionID &+= 1
        return Inspection(id: inspectionID, down: down, anchor: point, pointer: point, processID: processID,
                          isPhysical: Self.middleButtonIsDown)
    }

    private static var middleButtonIsDown: Bool {
        CGEventSource.buttonState(.hidSystemState, button: .center)
    }

    private static func offset(of point: CGPoint, from anchor: CGPoint) -> CGVector {
        CGVector(dx: point.x - anchor.x, dy: point.y - anchor.y)
    }

    private func perform(_ action: Support.Session.Action, release: CGEvent? = nil) {
        switch action {
        case .inspect:
            inspect(clickStarts: UserDefaults.standard.bool(forKey: DefaultsKey.middleClickAutoscrollClickStarts))
        case .start:
            startScrolling()
        case .stop:
            stopScrolling()
        case .replayPress:
            // A release that went past a switched-off tap already reached the
            // app; a press behind it would never be lifted.
            if let inspection, !inspection.isPhysical || Self.middleButtonIsDown {
                replay(inspection.down, at: CGEvent(source: nil)?.location ?? inspection.anchor)
            } else {
                session.reset()
            }
            endInspection()
        case .replayRelease:
            if let up = release?.copy() { replay(up, at: up.location) }
        case .replayClick:
            // Both halves land on the release, so the app reads one click and
            // the pointer stays where it is.
            if let inspection, let up = release?.copy() ?? inspection.down.copy() {
                up.type = .otherMouseUp
                replay(inspection.down, at: up.location)
                replay(up, at: up.location)
            }
            endInspection()
        }
    }

    private func replay(_ event: CGEvent, at point: CGPoint) {
        event.location = point
        event.timestamp = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        event.setIntegerValueField(.eventSourceUserData, value: Self.replayMarker)
        event.post(tap: .cgSessionEventTap)
    }

    // MARK: - What is under the press

    private func inspect(clickStarts: Bool) {
        guard let inspection else { return }
        let id = inspection.id
        requestRoute()
        let point = inspection.anchor
        let processID = inspection.processID
        inspectionQueue.async { [weak self] in
            let surface = Self.surface(at: point, processID: processID, clickStarts: clickStarts)
            DispatchQueue.main.async {
                guard let self, self.inspection?.id == id else { return }
                guard surface != .unknown else { return self.resolve(.unknown) }
                self.inspection?.surface = surface
                self.resolveIfComplete()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Support.inspectionTimeout) { [weak self] in
            guard let self, self.inspection?.id == id else { return }
            self.resolve(.unknown)
        }
    }

    /// Catches an empty wheel event past the window server's routing. Copies
    /// of it carry the window under the anchor, so every frame reaches that
    /// window wherever the pointer has gone, and never moves the pointer.
    private func requestRoute() {
        let tap = makeTap([.scrollWheel], location: .cgAnnotatedSessionEventTap) { [weak self] _, event in
            guard event.getIntegerValueField(.eventSourceUserData) == Self.routeMarker else {
                return Unmanaged.passUnretained(event)
            }
            let target = event.getIntegerValueField(.eventTargetUnixProcessID)
            if let self, self.session.isInspecting, target > 0, target != Int64(Self.ownProcessID) {
                self.inspection?.route = event.copy()
                // Completing stops this tap, which has to wait until its own
                // callback has returned.
                DispatchQueue.main.async { self.resolveIfComplete() }
            }
            return nil
        }
        guard tap.install(), let request = Self.wheelEvent(vertical: 0, horizontal: 0) else {
            tap.stop()
            return
        }
        routeTap = tap
        request.setIntegerValueField(.eventSourceUserData, value: Self.routeMarker)
        request.post(tap: .cgSessionEventTap)
    }

    private func resolveIfComplete() {
        guard let inspection, let surface = inspection.surface, inspection.route != nil else { return }
        resolve(surface)
    }

    private func resolve(_ surface: Support.Surface) {
        if let action = session.resolve(surface) { perform(action) }
        routeTap?.stop()
        routeTap = nil
    }

    private func endInspection() {
        inspection = nil
        routeTap?.stop()
        routeTap = nil
    }

    private static func surface(at point: CGPoint, processID: pid_t, clickStarts: Bool) -> Support.Surface {
        var samples: [Support.Surface] = []
        while true {
            samples.append(Support.surface(path: elementPath(at: point, processID: processID)))
            if let verdict = Support.verdict(samples, clickStarts: clickStarts) { return verdict }
            Thread.sleep(forTimeInterval: Support.sampleInterval)
        }
    }

    private static func elementPath(at point: CGPoint, processID: pid_t) -> [Support.Element] {
        let app = AXUIElementCreateApplication(processID)
        AXUIElementSetMessagingTimeout(app, 0.1)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit) == .success
        else { return [] }
        var path: [Support.Element] = []
        while let element = hit, path.count < 40 {
            // The app's own timeout does not carry over to its elements.
            AXUIElementSetMessagingTimeout(element, 0.1)
            guard let role = attribute(kAXRoleAttribute, of: element) as? String else { break }
            path.append(Support.Element(
                role: role,
                subrole: attribute(kAXSubroleAttribute, of: element) as? String,
                hasScrollBar: role == kAXScrollAreaRole && hasScrollBar(element)))
            // Everything past the area that scrolls is outside the press.
            guard Support.surface(path: path) == .unknown else { break }
            hit = elementAttribute(kAXParentAttribute, of: element)
        }
        return path
    }

    private static func hasScrollBar(_ area: AXUIElement) -> Bool {
        [kAXVerticalScrollBarAttribute, kAXHorizontalScrollBarAttribute].contains { name in
            guard let bar = elementAttribute(name, of: area) else { return false }
            return attribute(kAXEnabledAttribute, of: bar) as? Bool != false
        }
    }

    private static func attribute(_ name: String, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    private static func elementAttribute(_ name: String, of element: AXUIElement) -> AXUIElement? {
        guard let value = attribute(name, of: element),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    // MARK: - What ends it

    /// Sits at the HID stage so it is ahead of every feature that gives the
    /// other buttons or Escape a meaning of their own.
    private func installInputTap() -> Bool {
        if inputTap?.isActive == true { return true }
        inputTap?.stop()
        let tap = makeTap([
            .leftMouseDown, .leftMouseUp, .leftMouseDragged,
            .rightMouseDown, .rightMouseUp, .rightMouseDragged,
            .otherMouseDown, .otherMouseUp, .otherMouseDragged,
            .keyDown, .keyUp,
        ], location: .cghidEventTap) { [weak self] in
            guard let self else { return Unmanaged.passUnretained($1) }
            return self.handleInput(type: $0, event: $1)
        }
        inputTap = tap.install() ? tap : nil
        return inputTap != nil
    }

    private func handleInput(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        let button = Support.Session.Input.button(event.getIntegerValueField(.mouseEventButtonNumber))
        let response: Support.Session.Response
        switch type {
        case .keyDown, .keyUp:
            guard event.getIntegerValueField(.keyboardEventKeycode) == Self.escapeKeyCode else { return pass }
            response = type == .keyDown ? session.end(by: .escape) : session.release(of: .escape)
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            response = session.end(by: button)
        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            response = session.release(of: button)
        default:
            // Dropping a drag here would freeze the pointer, so the app only
            // sees it move.
            if session.owedReleases.contains(button) { event.type = .mouseMoved }
            return pass
        }
        if let action = response.action { perform(action) }
        // Not from this tap's own callback.
        DispatchQueue.main.async { [weak self] in self?.releaseInputTapIfIdle() }
        return response.swallow ? nil : pass
    }

    private func releaseInputTapIfIdle() {
        guard !session.isScrolling, session.owedReleases.isEmpty else { return }
        inputTap?.stop()
        inputTap = nil
    }

    private func cancel() {
        if let action = session.cancel() { perform(action) }
    }

    private func installObservers() {
        let workspace = NSWorkspace.shared.notificationCenter
        let names: [(NotificationCenter, Notification.Name)] = [
            (workspace, NSWorkspace.didActivateApplicationNotification),
            (workspace, NSWorkspace.activeSpaceDidChangeNotification),
            (workspace, NSWorkspace.willSleepNotification),
            (workspace, NSWorkspace.screensDidSleepNotification),
            (.default, NSApplication.didChangeScreenParametersNotification),
        ]
        observers = names.map { center, name in
            (center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.cancel()
            })
        }
    }

    /// Ends autoscroll once another window has the focus or another app's
    /// window covers the anchor.
    private func checkWindow() {
        guard let inspection else { return }
        guard let windowID = WindowServerSupport.receivingWindow(at: inspection.anchor),
              WindowServerSupport.ownerProcessID(ofWindowID: windowID) == inspection.processID else {
            cancel()
            return
        }
        guard let front = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              front != Self.ownProcessID else { return }
        let id = inspection.id
        inspectionQueue.async { [weak self] in
            guard let focused = WindowActivator.focusedWindowID(for: front) else { return }
            DispatchQueue.main.async {
                guard let self, self.inspection?.id == id, self.session.isScrolling else { return }
                if let known = self.focusedWindowID, known != focused { self.cancel() }
                self.focusedWindowID = focused
            }
        }
    }

    // MARK: - Scrolling

    private func startScrolling() {
        // Without the tap that ends it early, autoscroll must not begin.
        guard let inspection, let screen = NSScreen.withMouse, installInputTap() else {
            cancel()
            return
        }
        panel.show(at: inspection.anchor)
        installObservers()
        carry = (0, 0)
        focusedWindowID = nil
        nextFocusCheck = 0
        lastFrameTimestamp = nil
        let link = screen.displayLink(target: self, selector: #selector(displayLinkDidFire(_:)))
        displayLink = link
        link.add(to: .main, forMode: .common)
    }

    private func stopScrolling() {
        // A display link retains its target until it is invalidated.
        displayLink?.invalidate()
        displayLink = nil
        for observer in observers { observer.center.removeObserver(observer.token) }
        observers = []
        panel.hide()
        endInspection()
        // This can run inside that tap's own callback, or after it has
        // already passed the release that ends scrolling.
        DispatchQueue.main.async { [weak self] in self?.releaseInputTapIfIdle() }
    }

    @objc private func displayLinkDidFire(_ sender: CADisplayLink) {
        guard sender === displayLink, let inspection else { return }
        // The release went past a tap that was switched off at that moment.
        if session.isHeld, inspection.isPhysical, !Self.middleButtonIsDown {
            cancel()
            session.reset()
            return
        }
        if sender.timestamp >= nextFocusCheck {
            nextFocusCheck = sender.timestamp + Self.focusCheckInterval
            checkWindow()
            guard session.isScrolling else { return }
        }
        let elapsed = lastFrameTimestamp.map { sender.timestamp - $0 } ?? 0
        lastFrameTimestamp = sender.timestamp
        guard let pointer = session.isHeld ? inspection.pointer : CGEvent(source: nil)?.location else { return }
        let offset = Self.offset(of: pointer, from: inspection.anchor)
        let distance = Support.wheelDistance(offset: offset, elapsed: elapsed)
        let vertical = SmoothScrollSupport.wholePixels(
            distance.vertical, carry: SmoothScrollSupport.carry(carry.vertical, continuing: distance.vertical))
        let horizontal = SmoothScrollSupport.wholePixels(
            distance.horizontal, carry: SmoothScrollSupport.carry(carry.horizontal, continuing: distance.horizontal))
        carry = (vertical.carry, horizontal.carry)
        guard vertical.pixels != 0 || horizontal.pixels != 0 else { return }
        post(vertical: Int32(vertical.pixels), horizontal: Int32(horizontal.pixels), route: inspection.route)
    }

    private static func wheelEvent(vertical: Int32, horizontal: Int32) -> CGEvent? {
        CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                wheel1: vertical, wheel2: horizontal, wheel3: 0)
    }

    /// The frame keeps the route it was given and takes only the distance.
    private func post(vertical: Int32, horizontal: Int32, route: CGEvent?) {
        guard let event = route?.copy(),
              let pixels = Self.wheelEvent(vertical: vertical, horizontal: horizontal),
              let target = pid_t(exactly: event.getIntegerValueField(.eventTargetUnixProcessID)) else { return }
        for field: CGEventField in [
            .scrollWheelEventIsContinuous,
            .scrollWheelEventDeltaAxis1, .scrollWheelEventDeltaAxis2,
            .scrollWheelEventPointDeltaAxis1, .scrollWheelEventPointDeltaAxis2,
        ] {
            event.setIntegerValueField(field, value: pixels.getIntegerValueField(field))
        }
        for field: CGEventField in [.scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis2] {
            event.setDoubleValueField(field, value: pixels.getDoubleValueField(field))
        }
        event.setIntegerValueField(.eventSourceUserData, value: ScrollWheelSupport.syntheticTag)
        event.setIntegerValueField(.eventSourceUnixProcessID, value: Int64(Self.ownProcessID))
        event.flags = []
        event.timestamp = pixels.timestamp
        event.postToPid(target)
    }
}
