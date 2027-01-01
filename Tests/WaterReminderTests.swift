// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum WaterReminderTests {
    static func run(_ suite: TestSuite) {
        let domain = "com.vorssaint.tests.water-reminders"
        let defaults = UserDefaults(suiteName: domain)!
        defaults.removePersistentDomain(forName: domain)
        defer { defaults.removePersistentDomain(forName: domain) }
        for (key, value) in Defaults.registeredDefaults where key.hasPrefix("notch") { defaults.set(value, forKey: key) }
        for (key, value) in AppFeature.availabilityDefaults { defaults.set(value, forKey: key) }
        defaults.set(true, forKey: DefaultsKey.notchEnabled)
        suite.expect(!WaterReminderSchedule.enabled(in: defaults)
                     && !defaults.bool(forKey: DefaultsKey.notchWaterSound)
                     && defaults.bool(forKey: DefaultsKey.notchWaterSkipFullscreen),
                     "water reminders require opt-in, sound starts off and full screen stays quiet")
        let keys = [DefaultsKey.notchWaterEnabled, DefaultsKey.notchWaterMinutes, DefaultsKey.notchWaterSound,
                    DefaultsKey.notchWaterSkipFullscreen, DefaultsKey.notchWaterTone,
                    DefaultsKey.notchWaterQuietHours, DefaultsKey.notchWaterSkipMicrophone]
        suite.expect(Set(keys).isSubset(of: SettingsBackupSupport.exportKeys()), "water preferences travel in backups")
        suite.expect(!NotchSupport.routes(.water, in: defaults), "water does not route by default")
        defaults.set(true, forKey: DefaultsKey.notchWaterEnabled)
        suite.expect(!WaterReminderSchedule.enabled(in: defaults) && !AppFeature.notchWater.installedByDefault
                     && !AppFeature.notch.initialInstallGroup.contains(.notchWater),
                     "only a separate feature install enables water reminders")
        defaults.set(true, forKey: AppFeature.notchWater.availabilityKey)
        suite.expect(NotchSupport.routes(.water, in: defaults) && NotchEvent.water.duration == 3
                     && AppFeature.notchWater.permissions.isEmpty,
                     "the bubble lasts three seconds and needs no notifications permission")
        suite.expect(WaterReminderTone.pop.systemName == "Pop" && WaterReminderTone.pop.fileName == nil,
                     "a clean build can play built-in Mac sounds without bundled audio")
        suite.expect(WaterReminderSchedule.enabled(in: defaults), "water works independently of a session")
        for key in [DefaultsKey.notchEnabled, AppFeature.notchWater.availabilityKey, AppFeature.notch.availabilityKey] {
            defaults.set(false, forKey: key)
            suite.expect(!WaterReminderSchedule.enabled(in: defaults), "water reminders respect " + key)
            defaults.set(true, forKey: key)
        }
        defaults.set("timer", forKey: DefaultsKey.notchHiddenModules)
        defaults.set(false, forKey: AppFeature.notchTimer.availabilityKey)
        defaults.set(false, forKey: DefaultsKey.notchTimerEnabled)
        suite.expect(WaterReminderSchedule.enabled(in: defaults) && NotchSupport.routes(.water, in: defaults),
                     "hiding or uninstalling Timer has no effect on Take a sip")
        defaults.set(-90, forKey: DefaultsKey.notchWaterMinutes)
        suite.expect(WaterReminderSchedule.minutes(in: defaults) == 30, "bad backup falls back to 30 minutes")
        suite.expect(WaterReminderTone.selected("Pour", among: [.sip, .pour, .system]) == .pour,
                     "keep the selected sound when available")
        suite.expect(WaterReminderTone.selected("../file.wav", among: [.sip, .system]) == .sip
                     && WaterReminderTone.selected("Sip", among: [.system]) == .system,
                     "never read paths from preferences, safely handle builds missing a sound")
        suite.expect(WaterReminderTone.system.fileName == nil && WaterReminderTone.sip.fileName == "Water-Sip.wav",
                     "system and bundled cues resolve separately")
        for language in AppLanguage.allCases {
            let text = WaterReminderStrings.localized(language)
            let names = WaterReminderTone.allCases.map(text.name(for:))
            suite.expect(!text.listen.isEmpty && !names.contains("") && Set(names).count == names.count,
                         "sound picker in " + language.rawValue)
            suite.expect([text.title, text.message, text.hint, text.interval, text.fullscreen,
                          text.quietHours, text.microphone, text.sound, text.snoozeLong].allSatisfy { !$0.isEmpty },
                         "water labels are present in " + language.rawValue)
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        for (hour, minute, silent) in [(21, 59, false), (22, 0, true), (0, 0, true), (6, 59, true), (7, 0, false)] {
            let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: hour, minute: minute))!
            suite.expect(WaterReminderSchedule.isQuietHour(at: date, calendar: calendar) == silent,
                         "quiet hours respect the local 22:00 and 07:00 boundaries")
        }
        let t = Date(timeIntervalSince1970: 1_000_000)
        func at(_ seconds: Double) -> Date { t.addingTimeInterval(seconds) }
        var clock = WaterReminderSchedule()
        for interval in [15, 30, 60] {
            defaults.set(interval, forKey: DefaultsKey.notchWaterMinutes)
            clock.sync(minutes: WaterReminderSchedule.minutes(in: defaults), now: t)
            let seconds = Double(interval * 60)
            clock.sync(minutes: interval, now: at(10))
            suite.expect(!clock.consume(now: at(seconds - 1), quiet: false), "never fire early")
            suite.expect(clock.consume(now: at(seconds), quiet: false), "fire on time despite unrelated preferences")
            suite.expect(!clock.consume(now: at(seconds), quiet: false), "one bubble per deadline")
            suite.expect(!clock.consume(now: at(2 * seconds), quiet: true) && clock.due == at(3 * seconds),
                         "skip a quiet interval without catch-up")
        }
        clock.snooze(hours: 1, now: t)
        clock.sync(minutes: 15, now: at(5))
        clock.suspend()
        suite.expect(clock.due == nil && !clock.consume(now: at(100), quiet: false), "no work while asleep")
        clock.sync(minutes: 15, now: at(200))
        suite.expect(clock.due == at(3600) && clock.consume(now: at(3600), quiet: false)
                     && clock.snoozedUntil == nil && clock.due == at(4500), "snooze survives lock and interval changes")
        clock.snooze(hours: 3, now: t)
        suite.expect(clock.due == at(10800), "long snooze")
        clock.resume(now: at(100))
        suite.expect(clock.due == at(1000) && clock.snoozedUntil == nil, "resume starts a fresh interval")
        suite.expect(!clock.consume(now: at(2200), quiet: false) && clock.due == at(3100), "drop stale alerts")
        clock.suspend()
        clock.sync(minutes: 15, now: at(5000))
        suite.expect(clock.due == at(5900), "no stale reminder on wake")
    }
}
