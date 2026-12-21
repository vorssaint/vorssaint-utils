// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreText
import Foundation

enum MenuBarCalendarStyle: String, CaseIterable, Identifiable {
    case time
    case date
    case dateAndTime
    case weekdayDate
    case weekdayDateAndTime
    case twoLine
    case layout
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
        case .layout: return text.layout
        case .custom: return text.custom
        }
    }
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

enum MenuBarCalendarComponent: String, CaseIterable, Identifiable, Hashable {
    case weekday
    case date
    case time
    case nextEvent

    var id: String { rawValue }

    func title(_ text: MenuBarCalendarStrings) -> String {
        switch self {
        case .weekday: return text.weekday
        case .date: return text.date
        case .time: return text.time
        case .nextEvent: return text.nextEvent
        }
    }

    var symbol: String {
        switch self {
        case .weekday: return "calendar.day.timeline.left"
        case .date: return "calendar"
        case .time: return "clock"
        case .nextEvent: return "bell"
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

struct MenuBarCalendarLayout: Equatable {
    let rows: [[MenuBarCalendarComponent]]

    static let standard = MenuBarCalendarLayout(rows: [[.date, .time]])
}

/// The menu bar title is a pure value: defaults in, text out. The controller
/// and the Settings preview both format through here, so they cannot drift.
enum MenuBarCalendarSupport {
    static let defaultStyle = MenuBarCalendarStyle.dateAndTime
    static let defaultCustomFormat = "EEE d MMM HH:mm"
    static let maximumTitleLength = 34
    static let defaultRowOrderRaw = MenuBarCalendarComponent.allCases
        .map(\.rawValue).joined(separator: ",")
    static let defaultRow1ItemsRaw = [MenuBarCalendarComponent.date, .time]
        .map(\.rawValue).joined(separator: ",")
    static let defaultRow2ItemsRaw = MenuBarCalendarComponent.weekday.rawValue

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

    static var layout: MenuBarCalendarLayout {
        layout(in: .standard)
    }

    static func layout(in defaults: UserDefaults) -> MenuBarCalendarLayout {
        layout(
            row1Order: defaults.string(forKey: DefaultsKey.menuBarCalendarRow1Order)
                ?? defaultRowOrderRaw,
            row1Items: defaults.string(forKey: DefaultsKey.menuBarCalendarRow1Items)
                ?? defaultRow1ItemsRaw,
            row2Order: defaults.string(forKey: DefaultsKey.menuBarCalendarRow2Order)
                ?? defaultRowOrderRaw,
            row2Items: defaults.string(forKey: DefaultsKey.menuBarCalendarRow2Items)
                ?? defaultRow2ItemsRaw,
            twoLines: defaults.bool(forKey: DefaultsKey.menuBarCalendarTwoLines))
    }

    static func layout(row1Order: String, row1Items: String, row2Order: String,
                       row2Items: String, twoLines: Bool) -> MenuBarCalendarLayout {
        let first = Set(rowComponents(row1Items))
        var rows = [orderedComponents(row1Order).filter { first.contains($0) }]
        if twoLines {
            let second = Set(rowComponents(row2Items))
            rows.append(orderedComponents(row2Order).filter { second.contains($0) })
        }
        return MenuBarCalendarLayout(rows: rows)
    }

    /// Every component once, stored order first, then missing ones in their
    /// standard order. Keeps hidden components in their slot when re-shown.
    static func orderedComponents(_ raw: String?) -> [MenuBarCalendarComponent] {
        let parsed = rowComponents(raw)
        let seen = Set(parsed)
        return parsed + MenuBarCalendarComponent.allCases.filter { !seen.contains($0) }
    }

    /// Chosen components in stored order, ignoring unknown or repeated names.
    static func rowComponents(_ raw: String?) -> [MenuBarCalendarComponent] {
        guard let raw else { return [] }
        var seen = Set<MenuBarCalendarComponent>()
        return raw.split(separator: ",").compactMap { part in
            let token = String(part).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let component = MenuBarCalendarComponent(rawValue: token),
                  seen.insert(component).inserted else { return nil }
            return component
        }
    }

    static func rowContains(_ component: MenuBarCalendarComponent, in raw: String?) -> Bool {
        rowComponents(raw).contains(component)
    }

    static func toggledComponent(_ component: MenuBarCalendarComponent, shown: Bool,
                                 in raw: String?) -> String {
        var components = rowComponents(raw)
        if shown {
            if !components.contains(component) { components.append(component) }
        } else {
            components.removeAll { $0 == component }
        }
        return joinedRow(components)
    }

    static func joinedRow(_ components: [MenuBarCalendarComponent]) -> String {
        components.map(\.rawValue).joined(separator: ",")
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
                           calendar: Calendar = .current,
                           layout: MenuBarCalendarLayout? = nil) -> String {
        let template: String
        switch style {
        case .time: template = showsSeconds ? "jmmss" : "jmm"
        case .date: template = "MMMd"
        case .dateAndTime: template = showsSeconds ? "MMMd jmmss" : "MMMd jmm"
        case .weekdayDate: template = "EEEMMMd"
        case .weekdayDateAndTime: template = showsSeconds ? "EEEMMMd jmmss" : "EEEMMMd jmm"
        case .twoLine:
            let date = localizedPattern("MMMd", locale: locale, calendar: calendar)
            let weekday = localizedPattern("EEE", locale: locale, calendar: calendar)
            let time = localizedPattern(showsSeconds ? "jmmss" : "jmm",
                                        locale: locale, calendar: calendar)
            return date + "\n" + weekday + " " + time
        case .layout:
            let components = (layout ?? .standard).rows.flatMap { $0 }
            if components.contains(.time) {
                return localizedPattern(showsSeconds ? "jmmss" : "jmm",
                                        locale: locale, calendar: calendar)
            }
            if components.contains(.weekday) {
                return localizedPattern("EEE", locale: locale, calendar: calendar)
            }
            if components.contains(.date) {
                return localizedPattern("MMMd", locale: locale, calendar: calendar)
            }
            return ""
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
                          calendar: Calendar = .current,
                          layout: MenuBarCalendarLayout? = nil,
                          events: [NotchCalendarEvent] = [],
                          untitled: String = "") -> String {
        if style == .layout {
            return layoutText(now: now, layout: layout ?? .standard, events: events,
                              showsSeconds: showsSeconds, locale: locale,
                              calendar: calendar, untitled: untitled)
        }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = dateFormat(style: style, customFormat: customFormat,
                                          showsSeconds: showsSeconds, locale: locale,
                                          calendar: calendar)
        return formatter.string(from: now)
    }

    private static func layoutText(now: Date, layout: MenuBarCalendarLayout,
                                   events: [NotchCalendarEvent], showsSeconds: Bool,
                                   locale: Locale, calendar: Calendar,
                                   untitled: String) -> String {
        let eventName = nextEvent(events, now: now).map { event -> String in
            let name = event.title.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? untitled : name
        } ?? ""
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        func piece(_ component: MenuBarCalendarComponent) -> String {
            switch component {
            case .weekday:
                formatter.dateFormat = localizedPattern("EEE", locale: locale, calendar: calendar)
            case .date:
                formatter.dateFormat = localizedPattern("MMMd", locale: locale, calendar: calendar)
            case .time:
                formatter.dateFormat = localizedPattern(showsSeconds ? "jmmss" : "jmm",
                                                          locale: locale, calendar: calendar)
            case .nextEvent:
                return eventName
            }
            return formatter.string(from: now)
        }
        return layout.rows.map { row in
            var result = ""
            var previousWasEvent = false
            for component in row {
                let value = piece(component)
                guard !value.isEmpty else { continue }
                if result.isEmpty {
                    result = value
                } else if component == .nextEvent || previousWasEvent {
                    result += " · " + value
                } else {
                    result += " " + value
                }
                previousWasEvent = component == .nextEvent
            }
            return result
        }.filter { !$0.isEmpty }.joined(separator: "\n")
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
                      maximumLength: Int = maximumTitleLength,
                      layout: MenuBarCalendarLayout? = nil) -> String {
        var title = clockText(now: now, style: style, customFormat: customFormat,
                              showsSeconds: showsSeconds, locale: locale,
                              calendar: calendar, layout: layout,
                              events: events, untitled: untitled)
        if style != .layout, showsNextEvent, let event = nextEvent(events, now: now) {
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
