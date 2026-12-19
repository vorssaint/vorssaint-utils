// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum MenuBarCalendarStyle: String, CaseIterable, Identifiable {
    case time
    case date
    case dateAndTime
    case weekdayDate
    case weekdayDateAndTime
    case twoLine
    case custom

    var id: String { rawValue }

    static func sanitized(_ raw: String?) -> MenuBarCalendarStyle {
        raw.flatMap(Self.init(rawValue:)) ?? .dateAndTime
    }

    func title(_ text: MenuBarCalendarStrings) -> String {
        switch self {
        case .time: return text.time
        case .date: return text.date
        case .dateAndTime: return text.dateAndTime
        case .weekdayDate: return text.weekdayDate
        case .weekdayDateAndTime: return text.weekdayDateAndTime
        case .twoLine: return text.twoLine
        case .custom: return text.custom
        }
    }
}

/// The menu bar title is a pure value: defaults in, text out. The controller
/// and the Settings preview both format through here, so they cannot drift.
enum MenuBarCalendarSupport {
    static let defaultStyle = MenuBarCalendarStyle.dateAndTime
    static let defaultCustomFormat = "EEE d MMM HH:mm"
    static let maximumTitleLength = 34

    static var style: MenuBarCalendarStyle {
        style(in: .standard)
    }

    static func style(in defaults: UserDefaults) -> MenuBarCalendarStyle {
        MenuBarCalendarStyle.sanitized(defaults.string(forKey: DefaultsKey.menuBarCalendarStyle))
    }

    static var customFormat: String {
        customFormat(in: .standard)
    }

    static func customFormat(in defaults: UserDefaults) -> String {
        let stored = defaults.string(forKey: DefaultsKey.menuBarCalendarCustomFormat) ?? ""
        return stored.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static var showsSeconds: Bool {
        showsSeconds(in: .standard)
    }

    static func showsSeconds(in defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: DefaultsKey.menuBarCalendarShowsSeconds)
    }

    static var showsNextEvent: Bool {
        showsNextEvent(in: .standard)
    }

    static func showsNextEvent(in defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: DefaultsKey.menuBarCalendarShowsNextEvent)
    }

    static var showsIcon: Bool {
        showsIcon(in: .standard)
    }

    static func showsIcon(in defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: DefaultsKey.menuBarCalendarShowsIcon)
    }

    static var showsWeekNumbers: Bool {
        showsWeekNumbers(in: .standard)
    }

    static func showsWeekNumbers(in defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: DefaultsKey.menuBarCalendarWeekNumbers)
    }

    static var isEnabled: Bool {
        isEnabled(in: .standard)
    }

    static func isEnabled(in defaults: UserDefaults) -> Bool {
        AppFeature.notchCalendar.isAvailable(in: defaults)
            && defaults.bool(forKey: DefaultsKey.menuBarCalendarEnabled)
    }

    /// Stored as excluded identifiers so a calendar added later starts shown.
    static func excludedCalendars(in defaults: UserDefaults = .standard) -> Set<String> {
        Set(defaults.stringArray(forKey: DefaultsKey.menuBarCalendarExcluded) ?? [])
    }

    static func setCalendar(_ identifier: String, shown: Bool,
                            in defaults: UserDefaults = .standard) {
        var excluded = excludedCalendars(in: defaults)
        if shown { excluded.remove(identifier) } else { excluded.insert(identifier) }
        defaults.set(excluded.sorted(), forKey: DefaultsKey.menuBarCalendarExcluded)
    }

    /// A date format string that follows the chosen locale's field order and
    /// 12/24-hour habit. Custom patterns win when they produce a date.
    static func dateFormat(style: MenuBarCalendarStyle, customFormat: String,
                           showsSeconds: Bool, locale: Locale,
                           calendar: Calendar = .current) -> String {
        let template: String
        switch style {
        case .time: template = showsSeconds ? "jmmss" : "j"
        case .date: template = "MMMd"
        case .dateAndTime: template = showsSeconds ? "MMMd jmmss" : "MMMd j"
        case .weekdayDate: template = "EEEMMMd"
        case .weekdayDateAndTime: template = showsSeconds ? "EEEMMMd jmmss" : "EEEMMMd j"
        case .twoLine:
            let date = localizedPattern("MMMd", locale: locale, calendar: calendar)
            let weekday = localizedPattern("EEE", locale: locale, calendar: calendar)
            let time = localizedPattern(showsSeconds ? "jmmss" : "jmm",
                                        locale: locale, calendar: calendar)
            return date + "\n" + weekday + " " + time
        case .custom:
            let pattern = customFormat.trimmingCharacters(in: .whitespacesAndNewlines)
            return pattern.isEmpty ? dateFormat(style: .dateAndTime, customFormat: "",
                                                showsSeconds: showsSeconds, locale: locale,
                                                calendar: calendar) : pattern
        }
        return localizedPattern(template, locale: locale, calendar: calendar)
    }

    private static func localizedPattern(_ template: String, locale: Locale,
                                         calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.dateFormat
    }

    static func clockText(now: Date, style: MenuBarCalendarStyle, customFormat: String,
                          showsSeconds: Bool, locale: Locale,
                          calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = dateFormat(style: style, customFormat: customFormat,
                                          showsSeconds: showsSeconds, locale: locale,
                                          calendar: calendar)
        return formatter.string(from: now)
    }

    static func nextEvent(_ events: [NotchCalendarEvent], now: Date) -> NotchCalendarEvent? {
        NotchCalendarSupport.next(events, now: now)
    }

    /// Clock plus, optionally, the next event's title. The tooltip carries the
    /// full detail; this string stays short enough for a crowded menu bar.
    static func title(now: Date, events: [NotchCalendarEvent],
                      style: MenuBarCalendarStyle, customFormat: String,
                      showsSeconds: Bool, showsNextEvent: Bool, locale: Locale,
                      calendar: Calendar = .current, untitled: String = "",
                      maximumLength: Int = maximumTitleLength) -> String {
        var title = clockText(now: now, style: style, customFormat: customFormat,
                              showsSeconds: showsSeconds, locale: locale, calendar: calendar)
        if showsNextEvent, let event = nextEvent(events, now: now) {
            let name = event.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let eventName = name.isEmpty ? untitled : name
            if !eventName.isEmpty { title += " · " + eventName }
        }
        return compact(title, limit: maximumLength)
    }

    static func compact(_ text: String, limit: Int) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false).map { line in
            let collapsed = line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard collapsed.count > limit, limit > 1 else { return collapsed }
            return String(collapsed.prefix(limit - 1)) + "…"
        }.joined(separator: "\n")
    }
}
