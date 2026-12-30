// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Runs the bar's own running-app lookup and restart against a made-up list of processes.
enum CommandBarRunningAppTests {
    enum InstalledApps {
        struct InstalledApp { let bundleID: String?; let url: URL }
    }
    /// Quits without a workspace notification, as a menu bar app does.
    final class NSRunningApplication: NSObject {
        static var current: NSRunningApplication?
        let activationPolicy: NSApplication.ActivationPolicy
        let processIdentifier: pid_t = 4242
        @objc dynamic var isTerminated: Bool
        let bundleIdentifier: String?
        let bundleURL: URL?
        init(_ policy: NSApplication.ActivationPolicy, _ bundleID: String, _ path: String, terminated: Bool = false) {
            activationPolicy = policy
            isTerminated = terminated
            bundleIdentifier = bundleID
            bundleURL = URL(fileURLWithPath: path)
        }
        /// The bar looks the process up again before it quits it.
        convenience init?(processIdentifier: pid_t) {
            guard let app = Self.current, app.processIdentifier == processIdentifier,
                  let bundleID = app.bundleIdentifier, let path = app.bundleURL?.path else { return nil }
            self.init(app.activationPolicy, bundleID, path, terminated: app.isTerminated)
        }
        var quitRequested = false
        func activate() {}
        func terminate() -> Bool {
            Self.current?.quitRequested = true
            return true
        }
    }
    final class NSWorkspace {
        struct OpenConfiguration {}
        static let shared = NSWorkspace()
        var runningApplications: [NSRunningApplication] = []
        var opened: [URL] = []
        func openApplication(at url: URL, configuration: OpenConfiguration,
                             completionHandler: @escaping (NSRunningApplication?, Error?) -> Void) {
            opened.append(url)
        }
    }
    class Fixture {
        var cachedApps: [InstalledApps.InstalledApp] = []
        var restartObserver: NSKeyValueObservation?
        var restartApp: NSRunningApplication?
        var restartURL: URL?
        func hide() {}
    }

    static func run(_ suite: TestSuite) {
        defer { NSWorkspace.shared.runningApplications = [] }
        let menuBar = InstalledApps.InstalledApp(bundleID: "test.menubar", url: URL(fileURLWithPath: "/Applications/MenuBar.app"))
        let both = InstalledApps.InstalledApp(bundleID: "test.both", url: URL(fileURLWithPath: "/Applications/Both.app"))
        let agent = InstalledApps.InstalledApp(bundleID: "test.agent", url: URL(fileURLWithPath: "/Applications/Agent.app"))
        let service = Service()
        service.cachedApps = [menuBar, both, agent]
        let accessory = NSRunningApplication(.accessory, "test.menubar", "/Applications/MenuBar.app")
        let regular = NSRunningApplication(.regular, "test.both", "/Applications/Both.app")
        NSWorkspace.shared.runningApplications = [
            NSRunningApplication(.accessory, "test.menubar", "/Applications/MenuBar.app", terminated: true),
            accessory,
            NSRunningApplication(.accessory, "test.both", "/Applications/Both.app"),
            regular,
            NSRunningApplication(.prohibited, "test.agent", "/Applications/Agent.app"),
        ]
        suite.expect(service.runningApplication(for: menuBar) === accessory,
                     "an app that lives only in the menu bar counts as running")
        suite.expect(service.runningApplication(for: both) === regular,
                     "the copy with a Dock icon wins over a menu bar copy of the same app")
        suite.expect(service.runningApplication(for: agent) == nil,
                     "a process that can never show a window does not count as running")
        NSWorkspace.shared.runningApplications = []
        suite.expect(service.runningApplication(for: menuBar) == nil, "an app that quit is not running")

        NSRunningApplication.current = accessory
        defer { NSRunningApplication.current = nil }
        service.restart(accessory, at: menuBar.url)
        wait { accessory.quitRequested }
        suite.expect(accessory.quitRequested && NSWorkspace.shared.opened.isEmpty,
                     "restart asks a menu bar app to quit and waits for it")
        accessory.isTerminated = true
        wait { !NSWorkspace.shared.opened.isEmpty }
        suite.expect(NSWorkspace.shared.opened == [menuBar.url],
                     "restart opens a menu bar app again once it has quit")
        suite.expect(service.restartObserver == nil && service.restartApp == nil,
                     "a finished restart leaves nothing waiting")
    }

    private static func wait(until done: () -> Bool) {
        let deadline = Date(timeIntervalSinceNow: 2)
        while !done(), Date() < deadline { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
    }
}
