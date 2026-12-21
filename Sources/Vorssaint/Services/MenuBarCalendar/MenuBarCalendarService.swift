// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import EventKit

/// EventKit objects stay on one actor; only immutable display values reach UI.
private actor MenuBarCalendarReader {
    private lazy var store = EKEventStore()

    func read(interval: DateInterval, excluded: Set<String>) -> [NotchCalendarEvent] {
        guard !Task.isCancelled,
              EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return [] }
        let calendars = NotchCalendarSupport.calendarsToRead(
            store.calendars(for: .event), excluded: excluded,
            identifier: \.calendarIdentifier)
        if calendars?.isEmpty == true { return [] }
        let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end,
                                                 calendars: calendars)
        return store.events(matching: predicate).compactMap { event in
            guard event.status != .canceled,
                  event.attendees?.contains(where: {
                      $0.isCurrentUser && $0.participantStatus == .declined
                  }) != true,
                  let identifier = event.eventIdentifier,
                  let start = event.startDate, let end = event.endDate else { return nil }
            let recurring = event.hasRecurrenceRules || event.isDetached
            let countdownKey = NotchCalendarSupport.countdownKey(
                identifier: identifier,
                occurrence: recurring ? event.occurrenceDate ?? start : nil)
            return NotchCalendarEvent(
                id: identifier + ":" + String(start.timeIntervalSinceReferenceDate),
                title: event.title ?? "", calendar: event.calendar.title,
                start: start, end: end, allDay: event.isAllDay,
                location: event.location ?? "", color: Self.tint(event.calendar),
                calendarItemIdentifier: event.calendarItemIdentifier,
                recurring: recurring, countdownKey: countdownKey)
        }
    }

    func calendars() -> [NotchCalendarChoice] {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return [] }
        return store.calendars(for: .event).map {
            NotchCalendarChoice(id: $0.calendarIdentifier, title: $0.title,
                                sourceID: $0.source?.sourceIdentifier ?? "",
                                source: $0.source?.title ?? "", color: Self.tint($0))
        }
    }

    private static func tint(_ calendar: EKCalendar) -> NotchCalendarColor {
        let color = calendar.cgColor.flatMap { NSColor(cgColor: $0)?.usingColorSpace(.sRGB) }
        return color.map {
            NotchCalendarColor(red: $0.redComponent, green: $0.greenComponent,
                               blue: $0.blueComponent)
        } ?? .fallback
    }
}

/// Owned by the menu bar calendar's own enable key, independent of the
/// Dynamic Island. Reads the visible month plus the current week so the menu
/// bar always knows the next appointment. No event text is persisted.
final class MenuBarCalendarService: NSObject, ObservableObject {
    static let shared = MenuBarCalendarService()

    @Published private(set) var events: [NotchCalendarEvent] = []
    @Published private(set) var loading = false
    @Published var visibleMonth: Date?

    private var reader: MenuBarCalendarReader?
    private var task: Task<Void, Never>?
    private var refreshTimer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var permissionSubscription: AnyCancellable?
    private var generation = UUID()
    private var excludedCalendars = Set<String>()

    private override init() { super.init() }

    /// Every event calendar on this Mac, for Settings. Works while the reader
    /// is stopped.
    func calendarChoices() async -> [NotchCalendarChoice] {
        await (reader ?? MenuBarCalendarReader()).calendars()
    }

    func load(month: Date?) {
        visibleMonth = month
        refresh()
    }

    func syncWithPreferences() {
        guard MenuBarCalendarSupport.isEnabled else { stop(); return }
        let excluded = MenuBarCalendarSupport.excludedCalendars()
        guard reader == nil else {
            guard excluded != excludedCalendars else { return }
            excludedCalendars = excluded
            events = []
            refresh()
            return
        }
        excludedCalendars = excluded
        reader = MenuBarCalendarReader()
        for name in [Notification.Name.EKEventStoreChanged,
                     NSApplication.didBecomeActiveNotification,
                     .NSSystemClockDidChange, .NSSystemTimeZoneDidChange,
                     .NSCalendarDayChanged] {
            observers.append(NotificationCenter.default.addObserver(
                forName: name, object: nil, queue: .main) { [weak self] _ in
                    self?.refresh()
                })
        }
        permissionSubscription = Permissions.shared.$calendarAccess
            .removeDuplicates().dropFirst()
            .sink { [weak self] _ in self?.refresh() }
        refresh()
    }

    func refresh() {
        task?.cancel()
        refreshTimer?.invalidate(); refreshTimer = nil
        generation = UUID()
        guard MenuBarCalendarSupport.isEnabled, let reader else { stop(); return }
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
            events = []
            loading = false
            return
        }
        let requested = generation
        let now = Date()
        let interval = NotchCalendarSupport.readInterval(month: visibleMonth, now: now)
        let currentInterval = NotchCalendarSupport.readInterval(month: nil, now: now)
        let excluded = excludedCalendars
        loading = events.isEmpty
        task = Task { @MainActor [weak self] in
            let result = await reader.read(interval: interval, excluded: excluded)
            let current = interval == currentInterval
                ? result
                : await reader.read(interval: currentInterval, excluded: excluded)
            guard !Task.isCancelled, let self, self.generation == requested,
                  MenuBarCalendarSupport.isEnabled else { return }
            guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
                self.events = []
                self.loading = false
                self.task = nil
                return
            }
            self.events = NotchCalendarSupport.ordered(result + current)
            self.loading = false
            self.task = nil
            let next = NotchCalendarSupport.nextRefresh(self.events, now: Date())
            let timer = Timer(fireAt: next, interval: 0, target: self,
                              selector: #selector(self.timedRefresh),
                              userInfo: nil, repeats: false)
            timer.tolerance = 1
            RunLoop.main.add(timer, forMode: .common)
            self.refreshTimer = timer
        }
    }

    @objc private func timedRefresh() { refresh() }

    func stop() {
        generation = UUID()
        task?.cancel(); task = nil
        refreshTimer?.invalidate(); refreshTimer = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        permissionSubscription = nil
        reader = nil
        excludedCalendars = []
        events = []
        loading = false
    }
}
