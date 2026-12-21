// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// What a tap answered for the main thread owes every other app: an event is
/// never held for a main thread that is not answering, the handler still
/// decides whenever it answers in time, and a tap that missed events is told.
/// No tap is created: the hand-over is driven directly, with a main thread
/// that the checks hold back.
enum MainHandledTapTests {
    private static let patient = MainThreadGate.Limits(start: 30, startAfterStall: 30, run: 30, caution: 10)

    private static func same(_ verdict: Unmanaged<CGEvent>?, _ event: CGEvent) -> Bool {
        verdict?.toOpaque() == Unmanaged.passUnretained(event).toOpaque()
    }

    private static func keyDown() -> CGEvent? {
        CGEvent(keyboardEventSource: nil, virtualKey: 13, keyDown: true)
    }

    /// Answers one event the way the relay thread does, while this thread
    /// plays the main thread and takes the event as soon as it is queued.
    private static func deliver(_ relay: MainHandledTap.Relay, _ main: HeldMainThread,
                                _ link: MainHandledTap.Link, type: CGEventType,
                                event: CGEvent) -> (answered: Bool, verdict: Unmanaged<CGEvent>?) {
        let done = DispatchSemaphore(value: 0)
        var verdict: Unmanaged<CGEvent>?
        Thread.detachNewThread {
            verdict = relay.receive(link, proxy: nil, type: type, event: event)
            done.signal()
        }
        guard main.waitForPending(1) else { return (false, nil) }
        main.drain()
        guard done.wait(timeout: .now() + 10) == .success else { return (false, nil) }
        return (true, verdict)
    }

    static func run(_ suite: TestSuite) {
        suite.run("main handled tap answers") { checkAnswered(suite) }
        suite.run("main handled tap stall") { checkStall(suite) }
        suite.run("cleaning lock during a stall") { checkCleaningStall(suite) }
        suite.run("main handled tap overrun") { checkOverrun(suite) }
        suite.run("main handled tap notices and retirement") { checkNoticesAndRetirement(suite) }
        suite.run("main handled tap port hand-back") { checkPortHandBack(suite) }
        suite.run("main handled tap on the main run loop") { checkMainRunLoop(suite) }
        suite.run("main handled tap posts through its proxy") { checkProxyPosts(suite) }
        suite.run("main handled tap served by the relay thread") { checkRelayThread(suite) }
        suite.run("main handled tap as the app creates it") { checkCreatedTap(suite) }
    }

    /// A private Mach port that stands in for the port of a tap, and what
    /// happened each time a message reached it. It never enters the window
    /// server's event chain, regardless of the runner's grants.
    private final class ServedPort {
        struct Answer {
            let onRelayThread: Bool
            let verdict: Unmanaged<CGEvent>?
        }

        let answered = DispatchSemaphore(value: 0)
        private let lock = NSLock()
        private var current: (() -> Unmanaged<CGEvent>?)?
        private var recorded: [Answer] = []

        /// What the callback of the port does with an event.
        var responder: (() -> Unmanaged<CGEvent>?)? {
            get { lock.withLock { current } }
            set { lock.withLock { current = newValue } }
        }

        var answers: [Answer] { lock.withLock { recorded } }

        /// The port's callback reads this object, so the port must be given
        /// back before the object goes away.
        func makePort() -> CFMachPort? {
            var context = CFMachPortContext(version: 0,
                                            info: Unmanaged.passUnretained(self).toOpaque(),
                                            retain: nil, release: nil, copyDescription: nil)
            return CFMachPortCreate(kCFAllocatorDefault, { _, _, _, info in
                guard let info else { return }
                Unmanaged<ServedPort>.fromOpaque(info).takeUnretainedValue().answer()
            }, &context, nil)
        }

        /// Runs on whatever thread serves the port, as a tap's callback does.
        private func answer() {
            guard let respond = responder else { return }
            let verdict = respond()
            let onRelayThread = Thread.current.name == "Vorssaint Input Relay"
            lock.withLock { recorded.append(Answer(onRelayThread: onRelayThread, verdict: verdict)) }
            answered.signal()
        }
    }

    /// Sends an empty message to `port`, which is what makes the run loop
    /// serving it call its callback: an event arriving from the window
    /// server, as far as that thread can tell.
    private static func signal(_ port: CFMachPort) -> Bool {
        var message = mach_msg_header_t()
        // The receive right is this process's, so the send right is made from it.
        message.msgh_bits = mach_msg_bits_t(MACH_MSG_TYPE_MAKE_SEND)
        message.msgh_size = mach_msg_size_t(MemoryLayout<mach_msg_header_t>.size)
        message.msgh_remote_port = CFMachPortGetPort(port)
        message.msgh_local_port = mach_port_t(MACH_PORT_NULL)
        return mach_msg(&message, MACH_SEND_MSG, message.msgh_size, 0,
                        mach_port_name_t(MACH_PORT_NULL), 0,
                        mach_port_name_t(MACH_PORT_NULL)) == MACH_MSG_SUCCESS
    }

    /// The whole path short of the window server: a private Mach port served
    /// by the real relay thread stands in for the tap's port, and a message
    /// sent to it for an event. This thread is the main thread.
    private static func checkRelayThread(_ suite: TestSuite) {
        guard let key = keyDown() else {
            suite.expect(false, "the test could not create a key event")
            return
        }
        var seen: [CGEventType] = []
        var offMain = 0
        let link = MainHandledTap.Link(callback: { _, type, _, _ in
            seen.append(type)
            if !Thread.isMainThread { offMain += 1 }
            return nil
        }, userInfo: nil)
        let served = ServedPort()
        guard let port = served.makePort(),
              let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
            suite.expect(false, "the test could not create a Mach port for the tap")
            return
        }
        MainHandledTap.serve(source)
        defer {
            link.retire()
            MainHandledTap.retire(port, source: source)
            MainHandledTap.settle()
        }

        let patientRelay = MainHandledTap.Relay(limits: patient)
        served.responder = { patientRelay.receive(link, proxy: nil, type: .keyDown, event: key) }
        guard signal(port) else {
            suite.expect(false, "the test could not send to its own port")
            return
        }
        let first = RealMainThread.spin(until: served.answered)
        let firstAnswer = served.answers.count == 1 ? served.answers.first : nil
        suite.expect(first && firstAnswer?.onRelayThread == true
                        && firstAnswer.map({ $0.verdict == nil }) == true
                        && seen == [.keyDown] && offMain == 0,
                     "an event reaching a served port is answered by the relay thread with what the handler decided on the main thread")

        // This thread does not spin its run loop now. A port it served itself
        // would not be answered at all until it did.
        let hastyRelay = MainHandledTap.Relay(
            limits: MainThreadGate.Limits(start: 0.05, startAfterStall: 30, run: 30, caution: 10))
        served.responder = { hastyRelay.receive(link, proxy: nil, type: .keyDown, event: key) }
        guard signal(port) else {
            suite.expect(false, "the test could not send to its own port again")
            return
        }
        let second = served.answered.wait(timeout: .now() + 10) == .success
        let secondAnswer = served.answers.count == 2 ? served.answers.last : nil
        suite.expect(second && secondAnswer?.onRelayThread == true
                        && secondAnswer.map({ same($0.verdict, key) }) == true
                        && seen == [.keyDown],
                     "with the main thread blocked the relay thread still answers, and the event goes on untouched")

        // Retired before the main thread is back: handed back, and never told
        // about what it missed.
        link.retire()
        MainHandledTap.retire(port, source: source)
        MainHandledTap.settle()
        let caughtUp = DispatchSemaphore(value: 0)
        MainThreadGate.runLoopScheduler { caughtUp.signal() }
        suite.expect(RealMainThread.spin(until: caughtUp) && !CFMachPortIsValid(port) && seen == [.keyDown],
                     "a tap retired while the main thread was behind is handed back and hears nothing more")
    }

    /// The tap as the app makes it, short of the window server: `create` with
    /// a private port in place of the tap's, the callback the window server
    /// would call, and the relay with the limits the app runs with.
    private static func checkCreatedTap(_ suite: TestSuite) {
        guard let key = keyDown(), let proxy = CGEventTapProxy(bitPattern: 0x1) else {
            suite.expect(false, "the test could not create a key event")
            return
        }
        final class Witness {}
        var seen: [CGEventType] = []
        weak var handlerState: Witness?
        let served = ServedPort()
        /// Kept in a scope of its own so that only the tap holds the handler.
        func makeTap() -> CFMachPort? {
            let witness = Witness()
            handlerState = witness
            return MainHandledTap.create(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: 0,
                callback: { _, type, _, _ in
                    _ = witness
                    seen.append(type)
                    return nil
                },
                userInfo: nil,
                makePort: { _, _, _, _, callback, userInfo in
                    served.responder = { callback(proxy, .keyDown, key, userInfo) }
                    return served.makePort()
                })
        }
        guard let port = makeTap(),
              let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
            suite.expect(false, "the test could not create a Mach port for the tap")
            return
        }
        MainHandledTap.serve(source)
        defer {
            MainHandledTap.retire(port, source: source)
            MainHandledTap.settle()
        }
        suite.expect(handlerState != nil, "a created tap keeps its handler")

        // This thread is the main thread and is busy: it does not spin its
        // run loop until the tap's callback has returned.
        guard signal(port) else {
            suite.expect(false, "the test could not send to its own port")
            return
        }
        let started = ProcessInfo.processInfo.systemUptime
        let returned = served.answered.wait(timeout: .now() + 30) == .success
        let waited = ProcessInfo.processInfo.systemUptime - started
        let answer = served.answers.first
        suite.expect(returned && answer?.onRelayThread == true
                        && answer.map({ same($0.verdict, key) }) == true && seen.isEmpty,
                     "a tap made by the app answers while the main thread is busy, and the event goes on untouched")
        suite.expect(waited < 20, "the wait for a busy main thread ends on its own, took \(waited) s")

        MainHandledTap.retire(port, source: source)
        MainHandledTap.settle()
        suite.expect(!CFMachPortIsValid(port), "retiring a created tap hands its port back")
        let caughtUp = DispatchSemaphore(value: 0)
        MainThreadGate.runLoopScheduler { caughtUp.signal() }
        suite.expect(RealMainThread.spin(until: caughtUp) && seen.isEmpty,
                     "a retired tap is not told about what it missed")
        suite.expect(handlerState == nil, "a retired tap lets go of its handler")
    }

    /// A handler may have an event posted through the tap's proxy, which is
    /// only good inside the callback and on the thread that runs it.
    private static func checkProxyPosts(_ suite: TestSuite) {
        guard let release = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp,
                                    mouseCursorPosition: .zero, mouseButton: .left),
              let replayed = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown,
                                     mouseCursorPosition: .zero, mouseButton: .left),
              let proxy = CGEventTapProxy(bitPattern: 0x1) else {
            suite.expect(false, "the test could not create its events")
            return
        }
        let main = HeldMainThread()
        let record = NSLock()
        var postedEvents: [CGEvent] = []
        var postedElsewhere = 0
        var askingThread: Thread?
        var answered = false
        let posting: MainHandledTap.Relay.Posting = { event, through in
            record.withLock {
                postedEvents.append(event)
                // Only the thread answering the tap, while it still answers,
                // holds a proxy that is good.
                if Thread.current !== askingThread || through != proxy || answered {
                    postedElsewhere += 1
                }
            }
        }
        let patientRelay = MainHandledTap.Relay(schedule: main.schedule, limits: patient,
                                                postThroughProxy: posting)
        let hasty = MainThreadGate.Limits(start: 30, startAfterStall: 30, run: 0.02, caution: 10)
        let hastyRelay = MainHandledTap.Relay(schedule: main.schedule, limits: hasty,
                                              postThroughProxy: posting)
        // Long enough for a handler that posts first thing, short enough to
        // end while that handler lingers.
        let lingering = MainThreadGate.Limits(start: 30, startAfterStall: 30, run: 0.2, caution: 10)
        let lingeringRelay = MainHandledTap.Relay(schedule: main.schedule, limits: lingering,
                                                  postThroughProxy: posting)
        suite.expect(!patientRelay.post(replayed, through: proxy),
                     "nothing is posted through a proxy outside a handler")

        var accepted: [Bool] = []
        let relayGaveUp = DispatchSemaphore(value: 0)
        let link = MainHandledTap.Link(callback: { handed, type, event, _ in
            guard let handed else { return Unmanaged.passUnretained(event) }
            if type == .leftMouseUp {
                accepted.append(patientRelay.post(replayed, through: handed))
            } else if type == .rightMouseUp {
                // The relay stops waiting while this handler is still busy.
                relayGaveUp.wait()
                accepted.append(hastyRelay.post(replayed, through: handed))
            } else if type == .otherMouseUp {
                // Taken while the relay still waits; the handler then
                // outlasts the wait.
                accepted.append(lingeringRelay.post(replayed, through: handed))
                relayGaveUp.wait()
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: nil)

        /// Answers one event on a thread of its own, as the relay thread
        /// would, while this thread plays the main thread.
        func answer(_ relay: MainHandledTap.Relay, _ type: CGEventType, then: @escaping () -> Void) -> Bool {
            let done = DispatchSemaphore(value: 0)
            record.withLock { answered = false }
            Thread.detachNewThread {
                record.withLock { askingThread = Thread.current }
                let verdict = relay.receive(link, proxy: proxy, type: type, event: release)
                // An answer that is not the event itself was made for the
                // system to own, and nothing here hands it on.
                if let verdict, !same(verdict, release) { verdict.release() }
                record.withLock { answered = true }
                then()
                done.signal()
            }
            guard main.waitForPending(1) else { return false }
            main.drain()
            return done.wait(timeout: .now() + 10) == .success
        }

        guard answer(patientRelay, .leftMouseUp, then: {}) else {
            suite.expect(false, "the relay never answered the event")
            return
        }
        let first = record.withLock { (events: postedEvents, elsewhere: postedElsewhere) }
        suite.expect(accepted == [true] && first.events.count == 1 && first.events.first === replayed,
                     "an event a handler posts through the proxy is posted once")
        suite.expect(first.elsewhere == 0,
                     "it is posted by the thread answering the tap, with its proxy, before the answer")

        guard answer(hastyRelay, .rightMouseUp, then: { relayGaveUp.signal() }) else {
            suite.expect(false, "the relay never answered the second event")
            return
        }
        let second = record.withLock { postedEvents.count }
        suite.expect(accepted == [true, false] && second == 1,
                     "a handler the relay stopped waiting for is refused the proxy and nothing is posted")

        guard answer(lingeringRelay, .otherMouseUp, then: { relayGaveUp.signal() }) else {
            suite.expect(false, "the relay never answered the third event")
            return
        }
        // A machine too busy to let the handler post within the wait refuses
        // it instead, which is the case above; either way the two agree.
        let third = record.withLock { (count: postedEvents.count, elsewhere: postedElsewhere) }
        suite.expect(accepted.count == 3 && third.count == (accepted.last == true ? 2 : 1) && third.elsewhere == 0,
                     "an event taken for the proxy still goes out, from the thread answering the tap, when the handler then outlasts the wait")
    }

    private static func checkAnswered(_ suite: TestSuite) {
        guard let key = keyDown() else {
            suite.expect(false, "the test could not create a key event")
            return
        }
        let main = HeldMainThread()
        let relay = MainHandledTap.Relay(schedule: main.schedule, limits: patient)
        var seen: [CGEventType] = []
        var swallow = false
        let link = MainHandledTap.Link(callback: { _, type, event, _ in
            seen.append(type)
            return swallow ? nil : Unmanaged.passUnretained(event)
        }, userInfo: nil)

        let passed = deliver(relay, main, link, type: .keyDown, event: key)
        suite.expect(passed.answered && same(passed.verdict, key),
                     "an event the handler lets through goes on as the handler returned it")
        swallow = true
        let swallowed = deliver(relay, main, link, type: .keyDown, event: key)
        suite.expect(swallowed.answered && swallowed.verdict == nil,
                     "an event the handler takes is taken")
        suite.expect(seen == [.keyDown, .keyDown] && main.pending == 0,
                     "the handler sees each event once and nothing else is queued")
    }

    private static func checkCleaningStall(_ suite: TestSuite) {
        guard let key = keyDown(),
              let escape = CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: true) else {
            suite.expect(false, "the test could not create keyboard events")
            return
        }
        let main = HeldMainThread()
        let limits = MainThreadGate.Limits(start: 0.02, startAfterStall: 0.02, run: 0.02, caution: 10)
        let relay = MainHandledTap.Relay(schedule: main.schedule, limits: limits)
        let counter = CleaningUnlockCounter(requiredKeyCode: 53, threshold: 5, pressWindow: 6)
        var unlocks = 0
        let policy = CleaningStallPolicy(unlock: counter) { _ in unlocks += 1 }
        let lock = MainHandledTap.Link(callback: { _, _, _, _ in nil }, userInfo: nil, stallPolicy: policy)
        let normal = MainHandledTap.Link(callback: { _, _, _, _ in nil }, userInfo: nil)
        func blocked(_ type: CGEventType, _ event: CGEvent) -> Bool {
            relay.receive(lock, proxy: nil, type: type, event: event) == nil
        }
        suite.expect(blocked(.keyDown, key) && blocked(.keyUp, key) && blocked(.flagsChanged, key)
                     && blocked(.scrollWheel, key) && blocked(CGEventType(rawValue: 14)!, key),
                     "the first timeout and later skipped events cannot bypass a cleaning lock")
        suite.expect(!blocked(.leftMouseDown, key) && !blocked(.leftMouseUp, key)
                     && !blocked(.otherMouseDown, key) && !blocked(.otherMouseUp, key),
                     "clicks still reach the unlock button")
        main.drain()
        suite.expect(same(relay.receive(normal, proxy: nil, type: .keyDown, event: key), key)
                     && blocked(.keyDown, key), "only the cleaning lock consumes input during another tap's stall")
        for _ in 0..<4 { _ = blocked(.keyDown, escape) }
        escape.setIntegerValueField(.keyboardEventAutorepeat, value: 1)
        _ = blocked(.keyDown, escape)
        escape.setIntegerValueField(.keyboardEventAutorepeat, value: 0)
        _ = blocked(.flagsChanged, key)
        for _ in 0..<4 { _ = blocked(.keyDown, escape) }
        suite.expect(unlocks == 0 && blocked(.keyDown, escape) && unlocks == 1 && !blocked(.keyDown, key),
                     "the fifth distinct Escape unlocks even without the main thread")
        main.drain()
        let fresh = MainHandledTap.Link(callback: { _, _, _, _ in nil }, userInfo: nil,
                                        stallPolicy: CleaningStallPolicy(unlock: counter) { _ in unlocks += 1 })
        suite.expect(relay.receive(fresh, proxy: nil, type: .keyDown, event: key) == nil,
                     "a new cleaning lock never inherits an emergency unlock")
        fresh.retire()
        suite.expect(same(relay.receive(fresh, proxy: nil, type: .keyDown, event: key), key),
                     "a retired cleaning lock lets input through")
        main.drain()
        let source = (try? String(contentsOfFile: "Sources/Vorssaint/Services/CleaningMode/CleaningModeManager.swift",
                                  encoding: .utf8)) ?? ""
        suite.expect(source.contains("stallPolicy: policy") && source.contains("self.stallPolicy === policy"),
                     "the installed cleaning tap owns its delay policy and ignores stale unlocks")

        let slowMain = HeldMainThread()
        let slowRelay = MainHandledTap.Relay(schedule: slowMain.schedule,
                                              limits: .init(start: 5, run: 0.02))
        let resume = DispatchSemaphore(value: 0)
        let finished = DispatchSemaphore(value: 0)
        let slow = MainHandledTap.Link(callback: { _, type, _, _ in
            if type == .keyDown { _ = resume.wait(timeout: .now() + 5) }
            return nil
        }, userInfo: nil, stallPolicy: CleaningStallPolicy(unlock: counter) { _ in })
        var consumed = false
        Thread.detachNewThread {
            consumed = slowRelay.receive(slow, proxy: nil, type: .keyDown, event: key) == nil
            resume.signal()
            finished.signal()
        }
        let started = slowMain.waitForPending(1)
        slowMain.drain()
        suite.expect(started && finished.wait(timeout: .now() + 5) == .success && consumed,
                     "the lock also consumes a key when its handler starts but overruns the time limit")
    }

    private static func checkStall(_ suite: TestSuite) {
        guard let key = keyDown() else {
            suite.expect(false, "the test could not create a key event")
            return
        }
        let main = HeldMainThread()
        let limits = MainThreadGate.Limits(start: 0.02, startAfterStall: 30, run: 30, caution: 10)
        let relay = MainHandledTap.Relay(schedule: main.schedule, limits: limits, clock: { 100 })
        var seen: [CGEventType] = []
        var noticeProxies: [Bool] = []
        var noticeIsTheEvent = false
        let link = MainHandledTap.Link(callback: { proxy, type, event, _ in
            seen.append(type)
            if type == .tapDisabledByTimeout {
                noticeProxies.append(proxy == nil)
                noticeIsTheEvent = event === key
            }
            return nil
        }, userInfo: nil)

        // Nobody takes the event: this thread is the main thread and is busy.
        let held = relay.receive(link, proxy: nil, type: .keyDown, event: key)
        suite.expect(same(held, key) && seen.isEmpty,
                     "an event the main thread does not take goes on untouched, unseen by the handler")
        let started = ProcessInfo.processInfo.systemUptime
        let next = relay.receive(link, proxy: nil, type: .keyDown, event: key)
        let waited = ProcessInfo.processInfo.systemUptime - started
        suite.expect(same(next, key) && main.pending == 2 && waited < 5,
                     "while the main thread is behind, later events go on at once and are not queued")

        main.drain()
        suite.expect(seen == [.tapDisabledByTimeout] && noticeProxies == [true] && !noticeIsTheEvent,
                     "the tap that missed events gets one notice, with no proxy and no event of its own, got \(seen)")

        let after = deliver(relay, main, link, type: .keyDown, event: key)
        suite.expect(after.answered && after.verdict == nil && seen == [.tapDisabledByTimeout, .keyDown],
                     "once the main thread is back the handler decides again")
    }

    private static func checkOverrun(_ suite: TestSuite) {
        let origin = CGPoint(x: 10, y: 20)
        guard let press = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown,
                                  mouseCursorPosition: origin, mouseButton: .left) else {
            suite.expect(false, "the test could not create a mouse event")
            return
        }
        let main = HeldMainThread()
        let limits = MainThreadGate.Limits(start: 30, startAfterStall: 30, run: 0.02, caution: 10)
        let relay = MainHandledTap.Relay(schedule: main.schedule, limits: limits)
        let release = DispatchSemaphore(value: 0)
        let done = DispatchSemaphore(value: 0)
        var seen: [CGEventType] = []
        let link = MainHandledTap.Link(callback: { _, type, event, _ in
            seen.append(type)
            guard type == .leftMouseDown else { return Unmanaged.passUnretained(event) }
            // The handler is already rewriting the event when the relay stops
            // waiting, and decides to take it only after that.
            event.location = CGPoint(x: 500, y: 600)
            release.wait()
            return nil
        }, userInfo: nil)

        var verdict: Unmanaged<CGEvent>?
        Thread.detachNewThread {
            verdict = relay.receive(link, proxy: nil, type: .leftMouseDown, event: press)
            release.signal()
            done.signal()
        }
        guard main.waitForPending(1) else {
            suite.expect(false, "the event never reached the main thread")
            return
        }
        main.drain()
        guard done.wait(timeout: .now() + 10) == .success else {
            suite.expect(false, "the relay never answered the event")
            return
        }
        let answered = verdict?.takeRetainedValue()
        suite.expect(answered != nil && answered !== press && answered?.location == origin,
                     "a handler that overruns does not hold the event: the system gets it as it arrived")
        suite.expect(seen == [.leftMouseDown, .tapDisabledByTimeout],
                     "a tap whose handler overran is told it missed the event, got \(seen)")
    }

    private static func checkNoticesAndRetirement(_ suite: TestSuite) {
        guard let key = keyDown() else {
            suite.expect(false, "the test could not create a key event")
            return
        }
        let notice = MainHandledTap.Relay.missedEventsNotice()
        suite.expect(notice != nil
                        && notice?.getIntegerValueField(.eventSourceUnixProcessID) == 0
                        && notice?.getIntegerValueField(.eventSourceUserData) == 0,
                     "the missed-events notice carries no sender and no marker a handler could take for its own")

        let main = HeldMainThread()
        let relay = MainHandledTap.Relay(schedule: main.schedule, limits: patient)
        var seen: [CGEventType] = []
        let link = MainHandledTap.Link(callback: { _, type, event, _ in
            seen.append(type)
            return Unmanaged.passUnretained(event)
        }, userInfo: nil)

        // A notice from the window server is passed on without waiting.
        let forwarded = relay.receive(link, proxy: nil, type: .tapDisabledByUserInput, event: key)
        suite.expect(same(forwarded, key) && main.pending == 1 && seen.isEmpty,
                     "a disabling notice is answered at once and queued for the main thread")
        main.drain()
        suite.expect(seen == [.tapDisabledByUserInput], "the handler gets the notice on the main thread")

        // Retired while an event and a notice are still queued for it.
        let done = DispatchSemaphore(value: 0)
        var verdict: Unmanaged<CGEvent>?
        Thread.detachNewThread {
            verdict = relay.receive(link, proxy: nil, type: .keyDown, event: key)
            done.signal()
        }
        guard main.waitForPending(1) else {
            suite.expect(false, "the event never reached the main thread")
            return
        }
        _ = relay.receive(link, proxy: nil, type: .tapDisabledByTimeout, event: key)
        link.retire()
        main.drain()
        suite.expect(done.wait(timeout: .now() + 10) == .success && same(verdict, key)
                        && seen == [.tapDisabledByUserInput],
                     "a retired tap's handler is not called for what was queued, and the event goes on")
        let late = relay.receive(link, proxy: nil, type: .keyDown, event: key)
        suite.expect(same(late, key) && main.pending == 0 && seen == [.tapDisabledByUserInput],
                     "a retired tap answers without the main thread")
    }

    /// The real relay thread, with a private port that never enters the
    /// window server's event chain, regardless of the runner's grants.
    private static func checkPortHandBack(_ suite: TestSuite) {
        guard let port = CFMachPortCreate(kCFAllocatorDefault, { _, _, _, _ in }, nil, nil),
              let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
            suite.expect(false, "the test could not create a Mach port for the tap")
            return
        }
        MainHandledTap.serve(source)
        suite.expect(CFMachPortIsValid(port), "a served tap keeps its port")
        MainHandledTap.retire(port, source: source)
        // A tap that was never created, and one retired twice, have nothing
        // left to hand back.
        MainHandledTap.retire(nil, source: nil)
        MainHandledTap.retire(port, source: source)
        MainHandledTap.settle()
        suite.expect(!CFMachPortIsValid(port),
                     "retiring a served tap hands its port back on the relay thread")
    }

    /// The hand-over the app uses, to the real main run loop. This thread is
    /// the main thread: it takes an event only while the check spins its run
    /// loop, and is behind for as long as the check does not.
    private static func checkMainRunLoop(_ suite: TestSuite) {
        guard let key = keyDown() else {
            suite.expect(false, "the test could not create a key event")
            return
        }
        var seen: [CGEventType] = []
        var offMain = 0
        let link = MainHandledTap.Link(callback: { _, type, _, _ in
            seen.append(type)
            if !Thread.isMainThread { offMain += 1 }
            return nil
        }, userInfo: nil)
        let done = DispatchSemaphore(value: 0)

        let relay = MainHandledTap.Relay(limits: patient)
        var verdict: Unmanaged<CGEvent>? = Unmanaged.passUnretained(key)
        Thread.detachNewThread {
            verdict = relay.receive(link, proxy: nil, type: .keyDown, event: key)
            done.signal()
        }
        suite.expect(RealMainThread.spin(until: done) && verdict == nil && seen == [.keyDown] && offMain == 0,
                     "the handler answers on the main thread and the relay returns its answer, got \(seen)")

        // This thread does not spin its run loop, so nothing takes the event.
        let limits = MainThreadGate.Limits(start: 0.05, startAfterStall: 30, run: 30, caution: 10)
        let hasty = MainHandledTap.Relay(limits: limits)
        var passed: Unmanaged<CGEvent>?
        Thread.detachNewThread {
            passed = hasty.receive(link, proxy: nil, type: .keyDown, event: key)
            done.signal()
        }
        suite.expect(done.wait(timeout: .now() + 10) == .success && same(passed, key) && seen == [.keyDown],
                     "an event the main run loop does not take in time goes on untouched, unseen by the handler")
        let caughtUp = DispatchSemaphore(value: 0)
        MainThreadGate.runLoopScheduler { caughtUp.signal() }
        suite.expect(RealMainThread.spin(until: caughtUp)
                        && seen == [.keyDown, .tapDisabledByTimeout] && offMain == 0,
                     "once the main run loop turns again the tap is told it missed events, got \(seen)")
    }
}
