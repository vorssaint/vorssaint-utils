// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Runs the real restart sequence against a made-up app; no process is signalled.
enum KillProcessRestartTests {
    struct KillProcessEntry {
        let pid: pid_t
        let bundleURL: URL?
        var isProtected = false
    }
    /// Quits without a workspace notification, as a menu bar app does.
    final class NSRunningApplication: NSObject {
        static var current: NSRunningApplication?
        @objc dynamic var isTerminated = false
        override init() {}
        /// Restart looks the app up itself, so `current` becomes the copy it watches.
        convenience init?(processIdentifier: pid_t) {
            guard let app = Self.current else { return nil }
            self.init()
            isTerminated = app.isTerminated
            Self.current = self
        }
    }
    final class NSWorkspace {
        struct OpenConfiguration {}
        static let shared = NSWorkspace()
        var opened: [URL] = []
        func openApplication(at url: URL, configuration: OpenConfiguration,
                             completionHandler: @escaping (NSRunningApplication?, Error?) -> Void) {
            opened.append(url)
        }
    }
    class Fixture {
        enum DirectKillResult { case killed, alreadyGone, needsAdmin, failed, stale }
        static var result = DirectKillResult.killed
        static var kills = 0
        static func target(for entry: KillProcessEntry) -> pid_t? { entry.pid }
        static func attemptDirectKill(target: pid_t, force: Bool) -> DirectKillResult {
            DispatchQueue.main.sync { kills += 1 }
            return result
        }
        var restartObserver: NSKeyValueObservation?
        var pendingRestartApp: NSRunningApplication?
        var pendingRestartURL: URL?
        func refresh(force: Bool) {}
    }

    static func run(_ suite: TestSuite) {
        let workspace = NSWorkspace.shared
        let url = URL(fileURLWithPath: "/Applications/MenuBar.app")
        let entry = KillProcessEntry(pid: 4242, bundleURL: url)
        let service = Service()
        defer { NSRunningApplication.current = nil }

        service.restart(entry)
        suite.expect(service.pendingRestartURL == nil, "an app that is already gone is not restarted")

        NSRunningApplication.current = NSRunningApplication()
        service.restart(entry)
        wait { Fixture.kills == 1 }
        suite.expect(Fixture.kills == 1 && workspace.opened.isEmpty,
                     "restart asks a menu bar app to quit and waits for it")
        NSRunningApplication.current?.isTerminated = true
        wait { !workspace.opened.isEmpty }
        suite.expect(workspace.opened == [url], "restart opens a menu bar app again once it has quit")
        suite.expect(service.restartObserver == nil && service.pendingRestartURL == nil,
                     "a finished restart leaves nothing waiting")

        Fixture.result = .failed
        NSRunningApplication.current = NSRunningApplication()
        service.restart(entry)
        wait { service.pendingRestartURL == nil }
        NSRunningApplication.current?.isTerminated = true
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        suite.expect(workspace.opened == [url], "an app that could not be asked to quit is not opened later")
    }

    private static func wait(until done: () -> Bool) {
        let deadline = Date(timeIntervalSinceNow: 2)
        while !done(), Date() < deadline { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
    }
}
