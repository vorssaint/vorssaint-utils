// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreText
import Foundation

/// What one row of the menu bar clock shows. Presets follow the locale's
/// field order and 12/24-hour habit; custom takes a Unicode date pattern.
enum MenuBarCalendarStyle: String, CaseIterable, Identifiable {
    case date
    case weekdayDate
    case time
    case weekdayTime
    case dateAndTime
    case weekdayDateAndTime
    case nextEvent
    case custom

    var id: String { rawValue }

    /// The one-line clock adds the next event with its own toggle, so it
    /// does not offer the event as the whole line.
    static let singleLineChoices = allCases.filter { $0 != .nextEvent }
    static let rowChoices = allCases

    static func sanitized(_ raw: String?,
                          fallback: MenuBarCalendarStyle = .dateAndTime) -> MenuBarCalendarStyle {
        raw.flatMap(Self.init(rawValue:)) ?? fallback
    }

    /// The localized template, or nil where the row is not a date pattern.
    func template(showsSeconds: Bool) -> String? {
        let time = showsSeconds ? "jmmss" : "jmm"
        switch self {
        case .date: return "MMMd"
        case .weekdayDate: return "EEEMMMd"
        case .time: return time
        case .weekdayTime: return "EEE" + time
        case .dateAndTime: return "MMMd" + time
        case .weekdayDateAndTime: return "EEEMMMd" + time
        case .nextEvent, .custom: return nil
        }
    }
}

/// One row of the clock. The custom pattern is kept while a preset is
/// picked, so switching back restores it.
struct MenuBarCalendarLine: Equatable {
    let style: MenuBarCalendarStyle
    let customFormat: String

    init(style: MenuBarCalendarStyle, customFormat: String = "") {
        self.style = style
        self.customFormat = customFormat.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// The rows of the clock: one, or two stacked.
struct MenuBarCalendarFormat: Equatable {
    let lines: [MenuBarCalendarLine]

    static let standard = MenuBarCalendarFormat(lines: [MenuBarCalendarLine(style: .dateAndTime)])
}

enum MenuBarCalendarAlignment: String, CaseIterable, Identifiable {
    case left
    case center
    case right

    var id: String { rawValue }

    static func sanitized(_ raw: String?) -> MenuBarCalendarAlignment {
        raw.flatMap(Self.init(rawValue:)) ?? .center
    }

    func title(_ text: MenuBarCalendarStrings) -> String {
        switch self {
        case .left: return text.alignLeft
        case .center: return text.alignCenter
        case .right: return text.alignRight
        }
    }

    var textAlignment: NSTextAlignment {
        switch self {
        case .left: return .left
        case .center: return .center
        case .right: return .right
        }
    }
}

enum MenuBarCalendarIconStyle: String, CaseIterable, Identifiable {
    case plain
    case date

    var id: String { rawValue }

    static func sanitized(_ raw: String?) -> MenuBarCalendarIconStyle {
        raw.flatMap(Self.init(rawValue:)) ?? .plain
    }

    func title(_ text: MenuBarCalendarStrings) -> String {
        switch self {
        case .plain: return text.iconPlain
        case .date: return text.weekdayDate
        }
    }
}

/// The menu bar title is a pure value: defaults in, text out. The controller
/// and the Settings preview both format through here, so they cannot drift.
enum MenuBarCalendarSupport {
    static let defaultStyle = MenuBarCalendarStyle.dateAndTime
    static let defaultLine1Style = MenuBarCalendarStyle.date
    static let defaultLine2Style = MenuBarCalendarStyle.weekdayTime
    static let defaultCustomFormat = "EEE d MMM HH:mm"
    static let maximumTitleLength = 34

    static var format: MenuBarCalendarFormat {
        format(in: .standard)
    }

    /// One line uses its own style; two lines keep theirs apart, so switching
    /// between the layouts loses neither.
    static func format(in defaults: UserDefaults) -> MenuBarCalendarFormat {
        func line(style key: String, custom customKey: String,
                  fallback: MenuBarCalendarStyle,
                  choices: [MenuBarCalendarStyle]) -> MenuBarCalendarLine {
            var style = MenuBarCalendarStyle.sanitized(defaults.string(forKey: key),
                                                       fallback: fallback)
            if !choices.contains(style) { style = fallback }
            return MenuBarCalendarLine(style: style,
                                       customFormat: defaults.string(forKey: customKey) ?? "")
        }
        guard defaults.bool(forKey: DefaultsKey.menuBarCalendarTwoLines) else {
            return MenuBarCalendarFormat(lines: [
                line(style: DefaultsKey.menuBarCalendarStyle,
                     custom: DefaultsKey.menuBarCalendarCustomFormat,
                     fallback: defaultStyle, choices: MenuBarCalendarStyle.singleLineChoices),
            ])
        }
        return MenuBarCalendarFormat(lines: [
            line(style: DefaultsKey.menuBarCalendarLine1Style,
                 custom: DefaultsKey.menuBarCalendarLine1CustomFormat,
                 fallback: defaultLine1Style, choices: MenuBarCalendarStyle.rowChoices),
            line(style: DefaultsKey.menuBarCalendarLine2Style,
                 custom: DefaultsKey.menuBarCalendarLine2CustomFormat,
                 fallback: defaultLine2Style, choices: MenuBarCalendarStyle.rowChoices),
        ])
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

    static var iconStyle: MenuBarCalendarIconStyle {
        iconStyle(in: .standard)
    }

    static func iconStyle(in defaults: UserDefaults) -> MenuBarCalendarIconStyle {
        MenuBarCalendarIconStyle.sanitized(
            defaults.string(forKey: DefaultsKey.menuBarCalendarIconStyle))
    }

    static var alignment: MenuBarCalendarAlignment {
        alignment(in: .standard)
    }

    static func alignment(in defaults: UserDefaults) -> MenuBarCalendarAlignment {
        MenuBarCalendarAlignment.sanitized(
            defaults.string(forKey: DefaultsKey.menuBarCalendarAlignment))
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

    /// The date pattern of one row, or nil for the next-event row. An empty
    /// custom pattern falls back to date and time.
    static func pattern(for line: MenuBarCalendarLine, showsSeconds: Bool, locale: Locale,
                        calendar: Calendar = .current) -> String? {
        if line.style == .custom {
            return line.customFormat.isEmpty
                ? pattern(for: MenuBarCalendarLine(style: defaultStyle),
                          showsSeconds: showsSeconds, locale: locale, calendar: calendar)
                : line.customFormat
        }
        return line.style.template(showsSeconds: showsSeconds)
            .map { localizedPattern($0, locale: locale, calendar: calendar) }
    }

    /// Every row's pattern, one per line. The controller schedules its
    /// timer from this, so it ticks every second only while seconds show.
    static func dateFormat(format: MenuBarCalendarFormat, showsSeconds: Bool, locale: Locale,
                           calendar: Calendar = .current) -> String {
        format.lines.compactMap {
            pattern(for: $0, showsSeconds: showsSeconds, locale: locale, calendar: calendar)
        }.joined(separator: "\n")
    }

    /// Whether a row shows the time, so the seconds option has an effect.
    /// A custom pattern counts when it has an hour field outside quotes.
    static func includesTime(_ format: MenuBarCalendarFormat) -> Bool {
        format.lines.contains { line in
            switch line.style {
            case .time, .weekdayTime, .dateAndTime, .weekdayDateAndTime:
                return true
            case .date, .weekdayDate, .nextEvent:
                return false
            case .custom:
                let unquoted = line.customFormat
                    .split(separator: "'", omittingEmptySubsequences: false)
                    .enumerated().filter { $0.offset.isMultiple(of: 2) }
                    .map(\.element).joined()
                return unquoted.contains { "hHkKjJ".contains($0) }
            }
        }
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

    /// The text of one row, as the Settings menus show it for each choice.
    static func lineText(_ line: MenuBarCalendarLine, now: Date,
                         events: [NotchCalendarEvent] = [], showsSeconds: Bool,
                         locale: Locale, calendar: Calendar = .current,
                         untitled: String = "") -> String {
        guard let pattern = pattern(for: line, showsSeconds: showsSeconds,
                                    locale: locale, calendar: calendar) else {
            return nextEventName(events, now: now, untitled: untitled) ?? ""
        }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = pattern
        return formatter.string(from: now)
    }

    static func nextEvent(_ events: [NotchCalendarEvent], now: Date) -> NotchCalendarEvent? {
        NotchCalendarSupport.next(events, now: now)
    }

    private static func nextEventName(_ events: [NotchCalendarEvent], now: Date,
                                      untitled: String) -> String? {
        guard let event = nextEvent(events, now: now) else { return nil }
        let name = event.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let shown = name.isEmpty ? untitled : name
        return shown.isEmpty ? nil : shown
    }

    /// Whether the clock mentions the next event at all, as its own row or
    /// as a suffix; the tooltip then explains an empty schedule.
    static func wantsNextEvent(_ format: MenuBarCalendarFormat, showsNextEvent: Bool) -> Bool {
        showsNextEvent || format.lines.contains { $0.style == .nextEvent }
    }

    /// The rows, one per line, with the next event after the last row unless
    /// a row already shows it. An empty row is dropped, so a next-event row
    /// with nothing scheduled leaves a single line. The tooltip carries the
    /// full detail; this string stays short enough for a crowded menu bar.
    static func title(now: Date, events: [NotchCalendarEvent],
                      format: MenuBarCalendarFormat, showsSeconds: Bool,
                      showsNextEvent: Bool, locale: Locale,
                      calendar: Calendar = .current, untitled: String = "",
                      maximumLength: Int = maximumTitleLength) -> String {
        var rows = format.lines.map {
            lineText($0, now: now, events: events, showsSeconds: showsSeconds,
                     locale: locale, calendar: calendar, untitled: untitled)
        }.filter { !$0.isEmpty }
        if showsNextEvent, !format.lines.contains(where: { $0.style == .nextEvent }),
           let name = nextEventName(events, now: now, untitled: untitled), !rows.isEmpty {
            rows[rows.count - 1] += " · " + name
        }
        return compact(rows.joined(separator: "\n"), limit: maximumLength)
    }

    static func compact(_ text: String, limit: Int) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false).map { line in
            let collapsed = line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard collapsed.count > limit, limit > 1 else { return collapsed }
            return String(collapsed.prefix(limit - 1)) + "…"
        }.joined(separator: "\n")
    }
}

/// Composes the menu bar calendar title into one template image, so AppKit
/// centers the block vertically and the user's alignment applies per line.
enum MenuBarCalendarStatusRenderer {
    static let canvasHeight: CGFloat = 22
    private static let iconGap: CGFloat = 4
    private static let horizontalPadding: CGFloat = 0.75
    private static let stackedLineHeight: CGFloat = 10.2

    static func image(title: String, font: NSFont, alignment: MenuBarCalendarAlignment,
                      icon: NSImage? = nil) -> NSImage {
        let lines = title
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
        let ctFont: CTFont = font as CTFont
        let ink = NSColor.black
        let ctLines = lines.map { line -> CTLine in
            let attributes: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): ctFont,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): ink.cgColor,
            ]
            return CTLineCreateWithAttributedString(
                NSAttributedString(string: line, attributes: attributes) as CFAttributedString)
        }
        let widths = ctLines.map { line -> CGFloat in
            CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        }
        let textWidth = ceil(widths.max() ?? 0)
        let iconSize = icon?.size ?? .zero
        let iconArea = icon == nil ? 0 : ceil(iconSize.width) + iconGap
        let canvas = NSSize(
            width: ceil(iconArea + textWidth + horizontalPadding * 2),
            height: canvasHeight)
        let pitch = lines.count > 1 ? stackedLineHeight : 0
        let image = NSImage(size: canvas, flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            if let icon {
                icon.draw(
                    in: NSRect(x: horizontalPadding,
                               y: (canvasHeight - iconSize.height) / 2,
                               width: iconSize.width, height: iconSize.height),
                    from: .zero, operation: .sourceOver, fraction: 1)
            }
            let baselines = ctLines.indices.map { -CGFloat($0) * pitch }
            var inkBounds = CGRect.null
            for (index, line) in ctLines.enumerated() {
                let lineBounds = CTLineGetBoundsWithOptions(line, [.useGlyphPathBounds])
                inkBounds = inkBounds.union(lineBounds.offsetBy(dx: 0, dy: baselines[index]))
            }
            let blockBounds: CGRect
            if inkBounds.isNull || inkBounds.isEmpty {
                var ascent: CGFloat = 0
                var descent: CGFloat = 0
                _ = CTLineGetTypographicBounds(ctLines[0], &ascent, &descent, nil)
                let topBaseline = -CGFloat(lines.count - 1) * pitch
                blockBounds = CGRect(
                    x: 0, y: topBaseline - descent, width: textWidth,
                    height: ascent + descent + CGFloat(lines.count - 1) * pitch)
            } else {
                blockBounds = inkBounds
            }
            let yShift = canvasHeight / 2 - blockBounds.midY
            let textStartX = horizontalPadding + iconArea
            for (index, line) in ctLines.enumerated() {
                let x: CGFloat
                switch alignment {
                case .left: x = textStartX
                case .center: x = textStartX + (textWidth - widths[index]) / 2
                case .right: x = textStartX + textWidth - widths[index]
                }
                context.textPosition = CGPoint(x: x, y: baselines[index] + yShift)
                CTLineDraw(line, context)
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// The menu bar badge for the calendar feature. Plain is the system calendar
/// glyph; date draws a template calendar page with the abbreviated weekday
/// and day number, so the menu bar tint keeps it legible in either appearance.
enum MenuBarCalendarIcon {
    private static let plainSymbol = "calendar"

    static func cacheKey(style: MenuBarCalendarIconStyle, now: Date, locale: Locale,
                         calendar: Calendar = .current) -> String {
        switch style {
        case .plain:
            return style.rawValue
        case .date:
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.setLocalizedDateFormatFromTemplate("EEEd")
            return style.rawValue + "|" + locale.identifier + "|" + formatter.string(from: now)
        }
    }

    static func image(style: MenuBarCalendarIconStyle, now: Date = Date(),
                      locale: Locale, calendar: Calendar = .current) -> NSImage? {
        switch style {
        case .plain:
            let symbol = NSImage(systemSymbolName: plainSymbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 13, weight: .medium))
            symbol?.isTemplate = true
            return symbol
        case .date:
            return dateImage(now: now, locale: locale, calendar: calendar)
        }
    }

    private static func dateImage(now: Date, locale: Locale,
                                  calendar: Calendar) -> NSImage {
        let weekday = text(template: "EEE", now: now, locale: locale, calendar: calendar)
        let day = text(template: "d", now: now, locale: locale, calendar: calendar)
        let ink = NSColor.black
        // As tall as the two-line clock, inside the 22 pt status canvas, with
        // room between the day number and the bottom edge of the page.
        let canvas = NSSize(width: 21, height: 20)
        let image = NSImage(size: canvas, flipped: false) { _ in
            ink.setStroke()
            let page = NSBezierPath(
                roundedRect: NSRect(x: 1, y: 0.6, width: 19, height: 16.8),
                xRadius: 2.8, yRadius: 2.8)
            page.lineWidth = 1.05
            page.stroke()
            let header = NSBezierPath()
            header.lineWidth = 1
            header.move(to: NSPoint(x: 1.9, y: 14.6))
            header.line(to: NSPoint(x: 19.1, y: 14.6))
            header.stroke()
            let rings = NSBezierPath()
            rings.lineWidth = 1.1
            rings.lineCapStyle = .round
            for x in [CGFloat(5.6), 15.4] {
                rings.move(to: NSPoint(x: x, y: 15.6))
                rings.line(to: NSPoint(x: x, y: 19.4))
            }
            rings.stroke()
            let weekdayLine = line(weekday, font: NSFont.systemFont(ofSize: 5.4, weight: .semibold),
                                   ink: ink)
            let dayLine = line(day, font: NSFont.systemFont(ofSize: 9, weight: .bold),
                               ink: ink)
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            func drawCentered(_ line: CTLine, centerY: CGFloat) {
                let bounds = CTLineGetBoundsWithOptions(line, [.useGlyphPathBounds])
                context.textPosition = CGPoint(x: canvas.width / 2 - bounds.midX,
                                               y: centerY - bounds.midY)
                CTLineDraw(line, context)
            }
            drawCentered(weekdayLine, centerY: 11.9)
            drawCentered(dayLine, centerY: 5.4)
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func line(_ text: String, font: NSFont, ink: NSColor) -> CTLine {
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font as CTFont,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): ink.cgColor,
        ]
        return CTLineCreateWithAttributedString(
            NSAttributedString(string: text, attributes: attributes) as CFAttributedString)
    }

    private static func text(template: String, now: Date, locale: Locale,
                             calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: now)
    }
}
