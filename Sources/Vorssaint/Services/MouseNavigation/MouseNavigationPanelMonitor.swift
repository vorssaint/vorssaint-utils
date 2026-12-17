// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import ApplicationServices
import Foundation

/// The tap must decide whether a browser keeps the original Down before
/// returning it. Observe just the front app and never wait for it in the tap.
final class MouseNavigationPanelMonitor {
    typealias Panel = MouseNavigationSupport.FilePanel

    private let queue = DispatchQueue(label: "com.vorssaint.mouse-navigation.focus", qos: .userInitiated)
    private var observer: AXObserver?
    private var watchedPID: pid_t?
    private var refresh: DispatchWorkItem?
    private(set) var panel: Panel?
    private var revision = 0
    private var observesFocus = false
    private var readFailed = false
    private var lastRetry: TimeInterval = -.infinity

    func watch(_ pid: pid_t?) {
        invalidate()
        watchedPID = pid
        observesFocus = false
        lastRetry = -.infinity
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            self.observer = nil
        }
        guard let pid, pid > 0 else { return }
        var created: AXObserver?
        guard AXObserverCreate(pid, { observer, _, _, context in
            guard let context else { return }
            let monitor = Unmanaged<MouseNavigationPanelMonitor>.fromOpaque(context).takeUnretainedValue()
            guard let current = monitor.observer, CFEqual(current, observer),
                  let pid = monitor.watchedPID else { return }
            monitor.update(pid)
        }, &created) == .success, let created else {
            update(pid)
            return
        }
        observer = created
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
        queue.async { [weak self] in
            guard let self else { return }
            let app = AXUIElementCreateApplication(pid)
            guard AXUIElementSetMessagingTimeout(app, 0.03) == .success else { return }
            for name in [kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification,
                         kAXWindowCreatedNotification, kAXSheetCreatedNotification] {
                let result = AXObserverAddNotification(created, app, name as CFString,
                                                       Unmanaged.passUnretained(self).toOpaque())
                if name == kAXFocusedWindowChangedNotification, result == .success {
                    DispatchQueue.main.async { [weak self] in
                        guard let self, let current = self.observer, CFEqual(current, created) else { return }
                        self.observesFocus = true
                    }
                }
                if result == .cannotComplete { break }
            }
        }
        update(pid)
    }

    /// A missed dismissal can leave the old number cached. Let this click
    /// through and repair the cache off the tap. Without a working observer
    /// retry on demand, never on a timer or on every drag.
    func retryIfNeeded(_ pid: pid_t) {
        guard pid == watchedPID, refresh == nil, panel != nil || !observesFocus || readFailed else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastRetry >= 0.5 else { return }
        lastRetry = now
        update(pid)
    }

    private func invalidate() {
        revision &+= 1
        panel = nil
        refresh?.cancel()
        refresh = nil
    }

    private func update(_ pid: pid_t) {
        invalidate()
        let token = revision
        let work = DispatchWorkItem { [weak self, observer] in
            let result = Self.read(pid)
            if let observer, let result, result.panel != nil, let self {
                AXObserverAddNotification(observer, result.element, kAXUIElementDestroyedNotification as CFString,
                                          Unmanaged.passUnretained(self).toOpaque())
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.revision == token else { return }
                self.panel = result?.panel
                self.readFailed = result == nil
                self.refresh = nil
            }
        }
        refresh = work
        queue.async(execute: work)
    }

    /// A failed read is distinct from a normal window without an identifier.
    struct Focus {
        let element: AXUIElement
        let windowID: CGWindowID?
        let panel: Panel?
    }

    /// The click asking is already swallowed. A focus change in the same app
    /// while the answer is on its way asks once more instead of losing it.
    func verify(_ pid: pid_t, asksAgain: Bool = true, then completion: @escaping (Focus?) -> Void) {
        let token = revision
        queue.async { [weak self] in
            let result = Self.read(pid)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                guard token == self.revision else {
                    if asksAgain, pid == self.watchedPID { self.verify(pid, asksAgain: false, then: completion) }
                    return
                }
                self.panel = result?.panel
                self.readFailed = result == nil
                completion(result)
            }
        }
    }

    private enum ReadError: Error { case unavailable }

    /// Read identity only. A sheet may be the focused window itself, or the
    /// top-level element of the focused control inside its parent window.
    private static func read(_ pid: pid_t) -> Focus? {
        func attribute(_ name: String, of element: AXUIElement) throws -> CFTypeRef? {
            var value: CFTypeRef?
            switch AXUIElementCopyAttributeValue(element, name as CFString, &value) {
            case .success: return value
            case .noValue, .attributeUnsupported: return nil
            default: throw ReadError.unavailable
            }
        }
        func element(_ name: String, of parent: AXUIElement, hostedControl: Bool = false) throws -> AXUIElement? {
            guard let value = try attribute(name, of: parent) else { return nil }
            guard CFGetTypeID(value) == AXUIElementGetTypeID() else { throw ReadError.unavailable }
            let result = value as! AXUIElement
            var owner: pid_t = 0
            guard AXUIElementGetPid(result, &owner) == .success, owner > 0 else { throw ReadError.unavailable }
            // A native panel can host a control from another process. Never
            // query that process or use it to establish the panel's identity.
            if owner != pid && hostedControl { return nil }
            guard owner == pid, AXUIElementSetMessagingTimeout(result, 0.03) == .success
            else { throw ReadError.unavailable }
            return result
        }
        func parentWindow(of sheet: AXUIElement) throws -> AXUIElement? {
            try element(kAXWindowAttribute, of: sheet) ?? element(kAXParentAttribute, of: sheet)
        }
        do {
            let app = AXUIElementCreateApplication(pid)
            guard AXUIElementSetMessagingTimeout(app, 0.03) == .success,
                  let window = try element(kAXFocusedWindowAttribute, of: app) else { return nil }
            guard var role = try attribute(kAXRoleAttribute, of: window) as? String,
                  role == kAXWindowRole || role == kAXSheetRole else { return nil }
            var target = window
            var identifier = try attribute(kAXIdentifierAttribute, of: window) as? String
            let direct = MouseNavigationSupport.isFilePanel(identifier: identifier)
            if let control = try element(kAXFocusedUIElementAttribute, of: app, hostedControl: direct),
               let top = try element(kAXTopLevelUIElementAttribute, of: control), !CFEqual(top, window) {
                let topRole = try attribute(kAXRoleAttribute, of: top) as? String
                if topRole == kAXSheetRole, let parent = try parentWindow(of: top),
                   CFEqual(parent, window) {
                    target = top
                    role = kAXSheetRole
                    identifier = try attribute(kAXIdentifierAttribute, of: top) as? String
                } else {
                    guard direct, role == kAXSheetRole, topRole == kAXWindowRole,
                          let parent = try parentWindow(of: window), CFEqual(parent, top)
                    else { return nil }
                }
            }
            var id = AXWindowResolver.windowID(for: target)
            guard MouseNavigationSupport.isFilePanel(identifier: identifier) else {
                return Focus(element: target, windowID: id, panel: nil)
            }
            if id == nil, role == kAXSheetRole, let parent = try parentWindow(of: target) {
                id = AXWindowResolver.windowID(for: parent)
            }
            guard let panel = Panel(pid: pid, windowID: id, identifier: identifier, element: target)
            else { return nil }
            return Focus(element: target, windowID: id, panel: panel)
        } catch {
            return nil
        }
    }
}
