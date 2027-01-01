// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

/// Tracks the on-screen frame of the Dock's stack grid. The grid is the one
/// Dock surface that reads local mouse-wheel input before the annotated event
/// tap can change it, so its wheel events have to be turned at the HID stage.
///
/// When a stack opens as a grid, the Dock makes an `AXGrid` inside an
/// `AXScrollArea` the focused element under one of its own dock items. A
/// focused-element observer refreshes the frame immediately; a slower poll
/// confirms that the grid is still in the Dock's accessibility tree and catches
/// missed notifications or a restarted Dock. The HID tap only reads the cached
/// frame under a lock and never asks Accessibility itself.
final class DockStackGridTracker {
    static let shared = DockStackGridTracker()

    private let frameLock = NSLock()
    private var gridFrame: CGRect?

    /// The tracker thread lives for the process; start and stop only schedule
    /// work on it. That keeps an AX call that is slow to return from leaving
    /// two threads owning the same observer when the feature is toggled.
    private let controlLock = NSLock()
    private var watching = false
    private var trackerLoop: CFRunLoop?

    // Tracker thread only.
    private var observer: AXObserver?
    private var observedPID: pid_t = 0
    private var dockApplication: AXUIElement?
    private var pollTimer: Timer?

    private init() {}

    /// Whether `point` (CoreGraphics screen coordinates, origin top left) is
    /// inside the currently open stack grid.
    func contains(_ point: CGPoint) -> Bool {
        frameLock.withLock {
            guard let frame = gridFrame else { return false }
            return point.x >= frame.minX && point.x <= frame.maxX
                && point.y >= frame.minY && point.y <= frame.maxY
        }
    }

    /// Starts or stops tracking the grid. Called with installing and removing
    /// the scroll taps.
    func setWatching(_ wanted: Bool) {
        controlLock.lock()
        let changed = watching != wanted
        watching = wanted
        controlLock.unlock()
        guard changed else { return }

        let loop = ensureTrackerThread()
        if wanted {
            clearFrame()
            CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue) { [weak self] in
                self?.startOnThread()
            }
        } else {
            // Stop acting on the old rectangle at once, even if the tracker
            // thread is still waiting for a slow Dock accessibility call.
            clearFrame()
            CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue) { [weak self] in
                self?.stopOnThread()
            }
        }
        CFRunLoopWakeUp(loop)
    }

    private func ensureTrackerThread() -> CFRunLoop {
        controlLock.lock()
        if let trackerLoop {
            controlLock.unlock()
            return trackerLoop
        }
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [weak self] in
            guard let self else {
                ready.signal()
                return
            }
            let loop = CFRunLoopGetCurrent()!
            self.controlLock.withLock { self.trackerLoop = loop }
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "Vorssaint Dock Stack Grid"
        thread.qualityOfService = QualityOfService.utility
        thread.start()
        controlLock.unlock()
        ready.wait()
        return controlLock.withLock { trackerLoop! }
    }

    private var isWatching: Bool { controlLock.withLock { watching } }

    private func startOnThread() {
        guard isWatching else { return }
        refreshOnThread()
        guard pollTimer == nil else { return }
        let timer = Timer(timeInterval: 0.75, repeats: true) { [weak self] _ in
            guard let self, self.isWatching else { return }
            self.refreshOnThread()
        }
        CFRunLoopAddTimer(CFRunLoopGetCurrent(), timer, .commonModes)
        pollTimer = timer
    }

    private func stopOnThread() {
        pollTimer?.invalidate()
        pollTimer = nil
        removeObserverOnThread()
        clearFrame()
    }

    /// Runs only on the tracker's own run loop, so the observer, its
    /// application element and the poll timer need no further locking.
    private func refreshOnThread() {
        guard isWatching else {
            clearFrame()
            return
        }
        guard ensureObserverOnThread() else {
            clearFrame()
            return
        }
        guard let dockApplication else {
            clearFrame()
            return
        }
        var focusedValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            dockApplication, kAXFocusedUIElementAttribute as CFString, &focusedValue
        ) == .success, let focusedValue else {
            clearFrame()
            return
        }
        let focused = unsafeBitCast(focusedValue, to: AXUIElement.self)
        Self.harden(focused)
        // A focused grid is the fast signal that a stack grid is open. Only
        // while that holds do we scan the Dock tree and take the rectangle
        // from a grid actually present there, so a stale focused element can
        // never leave a rectangle over ordinary windows.
        guard Self.gridFrame(from: focused) != nil else {
            clearFrame()
            return
        }
        updateFrame(Self.openGridFrame(in: dockApplication))
    }

    private func ensureObserverOnThread() -> Bool {
        let pid = NSRunningApplication.runningApplications(
            withBundleIdentifier: MouseAppExceptionSupport.dockBundleID
        ).first?.processIdentifier ?? 0
        guard pid > 0 else {
            removeObserverOnThread()
            return false
        }
        if pid == observedPID, observer != nil { return true }
        removeObserverOnThread()
        var created: AXObserver?
        guard AXObserverCreate(pid, Self.observerCallback, &created) == .success,
              let created else { return false }
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, 0.5)
        let source = AXObserverGetRunLoopSource(created)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
        AXObserverAddNotification(
            created, application, kAXFocusedUIElementChangedNotification as CFString,
            Unmanaged.passUnretained(self).toOpaque()
        )
        observer = created
        observedPID = pid
        dockApplication = application
        return true
    }

    private func removeObserverOnThread() {
        if let observer, let dockApplication {
            AXObserverRemoveNotification(
                observer, dockApplication, kAXFocusedUIElementChangedNotification as CFString)
            CFRunLoopRemoveSource(
                CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        observer = nil
        observedPID = 0
        dockApplication = nil
    }

    private static let observerCallback: AXObserverCallback = { _, _, _, refcon in
        guard let refcon else { return }
        let tracker = Unmanaged<DockStackGridTracker>.fromOpaque(refcon).takeUnretainedValue()
        tracker.refreshOnThread()
    }

    /// The focused element is inside a grid when its ancestor chain reaches an
    /// `AXGrid` and then the containing dock item.
    private static func gridFrame(from focused: AXUIElement) -> CGRect? {
        var current: AXUIElement? = focused
        var sawGrid = false
        for _ in 0..<8 {
            guard let element = current else { break }
            harden(element)
            let role = stringAttribute(element, kAXRoleAttribute) ?? ""
            if role == "AXGrid" { sawGrid = true }
            if role == "AXDockItem" { break }
            current = elementAttribute(element, kAXParentAttribute)
        }
        return sawGrid ? .zero : nil
    }

    /// Scans the Dock's own items for a grid group. Run only after the focused
    /// element already says a grid is open, so the ordinary pointer path pays
    /// nothing and a stale focused element cannot pin a rectangle in place.
    private static func openGridFrame(in application: AXUIElement) -> CGRect? {
        for top in children(of: application) {
            guard stringAttribute(top, kAXRoleAttribute) == "AXList" else { continue }
            for item in children(of: top)
            where stringAttribute(item, kAXRoleAttribute) == "AXDockItem" {
                for group in children(of: item)
                where stringAttribute(group, kAXRoleAttribute) == "AXGroup" {
                    for content in children(of: group)
                    where stringAttribute(content, kAXRoleAttribute) == "AXScrollArea" {
                        if let frame = frame(of: content) { return frame }
                    }
                }
            }
        }
        return nil
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        harden(element)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element, kAXChildrenAttribute as CFString, &value
        ) == .success, let value else { return [] }
        return value as? [AXUIElement] ?? []
    }

    private static func stringAttribute(_ element: AXUIElement, _ attribute: String) -> String? {
        harden(element)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value else { return nil }
        return value as? String
    }

    private static func elementAttribute(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        harden(element)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value else { return nil }
        return unsafeBitCast(value, to: AXUIElement.self)
    }

    private static func frame(of element: AXUIElement) -> CGRect? {
        harden(element)
        var positionValue: CFTypeRef?
        var sizeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element, kAXPositionAttribute as CFString, &positionValue
        ) == .success, let positionValue,
              AXUIElementCopyAttributeValue(
                element, kAXSizeAttribute as CFString, &sizeValue
              ) == .success, let sizeValue,
              CFGetTypeID(positionValue) == AXValueGetTypeID(),
              CFGetTypeID(sizeValue) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(unsafeBitCast(positionValue, to: AXValue.self), .cgPoint, &origin),
              AXValueGetValue(unsafeBitCast(sizeValue, to: AXValue.self), .cgSize, &size),
              origin.x.isFinite, origin.y.isFinite, size.width.isFinite, size.height.isFinite,
              size.width > 0, size.height > 0 else { return nil }
        return CGRect(origin: origin, size: size)
    }

    private static func harden(_ element: AXUIElement) {
        AXUIElementSetMessagingTimeout(element, 0.5)
    }

    private func updateFrame(_ frame: CGRect?) {
        frameLock.withLock { gridFrame = frame }
    }

    private func clearFrame() {
        updateFrame(nil)
    }
}
