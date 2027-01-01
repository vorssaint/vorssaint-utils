// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The two decisions behind the awake-blockers and app CPU alert features:
/// which sleep assertions are worth listing, and when a reading has held long
/// enough to alert. Pure production code runs here; no assertion is created
/// and no process is sampled.
enum SleepAndAppCPUAlertTests {
    static func run(_ suite: TestSuite) {
        // MARK: Awake blockers

        let owners: [Int32: Int32] = [101: 500, 102: 500, 999: 999]
        let owner: (Int32) -> Int32 = { owners[$0] ?? $0 }
        let displayName: (Int32, String?) -> String = { pid, fallback in
            fallback ?? "pid \(pid)"
        }

        let empty = SleepAssertionSupport.blockers(from: [], owner: owner,
                                                   displayName: displayName, ownPid: 999)
        suite.expect(empty.isEmpty, "no assertions means no awake blockers")

        // Two helper processes of one app, one of them holding two assertions
        // with a reason repeated across them.
        let merged = SleepAssertionSupport.blockers(from: [
            SleepAssertionInput(pid: 101, type: "PreventUserIdleSystemSleep", level: 255,
                                reason: "Playing audio", processName: "Music"),
            SleepAssertionInput(pid: 102, type: "PreventUserIdleDisplaySleep", level: 255,
                                reason: "Playing audio", processName: "Music"),
            SleepAssertionInput(pid: 102, type: "PreventUserIdleSystemSleep", level: 255,
                                reason: "Video call", processName: "Music"),
        ], owner: owner, displayName: displayName, ownPid: 999)
        suite.expect(merged.count == 1, "two processes of one app are one awake blocker")
        suite.expect(merged.first?.ownerPid == 500 && merged.first?.displayName == "Music",
                     "the blocker belongs to the responsible owner and its app name")
        suite.expect(Set(merged.first?.reasons ?? []) == ["Playing audio", "Video call"],
                     "merged reasons are deduplicated")
        suite.expect(Set(merged.first?.types ?? []) == ["PreventUserIdleSystemSleep",
                                                        "PreventUserIdleDisplaySleep"],
                     "merged assertion types are deduplicated")
        suite.expect(merged.first?.isSelf == false, "another app's assertion is not self")

        let filtered = SleepAssertionSupport.blockers(from: [
            SleepAssertionInput(pid: 110, type: "UserIsActive", level: 255,
                                reason: "User activity", processName: "App"),
            SleepAssertionInput(pid: 111, type: "PreventSystemSleep", level: 0,
                                reason: "Released", processName: "App"),
            SleepAssertionInput(pid: 112, type: "PreventSystemSleep", level: -1,
                                reason: "Released too", processName: "App"),
            SleepAssertionInput(pid: 113, type: "PreventSystemSleep", level: 255,
                                reason: "Holding", processName: "App"),
        ], owner: owner, displayName: displayName, ownPid: 999)
        suite.expect(filtered.map(\.ownerPid) == [113],
                     "only active Prevent* sleep assertions count as blockers")

        for name in ["powerd", "WindowServer", "runningboardd", "kernel_task", "loginwindow"] {
            let baseline = SleepAssertionSupport.blockers(from: [
                SleepAssertionInput(pid: 300, type: "PreventSystemSleep", level: 255,
                                    reason: "System", processName: name),
            ], owner: { $0 }, displayName: displayName, ownPid: 999)
            suite.expect(baseline.isEmpty, "\(name) is baseline system noise, not an awake blocker")
        }
        let ownSystem = SleepAssertionSupport.blockers(from: [
            SleepAssertionInput(pid: 999, type: "PreventSystemSleep", level: 255,
                                reason: "Ours", processName: "powerd"),
        ], owner: { $0 }, displayName: displayName, ownPid: 999)
        suite.expect(ownSystem.count == 1 && ownSystem.first?.isSelf == true,
                     "our own assertion is kept even when it carries a system name")

        let sorted = SleepAssertionSupport.blockers(from: [
            SleepAssertionInput(pid: 999, type: "PreventSystemSleep", level: 255,
                                reason: "Ours", processName: "Vorssaint"),
            SleepAssertionInput(pid: 101, type: "PreventSystemSleep", level: 255,
                                reason: "Theirs", processName: "Music"),
        ], owner: owner, displayName: displayName, ownPid: 999)
        suite.expect(sorted.count == 2, "distinct owners stay separate blockers")
        suite.expect(sorted.last?.ownerPid == 999 && sorted.last?.isSelf == true,
                     "the app's own blocker sorts last")
        suite.expect(sorted.dropLast().allSatisfy { !$0.isSelf },
                     "no other blocker is labelled self")

        // MARK: Sustained alert gate

        var defaultGate = SustainedAlertGate()
        suite.expect(defaultGate.isIdle, "a fresh gate is idle")
        suite.expect(!defaultGate.shouldAlert(reading: 95, threshold: 90, readAt: 100),
                     "the first hot reading starts the window")
        suite.expect(!defaultGate.isIdle, "a held reading leaves the gate holding")
        suite.expect(!defaultGate.shouldAlert(reading: 95, threshold: 90, readAt: 108),
                     "8 seconds is inside the default 12 second hold")
        suite.expect(defaultGate.shouldAlert(reading: 95, threshold: 90, readAt: 112),
                     "the default gate alerts once the reading holds 12 seconds")

        var longGate = SustainedAlertGate(sustainedSeconds: 300)
        _ = longGate.shouldAlert(reading: 50, threshold: 40, readAt: 1_000)
        suite.expect(!longGate.shouldAlert(reading: 50, threshold: 40, readAt: 1_299),
                     "a 300 second gate does not alert after 299 seconds")
        suite.expect(longGate.shouldAlert(reading: 50, threshold: 40, readAt: 1_300),
                     "a 300 second gate alerts at 300 seconds")

        var coolingGate = SustainedAlertGate(sustainedSeconds: 30)
        _ = coolingGate.shouldAlert(reading: 99, threshold: 90, readAt: 0)
        suite.expect(!coolingGate.shouldAlert(reading: 52, threshold: 90, readAt: 10),
                     "a reading back under the limit does not alert")
        suite.expect(coolingGate.isIdle, "cooling down returns the gate to idle")
        suite.expect(!coolingGate.shouldAlert(reading: 99, threshold: 90, readAt: 20),
                     "the window restarts after cooling")
        suite.expect(!coolingGate.shouldAlert(reading: 99, threshold: 90, readAt: 40),
                     "20 seconds into the restarted window is inside the 30 second hold")
        suite.expect(coolingGate.shouldAlert(reading: 99, threshold: 90, readAt: 50),
                     "the restarted window alerts on its own merits")

        var carriedGate = SustainedAlertGate()
        _ = carriedGate.shouldAlert(reading: 95, threshold: 90, readAt: 200)
        var repeatedAlerts = 0
        for _ in 0..<60 {
            if carriedGate.shouldAlert(reading: 95, threshold: 90, readAt: 200) {
                repeatedAlerts += 1
            }
        }
        suite.expect(repeatedAlerts == 0, "the same reading served again never ages into an alert")
        suite.expect(carriedGate.shouldAlert(reading: 95, threshold: 90, readAt: 212),
                     "a later distinct read still measures from the first one")

        var resetGate = SustainedAlertGate()
        _ = resetGate.shouldAlert(reading: 95, threshold: 90, readAt: 10)
        resetGate.reset()
        suite.expect(resetGate.isIdle, "reset returns the gate to idle")
        suite.expect(!resetGate.shouldAlert(reading: 95, threshold: 90, readAt: 20),
                     "after a reset the window starts over")
        _ = resetGate.shouldAlert(reading: nil, threshold: 90, readAt: 30)
        suite.expect(resetGate.isIdle, "a missing reading returns the gate to idle")

        // MARK: App CPU cores

        suite.expectClose(MetricFormat.appCPUCores(percentage: 0, processorCount: 10), 0,
                          "an idle app uses no cores")
        suite.expectClose(MetricFormat.appCPUCores(percentage: 10, processorCount: 10), 1.0,
                          "10 percent of ten cores is one core")
        suite.expectClose(MetricFormat.appCPUCores(percentage: 15, processorCount: 10), 1.5,
                          "15 percent of ten cores is one and a half cores")
        suite.expectClose(MetricFormat.appCPUCores(percentage: 100, processorCount: 8), 8.0,
                          "a full machine share uses every core")
        suite.expectClose(MetricFormat.appCPUCores(percentage: 100, processorCount: 0), 0,
                          "an unknown processor count reports no cores")
    }
}
