// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum NotchRemindersTests {
    static func run(_ suite: TestSuite) {
        let domain = "com.vorssaint.tests.notch-reminders.\(UUID())"
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        suite.expect((AppFeature.availabilityDefaults[AppFeature.notchReminders.availabilityKey] as? Bool) == false
                     && !AppFeature.notchReminders.isAvailable(in: defaults)
                     && !AppFeature.notch.initialInstallGroup.contains(.notchReminders)
                     && AppFeature.notchReminders.permissions == [.reminders],
                     "Reminders is an explicit install with its own permission")
        defaults.set(true, forKey: AppFeature.notch.availabilityKey)
        defaults.set(true, forKey: AppFeature.notchReminders.availabilityKey)
        defaults.set(true, forKey: DefaultsKey.notchRemindersEnabled)
        defaults.set(true, forKey: DefaultsKey.notchEnabled)
        suite.expect(NotchSupport.moduleShortcut("u", modules: NotchSupport.modules(in: defaults)) == .reminders
                     && AppFeature.activeFeatures(using: .reminders, defaults: defaults) == [.notchReminders],
                     "installed Reminders has a direct section key and reports its permission")
        defaults.set("reminders", forKey: DefaultsKey.notchHiddenModules)
        suite.expect(!NotchSupport.modules(in: defaults).contains(.reminders)
                     && AppFeature.activeFeatures(using: .reminders, defaults: defaults).isEmpty,
                     "hiding the section removes its shortcut and active permission use")

        let baseline = FeatureStrings.notchReminders(.enUS)
        for language in AppLanguage.allCases {
            LocalizationTests.check(FeatureStrings.notchReminders(language), against: baseline,
                                    name: "Reminders (\(language.rawValue))", suite: suite)
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Istanbul")!
        func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
        }

        let home = NotchReminderList(id: "home", title: "Home", writable: true)
        let work = NotchReminderList(id: "work", title: "Work", writable: false)
        let allDay = NotchReminder(id: "allDay", title: "Buy groceries", list: home,
                                   due: NotchReminder.captureDate(date(27), timeZone: calendar.timeZone))
        let timed = NotchReminder(id: "timed", title: "Pick up", list: work,
                                  due: DateComponents(year: 2026, month: 11, day: 27, hour: 18))
        let undated = NotchReminder(id: "undated", title: "Read", list: home, due: nil)
        suite.expect(allDay.group(at: date(27, 23, 59), calendar: calendar) == .today
                     && allDay.group(at: date(28), calendar: calendar) == .overdue,
                     "all-day reminders become overdue at midnight")
        suite.expect(timed.group(at: date(26, 18), calendar: calendar) == .upcoming
                     && timed.group(at: date(27, 18), calendar: calendar) == .today
                     && timed.group(at: date(27, 18, 1), calendar: calendar) == .overdue
                     && undated.group(at: date(27), calendar: calendar) == .undated,
                     "clock deadlines and undated rows use different boundaries")
        let zonedDue = DateComponents(timeZone: TimeZone(identifier: "America/New_York"),
                                     year: 2026, month: 11, day: 27, hour: 18, minute: 20)
        let newDay = NotchReminder.captureDate(date(28), timeZone: calendar.timeZone)
        let movedDue = NotchReminderDateEdit.day(newDay).applying(to: zonedDue)
        suite.expect(movedDue?.day == 28 && movedDue?.hour == 18 && movedDue?.minute == 20
                     && movedDue?.timeZone == zonedDue.timeZone,
                     "moving a reminder to another day preserves its assigned time and zone")
        let newlyDated = NotchReminderDateEdit.day(newDay).applying(to: nil)
        suite.expect(newlyDated?.day == 28 && newlyDated?.hour == nil && newlyDated?.timeZone == nil,
                     "adding a day to an undated reminder gives it an all-day deadline")
        suite.expect(NotchReminderDateEdit.unchanged.applying(to: zonedDue) == zonedDue
                     && NotchReminderDateEdit.remove.applying(to: zonedDue) == nil,
                     "title-only edits preserve the deadline and date removal clears it")

        var eastern = Calendar(identifier: .gregorian)
        eastern.timeZone = TimeZone(identifier: "America/New_York")!
        let oldAlarm = eastern.date(from: DateComponents(year: 2026, month: 3, day: 7, hour: 18))!
        let newDeadline = DateComponents(timeZone: eastern.timeZone, year: 2026, month: 3, day: 9, hour: 18)
        let shift = NotchReminderDateEdit.alarmDayShift(from: oldAlarm, to: newDeadline, calendar: eastern)
        let movedAlarm = shift.flatMap { eastern.date(byAdding: .day, value: $0, to: oldAlarm) }
        suite.expect(shift == 2 && movedAlarm == eastern.date(from: newDeadline),
                     "moving a reminder repairs an old absolute alarm and keeps its local time across DST")

        let reminders = [undated, timed, allDay]
        suite.expect(NotchReminder.visible(reminders, selectedLists: [], calendar: calendar).map(\.id)
                     == ["allDay", "timed", "undated"],
                     "dated reminders precede undated ones in chronological order")
        suite.expect(NotchReminder.visible(reminders, selectedLists: ["home"], calendar: calendar).map(\.id)
                     == ["allDay", "undated"]
                     && NotchReminder.visible(reminders, selectedLists: ["missing"], calendar: calendar).isEmpty
                     && NotchReminderListFilter.missing(["work", "missing"], in: [home, work]) == ["missing"],
                     "a missing selected list never falls back to showing all reminders")
        let saved = NotchReminderListFilter.encode(["home", "work"])
        suite.expect(NotchReminderListFilter.decode(saved) == ["home", "work"],
                     "list preferences round trip as identifiers")

        var state = NotchReminderOperations()
        let draft = NotchReminderDraft(title: " Draft ", date: date(27), listID: "gone")
        state.draft = draft
        let originalRead = state.beginRead()
        let renewedRead = state.beginRead()
        suite.expect(originalRead != renewedRead && state.read == renewedRead, "new reads supersede old ones")
        let write = state.beginWrite()
        let duplicate = state.beginWrite()
        suite.expect(write && !duplicate && state.read == nil, "a write blocks duplicates and invalidates outstanding reads")
        state.finishWrite()
        suite.expect(state.draft == draft && draft.trimmedTitle == "Draft",
                     "a failed write, including a missing target, preserves the entire draft")
        _ = state.beginWrite()
        state.finishWrite(savedDraft: draft)
        suite.expect(!state.writing && state.draft == NotchReminderDraft(), "successful capture clears the draft")
    }
}
