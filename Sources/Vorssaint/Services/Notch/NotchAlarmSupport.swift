// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

enum NotchAlarmSound: Codable, Equatable, Hashable {
    case system(name: String)
    case custom(fileName: String, displayName: String)

    static let defaultSystemName = "Glass"
    static let `default` = NotchAlarmSound.system(name: defaultSystemName)

    static var customSoundsDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return base.appendingPathComponent("Vorssaint", isDirectory: true)
            .appendingPathComponent("AlarmSounds", isDirectory: true)
    }

    static var supportedAudioExtensions: [String] {
        ["aiff", "aif", "wav", "mp3", "m4a", "caf"]
    }

    var systemName: String? {
        if case .system(let name) = self { return name }
        return nil
    }

    var customFileName: String? {
        if case .custom(let fileName, _) = self { return fileName }
        return nil
    }

    func resolvedURL(
        customDirectory: URL = Self.customSoundsDirectory,
        availableSystemSounds: [String] = TextSnippetSupport.alertSoundNames,
        fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) -> URL {
        switch self {
        case .custom(let fileName, _):
            let url = customDirectory.appendingPathComponent(fileName)
            if !fileName.isEmpty, fileExists(url.path) {
                return url
            }
            let fallback = TextSnippetSupport.resolvedSoundName(stored: nil,
                                                               available: availableSystemSounds,
                                                               fallback: Self.defaultSystemName)
                ?? Self.defaultSystemName
            return TextSnippetSupport.soundFileURL(for: fallback)
        case .system(let name):
            let resolved = TextSnippetSupport.resolvedSoundName(stored: name,
                                                               available: availableSystemSounds,
                                                               fallback: Self.defaultSystemName)
                ?? Self.defaultSystemName
            return TextSnippetSupport.soundFileURL(for: resolved)
        }
    }

    func displayName(language: AppLanguage) -> String {
        switch self {
        case .system(let name):
            return AlertSoundStrings.displayName(for: name, language: language)
        case .custom(_, let displayName):
            return displayName
        }
    }

    static func loadDefault(in defaults: UserDefaults = .standard) -> NotchAlarmSound {
        let stored = defaults.string(forKey: DefaultsKey.notchAlarmDefaultSound)
        if let stored, stored.hasPrefix("custom:") {
            let fileName = String(stored.dropFirst("custom:".count))
            let url = customSoundsDirectory.appendingPathComponent(fileName)
            if !fileName.isEmpty, FileManager.default.fileExists(atPath: url.path) {
                let label = url.deletingPathExtension().lastPathComponent
                return .custom(fileName: fileName, displayName: label.isEmpty ? fileName : label)
            }
        }
        let resolved = TextSnippetSupport.resolvedSoundName(stored: stored,
                                                           fallback: defaultSystemName) ?? defaultSystemName
        return .system(name: resolved)
    }

    var preferenceValue: String {
        switch self {
        case .system(let name):
            return name
        case .custom(let fileName, _):
            return "custom:\(fileName)"
        }
    }
}

struct NotchAlarmItem: Codable, Equatable, Identifiable {
    let id: UUID
    var hour: Int
    var minute: Int
    var label: String
    var enabled: Bool
    var nextFireDate: Date?
    var timeZoneIdentifier: String?
    var sound: NotchAlarmSound
    var ringDuration: TimeInterval
    var snoozeEnabled: Bool

    init(id: UUID = UUID(),
         hour: Int,
         minute: Int,
         label: String = "",
         enabled: Bool = true,
         nextFireDate: Date? = nil,
         timeZoneIdentifier: String? = nil,
         sound: NotchAlarmSound = .default,
         ringDuration: TimeInterval = NotchAlarmSupport.defaultRingDuration,
         snoozeEnabled: Bool = true) {
        self.id = id
        self.hour = min(23, max(0, hour))
        self.minute = min(59, max(0, minute))
        self.label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        self.enabled = enabled
        self.nextFireDate = enabled ? nextFireDate : nil
        self.timeZoneIdentifier = enabled && nextFireDate != nil ? timeZoneIdentifier : nil
        self.sound = sound
        self.ringDuration = NotchAlarmSupport.sanitizedRingDuration(ringDuration)
        self.snoozeEnabled = snoozeEnabled
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(UUID.self, forKey: .id)
        let hour = try container.decode(Int.self, forKey: .hour)
        let minute = try container.decode(Int.self, forKey: .minute)
        let label = try container.decodeIfPresent(String.self, forKey: .label) ?? ""
        let enabled = try container.decode(Bool.self, forKey: .enabled)
        let nextFireDate = try container.decodeIfPresent(Date.self, forKey: .nextFireDate)
        let timeZoneIdentifier = try container.decodeIfPresent(String.self, forKey: .timeZoneIdentifier)
        let sound = try container.decodeIfPresent(NotchAlarmSound.self, forKey: .sound) ?? .default
        let ringDuration = try container.decodeIfPresent(TimeInterval.self, forKey: .ringDuration)
            ?? NotchAlarmSupport.defaultRingDuration
        let snoozeEnabled = try container.decodeIfPresent(Bool.self, forKey: .snoozeEnabled) ?? true
        self.init(id: id, hour: hour, minute: minute, label: label, enabled: enabled,
                  nextFireDate: nextFireDate, timeZoneIdentifier: timeZoneIdentifier,
                  sound: sound, ringDuration: ringDuration, snoozeEnabled: snoozeEnabled)
    }

    var timeText: String {
        String(format: "%02d:%02d", hour, minute)
    }

    func formattedTime(locale: Locale, calendar: Calendar = .current) -> String {
        guard let date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) else {
            return timeText
        }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

enum NotchAlarmState: Equatable {
    case idle
    case ringing(alarmID: UUID, label: String, timeText: String, snoozeCount: Int,
                 ringEndsAt: Date, sound: NotchAlarmSound, ringDuration: TimeInterval, snoozeEnabled: Bool)
    case snoozed(alarmID: UUID, label: String, timeText: String, snoozeCount: Int,
                 resumeAt: Date, sound: NotchAlarmSound, ringDuration: TimeInterval, snoozeEnabled: Bool)

    var isActive: Bool {
        self != .idle
    }

    var isRinging: Bool {
        if case .ringing = self { return true }
        return false
    }

    var isSnoozed: Bool {
        if case .snoozed = self { return true }
        return false
    }

    var alarmID: UUID? {
        switch self {
        case .idle: return nil
        case .ringing(let id, _, _, _, _, _, _, _), .snoozed(let id, _, _, _, _, _, _, _): return id
        }
    }

    var label: String {
        switch self {
        case .idle: return ""
        case .ringing(_, let label, _, _, _, _, _, _), .snoozed(_, let label, _, _, _, _, _, _): return label
        }
    }

    var timeText: String {
        switch self {
        case .idle: return ""
        case .ringing(_, _, let timeText, _, _, _, _, _), .snoozed(_, _, let timeText, _, _, _, _, _): return timeText
        }
    }

    var snoozeCount: Int {
        switch self {
        case .idle: return 0
        case .ringing(_, _, _, let count, _, _, _, _), .snoozed(_, _, _, let count, _, _, _, _): return count
        }
    }

    var snoozeEnabled: Bool {
        switch self {
        case .idle: return false
        case .ringing(_, _, _, _, _, _, _, let enabled), .snoozed(_, _, _, _, _, _, _, let enabled): return enabled
        }
    }

    var ringDuration: TimeInterval {
        switch self {
        case .idle: return NotchAlarmSupport.defaultRingDuration
        case .ringing(_, _, _, _, _, _, let duration, _), .snoozed(_, _, _, _, _, _, let duration, _): return duration
        }
    }

    var nextTransitionDate: Date? {
        switch self {
        case .idle: return nil
        case .ringing(_, _, _, _, let ringEndsAt, _, _, _): return ringEndsAt
        case .snoozed(_, _, _, _, let resumeAt, _, _, _): return resumeAt
        }
    }
}

enum NotchAlarmReconcileAction: Equatable {
    case unchanged
    case startRinging(NotchAlarmState)
    case enterSnooze(NotchAlarmState)
    case turnOff
}

struct NotchAlarmQueueEntry: Equatable {
    let alarmID: UUID
    let label: String
    let timeText: String
    let snoozeCount: Int
    let sound: NotchAlarmSound
    let ringDuration: TimeInterval
    let snoozeEnabled: Bool
    let dueAt: Date
}

enum NotchAlarmSupport {
    static let minimumRingDuration: TimeInterval = 3
    static let defaultRingDuration: TimeInterval = 6
    static let ringDurationPresets: [Int] = [3, 6, 10, 15, 30, 60]
    static let ringDuration: TimeInterval = defaultRingDuration
    static let snoozeDuration: TimeInterval = 10 * 60
    static let maxAutoSnoozes = 3
    /// Grace window for normal timer jitter while awake. If current Mac time
    /// jumped further past the target (for example while asleep), the alarm is
    /// considered past due and turned off.
    static let wakeTolerance: TimeInterval = 15

    static func sanitizedRingDuration(_ seconds: TimeInterval) -> TimeInterval {
        guard seconds.isFinite else { return defaultRingDuration }
        return max(minimumRingDuration, seconds.rounded())
    }

    static func sanitizedVolume(_ value: Double) -> Double {
        guard value.isFinite else { return 0.85 }
        return min(1.0, max(0.1, value))
    }

    static func volume(in defaults: UserDefaults = .standard) -> Double {
        let raw = defaults.object(forKey: DefaultsKey.notchAlarmVolume) as? Double ?? 0.85
        return sanitizedVolume(raw)
    }

    /// Computes the next occurrence of `(hour, minute)` strictly after `now`
    /// using the Mac's current calendar and time zone.
    static func nextOccurrence(hour: Int, minute: Int, after now: Date, calendar: Calendar = .current) -> Date {
        let clampedHour = min(23, max(0, hour))
        let clampedMinute = min(59, max(0, minute))
        let components = DateComponents(hour: clampedHour, minute: clampedMinute, second: 0)
        if let candidate = calendar.nextDate(after: now, matching: components, matchingPolicy: .nextTime,
                                             repeatedTimePolicy: .first, direction: .forward) {
            return candidate
        }
        return now.addingTimeInterval(60)
    }

    /// Evaluates stored alarms against the Mac's current wall-clock time:
    /// - Enabled alarms whose target time already passed beyond `tolerance` are
    ///   turned off (`enabled = false`, `nextFireDate = nil`).
    /// - Enabled alarms due within `(now - tolerance)...now` fire and are marked
    ///   off on the stored list (ring/snooze lifecycle owns them from there).
    /// - Enabled future alarms scheduled in a different time zone are
    ///   rescheduled for `(hour, minute)` in `calendar.timeZone`.
    static func reconcileAlarms(
        _ alarms: [NotchAlarmItem],
        at now: Date,
        tolerance: TimeInterval = wakeTolerance,
        calendar: Calendar = .current
    ) -> (updated: [NotchAlarmItem], dueAlarms: [NotchAlarmItem], turnedOffIDs: [UUID]) {
        evaluateAlarms(alarms, at: now, tolerance: tolerance, calendar: calendar, forceRescheduleFuture: false)
    }

    /// Reschedules all enabled future wall-clock alarms into `calendar.timeZone`
    /// after a system time zone change while still turning off past-due alarms.
    static func rescheduleForTimeZoneChange(
        _ alarms: [NotchAlarmItem],
        at now: Date,
        tolerance: TimeInterval = wakeTolerance,
        calendar: Calendar = .current
    ) -> (updated: [NotchAlarmItem], dueAlarms: [NotchAlarmItem], turnedOffIDs: [UUID]) {
        evaluateAlarms(alarms, at: now, tolerance: tolerance, calendar: calendar, forceRescheduleFuture: true)
    }

    private static func evaluateAlarms(
        _ alarms: [NotchAlarmItem],
        at now: Date,
        tolerance: TimeInterval,
        calendar: Calendar,
        forceRescheduleFuture: Bool
    ) -> (updated: [NotchAlarmItem], dueAlarms: [NotchAlarmItem], turnedOffIDs: [UUID]) {
        var updated: [NotchAlarmItem] = []
        var dueAlarms: [NotchAlarmItem] = []
        var turnedOffIDs: [UUID] = []
        let currentZoneID = calendar.timeZone.identifier

        for var alarm in alarms {
            guard alarm.enabled else {
                alarm.nextFireDate = nil
                alarm.timeZoneIdentifier = nil
                updated.append(alarm)
                continue
            }
            guard let target = alarm.nextFireDate else {
                alarm.nextFireDate = nextOccurrence(hour: alarm.hour, minute: alarm.minute, after: now, calendar: calendar)
                alarm.timeZoneIdentifier = currentZoneID
                updated.append(alarm)
                continue
            }
            if target <= now - tolerance {
                alarm.enabled = false
                alarm.nextFireDate = nil
                alarm.timeZoneIdentifier = nil
                turnedOffIDs.append(alarm.id)
                updated.append(alarm)
            } else if target <= now {
                dueAlarms.append(alarm)
                alarm.enabled = false
                alarm.nextFireDate = nil
                alarm.timeZoneIdentifier = nil
                updated.append(alarm)
            } else {
                if forceRescheduleFuture
                    || (alarm.timeZoneIdentifier != nil && alarm.timeZoneIdentifier != currentZoneID) {
                    alarm.nextFireDate = nextOccurrence(hour: alarm.hour, minute: alarm.minute, after: now, calendar: calendar)
                    alarm.timeZoneIdentifier = currentZoneID
                } else if alarm.timeZoneIdentifier == nil {
                    alarm.timeZoneIdentifier = currentZoneID
                }
                updated.append(alarm)
            }
        }
        return (updated, dueAlarms, turnedOffIDs)
    }

    /// Advances an active ringing or snoozed state against the Mac's current time.
    static func reconcileState(
        _ state: NotchAlarmState,
        at now: Date,
        tolerance: TimeInterval = wakeTolerance
    ) -> NotchAlarmReconcileAction {
        switch state {
        case .idle:
            return .unchanged
        case let .ringing(id, label, timeText, snoozeCount, ringEndsAt, sound, ringDuration, snoozeEnabled):
            guard now >= ringEndsAt else { return .unchanged }
            if now >= ringEndsAt + tolerance {
                return .turnOff
            }
            guard snoozeEnabled, snoozeCount < maxAutoSnoozes else {
                return .turnOff
            }
            let resumeAt = ringEndsAt.addingTimeInterval(snoozeDuration)
            return .enterSnooze(.snoozed(alarmID: id, label: label, timeText: timeText,
                                         snoozeCount: snoozeCount + 1, resumeAt: resumeAt, sound: sound,
                                         ringDuration: ringDuration, snoozeEnabled: snoozeEnabled))
        case let .snoozed(id, label, timeText, snoozeCount, resumeAt, sound, ringDuration, snoozeEnabled):
            guard now >= resumeAt else { return .unchanged }
            if now >= resumeAt + tolerance {
                return .turnOff
            }
            let duration = sanitizedRingDuration(ringDuration)
            let ringEndsAt = now.addingTimeInterval(duration)
            return .startRinging(.ringing(alarmID: id, label: label, timeText: timeText,
                                          snoozeCount: snoozeCount, ringEndsAt: ringEndsAt, sound: sound,
                                          ringDuration: duration, snoozeEnabled: snoozeEnabled))
        }
    }

    static func loadAlarms(in defaults: UserDefaults = .standard) -> [NotchAlarmItem] {
        guard let raw = defaults.string(forKey: DefaultsKey.notchAlarms), !raw.isEmpty,
              let data = raw.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([NotchAlarmItem].self, from: data) else {
            return []
        }
        return decoded
    }

    static func saveAlarms(_ alarms: [NotchAlarmItem], in defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(alarms),
              let raw = String(data: data, encoding: .utf8) else { return }
        defaults.set(raw, forKey: DefaultsKey.notchAlarms)
    }

    static func sortedAlarms(_ alarms: [NotchAlarmItem]) -> [NotchAlarmItem] {
        alarms.sorted {
            if $0.hour != $1.hour { return $0.hour < $1.hour }
            if $0.minute != $1.minute { return $0.minute < $1.minute }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    static func compactText(for state: NotchAlarmState, at now: Date, locale: Locale) -> String {
        switch state {
        case .idle:
            return ""
        case .ringing(_, _, let timeText, _, _, _, _, _):
            return timeText
        case .snoozed(_, _, _, _, let resumeAt, _, _, _):
            let remaining = max(0, resumeAt.timeIntervalSince(now))
            return NotchTimerSupport.compactText(remaining, locale: locale)
        }
    }

    static func showsActivity(_ state: NotchAlarmState, in defaults: UserDefaults = .standard) -> Bool {
        state.isActive && NotchTimerSupport.isEnabled(in: defaults)
    }

    static let stripWingRange: ClosedRange<CGFloat> = 44...72
}
