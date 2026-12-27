// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// A wait for the main thread that always ends.
///
/// A thread answering the window server holds the event it was given until it
/// answers, and the window server holds every other click and key behind that
/// event. Work that has to happen on the main thread therefore cannot be
/// waited for without a limit: a main thread that is busy drawing, asking
/// Accessibility or coming back from display sleep would stop input in every
/// app for as long as it takes.
///
/// The gate hands the work to the main thread and waits for two things, each
/// with its own limit: for the work to start, and then for it to finish. Work
/// that did not start in time is withdrawn and never runs. While the main
/// thread is known to be behind, later requests are refused at once instead
/// of each paying the wait again, until the main thread reaches the marker the
/// gate left for it.
final class MainThreadGate {
    enum Outcome<Value> {
        /// The work ran and this is what it returned.
        case completed(Value)
        /// The work did not start in time and never will.
        case skipped
        /// The work started and did not finish in time. It keeps running, and
        /// what it returns is given to `discardingLate`.
        case overran
    }

    struct Limits {
        /// How long the main thread has to start the work. Kept under the
        /// second the window server is said to give a tap, so an event is
        /// let go here before the tap would be switched off over it.
        var start: TimeInterval = 0.75
        /// The same, for a while after it fell behind: a main thread that
        /// stalls in bursts should not cost a full wait every time.
        var startAfterStall: TimeInterval = 0.25
        /// How long the work has to finish once it started.
        var run: TimeInterval = 1.0
        /// How long `startAfterStall` applies after the main thread caught up.
        var caution: TimeInterval = 10
        /// How long a stall may go on before another marker is queued for the
        /// main thread. A marker waits with what was queued around it when
        /// something ahead of it runs a loop of its own, while a marker
        /// queued later is served inside that loop.
        var markerRetry: TimeInterval = 5
    }

    /// Queues a block for the main thread. Never runs it inline.
    typealias Scheduler = (@escaping () -> Void) -> Void

    /// Served by the main run loop in the common modes, like a run-loop
    /// source: it also runs inside a nested loop a main-queue block started.
    static let runLoopScheduler: Scheduler = { block in
        let main = CFRunLoopGetMain()
        CFRunLoopPerformBlock(main, CFRunLoopMode.commonModes.rawValue, block)
        CFRunLoopWakeUp(main)
    }

    /// Served in order with everything else on the main queue.
    static let mainQueueScheduler: Scheduler = { block in
        DispatchQueue.main.async(execute: block)
    }

    /// For the threads that used to block on the main queue from a tap.
    static let mainQueue = MainThreadGate(schedule: mainQueueScheduler)

    private enum State {
        case pending, running, finished, abandoned, expired
    }

    private final class Ticket {
        var state = State.pending
        var deadline = DispatchTime.distantFuture
        var decision: Bool?
        /// Signalled when the work starts and again when it finishes in time.
        let progress = DispatchSemaphore(value: 0)
    }

    private final class Box<Value> {
        var value: Value?
    }

    private let schedule: Scheduler
    private let limits: Limits
    private let clock: () -> TimeInterval
    private let lock = NSLock()
    /// Called on the main thread once it caught up, with every owner whose
    /// work was skipped or overran since the stall began.
    private var onRecovered: (([AnyObject]) -> Void)?
    private var stalled = false
    private var markerQueuedAt: TimeInterval = 0
    private var cautiousUntil: TimeInterval = 0
    private var missed: [ObjectIdentifier: AnyObject] = [:]
    /// The work the main thread is inside of, innermost last.
    private var running: [Ticket] = []

    init(schedule: @escaping Scheduler,
         limits: Limits = Limits(),
         clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         onRecovered: (([AnyObject]) -> Void)? = nil) {
        self.schedule = schedule
        self.limits = limits
        self.clock = clock
        self.onRecovered = onRecovered
    }

    /// Whether the main thread is known to be behind right now.
    var isStalled: Bool { lock.withLock { stalled } }

    /// How long the main thread has to start work asked for now.
    var startLimit: TimeInterval { lock.withLock { startLimitLocked() } }

    private func startLimitLocked() -> TimeInterval {
        clock() < cautiousUntil ? limits.startAfterStall : limits.start
    }

    /// Runs `work` on the main thread and waits for it within the limits.
    ///
    /// Never call this on the main thread. `owner` is reported to
    /// `onRecovered` when its work was skipped or overran. `discardingLate`
    /// receives, on the main thread, the result of work that overran.
    func run<Value>(for owner: AnyObject? = nil,
                    discardingLate discard: ((Value) -> Void)? = nil,
                    _ work: @escaping () -> Value) -> Outcome<Value> {
        run(ticket: Ticket(), owner: owner, discard: discard, work)
    }

    /// Use pending to skip further reads, never to authorize an effect.
    /// Call commit immediately before acting, with the verdict for this key.
    /// A false return forbids the action. Otherwise the tap keeps waiting for
    /// normal event ordering, but even if the action outlasts the wait it
    /// already knows whether to swallow the key. Unclaimed keys pass through.
    func runDeciding(_ work: @escaping (_ pending: () -> Bool,
                                        _ commit: (_ consume: Bool) -> Bool) -> Void) -> Bool {
        let ticket = Ticket()
        let _: Outcome<Void> = run(ticket: ticket, owner: nil, discard: nil, deciding: true) { [self] in
            func pendingLocked() -> Bool {
                ticket.state == .running && ticket.decision == nil && DispatchTime.now() < ticket.deadline
            }
            work({ lock.withLock { pendingLocked() } }) { consume in
                lock.withLock {
                    guard pendingLocked() else { return false }
                    ticket.decision = consume
                    return true
                }
            }
        }
        // Expiration and commit take the same lock. No later commit can win.
        return ticket.decision ?? false
    }

    private func run<Value>(ticket: Ticket, owner: AnyObject?, discard: ((Value) -> Void)?,
                            deciding: Bool = false, _ work: @escaping () -> Value) -> Outcome<Value> {
        lock.lock()
        if stalled {
            noteMissedLocked(owner)
            let now = clock()
            let retryMarker = now - markerQueuedAt >= limits.markerRetry
            if retryMarker { markerQueuedAt = now }
            lock.unlock()
            if retryMarker { scheduleRecovery() }
            return .skipped
        }
        let startLimit = startLimitLocked()
        lock.unlock()

        let startDeadline = deciding ? DispatchTime.now() + startLimit : .distantFuture
        let box = Box<Value>()
        schedule { [self] in
            lock.lock()
            guard ticket.state == .pending, !deciding || DispatchTime.now() < startDeadline else {
                lock.unlock()
                return
            }
            ticket.state = .running
            if deciding { ticket.deadline = .now() + limits.run }
            running.append(ticket)
            lock.unlock()
            ticket.progress.signal()

            let value = work()

            lock.lock()
            running.removeAll { $0 === ticket }
            let awaited = ticket.state == .running
            if awaited {
                box.value = value
                ticket.state = .finished
            }
            lock.unlock()
            if awaited {
                ticket.progress.signal()
            } else {
                discard?(value)
            }
        }

        if ticket.progress.wait(timeout: deciding ? startDeadline : .now() + startLimit) == .timedOut {
            lock.lock()
            if ticket.state == .pending {
                ticket.state = .abandoned
                let needsMarker = noteStallLocked(owner)
                lock.unlock()
                if needsMarker { scheduleRecovery() }
                return .skipped
            }
            lock.unlock()
        }

        // The work started. Each wake is checked against the state, since the
        // start signal may still be waiting to be taken here.
        let deadline = deciding ? ticket.deadline : DispatchTime.now() + limits.run
        while true {
            let timedOut = ticket.progress.wait(timeout: deadline) == .timedOut
            lock.lock()
            if ticket.state == .finished, let value = box.value {
                lock.unlock()
                return .completed(value)
            }
            guard timedOut else {
                lock.unlock()
                continue
            }
            ticket.state = .expired
            let needsMarker = noteStallLocked(owner)
            lock.unlock()
            if needsMarker { scheduleRecovery() }
            return .overran
        }
    }

    /// Runs `action` only while the thread that asked for the work now running
    /// on the main thread is still waiting for it, and keeps that thread
    /// waiting until `action` returns. Main thread only, from inside the work.
    ///
    /// For what is only valid while the asking thread has not moved on, such
    /// as the proxy of the tap callback it is answering.
    func whileAwaited(_ action: () -> Void) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let ticket = running.last, ticket.state == .running else { return false }
        action()
        return true
    }

    private func noteMissedLocked(_ owner: AnyObject?) {
        guard let owner else { return }
        missed[ObjectIdentifier(owner)] = owner
    }

    /// Returns whether this call began the stall, which is when the marker
    /// for the main thread has to be queued.
    private func noteStallLocked(_ owner: AnyObject?) -> Bool {
        noteMissedLocked(owner)
        guard !stalled else { return false }
        stalled = true
        markerQueuedAt = clock()
        return true
    }

    /// Queued behind everything the main thread still has to get through, so
    /// reaching it means the main thread is answering again. Reaching a later
    /// marker first means the same, and the earlier one then finds nothing
    /// left to report.
    private func scheduleRecovery() {
        schedule { [self] in
            lock.lock()
            stalled = false
            cautiousUntil = clock() + limits.caution
            let owners = Array(missed.values)
            missed.removeAll()
            let notify = onRecovered
            lock.unlock()
            notify?(owners)
        }
    }
}
