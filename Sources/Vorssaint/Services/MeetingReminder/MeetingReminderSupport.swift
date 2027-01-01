// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// One meeting the reminder can show. Only display values: no EventKit
/// object leaves the reader, and nothing here is written to disk.
struct MeetingReminderEvent: Equatable, Identifiable, Sendable {
    /// The occurrence key: one series occurrence or one single event.
    let id: String
    let title: String
    let calendar: String
    let start: Date
    let end: Date
    var location = ""
    var notes = ""
    var organizer = ""
    var attendeeCount = 0
    var color: NotchCalendarColor = .fallback
    var link: MeetingLink?
    var calendarItemIdentifier = ""
    var recurring = false
}

enum MeetingReminderBackground: String, CaseIterable {
    case blur, solid, gradient, calendar

    static func sanitized(_ raw: String?) -> Self { raw.flatMap(Self.init(rawValue:)) ?? .blur }
}

enum MeetingReminderFont: String, CaseIterable {
    case standard, rounded, serif, monospaced

    static func sanitized(_ raw: String?) -> Self { raw.flatMap(Self.init(rawValue:)) ?? .rounded }
}

/// The look settings a preset sets at once. The overlay and Settings read
/// each one through its own defaults key.
struct MeetingReminderAppearance: Equatable {
    var background: MeetingReminderBackground = .blur
    var color = "#101418"
    var secondColor = "#3A2A6B"
    var opacity = 0.85
    var font: MeetingReminderFont = .rounded

    static let opacityRange = 0.4...1.0

    func write(to defaults: UserDefaults = .standard) {
        defaults.set(background.rawValue, forKey: DefaultsKey.meetingReminderBackground)
        defaults.set(color, forKey: DefaultsKey.meetingReminderColor)
        defaults.set(secondColor, forKey: DefaultsKey.meetingReminderSecondColor)
        defaults.set(opacity, forKey: DefaultsKey.meetingReminderOpacity)
        defaults.set(font.rawValue, forKey: DefaultsKey.meetingReminderFont)
    }

    enum Preset: String, CaseIterable {
        case calm, bold, minimal

        var appearance: MeetingReminderAppearance {
            var look = MeetingReminderAppearance()
            switch self {
            case .calm:
                look.background = .blur
                look.color = "#101418"
                look.opacity = 0.85
                look.font = .rounded
            case .bold:
                look.background = .calendar
                look.color = "#101418"
                look.opacity = 0.95
                look.font = .rounded
            case .minimal:
                look.background = .solid
                look.color = "#000000"
                look.opacity = 1
                look.font = .standard
            }
            return look
        }
    }
}

enum MeetingReminderSupport {
    static let leadPresets = [1, 2, 5, 10]
    static let defaultLeadMinutes = 1
    static let snoozePresets = [1, 5, 10]
    /// How far ahead one read looks. The service reads again well before
    /// this runs out.
    static let readAhead: TimeInterval = 12 * 60 * 60
    /// A started meeting stays eligible this long, so a Mac that wakes or
    /// unlocks a little late still shows it.
    static let lateGrace: TimeInterval = 10 * 60
    static let maximumRefresh: TimeInterval = 15 * 60

    static func leadMinutes(in defaults: UserDefaults = .standard) -> Int {
        let value = defaults.integer(forKey: DefaultsKey.meetingReminderLeadMinutes)
        return (1...60).contains(value) ? value : defaultLeadMinutes
    }

    static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        AppFeature.meetingReminder.isAvailable(in: defaults)
            && defaults.bool(forKey: DefaultsKey.meetingReminderEnabled)
    }

    /// When each meeting may show: `lead` before its start, or the end of a
    /// snooze. A dismissed meeting has no moment left.
    static func showMoment(_ event: MeetingReminderEvent, lead: TimeInterval,
                           handled: [String: Date]) -> Date? {
        let earliest = event.start.addingTimeInterval(-lead)
        guard let until = handled[handledKey(event)] else { return earliest }
        return until >= event.end ? nil : max(earliest, until)
    }

    /// When a meeting leaves the screen on its own: `lateGrace` after it
    /// starts, or after a snooze that runs past the start.
    static func leaves(_ event: MeetingReminderEvent, handled: [String: Date]) -> Date {
        let snoozedUntil = handled[handledKey(event)].map { max($0, event.start) } ?? event.start
        return min(event.end, snoozedUntil.addingTimeInterval(lateGrace))
    }

    /// Whether a meeting should be on screen at `now`.
    static func isDue(_ event: MeetingReminderEvent, now: Date, lead: TimeInterval,
                      handled: [String: Date]) -> Bool {
        guard let moment = showMoment(event, lead: lead, handled: handled) else { return false }
        return moment <= now && now < leaves(event, handled: handled)
    }

    static func due(_ events: [MeetingReminderEvent], now: Date, lead: TimeInterval,
                    handled: [String: Date]) -> [MeetingReminderEvent] {
        events.filter { isDue($0, now: now, lead: lead, handled: handled) }
            .sorted { ($0.start, $0.title) < ($1.start, $1.title) }
    }

    /// The next moment anything on screen changes: a meeting becomes due, a
    /// snooze runs out, or a shown meeting leaves its window.
    static func nextChange(_ events: [MeetingReminderEvent], now: Date, lead: TimeInterval,
                           handled: [String: Date]) -> Date {
        var moments = [now.addingTimeInterval(maximumRefresh)]
        for event in events {
            if let moment = showMoment(event, lead: lead, handled: handled), moment > now { moments.append(moment) }
            let leaves = leaves(event, handled: handled)
            if leaves > now { moments.append(leaves) }
        }
        return moments.min() ?? now.addingTimeInterval(maximumRefresh)
    }

    static func eligible(_ events: [MeetingReminderEvent], joinLinkOnly: Bool) -> [MeetingReminderEvent] {
        joinLinkOnly ? events.filter { $0.link != nil } : events
    }

    // MARK: Snooze and dismiss

    /// The occurrence key plus the start, so a meeting moved after a dismissal
    /// reminds again at its new time.
    static func handledKey(_ event: MeetingReminderEvent) -> String {
        "\(event.id)@\(Int(event.start.timeIntervalSinceReferenceDate))"
    }

    /// Handled keys mapped to the moment the meeting may show again; a
    /// dismissal stores the meeting's end. Kept on this Mac only.
    static func handled(in defaults: UserDefaults = .standard) -> [String: Date] {
        let stored = defaults.dictionary(forKey: DefaultsKey.meetingReminderHandled) as? [String: Double] ?? [:]
        return stored.mapValues { Date(timeIntervalSinceReferenceDate: $0) }
    }

    static func setHandled(_ event: MeetingReminderEvent, until: Date, now: Date = Date(),
                           in defaults: UserDefaults = .standard) {
        var entries = handled(in: defaults).filter { $0.value > now.addingTimeInterval(-24 * 60 * 60) }
        entries[handledKey(event)] = until
        defaults.set(entries.mapValues(\.timeIntervalSinceReferenceDate), forKey: DefaultsKey.meetingReminderHandled)
    }

    // MARK: Text

    /// The first lines a person wrote in the notes. Calendar services append
    /// their own join block under a divider line (Google's `-::~:~::~`,
    /// Teams' and Zoom's underscores), so reading stops at the first line
    /// made only of divider characters. Lines holding any link are skipped.
    static func notesPreview(_ notes: String, lines: Int = 3) -> String {
        var kept: [String] = []
        for raw in notes.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.count >= 8, line.allSatisfy({ "-_~:=*.".contains($0) }) { break }
            guard !line.isEmpty, !line.contains("://") else { continue }
            kept.append(line)
            if kept.count == lines { break }
        }
        return kept.joined(separator: " ")
    }

    /// Google and some CalDAV accounts name a calendar after its address,
    /// which reads as noise above the title. Such a name is left out.
    static func calendarLabel(_ title: String) -> String {
        title.contains("@") ? "" : title
    }

    /// Text on a filled color: dark on light colors, white otherwise.
    static func prefersDarkText(red: Double, green: Double, blue: Double) -> Bool {
        0.2126 * red + 0.7152 * green + 0.0722 * blue > 0.6
    }

    static func countdownText(until target: Date, now: Date) -> String {
        let seconds = max(0, Int(target.timeIntervalSince(now).rounded(.up)))
        let hours = seconds / 3600
        let minutes = seconds / 60 % 60
        let rest = seconds % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, rest)
            : String(format: "%d:%02d", minutes, rest)
    }

    static func sampleEvent(now: Date, lead: TimeInterval, text: MeetingReminderStrings) -> MeetingReminderEvent {
        let start = now.addingTimeInterval(max(lead, 60))
        return MeetingReminderEvent(
            id: "preview", title: text.sampleTitle, calendar: text.sampleCalendar,
            start: start, end: start.addingTimeInterval(30 * 60),
            location: text.sampleLocation, notes: text.sampleNotes, organizer: text.sampleOrganizer,
            attendeeCount: 6, color: NotchCalendarColor(red: 0.45, green: 0.36, blue: 0.95),
            link: MeetingLinks.link(from: URL(string: "https://zoom.us/j/85012345678")!))
    }
}
