// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// A Dock click on an application raises every one of its windows and the
/// window server announces focus for each. The burst exists so only the window
/// that actually kept focus is promoted to the use history (#4457).
enum SwitcherFocusBurstTests {
    static func run(_ suite: TestSuite) {
        model(suite)
        inventory(suite)
    }

    private static func model(_ suite: TestSuite) {
        suite.run("SwitcherFocusBurst") {
            typealias Known = SwitcherFocusBurst.Known
            var queries = 0
            func order(_ windows: [CGWindowID]) -> () -> [CGWindowID] {
                { queries += 1; return windows }
            }

            var single = SwitcherFocusBurst()
            single.add(11, pid: 400)
            suite.expect(single.pid == 400, "the burst remembers the announced application")
            suite.expect(single.resolve(frontToBack: order([12, 11, 13])) == 11 && queries == 0,
                         "a single focus announcement promotes its own window without a window server query")
            suite.expect(single.resolve(frontToBack: order([11])) == nil,
                         "resolving empties the burst")

            var dockClick = SwitcherFocusBurst()
            for id: CGWindowID in [21, 22, 23] { dockClick.add(id, pid: 500) }
            suite.expect(dockClick.resolve(frontToBack: order([21, 30, 22, 23])) == 21 && queries == 1,
                         "a Dock click promotes only the first raised window when it stays in front")

            var raisedBehind = SwitcherFocusBurst()
            for id: CGWindowID in [31, 32, 33] { raisedBehind.add(id, pid: 550) }
            suite.expect(raisedBehind.resolve(frontToBack: order([32, 31, 33])) == 32,
                         "the window the window server puts in front wins over the first announcement")

            // What the history knew before the burst, and what it learned while the burst settled.
            let before = UUID(), during = UUID()
            queries = 0
            var confirmedFocus = SwitcherFocusBurst()
            for id: CGWindowID in [21, 22, 23] { confirmedFocus.add(id, pid: 575, observation: before) }
            suite.expect(confirmedFocus.resolve(known: Known(windowID: 21, observation: before),
                                                frontToBack: order([22, 21, 23])) == 21 && queries == 0,
                         "a known focus among the candidates wins over a window raised above it, without a query")

            var readDuringBurst = SwitcherFocusBurst()
            for id: CGWindowID in [21, 22, 23] { readDuringBurst.add(id, pid: 575) }
            suite.expect(readDuringBurst.resolve(known: Known(windowID: 21, observation: during),
                                                 frontToBack: order([22, 21, 23])) == 21,
                         "an Accessibility read that lands while the burst settles names the window that kept focus")

            // The announcement for the window that kept focus can arrive before the activation is
            // recorded and be dropped. Its siblings must not be promoted in its place.
            var firstDropped = SwitcherFocusBurst()
            for id: CGWindowID in [22, 23] { firstDropped.add(id, pid: 575) }
            suite.expect(firstDropped.resolve(known: Known(windowID: 21, observation: during),
                                              frontToBack: order([22, 21, 23])) == nil && queries == 0,
                         "a focus recorded after the burst began drops raised siblings it does not name")

            var firstDroppedAfterRead = SwitcherFocusBurst()
            for id: CGWindowID in [22, 23] { firstDroppedAfterRead.add(id, pid: 575, observation: before) }
            suite.expect(firstDroppedAfterRead.resolve(known: Known(windowID: 21, observation: before),
                                                       frontToBack: order([21, 22, 23])) == nil,
                         "siblings raised behind the window already known to hold focus are not promoted")

            var staleRead = SwitcherFocusBurst()
            staleRead.add(32, pid: 576, observation: before)
            suite.expect(staleRead.resolve(known: Known(windowID: 31, observation: before),
                                           frontToBack: order([32, 31])) == 32,
                         "a window raised in front of an older known focus has taken it")

            var unconfirmedOutside = SwitcherFocusBurst()
            for id: CGWindowID in [31, 32] { unconfirmedOutside.add(id, pid: 576, observation: before) }
            suite.expect(unconfirmedOutside.resolve(known: Known(windowID: 30, observation: before),
                                                    frontToBack: order([32, 31])) == 32,
                         "an older known focus that is not on screen does not replace the candidates")

            var otherSpace = SwitcherFocusBurst()
            for id: CGWindowID in [42, 43] { otherSpace.add(id, pid: 577, observation: before) }
            suite.expect(otherSpace.resolve(known: Known(windowID: 41, observation: before),
                                            frontToBack: order([41, 42])) == 43,
                         "a candidate that is not on screen cannot be ruled out by the order")

            // A held announcement must not overrule the switcher's own newer switch.
            var supersededBySwitch = SwitcherFocusBurst()
            supersededBySwitch.add(52, pid: 578, observation: before)
            suite.expect(supersededBySwitch.resolve(known: Known(windowID: 51, observation: during),
                                                    frontToBack: order([52, 51])) == nil,
                         "an announcement held from before a switch does not replace the switch target")
            var confirmsSwitch = SwitcherFocusBurst()
            for id: CGWindowID in [52, 51] { confirmsSwitch.add(id, pid: 578, observation: before) }
            suite.expect(confirmsSwitch.resolve(known: Known(windowID: 51, observation: during),
                                                frontToBack: order([52, 51])) == 51,
                         "the switch target wins once the window server announces it too")

            var repeated = SwitcherFocusBurst()
            for id: CGWindowID in [21, 22, 23, 21] { repeated.add(id, pid: 500) }
            suite.expect(repeated.resolve(frontToBack: order([23, 21, 22])) == 23,
                         "a repeated announcement neither duplicates nor reorders the candidates")

            var closedDuringSettle = SwitcherFocusBurst()
            for id: CGWindowID in [91, 92] { closedDuringSettle.add(id, pid: 1000, observation: before) }
            closedDuringSettle.discard(91)
            suite.expect(closedDuringSettle.resolve(known: Known(windowID: 91, observation: before),
                                                    frontToBack: order([90])) == 92,
                         "a candidate destroyed before the settle is not resolved back into the history")
            var allClosed = SwitcherFocusBurst()
            allClosed.add(93, pid: 1000)
            allClosed.discard(93)
            queries = 0
            suite.expect(allClosed.resolve(known: Known(windowID: 94, observation: before),
                                           frontToBack: order([])) == nil && queries == 0,
                         "a burst whose only candidate was destroyed promotes nothing")

            var unlisted = SwitcherFocusBurst()
            for id: CGWindowID in [41, 42] { unlisted.add(id, pid: 600) }
            suite.expect(unlisted.resolve(frontToBack: order([90, 91])) == 41,
                         "with no candidate on screen the first announcement is promoted")

            // Two bursts in a row: the first has to fall back to the window
            // server's order because Accessibility has no answer, and the
            // second puts another candidate in front while Accessibility is
            // still silent. The recorded fallback must not win the second
            // burst as if Accessibility had confirmed it.
            var history = WindowFocusHistory()
            let request = history.activate(1100)!
            func settle(_ candidates: [CGWindowID], frontToBack: [CGWindowID]) -> CGWindowID? {
                var burst = SwitcherFocusBurst()
                for id in candidates {
                    burst.add(id, pid: 1100, observation: history.frontAppFocus(for: 1100).latest?.confirmation)
                }
                let focus = history.frontAppFocus(for: 1100)
                let winner = burst.resolve(known: focus.knownToFocusBurst, frontToBack: { frontToBack })
                if let winner {
                    let confirmed = focus.latest.map { $0.windowID == winner && $0.observedByAccessibility } ?? false
                    _ = history.focus(winner, for: request, observedByAccessibility: confirmed)
                }
                return winner
            }
            suite.expect(settle([111, 112], frontToBack: [111, 112]) == 111,
                         "the first burst falls back to the window server's order")
            suite.expect(history.frontAppFocus(for: 1100).knownToFocusBurst == nil,
                         "a window inferred from the window server's order is not passed on as known focus")
            suite.expect(settle([111, 112], frontToBack: [112, 111]) == 112,
                         "a recorded fallback does not win the next burst when another window is in front")
            _ = history.focus(111, for: request)
            suite.expect(settle([111, 112], frontToBack: [112, 111]) == 111,
                         "a live accessibility observation still outranks the window server's order")
            history.switched(to: 112, pid: 1100, previous: 111)
            suite.expect(history.frontAppFocus(for: 1100).knownToFocusBurst?.windowID == 112,
                         "the switcher's own switch is known focus before anything confirms it")

            var emptyOrder = SwitcherFocusBurst()
            for id: CGWindowID in [51, 52] { emptyOrder.add(id, pid: 700) }
            suite.expect(emptyOrder.resolve(frontToBack: order([])) == 51,
                         "an empty window server order promotes the first announcement")

            var switchedApps = SwitcherFocusBurst()
            switchedApps.add(61, pid: 800)
            switchedApps.add(62, pid: 900)
            suite.expect(switchedApps.pid == 900,
                         "another application starts a new burst instead of joining the old one")
            suite.expect(switchedApps.resolve(frontToBack: order([61, 62])) == 62,
                         "the new application's window is resolved on its own")

            var nothing = SwitcherFocusBurst()
            suite.expect(nothing.resolve(frontToBack: order([71])) == nil,
                         "an empty burst promotes nothing")

            var reset = SwitcherFocusBurst()
            reset.add(81, pid: 950)
            reset.reset()
            suite.expect(reset.resolve(frontToBack: order([81])) == nil,
                         "a reset burst promotes nothing")
        }
    }

    /// The same sequences through the production inventory: window server
    /// events in, use history out. Only the queues, the desktop and the window
    /// list are test doubles.
    private static func inventory(_ suite: TestSuite) {
        typealias Opening = SwitcherRememberedSelectionTests.SessionOpening
        typealias Windows = Opening.WindowEnumerator
        typealias Queues = Opening.DispatchQueue
        typealias Shared = SwitcherFullscreenScopeTests.Tracker
        let fixture = Opening.WindowUseTracker.history
        let app: pid_t = 10, other: pid_t = 9
        func window(_ id: CGWindowID, pid: pid_t) -> SwitcherItem {
            .window(id: id, title: "Window \(id)", appName: "App \(pid)", pid: pid, isOnScreen: true,
                    frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        }
        let saved = (items: Windows.items, reads: Windows.reads, history: Shared.shared.history,
                     focus: fixture.focusHistory, windows: fixture.windowHistory, recording: fixture.recording,
                     front: Opening.desktop.frontmostApplication, order: Opening.WindowUseTracker.physicalOrder,
                     apps: SwitcherFullscreenScopeTests.Enumerator.RunningApplication.apps)
        func resetQueues() {
            Queues.discoveries.reset()
            Queues.scans.reset()
            Queues.main.debounce.reset()
            Queues.main.deliveries.reset()
        }
        defer {
            resetQueues()
            Windows.items = saved.items
            Windows.reads = saved.reads
            Shared.shared.history = saved.history
            fixture.focusHistory = saved.focus
            fixture.windowHistory = saved.windows
            fixture.recording = saved.recording
            Opening.desktop.frontmostApplication = saved.front
            Opening.WindowUseTracker.physicalOrder = saved.order
            SwitcherFullscreenScopeTests.Enumerator.RunningApplication.apps = saved.apps
        }
        for pid in [app, other] { SwitcherFullscreenScopeTests.Enumerator.RunningApplication.apps[pid] = .init() }

        /// Windows 1 and 2 of another app were used last. The app's own windows 21, 22 and 23 are
        /// older, and 21 is the one that keeps focus when the app comes forward.
        func scenario(frontToBack: [CGWindowID] = [21, 22, 23, 1, 2],
                      _ body: (_ inventory: Opening.SwitcherWindowInventory, _ request: WindowFocusHistory.Request,
                               _ settle: () -> Void) -> Void) {
            resetQueues()
            let inventory = Opening.SwitcherWindowInventory()
            defer { inventory.stop() }
            Windows.items = [window(1, pid: other), window(2, pid: other),
                             window(21, pid: app), window(22, pid: app), window(23, pid: app)]
            Shared.shared.history = [1, 2, 21, 22, 23]
            fixture.recording = true
            fixture.focusHistory = WindowFocusHistory()
            Opening.WindowUseTracker.physicalOrder = frontToBack
            Opening.desktop.frontmostApplication = .init(processIdentifier: app)
            inventory.start()
            Queues.scans.drain()
            Queues.main.deliveries.drain()
            Queues.main.debounce.reset()
            // The Dock click activates the app. No window of it has been observed yet.
            let request = fixture.focusHistory.activate(app)!
            body(inventory, request) { Queues.main.debounce.drain() }
        }
        func announce(_ ids: CGWindowID...) {
            for id in ids { Opening.Events.shared.deliver?(.focused(id)) }
        }
        /// The watcher's Accessibility read of the app's focused window, through the production tracker code.
        func accessibilityReads(_ id: CGWindowID, for request: WindowFocusHistory.Request) {
            fixture.windowHistory = Shared.shared.history
            fixture.readAXFocus = { _ in id }
            _ = fixture.readFocusedWindow(for: request)
            fixture.readAXFocus = { _ in nil }
            Shared.shared.history = fixture.windowHistory
        }
        var history: [CGWindowID] { Shared.shared.history }
        var latest: WindowFocusHistory.Observation? { fixture.focusHistory.frontAppFocus(for: app).latest }

        suite.run("SwitcherFocusBurst inventory") {
            // Dock click: the window server answers alone.
            scenario { _, _, settle in
                announce(21, 22, 23)
                suite.expect(history == [1, 2, 21, 22, 23], "announcements wait for the burst to settle")
                settle()
                suite.expect(history == [21, 1, 2, 22, 23],
                             "a Dock click promotes only the window that kept focus, not every window it raised")
                suite.expect(latest?.windowID == 21 && latest?.wasObserved == true && latest?.observedByAccessibility == false,
                             "the window server's answer is recorded as observed, not as an Accessibility read")
            }

            // Dock click: Accessibility answers before the announcements.
            scenario { _, request, settle in
                accessibilityReads(21, for: request)
                announce(21, 22, 23)
                settle()
                suite.expect(history == [21, 1, 2, 22, 23] && latest?.observedByAccessibility == true,
                             "the window Accessibility already named stays the only one promoted")
            }

            // Dock click: Accessibility answers while the burst settles.
            scenario(frontToBack: [22, 21, 23, 1, 2]) { _, request, settle in
                announce(21, 22, 23)
                accessibilityReads(21, for: request)
                settle()
                suite.expect(history == [21, 1, 2, 22, 23] && latest?.windowID == 21,
                             "the Accessibility answer decides, even with a sibling raised above the focused window")
            }

            // Dock click: the focused window's announcement was dropped.
            scenario { _, request, settle in
                announce(22, 23)
                accessibilityReads(21, for: request)
                settle()
                suite.expect(history == [21, 1, 2, 22, 23] && latest?.windowID == 21,
                             "raised siblings are not promoted in place of the window Accessibility named")
            }

            // Dock click: dropped announcement, Accessibility answered first.
            scenario { _, request, settle in
                accessibilityReads(21, for: request)
                announce(22, 23)
                settle()
                suite.expect(history == [21, 1, 2, 22, 23] && latest?.windowID == 21,
                             "siblings raised behind the focused window stay where they were")
            }

            // A single focus change without Accessibility.
            scenario { _, _, settle in
                announce(22)
                settle()
                suite.expect(history == [22, 1, 2, 21, 23] && latest?.windowID == 22,
                             "one announced window is still recorded for an app Accessibility cannot read")
                Opening.WindowUseTracker.physicalOrder = [23, 22, 21, 1, 2]
                announce(23)
                settle()
                suite.expect(history == [23, 22, 1, 2, 21] && latest?.previousWindowID == 22,
                             "the next window of the same app follows, with the earlier one as its predecessor")
            }

            // Accessibility still names the window the user left.
            scenario(frontToBack: [22, 21, 23, 1, 2]) { _, request, settle in
                accessibilityReads(21, for: request)
                announce(22)
                settle()
                suite.expect(history == [22, 21, 1, 2, 23] && latest?.observedByAccessibility == false,
                             "a window raised in front of the last Accessibility answer is recorded")
            }

            // An unlisted window holds Accessibility focus.
            scenario { _, request, settle in
                announce(22)
                accessibilityReads(93, for: request)
                settle()
                suite.expect(history == [22, 93, 1, 2, 21, 23],
                             "an inspector's focus does not discard the listed window the user moved to")
            }

            // The switcher moves on while an announcement is held.
            scenario(frontToBack: [22, 21, 23, 1, 2]) { _, _, settle in
                Opening.WindowUseTracker.shared.recordSwitch(to: 22, pid: app, from: 21)
                announce(22)
                Opening.WindowUseTracker.shared.recordSwitch(to: 21, pid: app, from: 22)
                settle()
                suite.expect(history.prefix(2) == [21, 22] && latest?.windowID == 21,
                             "a held announcement cannot put the previous window back ahead of a newer switch")
                announce(21)
                settle()
                suite.expect(history.prefix(2) == [21, 22] && latest?.wasObserved == true,
                             "the announcement of the switch target then confirms it")
            }

            // A window closes while its announcement is held.
            scenario { _, _, settle in
                announce(21, 22)
                Windows.items.removeAll { $0.windowID == 21 }
                Opening.Events.shared.deliver?(.destroyed(21))
                settle()
                suite.expect(history == [22, 1, 2, 23], "a closed window does not return through its held announcement")
            }

            // Another app comes forward while a burst is held.
            scenario { _, _, settle in
                announce(21, 22, 23)
                _ = fixture.focusHistory.activate(other)
                Opening.desktop.frontmostApplication = .init(processIdentifier: other)
                settle()
                suite.expect(history == [1, 2, 21, 22, 23], "a burst of an app that lost the front promotes nothing")
            }

            // The switcher is turned off while a burst is held.
            scenario { inventory, _, settle in
                announce(21, 22, 23)
                inventory.stop()
                settle()
                suite.expect(history == [1, 2, 21, 22, 23], "a stopped inventory records nothing from a held burst")
            }
        }
    }
}
