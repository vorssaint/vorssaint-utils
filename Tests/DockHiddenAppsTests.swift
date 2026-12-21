// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum DockHiddenAppsTests {
    /// A Dock that only exists in memory, so nothing here reaches the real
    /// preference or restarts the Dock.
    final class FakeDock {
        var stored: Any?
        var forced = false
        var writable = true
        var restartable = true
        var events: [String] = []

        var system: DockHiddenAppsSystem {
            DockHiddenAppsSystem(
                read: { self.stored },
                isForced: { self.forced },
                write: { value in
                    self.events.append("write \(value)")
                    guard self.writable else { return false }
                    self.stored = NSNumber(value: value)
                    return true
                },
                restartDock: {
                    self.events.append("restart")
                    return self.restartable
                })
        }
    }

    private static func make(_ dock: FakeDock,
                             notifications: NotificationCenter = NotificationCenter()) -> DockHiddenApps {
        DockHiddenApps(system: dock.system, background: { $0() }, main: { $0() },
                       notifications: notifications)
    }

    static func run(_ suite: TestSuite) {
        suite.expect(!DockHiddenAppsSupport.isTranslucent(raw: nil),
                     "a missing showhidden key is the opaque system default")
        suite.expect(DockHiddenAppsSupport.isTranslucent(raw: NSNumber(value: true)),
                     "defaults write -bool YES reads as translucent")
        suite.expect(!DockHiddenAppsSupport.isTranslucent(raw: NSNumber(value: false)),
                     "defaults write -bool NO reads as opaque")
        suite.expect(DockHiddenAppsSupport.isTranslucent(raw: NSNumber(value: 1)),
                     "defaults write -int 1 reads as translucent")
        suite.expect(DockHiddenAppsSupport.isTranslucent(raw: "YES"),
                     "a string YES reads as translucent")
        suite.expect(!DockHiddenAppsSupport.isTranslucent(raw: "NO"),
                     "a string NO reads as opaque")
        suite.expect(!DockHiddenAppsSupport.isTranslucent(raw: [1]),
                     "an unexpected type reads as the opaque default")

        let existing = FakeDock()
        existing.stored = NSNumber(value: true)
        suite.expect(make(existing).translucent, "the toggle starts from the system's current value")

        let dock = FakeDock()
        let hidden = make(dock)
        suite.expect(!hidden.translucent, "the toggle starts off when the Dock uses its default")
        hidden.setTranslucent(true)
        suite.expect(dock.events == ["write true", "restart"],
                     "turning it on writes the preference, then restarts the Dock: \(dock.events)")
        suite.expect(hidden.translucent && !hidden.isApplying, "the toggle settles on the written value")
        hidden.setTranslucent(true)
        suite.expect(dock.events.count == 2, "the same value never restarts the Dock again")
        hidden.setTranslucent(false)
        suite.expect(dock.events == ["write true", "restart", "write false", "restart"],
                     "turning it off writes false and restarts the Dock: \(dock.events)")
        suite.expect(!hidden.translucent, "the toggle reads off after turning it off")

        dock.stored = NSNumber(value: true)
        hidden.refresh()
        suite.expect(hidden.translucent, "a change made in Terminal shows up on refresh")

        let failing = FakeDock()
        failing.writable = false
        let unwritten = make(failing)
        unwritten.setTranslucent(true)
        suite.expect(failing.events == ["write true"], "a failed write leaves the Dock running")
        suite.expect(!unwritten.translucent && !unwritten.isApplying,
                     "a failed write puts the toggle back on the stored value")

        let unrestarted = FakeDock()
        unrestarted.restartable = false
        let stuck = make(unrestarted)
        stuck.setTranslucent(true)
        suite.expect(unrestarted.events == ["write true", "restart", "write false"],
                     "a failed Dock restart writes the old value back: \(unrestarted.events)")
        suite.expect(!stuck.translucent && !stuck.isApplying,
                     "a failed Dock restart settles the toggle on what the running Dock shows")
        unrestarted.restartable = true
        stuck.setTranslucent(true)
        suite.expect(stuck.translucent && unrestarted.events.suffix(2) == ["write true", "restart"],
                     "after a failed restart the same request is tried again: \(unrestarted.events)")

        // Reopening Settings on the Dock page never runs the row's onAppear.
        let reopenCenter = NotificationCenter()
        let reopened = FakeDock()
        let reopenedToggle = make(reopened, notifications: reopenCenter)
        reopened.stored = NSNumber(value: true)
        reopenCenter.post(name: LaunchAtLoginSupport.settingsRefreshRequested, object: nil)
        suite.expect(reopenedToggle.translucent,
                     "reopening Settings reads a change made in Terminal while it was closed")

        let managed = FakeDock()
        managed.forced = true
        let forced = make(managed)
        forced.setTranslucent(true)
        suite.expect(forced.isForced && managed.events.isEmpty && !forced.translucent,
                     "a value forced by a profile is never written over")
    }
}
