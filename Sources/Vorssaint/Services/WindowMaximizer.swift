// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import Combine
import CoreGraphics

/// Overrides the green and red traffic-light buttons when their respective
/// features are enabled and Accessibility is granted.
final class WindowMaximizer: ObservableObject {
    static let shared = WindowMaximizer()

    @Published private(set) var isRunning = false

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var pendingClick: ClickTarget?
    private var originalFrames: [CGWindowID: AXFrame] = [:]
    private var maximizedFrames: [CGWindowID: AXFrame] = [:]
    private var frameAnimations: [CGWindowID: Timer] = [:]
    private var assistiveModeSuspensions: [CGWindowID: EnhancedUserInterfaceSuspension] = [:]

    private let clickTolerance: CGFloat = 8
    private let frameTolerance: CGFloat = 4
    private let zoomAnimationDuration: TimeInterval = 0.22

    private init() {
        SessionActivity.shared.onChange { [weak self] _ in self?.syncWithPreferences() }
    }

    private var maximizeWanted: Bool {
        AppFeature.windowMaximizer.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.windowMaximizeEnabled)
    }

    private var hideWanted: Bool {
        AppFeature.autoQuit.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.autoQuitEnabled)
            && UserDefaults.standard.bool(forKey: DefaultsKey.autoQuitHideInstead)
    }

    func syncWithPreferences() {
        let wanted = maximizeWanted || hideWanted
        if SessionActivitySupport.tapShouldRun(featureWanted: wanted,
                                               accessibilityGranted: AXIsProcessTrusted(),
                                               sessionIsActive: SessionActivity.shared.isActive) {
            start()
        } else {
            stop()
        }
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        MainHandledTap.retire(tap, source: runLoopSource)
        tap = nil
        runLoopSource = nil
        pendingClick = nil
        for timer in frameAnimations.values { timer.invalidate() }
        frameAnimations.removeAll()
        for suspension in assistiveModeSuspensions.values { suspension.resume() }
        assistiveModeSuspensions.removeAll()
        originalFrames.removeAll()
        maximizedFrames.removeAll()
        isRunning = false
    }

    private func start() {
        guard tap == nil else {
            isRunning = true
            return
        }

        let mask = CGEventMask(1 << CGEventType.leftMouseDown.rawValue)
            | CGEventMask(1 << CGEventType.leftMouseUp.rawValue)
        guard let tap = MainHandledTap.create(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let service = Unmanaged<WindowMaximizer>.fromOpaque(userInfo).takeUnretainedValue()
                return service.handle(type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            isRunning = false
            return
        }

        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = source
        MainHandledTap.serve(source)
        CGEvent.tapEnable(tap: tap, enable: true)
        isRunning = true
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // The next release may belong to a click that passed through during the gap.
            pendingClick = nil
            if SessionActivity.shared.isActive, AXIsProcessTrusted(), let tap {
                CGEvent.tapEnable(tap: tap, enable: true)
            } else {
                DispatchQueue.main.async { [weak self] in self?.syncWithPreferences() }
            }
            return Unmanaged.passUnretained(event)
        }

        // Never touch Accessibility from inside the tap when it is not granted:
        // a revoked permission (System Settings, or the app's own "Clear all
        // permissions") would make the AX hit-test below hang and freeze input.
        guard AXIsProcessTrusted() else { return Unmanaged.passUnretained(event) }

        switch type {
        case .leftMouseDown:
            guard event.flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift]).isEmpty,
                  let target = clickTarget(at: event.location)
            else {
                pendingClick = nil
                return Unmanaged.passUnretained(event)
            }
            pendingClick = target
            return nil

        case .leftMouseUp:
            guard let target = pendingClick else { return Unmanaged.passUnretained(event) }
            pendingClick = nil
            if target.acceptsMouseUp(at: event.location, tolerance: clickTolerance) {
                if target.kind == .close {
                    if let fresh = self.target(at: event.location, kind: .close),
                       fresh.windowID == target.windowID {
                        if hideWanted && isLastWindow(fresh),
                           let pid = pid(of: fresh.window),
                           let app = NSRunningApplication(processIdentifier: pid) {
                            _ = app.hide()
                        } else {
                            pressNativeButtonIfSafe(fresh)
                        }
                    }
                } else if let fresh = self.target(at: event.location, kind: .zoom),
                   fresh.windowID == target.windowID {
                    if !toggle(fresh) {
                        pressNativeButtonIfSafe(fresh)
                    }
                } else {
                    pressNativeButtonIfSafe(target)
                }
            }
            return nil

        default:
            return Unmanaged.passUnretained(event)
        }
    }

    private func clickTarget(at point: CGPoint) -> ClickTarget? {
        if hideWanted, let target = target(at: point, kind: .close), isLastWindow(target) {
            return target
        }
        return maximizeWanted ? target(at: point, kind: .zoom) : nil
    }

    private func isLastWindow(_ target: ClickTarget) -> Bool {
        guard let pid = pid(of: target.window),
              let app = NSRunningApplication(processIdentifier: pid),
              app.activationPolicy == .regular else { return false }
        var targetSubrole: CFTypeRef?
        guard AXUIElementCopyAttributeValue(target.window, kAXSubroleAttribute as CFString, &targetSubrole) == .success,
              (targetSubrole as? String) == "AXStandardWindow" else { return false }
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, 0.35)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else { return false }
        var targetPresent = false
        for window in windows {
            if CFEqual(window, target.window) {
                targetPresent = true
                continue
            }
            AXUIElementSetMessagingTimeout(window, 0.35)
            var subrole: CFTypeRef?
            guard AXUIElementCopyAttributeValue(window, kAXSubroleAttribute as CFString, &subrole) == .success,
                  let subrole = subrole as? String,
                  subrole == "AXFloatingWindow" || subrole == "AXSystemDialog"
            else { return false }
        }
        return targetPresent
    }

    private func target(at point: CGPoint, kind: TrafficLightButton) -> ClickTarget? {
        guard let candidate = WindowServerTrafficLightHitTest.candidate(at: point, button: kind),
              !isExcluded(pid: candidate.pid, kind: kind),
              let element = elementAt(point: point),
              let window = topLevelWindow(from: element),
              isNamedWindow(window),
              pid(of: window) == candidate.pid,
              !boolAttribute(window, "AXFullScreen"),
              let buttonFrame = buttonFrame(in: window, containing: point, kind: kind),
              let windowID = AXWindowResolver.windowID(for: window),
              let frame = frame(of: window)
        else { return nil }

        return ClickTarget(kind: kind, window: window,
                           button: buttonFrame.button,
                           windowID: windowID,
                           frame: frame,
                           buttonFrame: buttonFrame.frame,
                           allowsNativeFallback: buttonFrame.allowsNativeFallback)
    }

    /// The list is read here rather than cached: this only runs for a press on
    /// a traffic-light button, and a restored backup needs no reload to take effect.
    private func isExcluded(pid: pid_t, kind: TrafficLightButton) -> Bool {
        if kind == .close {
            guard let app = NSRunningApplication(processIdentifier: pid) else { return true }
            return AutoQuitSupport.isQuitExempt(
                bundleIdentifier: app.bundleIdentifier,
                bundleURL: app.bundleURL,
                isInDock: app.activationPolicy == .regular,
                exceptions: UserDefaults.standard.stringArray(forKey: DefaultsKey.autoQuitExceptions) ?? [],
                dockApps: [])
        }
        let excluded = UserDefaults.standard.stringArray(forKey: DefaultsKey.windowMaximizeExcludedApps) ?? []
        guard !excluded.isEmpty else { return false }
        return WindowMaximizerSupport.excludes(
            bundleIdentifier: NSRunningApplication(processIdentifier: pid)?.bundleIdentifier,
            excludedBundleIdentifiers: excluded)
    }

    @discardableResult
    private func toggle(_ target: ClickTarget) -> Bool {
        guard let current = frame(of: target.window),
              let screen = bestScreen(for: current)
        else { return false }

        let maximized = axFrame(fromAppKit: screen.windowLayoutVisibleFrame)
        // Revealing the strip may change its measured width before the second
        // click. Restore from the frame actually applied, not only today's size.
        let previousMaximized = maximizedFrames[target.windowID] ?? maximized
        if (current.isClose(to: previousMaximized, tolerance: frameTolerance)
            || current.isClose(to: maximized, tolerance: frameTolerance)),
           let original = originalFrames[target.windowID],
           original.size.width > 80,
           original.size.height > 80 {
            return changeFrame(to: original, of: target) { [weak self] success in
                if success {
                    self?.originalFrames.removeValue(forKey: target.windowID)
                    self?.maximizedFrames.removeValue(forKey: target.windowID)
                }
            }
        } else {
            originalFrames[target.windowID] = current
            maximizedFrames[target.windowID] = maximized
            if changeFrame(to: maximized, of: target, completion: { [weak self] success in
                if !success {
                    self?.originalFrames.removeValue(forKey: target.windowID)
                    self?.maximizedFrames.removeValue(forKey: target.windowID)
                }
            }) {
                return true
            }
            originalFrames.removeValue(forKey: target.windowID)
            maximizedFrames.removeValue(forKey: target.windowID)
            return false
        }
    }

    // The suspension lives in a dictionary rather than in the completion so a
    // superseding click or a stop() mid animation, which drop the completion,
    // cannot leave the app's assistive mode switched off.
    private func changeFrame(to frame: AXFrame,
                             of target: ClickTarget,
                             completion: @escaping (Bool) -> Void) -> Bool {
        assistiveModeSuspensions.removeValue(forKey: target.windowID)?.resume()
        assistiveModeSuspensions[target.windowID] = EnhancedUserInterfaceSuspension.suspend(forAppOf: target.window)
        let started = animateFrame(frame, on: target.window, windowID: target.windowID) { [weak self] success in
            self?.assistiveModeSuspensions.removeValue(forKey: target.windowID)?.resume()
            completion(success)
        }
        if !started {
            assistiveModeSuspensions.removeValue(forKey: target.windowID)?.resume()
        }
        return started
    }

    private func animateFrame(_ targetFrame: AXFrame,
                              on window: AXUIElement,
                              windowID: CGWindowID,
                              completion: @escaping (Bool) -> Void) -> Bool {
        guard let start = frame(of: window),
              canSetFrame(on: window) else { return false }
        frameAnimations[windowID]?.invalidate()

        let startedAt = Date()
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }

            let elapsed = Date().timeIntervalSince(startedAt)
            let progress = min(1, elapsed / self.zoomAnimationDuration)
            let eased = CGFloat(1 - pow(1 - progress, 3))
            let next = start.interpolated(to: targetFrame, progress: eased)
            _ = self.applyFrame(next, on: window)

            guard progress >= 1 else { return }
            timer.invalidate()
            self.frameAnimations[windowID] = nil
            self.settleFrame(targetFrame, on: window, windowID: windowID,
                             fallback: start, attempt: 0, completion: completion)
        }
        timer.tolerance = 0.004
        frameAnimations[windowID] = timer
        RunLoop.main.add(timer, forMode: .common)
        return true
    }

    private func canSetFrame(on window: AXUIElement) -> Bool {
        var positionSettable = DarwinBoolean(false)
        var sizeSettable = DarwinBoolean(false)
        let positionStatus = AXUIElementIsAttributeSettable(window,
                                                            kAXPositionAttribute as CFString,
                                                            &positionSettable)
        let sizeStatus = AXUIElementIsAttributeSettable(window,
                                                        kAXSizeAttribute as CFString,
                                                        &sizeSettable)
        return positionStatus == .success
            && sizeStatus == .success
            && positionSettable.boolValue
            && sizeSettable.boolValue
    }

    private func elementAt(point: CGPoint) -> AXUIElement? {
        let system = AXUIElementCreateSystemWide()
        // No cap here: on the system-wide element a timeout is the default for
        // every question this process asks, whoever asks it (#938).
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &element) == .success,
              let element
        else { return nil }
        AXUIElementSetMessagingTimeout(element, 0.35)
        return element
    }


    /// An application element answers a role query by switching a Chromium app's
    /// renderers into full accessibility mode for the rest of the process's life
    /// (issue #953), so it must never be asked for one. Its own pid names it:
    /// the element built from that pid is the same element, since Accessibility
    /// compares by value rather than by identity. Asking each element for its
    /// own pid also keeps this right where a parent chain crosses processes,
    /// which a sentinel built once from the starting element would miss.
    private func isApplicationElement(_ element: AXUIElement) -> Bool {
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        guard pid != 0 else { return false }
        return CFEqual(element, AXUIElementCreateApplication(pid))
    }

    /// For an element another element named as its window. Premiere Pro 2026
    /// gives its project window the layout area role; the parent walk below
    /// keeps asking for the window role, since a layout area can also sit
    /// inside a window.
    private func isNamedWindow(_ element: AXUIElement) -> Bool {
        let role = role(of: element)
        if role == (kAXWindowRole as String) { return true }
        guard role == "AXLayoutArea", let pid = pid(of: element) else { return false }
        return SwitcherSupport.describesWindow(
            role: role,
            bundleIdentifier: NSRunningApplication(processIdentifier: pid)?.bundleIdentifier)
    }

    private func topLevelWindow(from element: AXUIElement) -> AXUIElement? {
        guard !isApplicationElement(element) else { return nil }
        if role(of: element) == (kAXWindowRole as String) { return element }

        if let window = elementAttribute(element, kAXWindowAttribute as String) {
            AXUIElementSetMessagingTimeout(window, 0.35)
            if isNamedWindow(window) { return window }
        }
        if let window = elementAttribute(element, kAXTopLevelUIElementAttribute as String) {
            AXUIElementSetMessagingTimeout(window, 0.35)
            if isNamedWindow(window) { return window }
        }

        // The chain above a window is the application element itself, so an
        // element that never yields a window — a menu bar item, a detached
        // palette — walks onto it. Asking that element for a role is what puts
        // a Chromium app's renderers into full accessibility mode for the rest
        // of the process's life (issue #953), so stop there instead: the walk
        // already ends with no window in that case.
        var current = element
        for _ in 0..<8 {
            guard let parent = elementAttribute(current, kAXParentAttribute as String) else { return nil }
            if isApplicationElement(parent) { return nil }
            if role(of: parent) == (kAXWindowRole as String) { return parent }
            current = parent
        }
        return nil
    }

    private func buttonFrame(in window: AXUIElement, containing point: CGPoint, kind: TrafficLightButton) -> ButtonFrame? {
        let entries = kind == .close
            ? [(attribute: kAXCloseButtonAttribute as String, allowsNativeFallback: true)]
            : [
            (attribute: kAXZoomButtonAttribute as String, allowsNativeFallback: true),
            (attribute: kAXFullScreenButtonAttribute as String, allowsNativeFallback: false)
        ]
        for entry in entries {
            guard let button = elementAttribute(window, entry.attribute),
                  boolAttribute(button, kAXEnabledAttribute as String, default: true),
                  let frame = frame(of: button),
                  frame.insetBy(dx: -3, dy: -3).contains(point)
            else { continue }
            return ButtonFrame(button: button,
                               frame: frame,
                               allowsNativeFallback: entry.allowsNativeFallback)
        }
        return nil
    }

    // Some apps commit Accessibility size changes with a short delay, so reading
    // the frame right after setting it can still return the old value. Give the
    // window a grace period before deciding the app refused the frame; restoring
    // on a stale read is what used to leave a window moved to the screen edge
    // without ever growing. The wait lives in frameAnimations so a new animation
    // for the same window cancels a pending settle instead of fighting it.
    private func settleFrame(_ target: AXFrame,
                             on window: AXUIElement,
                             windowID: CGWindowID,
                             fallback: AXFrame,
                             attempt: Int,
                             completion: @escaping (Bool) -> Void) {
        guard applyFrame(target, on: window) else {
            restoreFrame(fallback, on: window)
            completion(false)
            return
        }
        if let actual = frame(of: window),
           WindowMaximizerSupport.overshoots(actual.size, target: target.size) {
            _ = applyFrame(AXFrame(origin: WindowMaximizerSupport.approachOrigin(for: target.origin,
                                                                                 tolerance: frameTolerance),
                                   size: target.size),
                           on: window)
            _ = applyFrame(target, on: window)
        }
        if let actual = frame(of: window), actual.isClose(to: target, tolerance: frameTolerance) {
            completion(true)
            return
        }
        guard attempt < 2 else {
            restoreFrame(fallback, on: window)
            completion(false)
            return
        }
        let timer = Timer(timeInterval: 0.15, repeats: false) { [weak self] _ in
            guard let self else {
                completion(false)
                return
            }
            self.frameAnimations[windowID] = nil
            if let actual = self.frame(of: window), actual.isClose(to: target, tolerance: self.frameTolerance) {
                completion(true)
            } else {
                self.settleFrame(target, on: window, windowID: windowID,
                                 fallback: fallback, attempt: attempt + 1, completion: completion)
            }
        }
        frameAnimations[windowID] = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func applyFrame(_ frame: AXFrame, on window: AXUIElement) -> Bool {
        let positioned = setPosition(frame.origin, on: window)
        let sized = setSize(frame.size, on: window)
        let repositioned = positioned && setPosition(frame.origin, on: window)
        return positioned && sized && repositioned
    }

    private func restoreFrame(_ frame: AXFrame?, on window: AXUIElement) {
        guard let frame else { return }
        _ = setPosition(frame.origin, on: window)
        _ = setSize(frame.size, on: window)
        _ = setPosition(frame.origin, on: window)
    }

    private func pressNativeButtonIfSafe(_ target: ClickTarget) {
        guard target.allowsNativeFallback else { return }
        AXUIElementPerformAction(target.button, kAXPressAction as CFString)
    }

    private func setPosition(_ point: CGPoint, on element: AXUIElement) -> Bool {
        var point = point
        guard let value = AXValueCreate(.cgPoint, &point) else { return false }
        return AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, value) == .success
    }

    private func setSize(_ size: CGSize, on element: AXUIElement) -> Bool {
        var size = size
        guard let value = AXValueCreate(.cgSize, &size) else { return false }
        return AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, value) == .success
    }

    private func frame(of element: AXUIElement) -> AXFrame? {
        guard let origin = pointAttribute(element, kAXPositionAttribute as String),
              let size = sizeAttribute(element, kAXSizeAttribute as String),
              size.width > 0,
              size.height > 0
        else { return nil }
        return AXFrame(origin: origin, size: size)
    }

    private func pointAttribute(_ element: AXUIElement, _ attribute: String) -> CGPoint? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value,
              CFGetTypeID(value) == AXValueGetTypeID()
        else { return nil }
        let axValue = value as! AXValue
        guard AXValueGetType(axValue) == .cgPoint else { return nil }
        var point = CGPoint.zero
        guard AXValueGetValue(axValue, .cgPoint, &point) else { return nil }
        return point
    }

    private func sizeAttribute(_ element: AXUIElement, _ attribute: String) -> CGSize? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value,
              CFGetTypeID(value) == AXValueGetTypeID()
        else { return nil }
        let axValue = value as! AXValue
        guard AXValueGetType(axValue) == .cgSize else { return nil }
        var size = CGSize.zero
        guard AXValueGetValue(axValue, .cgSize, &size) else { return nil }
        return size
    }

    private func elementAttribute(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value,
              CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        return (value as! AXUIElement)
    }

    private func pid(of element: AXUIElement) -> pid_t? {
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        return pid == 0 ? nil : pid
    }

    private func role(of element: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &value) == .success
        else { return nil }
        return value as? String
    }

    private func boolAttribute(_ element: AXUIElement, _ attribute: String, default defaultValue: Bool = false) -> Bool {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value
        else { return defaultValue }
        return (value as? Bool) ?? defaultValue
    }

    private func bestScreen(for frame: AXFrame) -> NSScreen? {
        let appKitFrame = appKitFrame(fromAX: frame)
        return NSScreen.screens.max { lhs, rhs in
            lhs.frame.intersection(appKitFrame).area < rhs.frame.intersection(appKitFrame).area
        } ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func axFrame(fromAppKit rect: NSRect) -> AXFrame {
        AXFrame(origin: CGPoint(x: rect.minX, y: menuBarScreenTopY - rect.maxY),
                size: rect.size)
    }

    private func appKitFrame(fromAX frame: AXFrame) -> NSRect {
        NSRect(x: frame.origin.x,
               y: menuBarScreenTopY - frame.origin.y - frame.size.height,
               width: frame.size.width,
               height: frame.size.height)
    }

    private var menuBarScreenTopY: CGFloat {
        let menuBarScreen = NSScreen.screens.first {
            abs($0.frame.minX) < 0.5 && abs($0.frame.minY) < 0.5
        }
        return (menuBarScreen ?? NSScreen.main ?? NSScreen.screens.first)?.frame.maxY ?? 0
    }
}

private struct ClickTarget {
    let kind: TrafficLightButton
    let window: AXUIElement
    let button: AXUIElement
    let windowID: CGWindowID
    let frame: AXFrame
    let buttonFrame: AXFrame
    let allowsNativeFallback: Bool

    func acceptsMouseUp(at point: CGPoint, tolerance: CGFloat) -> Bool {
        buttonFrame.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
    }
}

private struct ButtonFrame {
    let button: AXUIElement
    let frame: AXFrame
    let allowsNativeFallback: Bool
}

private struct AXFrame: Equatable {
    var origin: CGPoint
    var size: CGSize

    var minX: CGFloat { origin.x }
    var minY: CGFloat { origin.y }
    var maxX: CGFloat { origin.x + size.width }
    var maxY: CGFloat { origin.y + size.height }

    func contains(_ point: CGPoint) -> Bool {
        point.x >= minX && point.x <= maxX && point.y >= minY && point.y <= maxY
    }

    func insetBy(dx: CGFloat, dy: CGFloat) -> AXFrame {
        AXFrame(origin: CGPoint(x: origin.x + dx, y: origin.y + dy),
                size: CGSize(width: size.width - dx * 2, height: size.height - dy * 2))
    }

    func isClose(to other: AXFrame, tolerance: CGFloat) -> Bool {
        abs(origin.x - other.origin.x) <= tolerance
            && abs(origin.y - other.origin.y) <= tolerance
            && abs(size.width - other.size.width) <= tolerance
            && abs(size.height - other.size.height) <= tolerance
    }

    func interpolated(to other: AXFrame, progress: CGFloat) -> AXFrame {
        AXFrame(origin: CGPoint(x: origin.x + (other.origin.x - origin.x) * progress,
                                y: origin.y + (other.origin.y - origin.y) * progress),
                size: CGSize(width: size.width + (other.size.width - size.width) * progress,
                             height: size.height + (other.size.height - size.height) * progress))
    }
}

private extension NSRect {
    var area: CGFloat {
        guard !isNull, !isEmpty else { return 0 }
        return width * height
    }
}
