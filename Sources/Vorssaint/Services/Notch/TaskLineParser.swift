// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// What a matched token meant: a due date (times fold into the date), the
/// `#project`, or the priority. The island draws each kind as its own chip.
enum TaskTokenKind {
    case date, project, priority
}

/// One token the parser consumed, with where it sat in the typed line so the
/// island can draw it as a chip beside the plain title.
struct ParsedTaskToken {
    let range: Range<String.Index>
    let kind: TaskTokenKind
}

/// A typed line with its tokens taken out: the title, the optional due date
/// with whether a time was given, the optional `#project`, and the priority
/// where 1 is most urgent and 4 the default.
struct ParsedTaskLine {
    let title: String
    let due: Date?
    let dueHasTime: Bool
    let project: String?
    let priority: Int
    let tokens: [ParsedTaskToken]
}

/// Turns a typed line into a task: date words, times, `#project` and a
/// trailing `!` or `p1`..`p4`. Pure, so the island and the tests share it.
///
/// Date words, case-insensitive: today, tonight (today at 9pm), tomorrow
/// (tmr), weekdays as the next occurrence counting today, `next <weekday>`
/// as that day in the next Monday-start week, `next week` as next Monday,
/// and `in N days` / `in N weeks`. Times (`3pm`, `3:30pm`, `15:00`, optional
/// `at` before) combine with a date word, or mean today at that time
/// (tomorrow once past). Only whole tokens match, so `monday.com` stays.
enum TaskLineParser {
    private static let weekdays = [
        "monday": 2, "mon": 2,
        "tuesday": 3, "tue": 3, "tues": 3,
        "wednesday": 4, "wed": 4,
        "thursday": 5, "thu": 5, "thur": 5, "thurs": 5,
        "friday": 6, "fri": 6,
        "saturday": 7, "sat": 7,
        "sunday": 1, "sun": 1,
    ]

    /// Matches `3pm`, `3:30pm` and `15:00`, with an optional `am`/`pm`.
    /// A lone number is not a time: `buy 3 eggs` keeps its `3`.
    private static let timePattern = try! NSRegularExpression(
        pattern: #"^(\d{1,2})(?::(\d{2}))?\s*([aApP][mM])?$"#)

    static func parse(_ line: String, now: Date, calendar: Calendar) -> ParsedTaskLine {
        let day = calendar.startOfDay(for: now)
        var tokens: [(text: String, range: Range<String.Index>)] = []
        var cursor = line.startIndex
        while cursor < line.endIndex {
            while cursor < line.endIndex && line[cursor].isWhitespace { cursor = line.index(after: cursor) }
            guard cursor < line.endIndex else { break }
            let start = cursor
            while cursor < line.endIndex && !line[cursor].isWhitespace { cursor = line.index(after: cursor) }
            tokens.append((String(line[start..<cursor]), start..<cursor))
        }

        var titleParts: [String] = []
        var matched: [ParsedTaskToken] = []
        var dueDay: Date?
        var time: (hour: Int, minute: Int)?
        var atPending: Range<String.Index>?
        var project: String?
        var projectSet = false
        var priority = 4
        var i = 0

        func stripped(_ text: String) -> String {
            var core = text
            while let first = core.first, first.isWhitespace || "([{".contains(first) { core.removeFirst() }
            // A trailing ! stays: a lone one is top priority, and a title
            // word keeps its own mark.
            while let last = core.last, last.isWhitespace || ",.;:)]}?".contains(last) { core.removeLast() }
            return core
        }

        func consumeTime(_ text: String) -> (hour: Int, minute: Int)? {
            let raw = text.trimmingCharacters(in: .whitespaces)
            guard let match = timePattern.firstMatch(
                in: raw, range: NSRange(raw.startIndex..., in: raw)) else { return nil }
            func group(_ n: Int) -> String? {
                let range = match.range(at: n)
                guard range.location != NSNotFound, let r = Range(range, in: raw) else { return nil }
                return String(raw[r])
            }
            guard let hourText = group(1), var hour = Int(hourText) else { return nil }
            let minute = group(2).flatMap(Int.init) ?? 0
            guard minute < 60 else { return nil }
            if let suffix = group(3)?.lowercased() {
                guard (1...12).contains(hour) else { return nil }
                if suffix == "am" { hour = hour == 12 ? 0 : hour }
                else { hour = hour == 12 ? 12 : hour + 12 }
            } else {
                guard raw.contains(":") else { return nil }
                guard (0...23).contains(hour) else { return nil }
            }
            return (hour, minute)
        }

        while i < tokens.count {
            let token = tokens[i]
            let core = stripped(token.text)
            let lower = core.lowercased()

            // `in N days` / `in N weeks`.
            if lower == "in", i + 2 < tokens.count,
               let amount = Int(stripped(tokens[i + 1].text)) {
                let unit = stripped(tokens[i + 2].text).lowercased()
                let days: Int?
                if unit == "day" || unit == "days" { days = amount }
                else if unit == "week" || unit == "weeks" { days = amount * 7 }
                else { days = nil }
                if let days {
                    dueDay = calendar.date(byAdding: .day, value: days, to: day)
                    matched.append(ParsedTaskToken(range: token.range, kind: .date))
                    matched.append(ParsedTaskToken(range: tokens[i + 1].range, kind: .date))
                    matched.append(ParsedTaskToken(range: tokens[i + 2].range, kind: .date))
                    i += 3
                    continue
                }
            }

            // `next <weekday>` is that day in the next Monday-start week;
            // `next week` is next Monday.
            if lower == "next", i + 1 < tokens.count {
                let next = stripped(tokens[i + 1].text).lowercased()
                if next == "week" {
                    dueDay = Self.nextWeekMonday(from: day, calendar: calendar)
                    matched.append(ParsedTaskToken(range: token.range, kind: .date))
                    matched.append(ParsedTaskToken(range: tokens[i + 1].range, kind: .date))
                    i += 2
                    continue
                }
                if let target = weekdays[next] {
                    dueDay = Self.nextWeekday(target, from: day, calendar: calendar, nextWeek: true)
                    matched.append(ParsedTaskToken(range: token.range, kind: .date))
                    matched.append(ParsedTaskToken(range: tokens[i + 1].range, kind: .date))
                    i += 2
                    continue
                }
            }

            if lower == "today" {
                dueDay = day
                matched.append(ParsedTaskToken(range: token.range, kind: .date))
                i += 1
                continue
            }
            if lower == "tonight" {
                dueDay = day
                time = (21, 0)
                matched.append(ParsedTaskToken(range: token.range, kind: .date))
                i += 1
                continue
            }
            if lower == "tomorrow" || lower == "tmr" {
                dueDay = calendar.date(byAdding: .day, value: 1, to: day)
                matched.append(ParsedTaskToken(range: token.range, kind: .date))
                i += 1
                continue
            }
            if let target = weekdays[lower] {
                dueDay = Self.nextWeekday(target, from: day, calendar: calendar, nextWeek: false)
                matched.append(ParsedTaskToken(range: token.range, kind: .date))
                i += 1
                continue
            }
            if lower == "at", i + 1 < tokens.count,
               consumeTime(stripped(tokens[i + 1].text)) != nil {
                atPending = token.range
                i += 1
                continue
            }
            if let parsed = consumeTime(core) {
                time = parsed
                if let at = atPending {
                    matched.append(ParsedTaskToken(range: at, kind: .date))
                    atPending = nil
                }
                matched.append(ParsedTaskToken(range: token.range, kind: .date))
                i += 1
                continue
            }
            atPending = nil
            if core.hasPrefix("#"), core.count > 1 {
                if !projectSet {
                    project = String(core.dropFirst())
                    projectSet = true
                }
                matched.append(ParsedTaskToken(range: token.range, kind: .project))
                i += 1
                continue
            }
            if core == "!" {
                priority = 1
                matched.append(ParsedTaskToken(range: token.range, kind: .priority))
                i += 1
                continue
            }
            if let value = Self.priorityValue(lower) {
                priority = value
                matched.append(ParsedTaskToken(range: token.range, kind: .priority))
                i += 1
                continue
            }
            titleParts.append(token.text)
            i += 1
        }

        var due: Date?
        var dueHasTime = false
        if let time {
            dueHasTime = true
            let base = dueDay ?? day
            var components = calendar.dateComponents([.year, .month, .day], from: base)
            components.hour = time.hour
            components.minute = time.minute
            due = calendar.date(from: components)
            // A time alone means today at that time, or tomorrow once past.
            if dueDay == nil, let candidate = due, candidate <= now {
                due = calendar.date(byAdding: .day, value: 1, to: candidate)
            }
        } else {
            due = dueDay
        }

        let title = titleParts.joined(separator: " ")
        matched.sort { $0.range.lowerBound < $1.range.lowerBound }
        return ParsedTaskLine(title: title, due: due, dueHasTime: dueHasTime,
                              project: project, priority: priority, tokens: matched)
    }

    /// `!1`..`!4` and `p1`..`p4` as whole tokens, where 1 is most urgent.
    private static func priorityValue(_ lower: String) -> Int? {
        if lower.count == 2, lower.first == "p" || lower.first == "!" {
            if let value = lower.last.flatMap({ Int(String($0)) }), (1...4).contains(value) {
                return value
            }
        }
        return nil
    }

    /// The next `target` weekday (Gregorian 1 = Sunday .. 7 = Saturday),
    /// counting today. Asked with `next`, it is that day in the next
    /// Monday-start week instead, so Sunday still belongs to this week.
    private static func nextWeekday(_ target: Int, from day: Date,
                                    calendar: Calendar, nextWeek: Bool) -> Date? {
        if nextWeek {
            guard let monday = nextWeekMonday(from: day, calendar: calendar) else { return nil }
            return calendar.date(byAdding: .day, value: (target + 5) % 7, to: monday)
        }
        let current = calendar.component(.weekday, from: day)
        let ahead = (target - current + 7) % 7
        return calendar.date(byAdding: .day, value: ahead, to: day)
    }

    /// Monday of next week on a Monday-start calendar: the Monday of the
    /// week holding a week from today, so Sunday still counts as this week.
    private static func nextWeekMonday(from day: Date, calendar: Calendar) -> Date? {
        var iso = Calendar(identifier: .iso8601)
        iso.timeZone = calendar.timeZone
        iso.locale = calendar.locale
        guard let probe = calendar.date(byAdding: .day, value: 7, to: day),
              let week = iso.dateInterval(of: .weekOfYear, for: probe) else { return nil }
        return week.start
    }
}
