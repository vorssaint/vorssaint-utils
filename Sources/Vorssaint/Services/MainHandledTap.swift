// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// Event taps whose handler belongs on the main thread, answered by a thread
/// that never waits for it without a limit.
///
/// An active tap holds each event it asked for until its callback returns, and
/// the window server holds every later click and key behind that event. A tap
/// served by the main run loop therefore ties all input, in every app, to
/// whatever the main thread is doing: a slow redraw after the display wakes
/// stops the keyboard and the mouse buttons for as long as it lasts.
///
/// A tap made here is served by its own thread. Each event is handed to the
/// main thread through `MainThreadGate`, so the handler still runs there, one
/// event at a time, and its answer is used whenever it arrives in time. When
/// the main thread does not take the event in time, the event goes on
/// untouched; while the main thread stays behind, later events go on at once.
/// Once it catches up, every tap that missed an event is told so with the same
/// notice the window server sends for a tap it switched off, which is where
/// each handler already drops what it was tracking.
///
/// Used like the calls it replaces:
/// `create` for `CGEvent.tapCreate`, `serve` for adding the source to the main
/// run loop, `retire` for removing the source and invalidating the port.
enum MainHandledTap {
    /// A tap callback as the handlers see it. The proxy is nil for notices
    /// and must only be used through `post(_:through:)`.
    typealias Callback = (
        _ proxy: CGEventTapProxy?,
        _ type: CGEventType,
        _ event: CGEvent,
        _ userInfo: UnsafeMutableRawPointer?
    ) -> Unmanaged<CGEvent>?

    /// One tap's handler, kept alive for as long as its port can deliver.
    final class Link {
        let callback: Callback
        let userInfo: UnsafeMutableRawPointer?
        let isActiveTap: Bool
        private let lock = NSLock()
        private var retired = false

        init(callback: @escaping Callback,
             userInfo: UnsafeMutableRawPointer?,
             isActiveTap: Bool = true) {
            self.callback = callback
            self.userInfo = userInfo
            self.isActiveTap = isActiveTap
        }

        var isRetired: Bool { lock.withLock { retired } }

        func retire() {
            lock.withLock { retired = true }
        }
    }

    /// The hand-over itself, apart from the window server and the thread, so
    /// it can be exercised with a main thread that is made to stall.
    final class Relay {
        typealias Posting = (CGEvent, CGEventTapProxy) -> Void

        private let schedule: MainThreadGate.Scheduler
        private let gate: MainThreadGate
        private let postThroughProxy: Posting
        private let postsLock = NSLock()
        /// What the handler now running asked to have posted ahead of its
        /// answer.
        private var posts: [(event: CGEvent, proxy: CGEventTapProxy)] = []

        init(schedule: @escaping MainThreadGate.Scheduler = MainThreadGate.runLoopScheduler,
             limits: MainThreadGate.Limits = MainThreadGate.Limits(),
             clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
             postThroughProxy: @escaping Posting = { $0.tapPostEvent($1) }) {
            self.schedule = schedule
            self.postThroughProxy = postThroughProxy
            gate = MainThreadGate(schedule: schedule, limits: limits, clock: clock) { owners in
                Relay.reportMissedEvents(to: owners)
            }
        }

        /// Answers one callback of the tap. Runs on the thread serving it.
        func receive(_ link: Link, proxy: CGEventTapProxy?, type: CGEventType,
                     event: CGEvent) -> Unmanaged<CGEvent>? {
            guard !link.isRetired else { return Unmanaged.passUnretained(event) }

            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                // Nothing waits for the answer to a notice, and the proxy is
                // gone by the time the main thread reads it.
                schedule {
                    guard !link.isRetired else { return }
                    _ = link.callback(nil, type, event, link.userInfo)
                }
                return Unmanaged.passUnretained(event)
            }

            if link.isActiveTap, !ActiveEventTapGuard.shared.noteActiveTapActivity() {
                return Unmanaged.passUnretained(event)
            }

            // What the system gets if the handler is still busy with the
            // event when the wait ends: the handler may be changing it.
            let untouched = event.copy()
            let outcome = gate.run(
                for: link,
                discardingLate: { (late: Unmanaged<CGEvent>?) in
                    // An event the handler made is owned by whoever receives
                    // it, and nobody will.
                    if let late, late.toOpaque() != Unmanaged.passUnretained(event).toOpaque() {
                        late.release()
                    }
                },
                { () -> Unmanaged<CGEvent>? in
                    guard !link.isRetired else { return Unmanaged.passUnretained(event) }
                    return link.callback(proxy, type, event, link.userInfo)
                })
            // What the handler asked to have posted ahead of its answer goes
            // out here, on the thread the proxy belongs to. Nothing more is
            // taken for this event once the wait above has ended.
            let queued = postsLock.withLock { () -> [(event: CGEvent, proxy: CGEventTapProxy)] in
                defer { posts.removeAll() }
                return posts
            }
            for post in queued {
                postThroughProxy(post.event, post.proxy)
            }
            switch outcome {
            case .completed(let verdict):
                return verdict
            case .skipped:
                return Unmanaged.passUnretained(event)
            case .overran:
                guard let untouched else { return Unmanaged.passUnretained(event) }
                return Unmanaged.passRetained(untouched)
            }
        }

        /// Has `event` posted through the tap being answered, ahead of the
        /// answer of the handler now running, if the tap's callback is still
        /// waiting for that handler. Main thread only, from inside a handler.
        ///
        /// The proxy belongs to the callback on the thread serving the tap, so
        /// the event is posted from there as soon as the handler returns.
        /// False when that thread has moved on: the proxy is gone and the
        /// event has to be posted another way.
        func post(_ event: CGEvent, through proxy: CGEventTapProxy) -> Bool {
            gate.whileAwaited {
                postsLock.withLock { posts.append((event: event, proxy: proxy)) }
            }
        }

        /// What a tap is handed along with the notice that it missed events.
        /// Like the notice the window server sends, it stands for no event:
        /// it carries no position, no sender and no marker a handler could
        /// take for one of its own.
        static func missedEventsNotice() -> CGEvent? {
            guard let notice = CGEvent(source: nil) else { return nil }
            notice.setIntegerValueField(.eventSourceUnixProcessID, value: 0)
            notice.setIntegerValueField(.eventSourceUserData, value: 0)
            return notice
        }

        /// Runs on the main thread once it caught up.
        private static func reportMissedEvents(to owners: [AnyObject]) {
            for case let link as Link in owners where !link.isRetired {
                guard let notice = missedEventsNotice() else { continue }
                _ = link.callback(nil, .tapDisabledByTimeout, notice, link.userInfo)
            }
        }
    }

    static let relay = Relay()

    /// How the window server makes the port of a tap. Replaceable so the
    /// hand-over can be exercised with a port that never enters its event
    /// chain; the app always uses `CGEvent.tapCreate`.
    typealias PortFactory = (
        _ location: CGEventTapLocation,
        _ place: CGEventTapPlacement,
        _ options: CGEventTapOptions,
        _ mask: CGEventMask,
        _ callback: CGEventTapCallBack,
        _ userInfo: UnsafeMutableRawPointer?
    ) -> CFMachPort?

    /// Creates a tap whose `callback` runs on the main thread. Takes what
    /// `CGEvent.tapCreate` takes; the port is served with `serve`.
    static func create(tap location: CGEventTapLocation,
                       place: CGEventTapPlacement,
                       options: CGEventTapOptions,
                       eventsOfInterest mask: CGEventMask,
                       callback: @escaping Callback,
                       userInfo: UnsafeMutableRawPointer?,
                       makePort: PortFactory = {
                           ActiveEventTapGuard.shared.createTap(
                               tap: $0, place: $1, options: $2,
                               eventsOfInterest: $3, callback: $4, userInfo: $5)
                       }) -> CFMachPort? {
        let link = Link(callback: callback, userInfo: userInfo, isActiveTap: options == .defaultTap)
        let retained = Unmanaged.passRetained(link)
        guard let port = makePort(
            location,
            place,
            options,
            mask,
            { proxy, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let target = Unmanaged<Link>.fromOpaque(refcon).takeUnretainedValue()
                return MainHandledTap.relay.receive(target, proxy: proxy, type: type, event: event)
            },
            retained.toOpaque()
        ) else {
            retained.release()
            return nil
        }
        linksLock.withLock { links[ObjectIdentifier(port)] = (port, link) }
        return port
    }

    /// Serves the source of a tap made with `create` on the relay thread.
    /// Takes the source as `CFMachPortCreateRunLoopSource` hands it over.
    static func serve(_ source: CFRunLoopSource?) {
        guard let source else { return }
        CFRunLoopAddSource(runLoop, source, .commonModes)
    }

    /// Ends a tap made with `create`: its handler is never called again, and
    /// the source and the port are given back on the thread that serves them,
    /// once the callback that may be running there has returned.
    ///
    /// Never waits for that thread. Switch the tap off first, so nothing
    /// arrives between this call and the port going away.
    static func retire(_ port: CFMachPort?, source: CFRunLoopSource?) {
        let link = port.flatMap { port in
            linksLock.withLock { links.removeValue(forKey: ObjectIdentifier(port))?.link }
        }
        link?.retire()
        guard port != nil || source != nil else { return }
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) {
            if let source {
                CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, .commonModes)
            }
            if let port {
                CFMachPortInvalidate(port)
                ActiveEventTapGuard.shared.unregisterActiveTap(port)
            }
            // The port held the link for its callback; nothing can call it now.
            if let link {
                Unmanaged.passUnretained(link).release()
            }
        }
        CFRunLoopWakeUp(runLoop)
    }

    /// Has `event` posted ahead of the answer of the handler now running, if
    /// the tap's callback is still waiting for that handler. Returns false
    /// when it is not, and the proxy must not be used.
    static func post(_ event: CGEvent, through proxy: CGEventTapProxy) -> Bool {
        relay.post(event, through: proxy)
    }

    /// Waits until the relay thread has given back everything retired so far.
    /// For checks that read a port right after retiring it.
    static func settle() {
        let done = DispatchSemaphore(value: 0)
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) { done.signal() }
        CFRunLoopWakeUp(runLoop)
        done.wait()
    }

    /// Flushes any pending retirements if the relay thread has already started,
    /// without spawning the thread when no tap was ever served.
    static func settleIfStarted(timeout: TimeInterval = 0.5) {
        guard let loop = runLoopLock.withLock({ startedRunLoop }),
              CFRunLoopGetCurrent() !== loop else { return }
        let done = DispatchSemaphore(value: 0)
        CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue) { done.signal() }
        CFRunLoopWakeUp(loop)
        _ = done.wait(timeout: .now() + max(0, timeout))
    }

    private static let linksLock = NSLock()
    private static var links: [ObjectIdentifier: (port: CFMachPort, link: Link)] = [:]
    private static let runLoopLock = NSLock()
    private static var startedRunLoop: CFRunLoop?

    /// Built on first use: a setup with no such tap never starts the thread.
    private static var runLoop: CFRunLoop {
        if let existing = runLoopLock.withLock({ startedRunLoop }) {
            return existing
        }
        return runLoopLock.withLock {
            if let existing = startedRunLoop { return existing }
            var started: CFRunLoop?
            let ready = DispatchSemaphore(value: 0)
            let thread = Thread {
                started = CFRunLoopGetCurrent()
                // A run loop with no source of its own returns immediately; this
                // port is never signalled and exists only to keep it alive.
                RunLoop.current.add(NSMachPort(), forMode: .common)
                ready.signal()
                while true {
                    CFRunLoopRunInMode(.defaultMode, .greatestFiniteMagnitude, false)
                }
            }
            thread.name = "Vorssaint Input Relay"
            thread.qualityOfService = .userInteractive
            thread.start()
            // The wait orders the write above against the read below.
            ready.wait()
            let loop = started!
            startedRunLoop = loop
            return loop
        }
    }
}
