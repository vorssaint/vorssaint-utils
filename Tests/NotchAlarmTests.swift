// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

enum NotchAlarmTests {
    final class AlertDouble {
        var startedCount = 0
        var stoppedCount = 0
        func startRinging(sound: NotchAlarmSound, volume: Double) { startedCount += 1 }
        func stopRinging() { stoppedCount += 1 }
    }

    final class ServiceHost: NSObject {
        var alarms: [NotchAlarmItem] = []
        var state: NotchAlarmState = .idle
        let alert = AlertDouble()
        var fireTimer: Timer?
        var stateTimer: Timer?
        var sleeping = false
        var audioSuspendedForSleep = false
        var pendingQueue: [NotchAlarmQueueEntry] = []
        var snoozedQueue: [NotchAlarmQueueEntry] = []
        var featureEnabled = true
        var persistedAlarms: [NotchAlarmItem] = []
        var surfacedRingingCount = 0

        func persist() { persistedAlarms = alarms }
        func surfaceAlarmRinging() { surfacedRingingCount += 1 }
        @objc func handleFireTimer() {}
        @objc func handleStateTimer() {}

        deinit {
            fireTimer?.invalidate()
            stateTimer?.invalidate()
        }
    }

    static func run(_ suite: TestSuite) {
        suite.run("NotchAlarmTests") {
            schedulingContracts(suite)
            reconcilePastAlarmContracts(suite)
            timeZoneChangeContracts(suite)
            serviceTimeZoneReschedulingContracts(suite)
            sameMinuteDueAlarmsQueueContracts(suite)
            sleepWakeResumesRingingAudioContracts(suite)
            ringAndSnoozeCycleContracts(suite)
            perAlarmDurationAndNoSnoozeContracts(suite)
            soundAndBackupContracts(suite)
            stripGeometryContracts(suite)
        }
    }

    private static func schedulingContracts(_ suite: TestSuite) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 14, minute: 30, second: 10))!

        let laterToday = NotchAlarmSupport.nextOccurrence(hour: 15, minute: 0, after: now, calendar: calendar)
        let laterComps = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: laterToday)
        suite.expect(laterComps.day == 30 && laterComps.hour == 15 && laterComps.minute == 0 && laterComps.second == 0,
                     "a future time today schedules later the same day")

        let earlierToday = NotchAlarmSupport.nextOccurrence(hour: 9, minute: 15, after: now, calendar: calendar)
        let tomorrowComps = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: earlierToday)
        suite.expect(tomorrowComps.year == 2026 && tomorrowComps.month == 12 && tomorrowComps.day == 1
                     && tomorrowComps.hour == 9 && tomorrowComps.minute == 15,
                     "an earlier clock time schedules tomorrow's occurrence")

        let sameMinute = NotchAlarmSupport.nextOccurrence(hour: 14, minute: 30, after: now, calendar: calendar)
        suite.expect(calendar.component(.day, from: sameMinute) == 1,
                     "the current minute with seconds already past schedules tomorrow")
    }

    private static func reconcilePastAlarmContracts(_ suite: TestSuite) {
        let base = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let dueAlarm = NotchAlarmItem(hour: 7, minute: 0, label: "Wake", enabled: true,
                                      nextFireDate: base.addingTimeInterval(-3))
        let missedAlarm = NotchAlarmItem(hour: 6, minute: 30, label: "Missed", enabled: true,
                                         nextFireDate: base.addingTimeInterval(-120))
        let futureAlarm = NotchAlarmItem(hour: 8, minute: 0, label: "Future", enabled: true,
                                         nextFireDate: base.addingTimeInterval(3600))
        let disabledAlarm = NotchAlarmItem(hour: 5, minute: 0, label: "Off", enabled: false,
                                           nextFireDate: base.addingTimeInterval(-1000))

        let result = NotchAlarmSupport.reconcileAlarms([dueAlarm, missedAlarm, futureAlarm, disabledAlarm], at: base)
        suite.expect(result.dueAlarms.map(\.id) == [dueAlarm.id],
                     "only the alarm within the active tolerance window fires")
        suite.expect(result.turnedOffIDs == [missedAlarm.id],
                     "an alarm whose target time is already past the Mac clock turns off")

        let updatedMissed = result.updated.first { $0.id == missedAlarm.id }!
        let updatedFuture = result.updated.first { $0.id == futureAlarm.id }!
        suite.expect(!updatedMissed.enabled && updatedMissed.nextFireDate == nil,
                     "missed past alarms are disabled and cleared")
        suite.expect(updatedFuture.enabled && updatedFuture.nextFireDate == futureAlarm.nextFireDate,
                     "future alarms remain enabled")
    }

    private static func timeZoneChangeContracts(_ suite: TestSuite) {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        var ny = Calendar(identifier: .gregorian)
        ny.timeZone = TimeZone(identifier: "America/New_York")! // UTC-5 in December
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")! // UTC+9

        // 1. Moving west (UTC -> America/New_York): 18:00 local moves 5 hours later in absolute UTC time.
        let now1 = utc.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 15, minute: 0, second: 0))!
        let oldFireUTC = NotchAlarmSupport.nextOccurrence(hour: 18, minute: 0, after: now1, calendar: utc)
        let alarmWest = NotchAlarmItem(hour: 18, minute: 0, label: "Dinner", enabled: true,
                                       nextFireDate: oldFireUTC, timeZoneIdentifier: utc.timeZone.identifier)

        let movedWest = NotchAlarmSupport.rescheduleForTimeZoneChange([alarmWest], at: now1, calendar: ny)
        let newFireNY = movedWest.updated.first?.nextFireDate
        let expectedNY = ny.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 18, minute: 0, second: 0))!
        suite.expect(movedWest.dueAlarms.isEmpty && movedWest.turnedOffIDs.isEmpty
                     && newFireNY == expectedNY && newFireNY != oldFireUTC
                     && movedWest.updated.first?.timeZoneIdentifier == ny.timeZone.identifier,
                     "moving west reschedules a future alarm to 18:00 in the new time zone instead of keeping the old UTC date")

        // 2. Moving east (America/New_York -> UTC) when 18:00 UTC has not happened yet (now = 15:00 UTC / 10:00 EST):
        // old fire was 23:00 UTC (18:00 EST); new fire moves 5 hours earlier to 18:00 UTC.
        let alarmEast = NotchAlarmItem(hour: 18, minute: 0, label: "Evening", enabled: true,
                                       nextFireDate: expectedNY, timeZoneIdentifier: ny.timeZone.identifier)
        let movedEast = NotchAlarmSupport.rescheduleForTimeZoneChange([alarmEast], at: now1, calendar: utc)
        suite.expect(movedEast.updated.first?.nextFireDate == oldFireUTC
                     && movedEast.updated.first?.nextFireDate != expectedNY,
                     "moving east reschedules a future alarm earlier to match the local wall clock in the new zone")

        // 3. Moving east across the target hour (now = 11:00 UTC = 20:00 Tokyo; alarm was 18:00 UTC):
        // 18:00 Tokyo today already passed, so it moves to tomorrow 18:00 Tokyo rather than firing at 03:00 Tokyo.
        let now2 = utc.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 11, minute: 0, second: 0))!
        let fireTodayUTC = NotchAlarmSupport.nextOccurrence(hour: 18, minute: 0, after: now2, calendar: utc)
        let crossedAlarm = NotchAlarmItem(hour: 18, minute: 0, label: "Cross", enabled: true,
                                          nextFireDate: fireTodayUTC, timeZoneIdentifier: nil)
        let movedTokyo = NotchAlarmSupport.rescheduleForTimeZoneChange([crossedAlarm], at: now2, calendar: tokyo)
        let expectedTokyo = tokyo.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 18, minute: 0, second: 0))!
        suite.expect(movedTokyo.updated.first?.nextFireDate == expectedTokyo
                     && movedTokyo.updated.first?.nextFireDate != fireTodayUTC,
                     "rescheduling across an already-passed wall-clock hour picks the next occurrence in the new zone")

        // 4. Saved timeZoneIdentifier mismatch triggers rescheduling inside reconcileAlarms too (e.g., on relaunch).
        let relaunchReconcile = NotchAlarmSupport.reconcileAlarms([alarmWest], at: now1, calendar: ny)
        suite.expect(relaunchReconcile.updated.first?.nextFireDate == expectedNY
                     && relaunchReconcile.updated.first?.timeZoneIdentifier == ny.timeZone.identifier,
                     "reconcileAlarms also reschedules future alarms whose saved time zone differs from the current calendar")
    }

    private static func serviceTimeZoneReschedulingContracts(_ suite: TestSuite) {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        var ny = Calendar(identifier: .gregorian)
        ny.timeZone = TimeZone(identifier: "America/New_York")!

        let now = utc.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 15, minute: 0, second: 0))!
        let host = ServiceHost()
        host.addAlarm(hour: 18, minute: 0, label: "Flight", sound: .default, at: now, calendar: utc)

        let expectedUTC = utc.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 18, minute: 0, second: 0))!
        let expectedNY = ny.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 18, minute: 0, second: 0))!
        suite.expect(host.alarms.first?.nextFireDate == expectedUTC
                     && host.fireTimer?.fireDate == expectedUTC,
                     "service schedules the initial wall-clock alarm and timer in the starting time zone")

        host.handleTimeZoneChange(at: now, calendar: ny)
        suite.expect(host.alarms.first?.nextFireDate == expectedNY
                     && host.alarms.first?.nextFireDate != expectedUTC
                     && host.alarms.first?.timeZoneIdentifier == ny.timeZone.identifier
                     && host.persistedAlarms.first?.nextFireDate == expectedNY
                     && host.fireTimer?.fireDate == expectedNY,
                     "service reschedules future alarms, persists the new fire date, and resets the live timer on time zone change")
    }

    private static func sameMinuteDueAlarmsQueueContracts(_ suite: TestSuite) {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let t0 = utc.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 9, minute: 0, second: 0))!
        let fireAt = t0
        let first = NotchAlarmItem(hour: 9, minute: 0, label: "Standup", enabled: true,
                                   nextFireDate: fireAt, timeZoneIdentifier: utc.timeZone.identifier,
                                   ringDuration: 6, snoozeEnabled: true)
        let second = NotchAlarmItem(hour: 9, minute: 0, label: "Meds", enabled: true,
                                    nextFireDate: fireAt, timeZoneIdentifier: utc.timeZone.identifier,
                                    ringDuration: 6, snoozeEnabled: false)

        let host = ServiceHost()
        host.alarms = [first, second]
        host.reconcileNow(at: t0.addingTimeInterval(1), calendar: utc)

        suite.expect(host.state.isRinging && host.state.alarmID == first.id
                     && host.pendingQueue.map(\.alarmID) == [second.id]
                     && host.alarms.allSatisfy { !$0.enabled },
                     "when two alarms are due together, the first rings and the second stays retained in the pending queue")

        // Dismissing the first alarm immediately surfaces the retained second alarm.
        host.dismiss(at: t0.addingTimeInterval(2))
        suite.expect(host.state.isRinging && host.state.alarmID == second.id && host.pendingQueue.isEmpty,
                     "dismissing the first due alarm immediately rings the second alarm")

        host.dismiss(at: t0.addingTimeInterval(3))
        suite.expect(host.state == .idle, "dismissing the last queued alarm returns to idle")

        // Also test auto-snooze advancing to the second alarm without losing the first's snooze.
        let host2 = ServiceHost()
        host2.alarms = [first, second]
        host2.reconcileNow(at: t0, calendar: utc)
        suite.expect(host2.state.alarmID == first.id, "first alarm rings initially")
        host2.reconcileNow(at: t0.addingTimeInterval(6), calendar: utc)
        suite.expect(host2.state.isRinging && host2.state.alarmID == second.id
                     && host2.snoozedQueue.map(\.alarmID) == [first.id],
                     "when the first alarm finishes ringing into snooze, the queued second alarm starts ringing while keeping the first snoozed")
    }

    private static func sleepWakeResumesRingingAudioContracts(_ suite: TestSuite) {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let t0 = utc.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 10, minute: 0, second: 0))!
        let alarm = NotchAlarmItem(hour: 10, minute: 0, label: "Meeting", enabled: true,
                                   nextFireDate: t0, timeZoneIdentifier: utc.timeZone.identifier,
                                   ringDuration: 15, snoozeEnabled: false)

        let host = ServiceHost()
        host.alarms = [alarm]
        host.reconcileNow(at: t0, calendar: utc)
        suite.expect(host.state.isRinging && host.alert.startedCount == 1 && host.alert.stoppedCount == 0,
                     "ringing starts alarm audio")

        // Mac sleeps 2s into a 15s ring.
        host.setSleeping(true, at: t0.addingTimeInterval(2))
        suite.expect(host.sleeping && host.alert.stoppedCount == 1 && host.audioSuspendedForSleep && host.stateTimer == nil,
                     "sleep stops alarm audio and invalidates timers while keeping ringing state")

        // Mac wakes 5s into the 15s ring (10s remaining).
        host.setSleeping(false, at: t0.addingTimeInterval(5))
        suite.expect(!host.sleeping && host.state.isRinging && host.alert.startedCount == 2
                     && !host.audioSuspendedForSleep && host.stateTimer?.fireDate == t0.addingTimeInterval(15),
                     "waking before ringEndsAt resumes alarm audio and rearms the timer for the remaining ring duration")

        // Sleeping past ringEndsAt + tolerance turns off without resuming sound.
        host.setSleeping(true, at: t0.addingTimeInterval(6))
        host.setSleeping(false, at: t0.addingTimeInterval(40))
        suite.expect(host.state == .idle && host.alert.startedCount == 2,
                     "waking after the ring window expired turns the alarm off without restarting audio")
    }

    private static func ringAndSnoozeCycleContracts(_ suite: TestSuite) {
        let id = UUID()
        let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let ring0 = NotchAlarmState.ringing(alarmID: id, label: "Standup", timeText: "09:00",
                                            snoozeCount: 0,
                                            ringEndsAt: t0.addingTimeInterval(NotchAlarmSupport.defaultRingDuration),
                                            sound: .default,
                                            ringDuration: NotchAlarmSupport.defaultRingDuration,
                                            snoozeEnabled: true)

        suite.expect(NotchAlarmSupport.reconcileState(ring0, at: t0.addingTimeInterval(5)) == .unchanged,
                     "ringing continues during the 6-second window")

        let afterFirstRing = NotchAlarmSupport.reconcileState(ring0, at: t0.addingTimeInterval(6))
        guard case .enterSnooze(let snooze1) = afterFirstRing,
              case let .snoozed(_, _, _, count1, resume1, _, duration1, snoozeEnabled1) = snooze1 else {
            suite.expect(false, "6-second ring transitions to 10-minute auto-snooze")
            return
        }
        suite.expect(count1 == 1 && resume1 == t0.addingTimeInterval(6 + NotchAlarmSupport.snoozeDuration)
                     && duration1 == 6 && snoozeEnabled1,
                     "first auto-snooze schedules 10 minutes after the 6s ring ends")

        let wakeFromSnooze = NotchAlarmSupport.reconcileState(snooze1, at: resume1)
        suite.expect({
            if case .startRinging(let next) = wakeFromSnooze, case let .ringing(_, _, _, c, _, _, _, _) = next {
                return c == 1
            }
            return false
        }(), "snooze completion rings again for configured ring duration")

        // After 3rd snooze ring finishes, alarm turns off instead of snoozing a 4th time.
        let ring3 = NotchAlarmState.ringing(alarmID: id, label: "Standup", timeText: "09:00",
                                            snoozeCount: NotchAlarmSupport.maxAutoSnoozes,
                                            ringEndsAt: t0.addingTimeInterval(6),
                                            sound: .default,
                                            ringDuration: 6,
                                            snoozeEnabled: true)
        suite.expect(NotchAlarmSupport.reconcileState(ring3, at: t0.addingTimeInterval(6)) == .turnOff,
                     "alarm turns off after 3 auto-snoozes")

        // Sleeping past a snooze resume time turns the alarm off.
        suite.expect(NotchAlarmSupport.reconcileState(snooze1, at: resume1.addingTimeInterval(60)) == .turnOff,
                     "sleeping past a snoozed target turns the alarm off")
    }

    private static func perAlarmDurationAndNoSnoozeContracts(_ suite: TestSuite) {
        suite.expect(NotchAlarmSupport.sanitizedRingDuration(1) == 3
                     && NotchAlarmSupport.sanitizedRingDuration(3) == 3
                     && NotchAlarmSupport.sanitizedRingDuration(15) == 15
                     && NotchAlarmSupport.sanitizedRingDuration(.nan) == 6,
                     "ring duration enforces a 3-second minimum")

        let clampedItem = NotchAlarmItem(hour: 8, minute: 30, ringDuration: 2, snoozeEnabled: false)
        suite.expect(clampedItem.ringDuration == 3 && !clampedItem.snoozeEnabled,
                     "alarm item clamps ring duration to 3s minimum and preserves snoozeDisabled")

        let id = UUID()
        let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let noSnoozeRing = NotchAlarmState.ringing(alarmID: id, label: "Quick", timeText: "08:30",
                                                   snoozeCount: 0,
                                                   ringEndsAt: t0.addingTimeInterval(3),
                                                   sound: .default,
                                                   ringDuration: 3,
                                                   snoozeEnabled: false)
        suite.expect(NotchAlarmSupport.reconcileState(noSnoozeRing, at: t0.addingTimeInterval(2)) == .unchanged,
                     "3-second ring stays active before 3s elapses")
        suite.expect(NotchAlarmSupport.reconcileState(noSnoozeRing, at: t0.addingTimeInterval(3)) == .turnOff,
                     "alarm with snooze off turns off immediately after its ring ends")

        let custom15s = NotchAlarmState.snoozed(alarmID: id, label: "Custom", timeText: "09:00",
                                                snoozeCount: 1, resumeAt: t0.addingTimeInterval(600),
                                                sound: .default, ringDuration: 15, snoozeEnabled: true)
        let resumed = NotchAlarmSupport.reconcileState(custom15s, at: t0.addingTimeInterval(600))
        suite.expect({
            if case .startRinging(let next) = resumed,
               case let .ringing(_, _, _, _, ringEndsAt, _, dur, _) = next {
                return dur == 15 && ringEndsAt == t0.addingTimeInterval(615)
            }
            return false
        }(), "resumed snooze ring preserves custom 15s ring duration")

        // Backward compatibility: legacy JSON missing ringDuration and snoozeEnabled decodes cleanly.
        let legacyID = UUID()
        let legacyJSON = """
        [{"id":"\(legacyID.uuidString)","hour":7,"minute":15,"label":"Legacy","enabled":true,"sound":{"system":{"name":"Ping"}}}]
        """
        let decoded = try? JSONDecoder().decode([NotchAlarmItem].self, from: Data(legacyJSON.utf8))
        suite.expect(decoded?.count == 1 && decoded?.first?.ringDuration == 6 && decoded?.first?.snoozeEnabled == true,
                     "legacy saved alarms decode with 6s ring duration and snooze enabled defaults")
    }

    private static func soundAndBackupContracts(_ suite: TestSuite) {
        let missingCustom = NotchAlarmSound.custom(fileName: "does-not-exist-\(UUID().uuidString).mp3",
                                                   displayName: "Missing")
        let fallbackURL = missingCustom.resolvedURL(availableSystemSounds: ["Glass", "Ping"],
                                                    fileExists: { _ in false })
        suite.expect(fallbackURL.lastPathComponent == "Glass.aiff",
                     "missing custom audio file falls back safely to Glass.aiff")

        let customDir = URL(fileURLWithPath: "/tmp/vorssaint-test-sounds", isDirectory: true)
        let existingCustom = NotchAlarmSound.custom(fileName: "chime.mp3", displayName: "Chime")
        let resolvedCustom = existingCustom.resolvedURL(customDirectory: customDir,
                                                        availableSystemSounds: ["Glass"],
                                                        fileExists: { $0 == customDir.appendingPathComponent("chime.mp3").path })
        suite.expect(resolvedCustom.lastPathComponent == "chime.mp3",
                     "existing custom sound resolves to its stored file")

        let domain = "com.vorssaint.tests.notch-alarm"
        let defaults = UserDefaults(suiteName: domain)!
        defaults.removePersistentDomain(forName: domain)
        defer { defaults.removePersistentDomain(forName: domain) }
        let items = [NotchAlarmItem(hour: 7, minute: 45, label: "Coffee", enabled: true,
                                    nextFireDate: Date(timeIntervalSinceReferenceDate: 800_000_000),
                                    sound: .system(name: "Ping"), ringDuration: 15, snoozeEnabled: false)]
        NotchAlarmSupport.saveAlarms(items, in: defaults)
        suite.expect(NotchAlarmSupport.loadAlarms(in: defaults) == items,
                     "alarms round-trip through UserDefaults JSON storage")
        suite.expect(SettingsBackupSupport.exportKeys().isSuperset(of: [
            DefaultsKey.notchAlarms, DefaultsKey.notchAlarmDefaultSound, DefaultsKey.notchAlarmVolume
        ]), "alarm preferences travel in settings backup")
    }

    private static func stripGeometryContracts(_ suite: TestSuite) {
        let activities = NotchSupport.compactActivities(alarm: true, timer: true, downloads: true,
                                                        agents: false, calendar: false, music: true)
        suite.expect(activities.first == .alarm && NotchCompactActivity.alarm.module == .timer,
                     "active alarm leads compact activities and opens the timer/alarm page")

        let screen = CGRect(x: 0, y: 0, width: 1470, height: 956)
        let geometry = NotchGeometry(screen: screen, safeAreaTop: 32, cameraWidth: 180,
                                     menuBarHeight: 32, compactSideRoom: 200)
        let compact = geometry.compactAlarmGeometry(wing: 60)
        suite.expect(!compact.compactActivityUsesFooter && compact.compactActivityWingWidth >= 44,
                     "alarm strip fits beside the camera without dropping below it")
    }
}
