// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Runs the production refresh state machine against a controlled queue and
/// snapshot. No real process is listed or signalled.
enum KillProcessRefreshTests {
    typealias KillProcessEntry = Int

    final class Queue {
        enum QoS { case userInitiated }
        static let main = Queue()
        static let worker = Queue()
        var jobs: [() -> Void] = []
        static func global(qos: QoS) -> Queue { worker }
        func async(execute action: @escaping () -> Void) { jobs.append(action) }
        func drain() { while !jobs.isEmpty { jobs.removeFirst()() } }
    }

    class Fixture {
        typealias DispatchQueue = Queue
        var entries: [KillProcessEntry] = []
        var isRefreshing = false
        var hasLoadedOnce = false
        var refreshFailed = false
        var groupRelated = false
        let cacheLock = NSLock()
        var lastRefresh: TimeInterval = 0
        let cacheFreshSeconds: TimeInterval = 3
        static var snapshotResult: [KillProcessEntry]?
        static var snapshotCalls = 0
        static func snapshot(grouped: Bool) -> [KillProcessEntry]? {
            snapshotCalls += 1
            return snapshotResult
        }
    }

    static func run(_ suite: TestSuite) {
        defer {
            Queue.main.jobs = []
            Queue.worker.jobs = []
            Fixture.snapshotResult = nil
            Fixture.snapshotCalls = 0
        }

        let service = Service()

        Fixture.snapshotResult = nil
        service.refresh()
        suite.expect(service.isRefreshing && !service.refreshFailed,
                     "a refresh reports work in progress and no failure yet")
        Queue.worker.drain()
        suite.expect(service.isRefreshing && !service.refreshFailed,
                     "a finished snapshot waits for the main-queue publication")
        Queue.main.drain()
        suite.expect(!service.isRefreshing && service.refreshFailed && !service.hasLoadedOnce,
                     "a first-snapshot timeout finishes the request and reports a retryable failure")
        suite.expect(service.entries.isEmpty && Fixture.snapshotCalls == 1,
                     "a failed first snapshot invents no rows and starts no duplicate work")
        suite.expect(KillProcessSupport.listState(hasVisibleEntries: !service.entries.isEmpty,
                                                  hasLoadedOnce: service.hasLoadedOnce,
                                                  refreshFailed: service.refreshFailed) == .failed,
                     "the panel shows a retryable failure instead of an endless spinner")

        Fixture.snapshotResult = [101, 102]
        let calls = Fixture.snapshotCalls
        service.refresh()
        suite.expect(service.isRefreshing && !service.refreshFailed,
                     "a retry clears the previous failure while the request runs")
        Queue.worker.drain()
        suite.expect(Fixture.snapshotCalls == calls + 1,
                     "a non-forced refresh retries after a failure instead of short-circuiting on a cache never filled")
        Queue.main.drain()
        let previous = service.entries
        suite.expect(service.hasLoadedOnce && !service.refreshFailed && previous == [101, 102],
                     "a successful retry publishes rows and clears the error")

        Fixture.snapshotResult = nil
        service.refresh(force: true)
        Queue.worker.drain()
        Queue.main.drain()
        suite.expect(service.entries == previous && service.hasLoadedOnce && service.refreshFailed,
                     "a later timeout keeps the last successful rows and reports the failure")

        // A successful load whose search matches nothing stays an empty
        // result; only a finished request that never loaded is retryable.
        suite.expect(KillProcessSupport.listState(hasVisibleEntries: false,
                                                  hasLoadedOnce: true,
                                                  refreshFailed: false) == .empty,
                     "a successful load matching nothing shows the empty state, not a retry")
        suite.expect(KillProcessSupport.listState(hasVisibleEntries: false,
                                                  hasLoadedOnce: true,
                                                  refreshFailed: true) == .empty,
                     "a stale failed refresh does not turn an empty search into a retry")
        suite.expect(KillProcessSupport.listState(hasVisibleEntries: false,
                                                  hasLoadedOnce: false,
                                                  refreshFailed: false) == .loading,
                     "a request that has not finished yet keeps the loading state")
        suite.expect(KillProcessSupport.listState(hasVisibleEntries: true,
                                                  hasLoadedOnce: false,
                                                  refreshFailed: true) == .entries,
                     "visible rows stay listed when a refresh fails")
    }
}
