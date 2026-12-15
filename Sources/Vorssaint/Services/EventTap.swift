// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// One event tap, created, served and handed back the same way everywhere.
///
/// Every tap here exists to filter one feature's events, and every one of them
/// is disabled by the window server on a timeout or a lock. Re-arming is the
/// part a feature forgets, and a forgotten re-arm silently kills it until the
/// next preference sync. This type makes the decision explicit once: the owner
/// supplies a mask, a handler and a `rearm` policy, and the tap answers every
/// disabling notice with that policy or with "my owner stopped me, leave it".
///
/// One instance is one tap lifetime. `stop()` ends it, and a stopped tap
/// refuses to be installed or re-armed again; an owner that wants the feature
/// back makes a new instance from the same preferences.
///
/// Main thread only: the handler runs there, while the port is served by the
/// relay thread of `MainHandledTap`, so an event is never held for longer than
/// that relay waits for the main thread. Taps whose handler runs on a thread
/// of their own are not migrated to this type yet.
final class EventTap {
    typealias Handler = (CGEventType, CGEvent) -> Unmanaged<CGEvent>?

    /// How the window server hands over a tap: the port and the run-loop
    /// source that serves it. Replaceable so a port it cannot serve can be
    /// exercised without Accessibility; the app always uses `live`.
    struct Creation {
        typealias Port = (
            _ location: CGEventTapLocation,
            _ place: CGEventTapPlacement,
            _ options: CGEventTapOptions,
            _ mask: CGEventMask,
            _ callback: @escaping MainHandledTap.Callback,
            _ userInfo: UnsafeMutableRawPointer?
        ) -> CFMachPort?

        let port: Port
        let source: (CFMachPort) -> CFRunLoopSource?
        let setEnabled: (CFMachPort, Bool) -> Void

        static let live = Creation(
            port: { location, place, options, mask, callback, userInfo in
                MainHandledTap.create(
                    tap: location,
                    place: place,
                    options: options,
                    eventsOfInterest: mask,
                    callback: callback,
                    userInfo: userInfo
                )
            },
            source: { CFMachPortCreateRunLoopSource(kCFAllocatorDefault, $0, 0) },
            setEnabled: { ActiveEventTapGuard.shared.setEnabled(tap: $0, enable: $1) }
        )
    }

    private let location: CGEventTapLocation
    private let place: CGEventTapPlacement
    private let options: CGEventTapOptions
    private let mask: CGEventMask
    private let creation: Creation
    private let handler: Handler
    private let lifetime: EventTapLifetime
    /// Called on the main thread with this tap after a disabling notice tore it
    /// down, so the owner can release it before syncing again.
    private let onRearmRefused: ((EventTap) -> Void)?
    private let lock = NSLock()
    private var port: CFMachPort?
    private var source: CFRunLoopSource?

    /// `rearm` is asked on every disabling notice while the tap is owned. It
    /// has to be cheap and thread-safe for the thread serving the tap.
    init(location: CGEventTapLocation = .cgSessionEventTap,
         place: CGEventTapPlacement = .headInsertEventTap,
         options: CGEventTapOptions = .defaultTap,
         mask: CGEventMask,
         creation: Creation = .live,
         onRearmRefused: ((EventTap) -> Void)? = nil,
         handler: @escaping Handler,
         rearm: @escaping () -> Bool) {
        self.location = location
        self.place = place
        self.options = options
        self.mask = mask
        self.creation = creation
        self.onRearmRefused = onRearmRefused
        self.handler = handler
        lifetime = EventTapLifetime(rearm: rearm)
    }

    /// Creates the tap and has it served. Main thread only. A lifetime that
    /// already ended refuses to install.
    @discardableResult
    func install() -> Bool {
        guard lifetime.isActive else { return false }
        guard lock.withLock({ port }) == nil else { return true }
        guard let created = creation.port(
            location,
            place,
            options,
            mask,
            { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let tap = Unmanaged<EventTap>.fromOpaque(userInfo).takeUnretainedValue()
                return tap.receive(type: type, event: event)
            },
            Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }

        // A port no run loop serves would still be enabled and would make the
        // window server wait for an answer on every event. Nothing can be
        // served from it, so it is switched off and handed back, and
        // installation fails instead of reporting a tap that will never see
        // an event.
        guard let createdSource = creation.source(created) else {
            creation.setEnabled(created, false)
            MainHandledTap.retire(created, source: nil)
            return false
        }
        lock.withLock {
            port = created
            source = createdSource
        }
        MainHandledTap.serve(createdSource)
        creation.setEnabled(created, true)
        return true
    }

    /// Switches the tap off and hands its port back. The lifetime ends before
    /// the switch-off, so the notice that switch-off produces is not mistaken
    /// for one more reason to re-arm. Safe to call twice.
    func stop() {
        let (port, source) = lock.withLock { () -> (CFMachPort?, CFRunLoopSource?) in
            let current = (self.port, self.source)
            self.port = nil
            self.source = nil
            return current
        }
        guard lifetime.stop() || port != nil else { return }
        if let port {
            creation.setEnabled(port, false)
            MainHandledTap.retire(port, source: source)
        }
    }

    /// Whether this tap is in the event chain.
    var isInstalled: Bool { lock.withLock { port != nil } }

    /// Whether this tap can still enter the event chain. A tap its re-arm
    /// policy refused has ended its lifetime even though its port is handed
    /// back a turn later, so owners ask this rather than whether a tap exists.
    var isActive: Bool { lifetime.isActive }

    /// Runs on the main thread.
    private func receive(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        guard type == .tapDisabledByTimeout || type == .tapDisabledByUserInput else {
            return handler(type, event)
        }
        switch lifetime.recovery() {
        case .rearm:
            if let port = lock.withLock({ self.port }) {
                creation.setEnabled(port, true)
            }
        case .tearDown:
            // Invalidating the port from its own callback stack is unsafe;
            // finish this callback fail-open, then let the owner tear down.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                stop()
                onRearmRefused?(self)
            }
        case .leaveStopped:
            break
        }
        return Unmanaged.passUnretained(event)
    }
}
