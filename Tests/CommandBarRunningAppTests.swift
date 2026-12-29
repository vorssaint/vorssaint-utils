// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Runs the bar's own running-app lookup against a made-up list of processes.
enum CommandBarRunningAppTests {
    enum InstalledApps {
        struct InstalledApp { let bundleID: String?; let url: URL }
    }
    final class NSRunningApplication {
        let activationPolicy: NSApplication.ActivationPolicy
        let isTerminated: Bool
        let bundleIdentifier: String?
        let bundleURL: URL?
        init(_ policy: NSApplication.ActivationPolicy, _ bundleID: String, _ path: String, terminated: Bool = false) {
            activationPolicy = policy
            isTerminated = terminated
            bundleIdentifier = bundleID
            bundleURL = URL(fileURLWithPath: path)
        }
    }
    final class NSWorkspace {
        static let shared = NSWorkspace()
        var runningApplications: [NSRunningApplication] = []
    }
    class Fixture { var cachedApps: [InstalledApps.InstalledApp] = [] }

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
    }
}
