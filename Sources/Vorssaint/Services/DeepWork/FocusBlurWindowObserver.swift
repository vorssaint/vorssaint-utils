// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices

/// Reports window changes inside one app, such as ⌘` or the Window menu
/// switching between two windows of the same app, which raise no application
/// activation. It needs Accessibility. At most one app is watched at a time,
/// and `detach()` removes the run loop source and releases the observer, which
/// ends its notifications without another call into an app that may be hung.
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
    /// The app that last refused, and when to ask it again. Each try can block
    /// on a hung app until the messaging timeout.
    private var failure: (pid: pid_t, retryAt: TimeInterval)?
    private static let retryInterval: TimeInterval = 5
    private(set) var attachedPID: pid_t?

    var isAttached: Bool { observer != nil }

    /// Watches `pid`, replacing any earlier app. Returns false when Accessibility
    /// is missing or the app refuses, so the caller can fall back to polling.
    @discardableResult
    func attach(to pid: pid_t) -> Bool {
        if attachedPID == pid, observer != nil { return true }
        detach()
        guard AXIsProcessTrusted(), pid != ProcessInfo.processInfo.processIdentifier else { return false }
        let now = ProcessInfo.processInfo.systemUptime
        if let failure, failure.pid == pid, now < failure.retryAt { return false }
        failure = (pid, now + Self.retryInterval)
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
        for name in Self.notifications {
            switch AXObserverAddNotification(created, app, name as CFString, context) {
            case .success: attached = true
            // Not answering: a partial watch would miss switches, so poll instead.
            case .cannotComplete: return false
            default: break
            }
        }
        guard attached else { return false }
        failure = nil
        observer = created
        attachedPID = pid
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
        return true
    }

    func detach() {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        observer = nil
        attachedPID = nil
    }

    /// Lets the next `attach` ask at once, for an app that was just activated.
    func forgetFailure() { failure = nil }

    deinit { detach() }
}
