// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// What a thread that writes a preference may rely on: the write returns
/// without the main thread, whatever follows the change there. A writer that
/// waited would be parked on the main thread with the lock or queue it holds,
/// and a main thread waiting for either would never let it go.
enum DefaultsChangeObserverTests {
    private final class Record {
        private let lock = NSLock()
        private var onMain = 0
        private var offMain = 0

        func note() {
            lock.withLock {
                if Thread.isMainThread { onMain += 1 } else { offMain += 1 }
            }
        }

        var counts: (onMain: Int, offMain: Int) { lock.withLock { (onMain, offMain) } }
    }

    static func run(_ suite: TestSuite) {
        suite.run("defaults change observer") {
            let domain = "com.vorssaint.tests.defaults-change-observer"
            let defaults = UserDefaults(suiteName: domain)!
            defaults.removePersistentDomain(forName: domain)
            defer { defaults.removePersistentDomain(forName: domain) }

            let record = Record()
            let handled = DispatchSemaphore(value: 0)
            let token = DefaultsChangeObserver.observe {
                record.note()
                handled.signal()
            }
            defer { NotificationCenter.default.removeObserver(token) }

            // The checks run on the main thread, which serves its queue only
            // while a check spins the run loop.
            defaults.set(1, forKey: "main")
            let afterMainWrite = record.counts.onMain
            suite.expect(afterMainWrite >= 1,
                         "a preference written on the main thread reaches the handler before the write returns")
            while handled.wait(timeout: .now()) == .success {}

            let returned = DispatchSemaphore(value: 0)
            Thread {
                defaults.set(2, forKey: "background")
                returned.signal()
            }.start()
            suite.expect(returned.wait(timeout: .now() + 5) == .success,
                         "a preference written away from the main thread does not wait for the main thread")
            suite.expect(record.counts.onMain == afterMainWrite,
                         "that change waits for the main thread's next turn instead of holding its writer")
            suite.expect(RealMainThread.spin(until: handled),
                         "that change still reaches the handler once the main thread is free")
            suite.expect(record.counts.onMain > afterMainWrite,
                         "the handler ran on the main thread for the change made away from it")
            suite.expect(record.counts.offMain == 0,
                         "the handler never runs away from the main thread")
        }
    }
}
