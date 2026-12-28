// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// A main thread that only runs what it is given when the check says so, so a
/// stall lasts exactly as long as the check needs it to.
final class HeldMainThread {
    private let lock = NSLock()
    private var queue: [() -> Void] = []

    var schedule: MainThreadGate.Scheduler {
        { [self] block in lock.withLock { queue.append(block) } }
    }

    var pending: Int { lock.withLock { queue.count } }

    /// Runs everything queued, in order, on the calling thread.
    func drain() {
        while true {
            let next: (() -> Void)? = lock.withLock { queue.isEmpty ? nil : queue.removeFirst() }
            guard let next else { return }
            next()
        }
    }

    /// Runs only what was queued last, the way a loop started by something
    /// queued earlier serves what arrives while it runs.
    func runNewest() {
        let newest: (() -> Void)? = lock.withLock { queue.isEmpty ? nil : queue.removeLast() }
        newest?()
    }

    /// Waits for work to be queued by another thread.
    func waitForPending(_ count: Int, timeout: TimeInterval = 10) -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        while pending < count {
            guard ProcessInfo.processInfo.systemUptime < deadline else { return false }
            usleep(500)
        }
        return true
    }
}

/// The real main thread, which the checks run on: it takes what is queued for
/// it only while a check spins its run loop, and is behind for as long as the
/// check does not.
enum RealMainThread {
    /// Spins the main run loop until `done` is signalled. False if it never was.
    static func spin(until done: DispatchSemaphore, timeout: TimeInterval = 10) -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        while ProcessInfo.processInfo.systemUptime < deadline {
            if done.wait(timeout: .now()) == .success { return true }
            _ = RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.005))
        }
        return done.wait(timeout: .now()) == .success
    }
}

/// What a thread answering the window server may rely on when it needs the
/// main thread: the wait always ends, work that was given up on never runs
/// late, and a main thread that is behind is not waited for again until it
/// caught up.
enum MainThreadGateTests {
    private final class Owner {}

    /// Limits no healthy check comes near, for the paths where the main
    /// thread answers.
    private static let patient = MainThreadGate.Limits(start: 30, startAfterStall: 30, run: 30, caution: 10)

    private static func describe<Value>(_ outcome: MainThreadGate.Outcome<Value>) -> String {
        switch outcome {
        case .completed(let value): return "completed(\(value))"
        case .skipped: return "skipped"
        case .overran: return "overran"
        }
    }

    /// Asks the gate from another thread, as a tap thread would.
    private static func ask<Value>(_ gate: MainThreadGate, owner: AnyObject? = nil,
                                   discardingLate discard: ((Value) -> Void)? = nil,
                                   _ work: @escaping () -> Value,
                                   then report: @escaping (MainThreadGate.Outcome<Value>) -> Void) {
        Thread.detachNewThread {
            report(gate.run(for: owner, discardingLate: discard, work))
        }
    }

    static func run(_ suite: TestSuite) {
        suite.run("main thread gate answers") { checkAnswered(suite) }
        suite.run("main thread gate stall") { checkStall(suite) }
        suite.run("main thread gate overrun") { checkOverrun(suite) }
        suite.run("main thread gate key decisions") { checkDecisions(suite) }
        suite.run("main thread gate caution") { checkCaution(suite) }
        suite.run("main thread gate on the main queue") { checkMainQueue(suite) }
        suite.run("main thread gate marker retry") { checkMarkerRetry(suite) }
    }

    /// One marker is not always enough: it waits with what was queued around
    /// it when something ahead of it runs a loop of its own.
    private static func checkMarkerRetry(_ suite: TestSuite) {
        let main = HeldMainThread()
        var now: TimeInterval = 100
        var recovered: [[AnyObject]] = []
        let limits = MainThreadGate.Limits(start: 0.02, startAfterStall: 30, run: 30, caution: 10, markerRetry: 5)
        let gate = MainThreadGate(schedule: main.schedule, limits: limits, clock: { now },
                                  onRecovered: { recovered.append($0) })
        let owner = Owner()
        let first: MainThreadGate.Outcome<Void> = gate.run(for: owner) {}
        suite.expect(describe(first) == "skipped" && main.pending == 2,
                     "the stall under test leaves the withdrawn work and one marker queued")
        now = 104.9
        let soon: MainThreadGate.Outcome<Void> = gate.run(for: owner) {}
        suite.expect(describe(soon) == "skipped" && main.pending == 2,
                     "a stall that just began is not given a second marker")
        now = 105
        let later: MainThreadGate.Outcome<Void> = gate.run(for: owner) {}
        suite.expect(describe(later) == "skipped" && main.pending == 3,
                     "a stall that goes on is given another marker")
        now = 109.9
        let again: MainThreadGate.Outcome<Void> = gate.run(for: owner) {}
        suite.expect(describe(again) == "skipped" && main.pending == 3,
                     "markers are queued no more often than the retry period")

        // The first marker is held up; the later one is reached on its own.
        main.runNewest()
        suite.expect(!gate.isStalled && recovered.count == 1 && recovered.first?.first === owner,
                     "reaching the later marker ends the stall and reports who missed work")
        main.drain()
        suite.expect(!gate.isStalled && recovered.count == 2 && recovered.last?.isEmpty == true,
                     "the marker that was held up finds nothing left to report")
    }

    /// The hand-over the tap threads use, to the real main queue.
    private static func checkMainQueue(_ suite: TestSuite) {
        let done = DispatchSemaphore(value: 0)
        var outcome = "none"
        var ranOnMain = false
        let gate = MainThreadGate(schedule: MainThreadGate.mainQueueScheduler, limits: patient)
        ask(gate, { () -> Int in
            ranOnMain = Thread.isMainThread
            return 7
        }, then: {
            outcome = describe($0)
            done.signal()
        })
        suite.expect(RealMainThread.spin(until: done) && outcome == "completed(7)" && ranOnMain,
                     "work asked of the main queue runs on the main thread and is answered, got \(outcome)")

        // This thread does not spin its run loop, so nothing takes the work.
        let limits = MainThreadGate.Limits(start: 0.05, startAfterStall: 30, run: 30, caution: 10)
        let hasty = MainThreadGate(schedule: MainThreadGate.mainQueueScheduler, limits: limits)
        var ran = 0
        ask(hasty, { ran += 1 }, then: {
            outcome = describe($0)
            done.signal()
        })
        suite.expect(done.wait(timeout: .now() + 10) == .success && outcome == "skipped" && hasty.isStalled,
                     "work the main queue does not start in time is given up on, got \(outcome)")
        let caughtUp = DispatchSemaphore(value: 0)
        DispatchQueue.main.async { caughtUp.signal() }
        suite.expect(RealMainThread.spin(until: caughtUp) && ran == 0 && !hasty.isStalled,
                     "once the main queue runs again the withdrawn work stays withdrawn and the stall ends")
    }

    private static func checkAnswered(_ suite: TestSuite) {
        let main = HeldMainThread()
        var recoveries = 0
        let gate = MainThreadGate(schedule: main.schedule, limits: patient, onRecovered: { _ in recoveries += 1 })
        let done = DispatchSemaphore(value: 0)
        var outcome = "none"
        var awaitedInside = false
        ask(gate, { () -> Int in
            awaitedInside = gate.whileAwaited({})
            return 42
        }, then: {
            outcome = describe($0)
            done.signal()
        })
        guard main.waitForPending(1) else {
            suite.expect(false, "the work never reached the main thread")
            return
        }
        suite.expect(!gate.whileAwaited({}), "nothing is awaited before the work starts")
        main.drain()
        suite.expect(done.wait(timeout: .now() + 10) == .success && outcome == "completed(42)",
                     "work the main thread takes in time is answered with its result, got \(outcome)")
        suite.expect(awaitedInside, "the asking thread is still waiting while its work runs")
        suite.expect(!gate.isStalled && recoveries == 0 && main.pending == 0,
                     "an answered request leaves no stall and no marker behind")
    }

    private static func checkStall(_ suite: TestSuite) {
        let main = HeldMainThread()
        var recovered: [[AnyObject]] = []
        // After the stall the check hands work over again, and that hand-over
        // must not race a short wait: the wait after a stall is made patient
        // and the clock stands still inside the caution period.
        let limits = MainThreadGate.Limits(start: 0.02, startAfterStall: 30, run: 30, caution: 10)
        let gate = MainThreadGate(schedule: main.schedule, limits: limits, clock: { 100 },
                                  onRecovered: { recovered.append($0) })
        let first = Owner()
        let second = Owner()
        let done = DispatchSemaphore(value: 0)
        var outcome = "none"
        var ran = 0
        ask(gate, owner: first, { ran += 1 }, then: {
            outcome = describe($0)
            done.signal()
        })
        suite.expect(done.wait(timeout: .now() + 10) == .success && outcome == "skipped",
                     "work the main thread does not start in time is given up on, got \(outcome)")
        suite.expect(gate.isStalled, "a request that timed out marks the main thread as behind")
        suite.expect(main.pending == 2, "the stall leaves the withdrawn work and one marker queued")

        // The main thread is still stuck: the next request must not wait.
        let started = ProcessInfo.processInfo.systemUptime
        let later: MainThreadGate.Outcome<Void> = gate.run(for: second) { ran += 1 }
        let waited = ProcessInfo.processInfo.systemUptime - started
        suite.expect(describe(later) == "skipped" && main.pending == 2,
                     "while the main thread is behind, later work is refused without being queued")
        suite.expect(waited < 5, "a refused request returns at once, took \(waited) s")

        main.drain()
        suite.expect(ran == 0, "work that was given up on never runs once the main thread is back")
        suite.expect(!gate.isStalled, "reaching the marker ends the stall")
        let owners = recovered.first ?? []
        suite.expect(recovered.count == 1 && owners.count == 2
                        && owners.contains { $0 === first } && owners.contains { $0 === second },
                     "every owner that missed work is reported once the main thread caught up")

        ask(gate, owner: first, { ran += 1 }, then: {
            outcome = describe($0)
            done.signal()
        })
        guard main.waitForPending(1) else {
            suite.expect(false, "work after a stall never reached the main thread")
            return
        }
        main.drain()
        suite.expect(done.wait(timeout: .now() + 10) == .success && ran == 1 && recovered.count == 1,
                     "after the stall, work is handed to the main thread again")
    }

    private static func checkOverrun(_ suite: TestSuite) {
        let main = HeldMainThread()
        var recovered: [[AnyObject]] = []
        let limits = MainThreadGate.Limits(start: 30, startAfterStall: 30, run: 0.02, caution: 10)
        let gate = MainThreadGate(schedule: main.schedule, limits: limits, onRecovered: { recovered.append($0) })
        let owner = Owner()
        let release = DispatchSemaphore(value: 0)
        var outcome = "none"
        var late: [Int] = []
        var awaitedAfterOverrun = true
        var actionRan = false
        ask(gate, owner: owner, discardingLate: { late.append($0) }, { () -> Int in
            // Held until the asking thread gave up on the answer.
            release.wait()
            awaitedAfterOverrun = gate.whileAwaited { actionRan = true }
            return 7
        }, then: {
            outcome = describe($0)
            release.signal()
        })
        guard main.waitForPending(1) else {
            suite.expect(false, "the work never reached the main thread")
            return
        }
        main.drain()
        suite.expect(outcome == "overran",
                     "work that started and did not finish in time is reported as overrun, got \(outcome)")
        suite.expect(!awaitedAfterOverrun && !actionRan,
                     "what is only valid while the asking thread waits is refused after it moved on")
        suite.expect(late == [7], "the late result is handed to the discard handler instead of the asker")
        suite.expect(recovered.count == 1 && recovered.first?.first === owner && !gate.isStalled,
                     "an overrun is a stall that ends when the main thread gets past the work")
    }

    private static func decide(_ gate: MainThreadGate,
                               _ work: @escaping (() -> Bool, (Bool) -> Bool) -> Void,
                               then report: @escaping (Bool) -> Void) {
        Thread.detachNewThread { report(gate.runDeciding(work)) }
    }

    private static func checkDecisions(_ suite: TestSuite) {
        let main = HeldMainThread()
        let gate = MainThreadGate(schedule: main.schedule,
                                  limits: .init(start: 30, startAfterStall: 30, run: 0.05))
        for commitFirst in [false, true] {
            let done = DispatchSemaphore(value: 0)
            var consumed = false
            var actions = 0
            var returned = false
            var stillPending = true
            decide(gate, { pending, commit in
                // Hold either the last read or the first effect until the
                // tap returns. Neither can keep the ticket lock held.
                if !commitFirst { returned = done.wait(timeout: .now() + 5) == .success }
                if commit(true) { actions += 1 }
                if commit(true) { actions += 1 }
                if commitFirst { returned = done.wait(timeout: .now() + 5) == .success }
                stillPending = pending()
            }, then: {
                consumed = $0
                done.signal()
            })
            guard main.waitForPending(1) else {
                suite.expect(false, "the key decision never reached the main thread")
                return
            }
            main.drain()
            suite.expect(returned && !stillPending && consumed == commitFirst && actions == (commitFirst ? 1 : 0),
                         "only a key claimed before expiry can act, once, even if the action stalls")
            suite.expect(!gate.isStalled, "the gate recovers after either kind of delay")
        }

        // A nested loop delivers the outer answer while another key is
        // innermost. Taking the last running ticket would claim the wrong key.
        let nested = MainThreadGate(schedule: main.schedule, limits: patient)
        let outerDone = DispatchSemaphore(value: 0)
        let innerDone = DispatchSemaphore(value: 0)
        var answerOuter: (() -> Bool)?
        var outer = false
        var inner = true
        var outerCommitted = false
        var innerCommitted = false
        decide(nested, { _, commit in
            withoutActuallyEscaping(commit) { claim in
                answerOuter = { claim(true) }
                main.runNewest()
                answerOuter = nil
            }
        }, then: { outer = $0; outerDone.signal() })
        guard main.waitForPending(1) else {
            suite.expect(false, "missing outer key")
            return
        }
        decide(nested, { _, commit in
            outerCommitted = answerOuter?() == true
            innerCommitted = commit(false)
        }, then: { inner = $0; innerDone.signal() })
        guard main.waitForPending(2) else {
            suite.expect(false, "missing inner key")
            return
        }
        main.drain()
        suite.expect(outerDone.wait(timeout: .now() + 5) == .success
                     && innerDone.wait(timeout: .now() + 5) == .success && outer && !inner && outerCommitted && innerCommitted,
                     "nested decisions keep distinct key verdicts")
    }

    private static func checkCaution(_ suite: TestSuite) {
        let main = HeldMainThread()
        var now: TimeInterval = 100
        let limits = MainThreadGate.Limits(start: 0.02, startAfterStall: 0.005, run: 30, caution: 10)
        let gate = MainThreadGate(schedule: main.schedule, limits: limits, clock: { now })
        suite.expect(gate.startLimit == 0.02, "a main thread that never stalled gets the full wait")
        let outcome: MainThreadGate.Outcome<Void> = gate.run {}
        suite.expect(describe(outcome) == "skipped", "the stall under test was not produced")
        suite.expect(gate.startLimit == 0.02, "the shorter wait starts when the main thread is back, not before")
        now = 250
        main.drain()
        suite.expect(gate.startLimit == 0.005, "after a stall the main thread is waited for more briefly")
        now = 259.9
        suite.expect(gate.startLimit == 0.005, "the shorter wait lasts for the whole caution period")
        now = 260
        suite.expect(gate.startLimit == 0.02, "the full wait returns once the caution period is over")
    }
}
