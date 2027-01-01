// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Runs the production timer and refresh methods with a clock and overview
/// double. It neither opens windows nor queries the window server.
enum NotchMissionControlPollingTests {
    enum ProcessInfo {
        static var processInfo = Clock()
        struct Clock { var systemUptime: TimeInterval = 100 }
    }
    final class NotchFrameProbe {
        static var visible = false
        static var reads = 0
        static func overviewIsVisible(on screen: CGRect) -> Bool { reads += 1; return visible }
        static var animates = false
        init(collectionBehavior: Int) {}
        func serverAnimatesFrames(level: Int, screen: CGRect) -> Bool { Self.animates }
    }
    enum NotchOverviewEvents { static var observing = false }
    class State {
        final class Panel { var isVisible = true }
        let panel = Panel()
        var missionControlTimer: Timer?
        var concealedForMissionControl = false
        var overviewWasVisible = false
        var overviewExpectedUntil: TimeInterval = -.infinity
        var lastMissionControlCheck: TimeInterval = -.infinity
        var lastMissionControlProbe: TimeInterval = -.infinity
        var currentGeometry = NotchGeometry(screen: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                            safeAreaTop: 32, cameraWidth: 210)
        var frameReads = 0
        func sampleMissionControl() { frameReads += 1 }
        deinit { missionControlTimer?.invalidate() }
    }
    /// The state the production sampling reads and writes, with the frame
    /// probe, the fade and the restore replaced by doubles.
    class DropState {
        final class Panel {
            var isVisible = true
            var alphaValue: CGFloat = 1
            var ignoresMouseEvents = false
            let level = 0
            let collectionBehavior = 0
        }
        final class Canvas { var holdsFileDrop = false }
        let panel = Panel()
        let canvas = Canvas()
        var frameProbe: NotchFrameProbe?
        var missionControlFrameProbeCount = 0
        var concealedForMissionControl = false
        var restoringFromMissionControl = false
        var missionControlAlpha: CGFloat = 1
        var missionControlMouseEvents = false
        var mouseEventsBeforeHide: Bool?
        var desktopReadings = 0
        var overviewWasVisible = false
        var fileDropHeldUntil: TimeInterval = -.infinity
        var lastMissionControlCheck: TimeInterval = -.infinity
        var lastMissionControlProbe: TimeInterval = -.infinity
        var currentGeometry = NotchGeometry(screen: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                            safeAreaTop: 32, cameraWidth: 210)
        let missionControlCheckInterval: TimeInterval = 0.08
        var fades: [CGFloat] = []
        var restores = 0
        func updateMissionControlTimer() {}
        func syncMissionControlMonitoring() {}
        func fadeMissionControl(to alpha: CGFloat) { fades.append(alpha); panel.alphaValue = alpha }
        func restoreFromMissionControl() { restores += 1; concealedForMissionControl = false }
    }

    static func run(_ suite: TestSuite) {
        ProcessInfo.processInfo.systemUptime = 100
        NotchFrameProbe.visible = false
        NotchFrameProbe.reads = 0
        NotchOverviewEvents.observing = false
        let host = Host()
        defer { host.missionControlTimer?.invalidate() }
        host.syncMissionControlMonitoring()
        suite.expect(host.missionControlTimer?.timeInterval == 0.25 && host.frameReads == 0,
                     "resting islands use four window-list checks per second and no frame probe")
        let idleTimer = host.missionControlTimer!
        host.syncMissionControlMonitoring()
        suite.expect(host.missionControlTimer === idleTimer, "presentation updates reuse the idle timer")
        let before = NotchFrameProbe.reads
        ProcessInfo.processInfo.systemUptime += 0.1
        host.refreshMissionControlState()
        suite.expect(NotchFrameProbe.reads == before, "incidental idle checks respect the reduced cadence")
        NotchFrameProbe.visible = true
        host.refreshMissionControlState(now: true)
        suite.expect(host.missionControlTimer?.timeInterval == 0.08 && !idleTimer.isValid && host.frameReads == 1,
                     "an immediate reveal check detects overview and replaces the idle timer with the fast timer")
        let activeTimer = host.missionControlTimer!
        ProcessInfo.processInfo.systemUptime += 0.1
        host.refreshMissionControlState()
        suite.expect(host.missionControlTimer === activeTimer && host.frameReads == 1,
                     "an open overview keeps fast detection but throttles expensive frame probes")
        host.concealedForMissionControl = true
        host.panel.isVisible = false
        NotchFrameProbe.visible = false
        ProcessInfo.processInfo.systemUptime += 0.1
        host.refreshMissionControlState()
        suite.expect(host.missionControlTimer === activeTimer && host.frameReads == 2,
                     "a concealed island retains fast restoration after the overview disappears")
        host.concealedForMissionControl = false
        host.panel.isVisible = true
        host.syncMissionControlMonitoring()
        suite.expect(host.missionControlTimer?.timeInterval == 0.25 && !activeTimer.isValid,
                     "a restored island returns to the idle cadence")
        let restoredTimer = host.missionControlTimer!
        host.panel.isVisible = false
        host.syncMissionControlMonitoring()
        suite.expect(host.missionControlTimer == nil && !restoredTimer.isValid,
                     "an ordinary hidden island stops polling completely")
        dockEvents(suite)
        fileDropHold(suite)
    }

    /// With the Dock's overview notifications observed, a resting island
    /// reads the window list only when one arrives.
    private static func dockEvents(_ suite: TestSuite) {
        ProcessInfo.processInfo.systemUptime = 300
        NotchFrameProbe.visible = false
        NotchOverviewEvents.observing = true
        defer { NotchOverviewEvents.observing = false; NotchFrameProbe.visible = false }
        let host = Host()
        defer { host.missionControlTimer?.invalidate() }
        host.syncMissionControlMonitoring()
        suite.expect(host.missionControlTimer == nil,
                     "a resting island with Dock events keeps no polling timer")
        let reads = NotchFrameProbe.reads
        ProcessInfo.processInfo.systemUptime += 5
        host.refreshMissionControlState()
        suite.expect(host.missionControlTimer == nil && NotchFrameProbe.reads == reads + 1,
                     "an incidental check reads once and leaves no timer behind")

        host.overviewEventArrived()
        let early = host.missionControlTimer
        suite.expect(early?.timeInterval == 0.08 && host.frameReads == 0,
                     "an event that precedes the overview window keeps fast checks running")
        ProcessInfo.processInfo.systemUptime += 0.1
        NotchFrameProbe.visible = true
        host.refreshMissionControlState()
        suite.expect(host.frameReads == 1 && host.missionControlTimer === early,
                     "the overview window that follows its event is detected by the fast checks")

        host.concealedForMissionControl = true
        NotchFrameProbe.visible = false
        host.overviewEventArrived()
        ProcessInfo.processInfo.systemUptime += 2
        host.refreshMissionControlState()
        suite.expect(host.missionControlTimer?.timeInterval == 0.08,
                     "a concealed island keeps fast restoration after the exit event")
        host.concealedForMissionControl = false
        ProcessInfo.processInfo.systemUptime += 0.3
        host.refreshMissionControlState()
        suite.expect(host.missionControlTimer == nil,
                     "a restored island drops its timer at the next idle check")

        host.overviewEventArrived()
        ProcessInfo.processInfo.systemUptime += 1.1
        host.refreshMissionControlState()
        suite.expect(host.missionControlTimer == nil,
                     "an event with no overview behind it stops polling after a second")

        NotchOverviewEvents.observing = false
        host.overviewEventArrived()
        ProcessInfo.processInfo.systemUptime += 1.1
        host.refreshMissionControlState()
        suite.expect(host.missionControlTimer?.timeInterval == 0.25,
                     "losing the Dock events returns a resting island to the idle cadence")
    }

    /// Pushing a dragged file against the top of the screen opens Mission
    /// Control; the island a file is being dropped on stays under it.
    private static func fileDropHold(_ suite: TestSuite) {
        ProcessInfo.processInfo.systemUptime = 200
        NotchFrameProbe.visible = true
        NotchFrameProbe.animates = true
        defer { NotchFrameProbe.visible = false; NotchFrameProbe.animates = false }
        let host = DropHost()
        host.canvas.holdsFileDrop = true
        host.refreshMissionControlState(now: true)
        suite.expect(!host.concealedForMissionControl && host.fades.isEmpty && !host.panel.ignoresMouseEvents
                        && host.missionControlFrameProbeCount == 0,
                     "an overview that opens under an accepted file leaves the island up and reads no frame")
        ProcessInfo.processInfo.systemUptime += 0.1
        host.canvas.holdsFileDrop = false
        host.fileDropDidEnd()
        host.refreshMissionControlState()
        suite.expect(!host.concealedForMissionControl && host.missionControlFrameProbeCount == 0,
                     "an exit reported under the file keeps the island for a moment")
        ProcessInfo.processInfo.systemUptime += 0.1
        host.canvas.holdsFileDrop = true
        host.refreshMissionControlState()
        ProcessInfo.processInfo.systemUptime += 1
        host.refreshMissionControlState()
        suite.expect(!host.concealedForMissionControl && host.fades.isEmpty,
                     "a file back over the island holds it past the earlier exit")
        host.canvas.holdsFileDrop = false
        host.fileDropDidEnd()
        ProcessInfo.processInfo.systemUptime += 0.4
        host.refreshMissionControlState()
        suite.expect(!host.concealedForMissionControl, "the hold lasts half a second past the drop")
        ProcessInfo.processInfo.systemUptime += 0.2
        host.refreshMissionControlState()
        suite.expect(host.concealedForMissionControl && host.fades == [0] && host.panel.ignoresMouseEvents
                        && host.missionControlFrameProbeCount == 1,
                     "once the file is dropped or gone the next check conceals the island, without the slow probe interval")
        host.canvas.holdsFileDrop = true
        NotchFrameProbe.visible = false
        NotchFrameProbe.animates = false
        for _ in 0..<3 {
            ProcessInfo.processInfo.systemUptime += 0.1
            host.refreshMissionControlState()
        }
        suite.expect(host.restores == 1 && !host.concealedForMissionControl,
                     "a concealed island still restores on the desktop whatever the canvas reports")

        let plain = DropHost()
        NotchFrameProbe.visible = true
        NotchFrameProbe.animates = true
        plain.refreshMissionControlState(now: true)
        suite.expect(plain.concealedForMissionControl && plain.fades == [0] && plain.missionControlFrameProbeCount == 1,
                     "without a file over it the island conceals at once, as before")
    }
}
