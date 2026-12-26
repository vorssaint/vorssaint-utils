// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

extension KeepAwakeLidSleepContract {
    /// The lock's surroundings: the lid and displays are the suite's own.
    enum LidLock {
        static var requests = 0
        static var failures = 0
        static var takes = true
        static var locked = false
        static var checks: [() -> Void] = []
        static let environment = KeepAwakeLidLock.Environment(
            lidClosed: { BrightnessService.lid },
            externalDisplayConnected: { externalDisplay },
            requestLock: { requests += 1; if takes { locked = true } },
            isScreenLocked: { locked },
            after: { _, work in checks.append(work) },
            reportFailure: { failures += 1 })

        static func reset() {
            requests = 0; failures = 0; takes = true; locked = false; checks = []; LidLockMonitor.current = nil
        }

        static func confirm() {
            let due = checks; checks = []
            due.forEach { $0() }
        }
    }

    final class LidLockMonitor {
        static weak var current: LidLockMonitor?
        let onChange: () -> Void
        init(onChange: @escaping () -> Void) { self.onChange = onChange; Self.current = self }
    }
}

/// Runs the lid's lock through the production session bodies, with the lid,
/// the displays and the system's lock substituted.
enum KeepAwakeLidLockTests {
    private typealias C = KeepAwakeLidSleepContract
    private typealias Lock = KeepAwakeLidSleepContract.LidLock

    private static func session(lidClosed: Bool = false, external: Bool? = false, option: Bool = true) -> C.Service {
        let service = C.reset()
        Lock.reset()
        C.BrightnessService.lid = lidClosed
        C.externalDisplay = external
        service.isActive = true
        service.lockOnLidClose = option
        service.clamshellActive = true
        return service
    }

    private static func change(lidClosed: Bool? = nil, external: Bool? = nil) {
        if let lidClosed { C.BrightnessService.lid = lidClosed }
        if let external { C.externalDisplay = external }
        C.LidLockMonitor.current?.onChange()
    }

    static func run(expect: (Bool, String) -> Void) {
        locking(expect: expect)
        retries(expect: expect)
        session(expect: expect)
        C.externalDisplay = false
        for language in AppLanguage.allCases {
            let strings = FeatureStrings.keepAwakeLidLock(language)
            expect(!strings.title.isEmpty && !strings.caption.isEmpty && !strings.failed.isEmpty,
                   "the lid lock is worded in \(language)")
        }
    }

    private static func locking(expect: (Bool, String) -> Void) {
        let service = session()
        expect(Lock.requests == 0, "an open lid is not locked")
        change(lidClosed: true)
        change()
        Lock.confirm()
        expect(Lock.requests == 1 && Lock.checks.isEmpty, "closing the lid locks once and stops checking once it took")
        expect(service.isActive && service.clamshellActive, "the lock leaves the session and the closed-lid mode running")
        change(lidClosed: false)
        Lock.locked = false
        change(lidClosed: true)
        expect(Lock.requests == 2, "every close locks again")

        withExtendedLifetime(session(option: false)) {
            change(lidClosed: true)
            expect(Lock.requests == 0 && C.LidLockMonitor.current == nil, "with the option off nothing watches or locks")
        }

        let ended = session()
        ended.clamshellActive = false
        expect(C.LidLockMonitor.current == nil, "the lid is only watched while the closed-lid mode is on")

        withExtendedLifetime(session(lidClosed: true)) {
            change()
            expect(Lock.requests == 0, "starting with the lid already shut does not lock")
        }

        withExtendedLifetime(session(external: true)) {
            change(lidClosed: true)
            expect(Lock.requests == 0, "a Mac working on an external display is not locked")
            change(external: false)
            expect(Lock.requests == 1, "unplugging the last display with the lid shut locks")
        }

        withExtendedLifetime(session(external: nil)) {
            change(lidClosed: true)
            expect(Lock.requests == 1, "an unreadable display list locks rather than leaving the Mac open")
        }
    }

    private static func retries(expect: (Bool, String) -> Void) {
        withExtendedLifetime(session()) {
            Lock.takes = false
            change(lidClosed: true)
            Lock.confirm()
            Lock.takes = true
            Lock.confirm()
            Lock.confirm()
            expect(Lock.requests == 3 && Lock.checks.isEmpty && Lock.failures == 0,
                   "a lock that did not take is asked for again until it does")
        }

        withExtendedLifetime(session()) {
            Lock.takes = false
            change(lidClosed: true)
            for _ in 0..<20 { Lock.confirm() }
            expect(Lock.requests == KeepAwakeLidLock.maximumAttempts && Lock.checks.isEmpty && Lock.failures == 0,
                   "the attempts are bounded and nothing is shown to a shut lid")
            change(lidClosed: false)
            change()
            expect(Lock.failures == 1, "a lock that never took is reported once, when the lid opens")
        }

        withExtendedLifetime(session()) {
            Lock.takes = false
            change(lidClosed: true)
            Lock.confirm()
            change(lidClosed: false)
            Lock.confirm()
            expect(Lock.requests == 2 && Lock.checks.isEmpty && Lock.failures == 1,
                   "opening the lid ends the attempts, so nobody is locked out while using the Mac")
        }

        let ended = session()
        Lock.takes = false
        change(lidClosed: true)
        ended.clamshellActive = false
        Lock.confirm()
        expect(Lock.requests == 1 && Lock.checks.isEmpty, "a mode that ended does not lock later")
    }

    /// "Pause while the Mac is locked" must not stop what the lid is shut on.
    private static func session(expect: (Bool, String) -> Void) {
        let service = session()
        C.UserDefaults.standard.set(true, forKey: C.DefaultsKey.keepAwakePauseWhenLocked)
        change(lidClosed: true)
        service.screenLockStateDidChange(locked: true)
        C.drain()
        expect(!service.sessionPausedForScreenLock && service.clamshellActive,
               "the lid's own lock does not pause the session")
        service.screenLockStateDidChange(locked: false)
        service.screenLockStateDidChange(locked: true)
        C.drain()
        expect(service.sessionPausedForScreenLock && !service.clamshellActive,
               "a later lock that is not the lid's pauses the session as before")
    }
}
