// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Pure selection rules behind Show desktop.
enum QuickTogglesDesktopTests {
    static func run(_ suite: TestSuite) {
        let regular = QuickTogglesSupport.regularActivationPolicy
        let finder = Defaults.finderBundleIdentifier
        let vorssaint = QuickTogglesSupport.vorssaintBundleIdentifiers

        func app(_ pid: Int32,
                 _ id: String? = "com.example.App",
                 policy: Int? = nil,
                 terminated: Bool = false,
                 hidden: Bool = false) -> DesktopHideCandidate {
            DesktopHideCandidate(pid: pid,
                                 bundleIdentifier: id,
                                 activationPolicyRawValue: policy ?? regular,
                                 isTerminated: terminated,
                                 isHidden: hidden)
        }

        let ownPID: Int32 = 99
        let candidates = [
            app(1, "com.example.TextEdit"),
            app(2, finder),
            app(3, "com.example.Agent", policy: 1),
            app(4, "com.example.Background", policy: 2),
            app(5, "com.example.Terminated", terminated: true),
            app(6, "com.example.AlreadyHidden", hidden: true),
            app(ownPID, "com.example.Vorssaint"),
        ] + vorssaint.enumerated().map { index, id in
            app(Int32(20 + index), id)
        }
        suite.expect(
            QuickTogglesSupport.desktopHideTargets(candidates, ownPID: ownPID,
                                                   finderBundleID: finder) == [1],
            "Show desktop hides regular visible apps and skips Finder, Vorssaint, agents, terminated and already-hidden apps")

        suite.expect(
            QuickTogglesSupport.desktopHideTargets([], ownPID: ownPID,
                                                   finderBundleID: finder).isEmpty,
            "Show desktop with no running apps selects nothing")

        let hiddenPIDs: [Int32] = [8, 1, 2, 3, 4, 5, 6]
        let stillRunning = [
            app(1, "com.example.TextEdit"),
            app(3, "com.example.Agent", policy: 1),
            app(4, "com.example.Terminated", terminated: true),
            app(5, "com.example.Other"),
            app(6, "com.example.TextEdit"),
            app(7, "com.example.NeverHidden"),
            app(8, "com.example.TextEdit"),
        ]
        suite.expect(
            QuickTogglesSupport.desktopRestoreTargets(hiddenPIDs: hiddenPIDs,
                                                      stillRunning: stillRunning) == [8, 1, 5, 6],
            "restore keeps still-running regular pids in hidden order and drops quit, non-regular and terminated apps")

        suite.expect(
            QuickTogglesSupport.desktopRestoreTargets(hiddenPIDs: [1, 2],
                                                      stillRunning: [app(1, "com.example.TextEdit")]) == [1],
            "restore never includes a pid that was not hidden by this action")

        suite.expect(
            QuickTogglesSupport.desktopRestoreTargets(hiddenPIDs: [], stillRunning: stillRunning).isEmpty
                && QuickTogglesSupport.desktopRestoreTargets(hiddenPIDs: hiddenPIDs, stillRunning: []).isEmpty,
            "restore with empty input or no running apps returns an empty list without crashing")

        let legitimate = app(42, "com.example.Legitimate")
        suite.expect(
            QuickTogglesSupport.desktopHideTargets([legitimate], ownPID: ownPID,
                                                   finderBundleID: finder) == [42]
                && QuickTogglesSupport.desktopRestoreTargets(hiddenPIDs: [42],
                                                             stillRunning: [legitimate]) == [42],
            "a regular, running, visible app outside the exclusions is still hidden and restored")

        suite.expect(
            Defaults.registeredDefaults[DefaultsKey.panelToggleShowDesktop] as? Bool == true
                && SettingsBackupSupport.exportKeys().contains(DefaultsKey.panelToggleShowDesktop),
            "the Show desktop panel row is visible by default and travels in settings backups")
    }
}
