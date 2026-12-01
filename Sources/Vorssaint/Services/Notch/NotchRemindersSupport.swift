// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct NotchReminderList: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let writable: Bool
}

struct NotchReminder: Identifiable, Sendable {
    let id: String
    let title: String
    let list: NotchReminderList
    let due: DateComponents?

    enum Group: CaseIterable {
        case overdue, today, upcoming, undated
    }

    var hasTime: Bool {
        due?.hour != nil || due?.minute != nil || due?.second != nil
    }

    func dueDate(calendar: Calendar) -> Date? {
        guard var due, due.year != nil, due.month != nil, due.day != nil else { return nil }
        var dateCalendar = due.calendar ?? Calendar(identifier: .gregorian)
        dateCalendar.timeZone = due.timeZone ?? calendar.timeZone
        due.calendar = nil
        return dateCalendar.date(from: due)
    }

    func group(at now: Date, calendar: Calendar) -> Group {
        guard let date = dueDate(calendar: calendar) else { return .undated }
        var dueCalendar = calendar
        if let zone = due?.timeZone { dueCalendar.timeZone = zone }
        let startOfToday = dueCalendar.startOfDay(for: now)
        if hasTime ? date < now : date < startOfToday { return .overdue }
        return dueCalendar.isDate(date, inSameDayAs: now) ? .today : .upcoming
    }

    static func captureDate(_ date: Date, timeZone: TimeZone = .autoupdatingCurrent) -> DateComponents {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var components = calendar.dateComponents([.year, .month, .day], from: date)
        components.calendar = calendar
        return components
    }

    static func visible(_ reminders: [Self], selectedLists: Set<String>, calendar: Calendar) -> [Self] {
        reminders.filter { selectedLists.isEmpty || selectedLists.contains($0.list.id) }.sorted { lhs, rhs in
            switch (lhs.dueDate(calendar: calendar), rhs.dueDate(calendar: calendar)) {
            case let (left?, right?) where left != right: return left < right
            case (_?, nil): return true
            case (nil, _?): return false
            default:
                let order = lhs.title.localizedStandardCompare(rhs.title)
                return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
            }
        }
    }
}

/// A date edit changes the calendar day while preserving any assigned time.
enum NotchReminderDateEdit: Sendable {
    case unchanged, day(DateComponents), remove

    func applying(to original: DateComponents?) -> DateComponents? {
        switch self {
        case .unchanged: return original
        case .remove: return nil
        case .day(var day):
            day.hour = original?.hour
            day.minute = original?.minute
            day.second = original?.second
            day.nanosecond = original?.nanosecond
            day.timeZone = original?.timeZone
            return day
        }
    }

    /// The absolute alarm can be the date shown in Apple Reminders, even if
    /// a previous write changed only the deadline. Anchor on the first alarm
    /// so the chosen day also repairs a schedule that already drifted.
    static func alarmDayShift(from firstAlarm: Date, to due: DateComponents, calendar: Calendar) -> Int? {
        var day = due
        day.calendar = nil
        guard let deadline = calendar.date(from: day) else { return nil }
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: firstAlarm),
                                       to: calendar.startOfDay(for: deadline)).day
    }
}

struct NotchReminderDraft: Equatable, Sendable {
    var title = ""
    var date: Date?
    var listID: String?

    var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// Keeps refresh results and writes tied to the UI action that started them.
struct NotchReminderOperations {
    private(set) var read: UUID?
    private(set) var writing = false
    var draft = NotchReminderDraft()

    mutating func beginRead() -> UUID {
        let id = UUID()
        read = id
        return id
    }

    mutating func invalidateRead() { read = nil }

    mutating func beginWrite() -> Bool {
        guard !writing else { return false }
        writing = true
        invalidateRead()
        return true
    }

    mutating func finishWrite(savedDraft: NotchReminderDraft? = nil) {
        writing = false
        if let savedDraft, draft == savedDraft { draft = NotchReminderDraft() }
    }
}

enum NotchReminderListFilter {
    static func decode(_ data: Data) -> Set<String> {
        Set((try? JSONDecoder().decode([String].self, from: data)) ?? [])
    }

    static func encode(_ ids: Set<String>) -> Data {
        (try? JSONEncoder().encode(ids.sorted())) ?? Data()
    }

    static func missing(_ ids: Set<String>, in lists: [NotchReminderList]) -> Set<String> {
        ids.subtracting(lists.map(\.id))
    }
}
