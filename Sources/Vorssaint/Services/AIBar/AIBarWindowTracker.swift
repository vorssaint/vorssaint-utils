// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices

/// Follows the front Finder window while the AI Bar is open, so the strip can
/// stay hooked to its bottom edge. It exists only between `start()` and
/// `stop()`: nothing is observed, polled or cached before or after.
///
/// Everything runs on the main thread: the observer's source is on the main
/// run loop and `start()` and `stop()` are called from the service.
final class AIBarWindowTracker {
    private let onChange: (NSRect?) -> Void
    private var observer: AXObserver?
    private var application: AXUIElement?
    private var window: AXUIElement?
    /// Held while observing so the C callback can never see a freed tracker.
    private var retainedSelf: Unmanaged<AIBarWindowTracker>?

    private static let messagingTimeout: Float = 0.25
    private static let windowNotifications = [
        kAXMovedNotification, kAXResizedNotification, kAXUIElementDestroyedNotification,
        kAXWindowMiniaturizedNotification,
    ]

    /// `onChange` gets the window's frame in AppKit coordinates, and nil once
    /// the tracked window is closed or minimized.
    init(onChange: @escaping (NSRect?) -> Void) {
        self.onChange = onChange
    }

    /// Starts following Finder's front window and reports its frame at once.
    /// False, with nothing left registered, when Accessibility is not granted,
    /// Finder is not running or it has no standard window in front.
    func start() -> Bool {
        stop()
        guard AXIsProcessTrusted(),
              let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first
        else { return false }
        let pid = finder.processIdentifier
        let application = AXUIElementCreateApplication(pid)
        // A busy Finder must not hold the bar for the default timeout.
        AXUIElementSetMessagingTimeout(application, Self.messagingTimeout)
        var created: AXObserver?
        guard AXObserverCreate(pid, Self.callback, &created) == .success, let created else { return false }

        let reference = Unmanaged.passRetained(self)
        retainedSelf = reference
        observer = created
        self.application = application
        AXObserverAddNotification(created, application, kAXFocusedWindowChangedNotification as CFString,
                                  reference.toOpaque())
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
        guard attach() else {
            stop()
            return false
        }
        return true
    }

    /// Idempotent. No call to `onChange` follows it.
    func stop() {
        if let observer {
            detachWindow()
            if let application {
                AXObserverRemoveNotification(observer, application, kAXFocusedWindowChangedNotification as CFString)
            }
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        observer = nil
        application = nil
        window = nil
        retainedSelf?.release()
        retainedSelf = nil
    }

    // MARK: Window

    /// Moves the observation to Finder's front standard window and reports it.
    private func attach() -> Bool {
        detachWindow()
        guard let observer, let application, let candidate = Self.frontStandardWindow(of: application),
              let frame = Self.frame(of: candidate), let reference = retainedSelf else { return false }
        window = candidate
        for notification in Self.windowNotifications {
            AXObserverAddNotification(observer, candidate, notification as CFString, reference.toOpaque())
        }
        onChange(frame)
        return true
    }

    private func detachWindow() {
        if let observer, let window {
            for notification in Self.windowNotifications {
                AXObserverRemoveNotification(observer, window, notification as CFString)
            }
        }
        window = nil
    }

    private func handle(_ notification: String) {
        guard observer != nil else { return }
        switch notification {
        case kAXMovedNotification, kAXResizedNotification:
            if let window, let frame = Self.frame(of: window) { onChange(frame) }
        case kAXFocusedWindowChangedNotification:
            if !attach() { onChange(nil) }
        default:
            // Closed or minimized.
            detachWindow()
            onChange(nil)
        }
    }

    private static let callback: AXObserverCallback = { _, _, notification, reference in
        guard let reference else { return }
        Unmanaged<AIBarWindowTracker>.fromOpaque(reference).takeUnretainedValue().handle(notification as String)
    }

    // MARK: Accessibility reads

    private static func frontStandardWindow(of application: AXUIElement) -> AXUIElement? {
        for attribute in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(application, attribute as CFString, &value) == .success,
                  let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { continue }
            let candidate = value as! AXUIElement
            if string(candidate, kAXRoleAttribute) == kAXWindowRole,
               string(candidate, kAXSubroleAttribute) == kAXStandardWindowSubrole,
               !flag(candidate, kAXMinimizedAttribute) {
                return candidate
            }
        }
        return nil
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    private static func flag(_ element: AXUIElement, _ attribute: String) -> Bool {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return false }
        return (value as? Bool) ?? false
    }

    private static func frame(of window: AXUIElement) -> NSRect? {
        var position: CFTypeRef?
        var size: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &position) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &size) == .success,
              let position, let size,
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID(),
              let primaryHeight = NSScreen.screens.first?.frame.height else { return nil }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &origin),
              AXValueGetValue(size as! AXValue, .cgSize, &extent),
              extent.width > 0, extent.height > 0 else { return nil }
        return AIBarPlacement.appKitFrame(topLeft: origin, size: extent, primaryHeight: primaryHeight)
    }
}
