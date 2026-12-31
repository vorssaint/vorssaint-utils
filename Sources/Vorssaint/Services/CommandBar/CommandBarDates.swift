// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The questions about time that people put into a search field: what day is
/// it three weeks from now, how many days until a date, what time it is
/// somewhere else. Answered by the calendar this Mac already carries, never by
/// the network: the bar promised it does not go to the internet, and that
/// promise is worth more than a currency rate.
///
/// Deliberately narrow, like the calculator: every answer needs a full pattern
/// (a number, a unit and a direction, or a time word and a place). Anything
/// short of that is left to the search, because a launcher that guesses at
/// dates turns "3 dias" into an answer nobody asked for.
enum CommandBarDates {
    struct Result: Equatable {
        /// The answer itself, written the way this Mac writes dates.
        let formatted: String
        /// One line under it: the weekday, the place, whatever gives it sense.
        let detail: String
    }

    // MARK: - Parser vocabulary
    //
    // Not visible text: people type in their own words whatever the interface
    // language is, so each set carries the languages the app speaks, already
    // folded (no accents, lower case).

    private static let todayWords: Set<String> = [
        "today", "hoje", "heute", "hoy", "oggi", "aujourdhui", "aujourd'hui",
        "segodnya", "сегодня", "bugun", "今日", "오늘", "今天",
    ]
    private static let futureWords: Set<String> = [
        "in", "em", "daqui", "dentro", "nach", "tra", "fra", "dans", "через",
        "sonra", "後", "후", "后", "from",
    ]
    private static let pastWords: Set<String> = [
        "ago", "atras", "ha", "hace", "vor", "fa", "назад", "once", "前", "전",
    ]
    private static let untilWords: Set<String> = [
        "until", "till", "ate", "hasta", "bis", "fino", "jusqu", "до", "kadar",
        "까지", "까지는",
    ]
    private static let timeWords: Set<String> = [
        "time", "hora", "horas", "hour", "uhrzeit", "uhr", "ora", "heure",
        "время", "saat", "時刻", "時間", "시간", "时间", "现在",
    ]

    private static let units: [String: Calendar.Component] = {
        var map: [String: Calendar.Component] = [:]
        func add(_ names: [String], _ component: Calendar.Component) {
            for name in names { map[name] = component }
        }
        add(["day", "days", "dia", "dias", "tag", "tage", "giorno", "giorni",
             "jour", "jours", "den", "dnya", "dney", "дня", "дней", "день",
             "gun", "gunler", "日", "일", "天"], .day)
        add(["week", "weeks", "semana", "semanas", "woche", "wochen", "settimana",
             "settimane", "semaine", "semaines", "nedelya", "недели", "недель",
             "неделя", "hafta", "週", "주", "周", "星期"], .weekOfYear)
        add(["month", "months", "mes", "meses", "monat", "monate", "mese", "mesi",
             "mois", "месяц", "месяца", "месяцев", "ay", "月", "월", "个月"], .month)
        add(["year", "years", "ano", "anos", "jahr", "jahre", "anno", "anni",
             "an", "ans", "annee", "annees", "god", "года", "лет", "год", "yil",
             "年", "년"], .year)
        return map
    }()

    /// Places whose everyday name differs from the one the time zone database
    /// uses. The database covers the rest on its own, so this stays a handful
    /// rather than a table to maintain.
    private static let placeAliases: [String: String] = [
        "londres": "London", "lisboa": "Lisbon", "roma": "Rome",
        "moscou": "Moscow", "moscovo": "Moscow", "москва": "Moscow",
        "nova york": "New_York", "nueva york": "New_York", "nova iorque": "New_York",
        "cidade do mexico": "Mexico_City", "ciudad de mexico": "Mexico_City",
        "pequim": "Beijing", "pequin": "Beijing", "toquio": "Tokyo", "tokio": "Tokyo",
        "genebra": "Geneva", "viena": "Vienna", "copenhague": "Copenhagen",
        "praga": "Prague", "atenas": "Athens", "varsovia": "Warsaw",
        "bruxelas": "Brussels", "zurique": "Zurich", "munique": "Munich",
        "colonia": "Cologne", "estocolmo": "Stockholm", "hamburgo": "Hamburg",
    ]

    /// Every time zone by the folded name of the city in its identifier, built
    /// once. "America/Sao_Paulo" answers to "sao paulo".
    private static let zonesByCity: [String: TimeZone] = {
        var map: [String: TimeZone] = [:]
        for identifier in TimeZone.knownTimeZoneIdentifiers {
            guard let zone = TimeZone(identifier: identifier) else { continue }
            guard let city = identifier.split(separator: "/").last else { continue }
            let name = CommandBarSearch.normalized(
                city.replacingOccurrences(of: "_", with: " "))
            // The first identifier wins: the list is sorted, and the plain
            // "Europe/London" comes before any legacy link to it.
            if map[name] == nil { map[name] = zone }
        }
        for (alias, city) in placeAliases {
            let name = CommandBarSearch.normalized(city.replacingOccurrences(of: "_", with: " "))
            if let zone = map[name] { map[alias] = zone }
        }
        return map
    }()

    // MARK: - Answering

    static func evaluate(_ input: String,
                         now: Date = Date(),
                         calendar: Calendar = .current,
                         locale: Locale = .current) -> Result? {
        let trimmed = input.trimmingCharacters(in: .whitespaces)
        guard trimmed.count <= 80 else { return nil }
        let tokens = CommandBarSearch.normalized(trimmed).split(separator: " ").map(String.init)
        guard tokens.count >= 2 else { return nil }

        if let result = writtenDateAnswer(tokens, now: now, calendar: calendar, locale: locale) {
            return result
        }
        if let result = relativeDate(tokens, now: now, calendar: calendar, locale: locale) {
            return result
        }
        if let result = daysUntil(tokens, now: now, calendar: calendar, locale: locale) {
            return result
        }
        return timeSomewhereElse(tokens, now: now, locale: locale)
    }

    private static func writtenDateAnswer(_ tokens: [String], now: Date,
                                          calendar: Calendar, locale: Locale) -> Result? {
        func date(_ words: ArraySlice<String>, near reference: Date) -> Date? {
            parseDate(words.joined(separator: " "), now: reference, calendar: calendar,
                      locale: locale, nearest: true)
        }
        if tokens.starts(with: ["days", "between"]), let and = tokens.firstIndex(of: "and"),
           let start = date(tokens[2..<and], near: now),
           let end = date(tokens[(and + 1)...], near: start) {
            return dayCount(from: start, to: end, calendar: calendar, locale: locale)
        }

        let offset: ArraySlice<String>
        let anchor: ArraySlice<String>
        let backwards: Bool
        if let sign = tokens.firstIndex(where: { $0 == "+" || $0 == "-" }) {
            anchor = tokens[..<sign]
            offset = tokens[(sign + 1)...]
            backwards = tokens[sign] == "-"
        } else if let before = tokens.firstIndex(of: "before") {
            anchor = tokens[(before + 1)...]
            offset = tokens[..<before]
            backwards = true
        } else {
            return nil
        }
        guard (1...2).contains(offset.count), let first = offset.first else { return nil }
        let digits = first.prefix(while: \.isNumber)
        guard let amount = Int(digits), amount <= 10_000 else { return nil }
        let suffix = String(first.dropFirst(digits.count))
        guard suffix.isEmpty || offset.count == 1 else { return nil }
        let unit = offset.dropFirst().first ?? suffix
        let component: Calendar.Component
        switch unit {
        case "": component = .day
        case "mo": component = .month
        default:
            guard let known = units[unit] else { return nil }
            component = known
        }
        guard let start = date(anchor, near: now),
              let result = calendar.date(byAdding: component, value: backwards ? -amount : amount,
                                         to: start) else { return nil }
        return Result(formatted: longDate(result, calendar: calendar, locale: locale),
                      detail: weekday(result, calendar: calendar, locale: locale))
    }

    /// "in 3 weeks", "daqui 3 semanas", "3 days ago", "hoje + 10 dias".
    private static func relativeDate(_ tokens: [String],
                                     now: Date,
                                     calendar: Calendar,
                                     locale: Locale) -> Result? {
        // The number and its unit have to sit together; everything else in the
        // phrase only decides which way to count.
        var amount: Int?
        var component: Calendar.Component?
        for index in tokens.indices.dropLast() {
            guard let value = Int(tokens[index]), value.magnitude <= 10_000,
                  let unit = units[tokens[index + 1]] else { continue }
            amount = value
            component = unit
            break
        }
        guard let amount, let component else { return nil }

        let hasToday = tokens.contains(where: todayWords.contains)
        let hasPast = tokens.contains(where: pastWords.contains)
        let hasFuture = tokens.contains(where: futureWords.contains)
        let hasMinus = tokens.contains("-")
        // Without a direction "3 days" is not a question, and answering it
        // would push aside whatever the person was really looking for.
        guard hasToday || hasPast || hasFuture else { return nil }

        let backwards = hasPast || hasMinus
        guard let date = calendar.date(byAdding: component,
                                       value: backwards ? -amount : amount,
                                       to: now) else { return nil }
        return Result(formatted: longDate(date, calendar: calendar, locale: locale),
                      detail: weekday(date, calendar: calendar, locale: locale))
    }

    /// "days until 25/12", "dias ate 25/12": how far away a written date is.
    private static func daysUntil(_ tokens: [String],
                                  now: Date,
                                  calendar: Calendar,
                                  locale: Locale) -> Result? {
        guard let untilIndex = tokens.firstIndex(where: untilWords.contains),
              untilIndex + 1 < tokens.count else { return nil }
        let written = tokens[(untilIndex + 1)...].joined(separator: " ")
        guard let target = parseDate(written, now: now, calendar: calendar, locale: locale)
        else { return nil }
        return dayCount(from: now, to: target, calendar: calendar, locale: locale)
    }

    private static func dayCount(from start: Date, to target: Date,
                                 calendar: Calendar, locale: Locale) -> Result? {
        let startOfDay = calendar.startOfDay(for: start)
        let startOfTarget = calendar.startOfDay(for: target)
        guard let days = calendar.dateComponents([.day], from: startOfDay, to: startOfTarget).day
        else { return nil }
        let formatter = DateComponentsFormatter()
        formatter.calendar = {
            var calendar = calendar
            calendar.locale = locale
            return calendar
        }()
        formatter.allowedUnits = [.day]
        formatter.unitsStyle = .full
        guard let counted = formatter.string(from: DateComponents(day: abs(days)))
        else { return nil }
        return Result(formatted: counted, detail: longDate(target, calendar: calendar, locale: locale))
    }

    /// "time in tokyo", "hora em londres", "tokyo time".
    private static func timeSomewhereElse(_ tokens: [String],
                                          now: Date,
                                          locale: Locale) -> Result? {
        guard tokens.contains(where: timeWords.contains) else { return nil }
        // Whatever is left after the time word and the little joining words is
        // the name of the place, which may well be two words long.
        let rest = tokens.filter { !timeWords.contains($0) && !futureWords.contains($0)
            && $0 != "a" && $0 != "at" && $0 != "de" }
        guard !rest.isEmpty else { return nil }
        let name = rest.joined(separator: " ")
        guard let zone = zonesByCity[name] ?? zonesByCity[rest[rest.count - 1]] else { return nil }

        let time = DateFormatter()
        time.locale = locale
        time.timeZone = zone
        time.dateStyle = .none
        time.timeStyle = .short
        let day = DateFormatter()
        day.locale = locale
        day.timeZone = zone
        day.dateStyle = .full
        day.timeStyle = .none
        let place = zone.identifier.split(separator: "/").last
            .map { $0.replacingOccurrences(of: "_", with: " ") } ?? zone.identifier
        return Result(formatted: time.string(from: now),
                      detail: place + " · " + day.string(from: now))
    }

    // MARK: - Writing and reading dates

    private static func longDate(_ date: Date, calendar: Calendar, locale: Locale) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = calendar.timeZone
        formatter.locale = locale
        formatter.dateStyle = .long
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }

    private static func weekday(_ date: Date, calendar: Calendar, locale: Locale) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = calendar.timeZone
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate("EEEE")
        return formatter.string(from: date)
    }

    /// A countdown looks forward. Arithmetic uses the closest occurrence instead.
    private static func parseDate(_ written: String,
                                  now: Date,
                                  calendar: Calendar,
                                  locale: Locale,
                                  nearest: Bool = false) -> Date? {
        let day: Int
        let month: Int
        var explicitYear: Int?
        let words = written.split(separator: " ")
        if nearest && (2...3).contains(words.count) {
            let dayFirst = Int(words[0]) != nil
            let name = String(words[dayFirst ? 1 : 0])
            let number = words[dayFirst ? 0 : 1]
            guard let value = Int(number), number.allSatisfy(\.isNumber),
                  let index = monthNumber(name, calendar: calendar, locale: locale) else { return nil }
            day = value
            month = index
            if words.count == 3 {
                guard words[2].count == 4, words[2].allSatisfy(\.isNumber),
                      let year = Int(words[2]), year > 0 else { return nil }
                explicitYear = year
            }
        } else {
            if nearest {
                let fields = written.components(separatedBy: CharacterSet(charactersIn: "/.-"))
                guard (2...3).contains(fields.count),
                      fields.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return nil }
            }
            let short = DateFormatter()
            short.locale = locale
            short.calendar = calendar
            short.timeZone = calendar.timeZone
            short.dateStyle = .short
            short.timeStyle = .none
            if let date = short.date(from: written) { return date }

            let parts = written.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
            guard parts.count == 2 else { return nil }
            let order = dayComesFirst(locale: locale)
            day = order ? parts[0] : parts[1]
            month = order ? parts[1] : parts[0]
        }
        guard (1...31).contains(day), (1...12).contains(month) else { return nil }
        let year = calendar.component(.year, from: now)
        let today = calendar.startOfDay(for: now)
        // Even across a skipped leap year, February 29 recurs within eight years.
        let first = explicitYear ?? (nearest ? year - 8 : year)
        let last = explicitYear ?? (year + 8)
        var closest: Date?
        for candidateYear in first...last {
            let components = DateComponents(year: candidateYear, month: month, day: day)
            guard let candidate = calendar.date(from: components),
                  calendar.component(.month, from: candidate) == month,
                  calendar.component(.day, from: candidate) == day else { continue }
            if candidate >= today {
                if let closest, today.timeIntervalSince(closest) < candidate.timeIntervalSince(today) {
                    return closest
                }
                return candidate
            }
            if nearest { closest = candidate }
        }
        return closest
    }

    private static func monthNumber(_ name: String, calendar: Calendar, locale: Locale) -> Int? {
        var local = calendar
        for language in [locale, Locale(identifier: "en_US")] {
            local.locale = language
            for names in [local.monthSymbols, local.shortMonthSymbols] {
                if let index = names.firstIndex(where: { CommandBarSearch.normalized($0) == name }) {
                    return index + 1
                }
            }
        }
        return nil
    }

    /// Whether this Mac writes the day before the month.
    private static func dayComesFirst(locale: Locale) -> Bool {
        let format = DateFormatter.dateFormat(fromTemplate: "yMd", options: 0, locale: locale) ?? "M/d/y"
        guard let day = format.firstIndex(of: "d"), let month = format.firstIndex(of: "M")
        else { return false }
        return day < month
    }
}
