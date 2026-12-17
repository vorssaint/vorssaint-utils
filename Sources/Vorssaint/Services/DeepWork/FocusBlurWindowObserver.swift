// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices

/// Reports window changes inside one app, such as ⌘` or the Window menu
/// switching between two windows of the same app, which raise no application
/// activation. It needs Accessibility. At most one app is watched at a time,
/// and `detach()` removes the run loop source and every notification.
final class FocusBlurWindowObserver {
    /// The notifications that can change which window should stay sharp.
    static let notifications: [String] = [
        kAXFocusedWindowChangedNotification,
        kAXMainWindowChangedNotification,
        kAXWindowCreatedNotification,
        kAXWindowMiniaturizedNotification,
        kAXWindowDeminiaturizedNotification,
    ]

    var onChange: (() -> Void)?

    private var observer: AXObserver?
    private var application: AXUIElement?
    private(set) var attachedPID: pid_t?

    var isAttached: Bool { observer != nil }

    /// Watches `pid`, replacing any earlier app. Returns false when Accessibility
    /// is missing or the app refuses, so the caller can fall back to polling.
    @discardableResult
    func attach(to pid: pid_t) -> Bool {
        if attachedPID == pid, observer != nil { return true }
        detach()
        guard AXIsProcessTrusted(), pid != ProcessInfo.processInfo.processIdentifier else { return false }
        var created: AXObserver?
        let callback: AXObserverCallback = { _, _, _, context in
            guard let context else { return }
            Unmanaged<FocusBlurWindowObserver>.fromOpaque(context).takeUnretainedValue().onChange?()
        }
        guard AXObserverCreate(pid, callback, &created) == .success, let created else { return false }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.1)
        let context = Unmanaged.passUnretained(self).toOpaque()
        var attached = false
        for name in Self.notifications
        where AXObserverAddNotification(created, app, name as CFString, context) == .success {
            attached = true
        }
        guard attached else { return false }
        observer = created
        application = app
        attachedPID = pid
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
        return true
    }

    func detach() {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            if let application {
                for name in Self.notifications {
                    AXObserverRemoveNotification(observer, application, name as CFString)
                }
            }
        }
        observer = nil
        application = nil
        attachedPID = nil
    }

    deinit { detach() }
}
