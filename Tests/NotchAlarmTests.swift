// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

enum NotchAlarmTests {
    static func run(_ suite: TestSuite) {
        suite.run("NotchAlarmTests") {
            schedulingContracts(suite)
            reconcilePastAlarmContracts(suite)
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
