// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import Combine

/// Before macOS 27 the Dock posts accessibility notifications as Mission
/// Control, App Exposé and Show Desktop open and close. While they are
/// observed, a resting island reads the window list when one arrives rather
/// than four times a second. macOS 27 draws the overview from WindowManager
/// and is left to polling, as is any session without Accessibility or with
/// a Dock that refuses one of the notifications. The Dock is an agent app, so
/// NSWorkspace posts no launch or termination notice for it; its restarts are
/// followed through the running-applications list instead.
final class NotchOverviewEvents {
    static let shared = NotchOverviewEvents()
    static var observing: Bool { shared.observer != nil }

    /// Ends one island's interest; the Dock is released with the last one.
    final class Subscription {
        fileprivate var cancel: (() -> Void)?
        func invalidate() { cancel?(); cancel = nil }
        deinit { invalidate() }
    }

    private static let dockBundleID = "com.apple.dock"
    private static let notifications = ["AXExposeShowAllWindows", "AXExposeShowFrontWindows",
                                        "AXExposeShowDesktop", "AXExposeExit"]
    private var handlers: [UUID: () -> Void] = [:]
    private var observer: AXObserver?
    private var pid: pid_t?
    private var runningApplications: NSKeyValueObservation?
    private var permission: AnyCancellable?
    private var trusted = false
    private var retry: DispatchWorkItem?
    private var attempts = 0
    private var attemptedPID: pid_t?
    private static let maximumAttempts = 10

    private init() {}

    /// The handler runs on the main thread for every overview transition and
    /// whenever observation starts or stops, so the island can re-read once.
    func subscribe(_ handler: @escaping () -> Void) -> Subscription {
        let id = UUID()
        handlers[id] = handler
        if handlers.count == 1 { start() }
        let subscription = Subscription()
        subscription.cancel = { [weak self] in
            guard let self, self.handlers.removeValue(forKey: id) != nil, self.handlers.isEmpty else { return }
            self.stop()
        }
        return subscription
    }

    private var supported: Bool {
        if #available(macOS 27, *) { return false }
        return true
    }

    private func start() {
        guard supported else { return }
        runningApplications = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
            DispatchQueue.main.async { self?.attach() }
        }
        permission = Permissions.shared.$accessibility.removeDuplicates().sink { [weak self] trusted in
            self?.trusted = trusted
            self?.attach()
        }
    }

    private func stop() {
        runningApplications = nil
        permission = nil
        detach()
    }

    private func attach() {
        let dock = NSRunningApplication.runningApplications(withBundleIdentifier: Self.dockBundleID)
            .first { !$0.isTerminated }?.processIdentifier
        let next = trusted && !handlers.isEmpty ? dock : nil
        guard next != pid else { return }
        cancelRetry()
        release()
        if next != attemptedPID {
            attemptedPID = next
            attempts = 0
        }
        if let next {
            if let created = observe(next) {
                pid = next
                observer = created
            } else {
                scheduleRetry()
            }
        }
        notify()
    }

    /// A Dock that has just launched can refuse registrations until it has
    /// finished starting; polling covers the gap until a retry succeeds.
    private func scheduleRetry() {
        guard attempts < Self.maximumAttempts else { return }
        attempts += 1
        let work = DispatchWorkItem { [weak self] in
            self?.retry = nil
            self?.attach()
        }
        retry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private func cancelRetry() {
        retry?.cancel()
        retry = nil
    }

    private func observe(_ pid: pid_t) -> AXObserver? {
        var created: AXObserver?
        let callback: AXObserverCallback = { _, _, _, context in
            guard let context else { return }
            Unmanaged<NotchOverviewEvents>.fromOpaque(context).takeUnretainedValue().notify()
        }
        guard AXObserverCreate(pid, callback, &created) == .success, let created else { return nil }
        let dock = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(dock, 0.1)
        let context = Unmanaged.passUnretained(self).toOpaque()
        let attached = Self.notifications.filter {
            AXObserverAddNotification(created, dock, $0 as CFString, context) == .success
        }
        guard attached.count == Self.notifications.count else {
            attached.forEach { AXObserverRemoveNotification(created, dock, $0 as CFString) }
            return nil
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
        return created
    }

    private func detach() {
        cancelRetry()
        attemptedPID = nil
        guard observer != nil else { return }
        release()
        notify()
    }

    private func release() {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        observer = nil
        pid = nil
    }

    private func notify() {
        handlers.values.forEach { $0() }
    }
}
