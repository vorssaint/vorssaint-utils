// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// A build can supply any subset of the cues. A backup never supplies a
/// file path and a missing asset always leaves the system sound available.
enum WaterReminderTone: String, CaseIterable {
    case sip = "Sip", droplet = "Droplet", bubbles = "Bubbles", pour = "Pour"

    case pop = "Pop", bottle = "Bottle", glass = "Glass", system = "System"

    var systemName: String? {
        switch self {
        case .pop, .bottle, .glass: return rawValue
        default: return nil
        }
    }

    var fileName: String? { self == .system || systemName != nil ? nil : "Water-" + rawValue + ".wav" }

    static func available(in bundle: Bundle = .main) -> [Self] {
        allCases.filter { tone in
            guard let name = tone.fileName else { return true }
            return bundle.url(forResource: name, withExtension: nil) != nil
        }
    }

    static func selected(_ raw: String, among tones: [Self]) -> Self {
        if let tone = Self(rawValue: raw), tones.contains(tone) { return tone }
        return tones.first ?? .system
    }
}

/// Separate from the user's countdown or Pomodoro. Only the preferences travel
/// in a backup. The current deadline and any snooze belong to this session.
struct WaterReminderSchedule: Equatable {
    static let intervals = [15, 30, 60]
    private(set) var due: Date?
    private(set) var snoozedUntil: Date?
    private var interval: TimeInterval = 0

    static func minutes(in defaults: UserDefaults = .standard) -> Int {
        let value = defaults.integer(forKey: DefaultsKey.notchWaterMinutes)
        return intervals.contains(value) ? value : 30
    }

    static func enabled(in defaults: UserDefaults = .standard) -> Bool {
        NotchSupport.routes(.water, in: defaults)
    }

    /// Evaluate at the deadline in local time, including overnight and after travel.
    static func isQuietHour(at date: Date, calendar: Calendar = .current) -> Bool {
        let hour = calendar.component(.hour, from: date)
        return hour >= 22 || hour < 7
    }

    mutating func sync(minutes: Int, now: Date) {
        let seconds = TimeInterval(minutes * 60)
        // Frequent unrelated defaults changes must not push the deadline out.
        guard due == nil || interval != seconds else { return }
        interval = seconds
        if let snoozedUntil, snoozedUntil > now { due = snoozedUntil }
        else { resume(now: now) }
    }

    mutating func snooze(hours: Int, now: Date) {
        guard due != nil else { return }
        snoozedUntil = now.addingTimeInterval(TimeInterval(hours * 3600))
        due = snoozedUntil
    }

    mutating func resume(now: Date) {
        snoozedUntil = nil
        due = now.addingTimeInterval(interval)
    }

    mutating func suspend() { due = nil }

    /// Skip quiet periods instead of queuing reminders for later.
    mutating func consume(now: Date, quiet: Bool) -> Bool {
        guard let due, now >= due else { return false }
        resume(now: now)
        return !quiet && now.timeIntervalSince(due) < 60
    }
}
