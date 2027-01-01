// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import EventKit

/// EventKit objects stay on this actor; only display values leave it.
private actor MeetingReminderReader {
    private lazy var store = EKEventStore()

    func read(interval: DateInterval, includePending: Bool) -> [MeetingReminderEvent] {
        guard !Task.isCancelled, EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return [] }
        let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: nil)
        return store.events(matching: predicate).compactMap { event in
            guard !event.isAllDay, event.status != .canceled,
                  let identifier = event.eventIdentifier,
                  let start = event.startDate, let end = event.endDate, end > start else { return nil }
            // Someone else's invitation only counts once it is accepted, so an
            // unsolicited invite cannot take over the screen.
            if let me = event.attendees?.first(where: \.isCurrentUser) {
                switch me.participantStatus {
                case .declined: return nil
                case .accepted, .tentative, .delegated, .completed, .inProcess: break
                default: if !includePending { return nil }
                }
            }
            let recurring = event.hasRecurrenceRules || event.isDetached
            let key = NotchCalendarSupport.countdownKey(identifier: identifier,
                                                        occurrence: recurring ? event.occurrenceDate ?? start : nil)
            // Rooms, resources and people who declined are not counted.
            let people = event.attendees?.filter { $0.participantType == .person && $0.participantStatus != .declined } ?? []

            return MeetingReminderEvent(
                id: key, title: event.title ?? "", calendar: MeetingReminderSupport.calendarLabel(event.calendar.title),
                start: start, end: end, location: event.location ?? "", notes: event.notes ?? "",
                organizer: event.organizer?.isCurrentUser == true ? "" : (event.organizer?.name ?? ""),
                attendeeCount: people.count > 1 ? people.count : 0,
                color: Self.tint(event.calendar),
                link: MeetingLinks.find(url: event.url, location: event.location ?? "", notes: event.notes ?? ""),
                calendarItemIdentifier: event.calendarItemIdentifier, recurring: recurring)
        }
    }

    private static func tint(_ calendar: EKCalendar) -> NotchCalendarColor {
        let color = calendar.cgColor.flatMap { NSColor(cgColor: $0)?.usingColorSpace(.sRGB) }
        return color.map { NotchCalendarColor(red: $0.redComponent, green: $0.greenComponent,
                                              blue: $0.blueComponent) } ?? .fallback
    }
}

/// Watches Calendar and covers the screen shortly before a meeting starts.
/// Reads nothing while off. Snoozes and dismissals are kept by occurrence key
/// only; titles, notes and links stay in memory.
final class MeetingReminderService: NSObject, ObservableObject {
    static let shared = MeetingReminderService()

    /// What the overlay shows; empty while nothing is due.
    @Published private(set) var shown: [MeetingReminderEvent] = []
    private(set) var isPreview = false

    private var reader: MeetingReminderReader?
    private var events: [MeetingReminderEvent] = []
    private var readAt: Date?
    private var task: Task<Void, Never>?
    private var timer: Timer?
    /// Calendar syncs remote accounts on its own schedule, which can be
    /// minutes behind a meeting moved at short notice. With the switch on,
    /// this asks Calendar to reload; the change then arrives as
    /// `EKEventStoreChanged`, which reads again.
    private var calendarReloadTimer: Timer?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var permissionSubscription: AnyCancellable?
    private var generation = UUID()
    private var locked = false
    private var screenSaverRunning = false
    private var displaysSleeping = false
    /// False while another user has the console under Fast User Switching.
    private var onConsole = true

    private override init() { super.init() }

    private var hiddenBySession: Bool { locked || screenSaverRunning || displaysSleeping || !onConsole }

    private static var screenIsLocked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    func syncWithPreferences() {
        guard MeetingReminderSupport.isEnabled() else { stop(); return }
        if reader == nil { start() }
        updateReloadTimer()
        refresh(reread: true)
    }

    /// The timer runs only while the switch is on.
    private func updateReloadTimer() {
        let wanted = UserDefaults.standard.bool(forKey: DefaultsKey.meetingReminderReloadCalendar)
        guard wanted != (calendarReloadTimer != nil) else { return }
        calendarReloadTimer?.invalidate(); calendarReloadTimer = nil
        guard wanted else { return }
        let reload = Timer(timeInterval: MeetingReminderCalendarReload.interval, repeats: true) { [weak self] _ in
            self?.reloadCalendarIfWanted()
        }
        reload.tolerance = 20
        RunLoop.main.add(reload, forMode: .common)
        calendarReloadTimer = reload
    }

    private func start() {
        let reader = MeetingReminderReader()
        self.reader = reader
        locked = Self.screenIsLocked
        let local = NotificationCenter.default
        for name in [Notification.Name.EKEventStoreChanged, .NSSystemClockDidChange,
                     .NSSystemTimeZoneDidChange, .NSCalendarDayChanged] {
            observe(local, name) { [weak self] in self?.refresh(reread: true) }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.didWakeNotification) { [weak self] in
            self?.screenSaverRunning = false
            self?.displaysSleeping = false
            self?.locked = Self.screenIsLocked
            self?.refresh(reread: true)
        }
        observe(workspace, NSWorkspace.sessionDidResignActiveNotification) { [weak self] in
            self?.onConsole = false
            self?.refresh(reread: false)
        }
        observe(workspace, NSWorkspace.sessionDidBecomeActiveNotification) { [weak self] in
            self?.onConsole = true
            self?.refresh(reread: true)
        }
        observe(workspace, NSWorkspace.screensDidSleepNotification) { [weak self] in
            self?.displaysSleeping = true
            self?.refresh(reread: false)
        }
        observe(workspace, NSWorkspace.screensDidWakeNotification) { [weak self] in
            self?.displaysSleeping = false
            self?.refresh(reread: false)
        }
        let distributed = DistributedNotificationCenter.default()
        observe(distributed, Notification.Name("com.apple.screenIsLocked")) { [weak self] in
            self?.locked = true
            self?.refresh(reread: false)
        }
        observe(distributed, Notification.Name("com.apple.screenIsUnlocked")) { [weak self] in
            self?.locked = false
            self?.screenSaverRunning = false
            self?.refresh(reread: false)
        }
        observe(distributed, Notification.Name("com.apple.screensaver.didstart")) { [weak self] in
            self?.screenSaverRunning = true
            self?.refresh(reread: false)
        }
        observe(distributed, Notification.Name("com.apple.screensaver.didstop")) { [weak self] in
            self?.screenSaverRunning = false
            self?.refresh(reread: false)
        }
        permissionSubscription = Permissions.shared.$calendarAccess.removeDuplicates().dropFirst()
            .sink { [weak self] _ in self?.refresh(reread: true) }
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ handler: @escaping () -> Void) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { _ in handler() }
        observers.append((center, token))
    }

    /// Reads Calendar again when asked or when the last read is getting old,
    /// then decides what is on screen and when to look again.
    func refresh(reread: Bool) {
        guard let reader, MeetingReminderSupport.isEnabled() else { stop(); return }
        let now = Date()
        let stale = readAt.map { now.timeIntervalSince($0) > MeetingReminderSupport.readAhead / 2 } ?? true
        guard reread || stale else { apply(now: now); return }
        task?.cancel()
        generation = UUID()
        let requested = generation
        let interval = DateInterval(start: now.addingTimeInterval(-MeetingReminderSupport.lateGrace),
                                    duration: MeetingReminderSupport.readAhead)
        let includePending = UserDefaults.standard.bool(forKey: DefaultsKey.meetingReminderIncludePending)
        task = Task { @MainActor [weak self] in
            let result = await reader.read(interval: interval, includePending: includePending)
            guard !Task.isCancelled, let self, self.generation == requested else { return }
            self.events = result
            self.readAt = Date()
            self.task = nil
            self.apply(now: Date())
        }
    }

    private func apply(now: Date) {
        timer?.invalidate(); timer = nil
        let lead = TimeInterval(MeetingReminderSupport.leadMinutes() * 60)
        let handled = MeetingReminderSupport.handled()
        let joinLinkOnly = UserDefaults.standard.bool(forKey: DefaultsKey.meetingReminderJoinLinkOnly)
        let candidates = MeetingReminderSupport.eligible(events, joinLinkOnly: joinLinkOnly)
        if !isPreview {
            let due = hiddenBySession ? [] : MeetingReminderSupport.due(candidates, now: now, lead: lead,
                                                                        handled: handled)
            present(due)
        }
        let next = MeetingReminderSupport.nextChange(candidates, now: now, lead: lead, handled: handled)
        let timer = Timer(fireAt: next, interval: 0, target: self, selector: #selector(timerFired),
                          userInfo: nil, repeats: false)
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    @objc private func timerFired() { refresh(reread: false) }

    private func reloadCalendarIfWanted() {
        guard !hiddenBySession else { return }
        MeetingReminderCalendarReload.run()
    }

    private func present(_ due: [MeetingReminderEvent]) {
        let wasShowing = !shown.isEmpty
        let isNew = due.contains { event in !shown.contains { $0.id == event.id } }
        shown = due
        if due.isEmpty {
            MeetingReminderOverlay.shared.hide()
        } else {
            MeetingReminderOverlay.shared.show()
            if isNew || !wasShowing { playSound() }
        }
    }

    private func playSound() {
        guard UserDefaults.standard.bool(forKey: DefaultsKey.meetingReminderSound) else { return }
        NSSound(named: "Glass")?.play()
    }

    // MARK: Actions

    func join(_ event: MeetingReminderEvent) {
        if let url = event.link?.url, !isPreview {
            // The app's own link when the app is installed; the browser otherwise.
            let direct = MeetingLinks.appURL(for: url).flatMap { app in
                NSWorkspace.shared.urlForApplication(toOpen: app) == nil ? nil : app
            }
            NSWorkspace.shared.open(direct ?? url)
        }
        dismiss(event)
    }

    func dismiss(_ event: MeetingReminderEvent) {
        if isPreview { endPreview(); return }
        MeetingReminderSupport.setHandled(event, until: event.end)
        afterAction()
    }

    func snooze(_ event: MeetingReminderEvent, minutes: Int?) {
        if isPreview { endPreview(); return }
        let now = Date()
        // "Until it starts" on a started meeting snoozes for the shortest preset.
        let until = minutes.map { now.addingTimeInterval(TimeInterval($0 * 60)) }
            ?? (event.start > now ? event.start
                : now.addingTimeInterval(TimeInterval(MeetingReminderSupport.snoozePresets[0] * 60)))
        MeetingReminderSupport.setHandled(event, until: until)
        afterAction()
    }

    /// The overlay answers the click at once; a stale read follows after.
    private func afterAction() {
        apply(now: Date())
        refresh(reread: false)
    }

    func openInCalendar(_ event: MeetingReminderEvent) {
        let notchEvent = NotchCalendarEvent(id: event.id, title: event.title, calendar: event.calendar,
                                            start: event.start, end: event.end, allDay: false,
                                            location: event.location,
                                            calendarItemIdentifier: event.calendarItemIdentifier,
                                            recurring: event.recurring)
        if !isPreview, let url = NotchCalendarSupport.eventURL(notchEvent) { NSWorkspace.shared.open(url) }
        dismiss(event)
    }

    /// Shows the overlay with a sample meeting, whatever the schedule says.
    func preview() {
        let lead = TimeInterval(MeetingReminderSupport.leadMinutes() * 60)
        isPreview = true
        shown = [MeetingReminderSupport.sampleEvent(now: Date(), lead: lead,
                                                    text: FeatureStrings.meetingReminder(L10n.shared.language))]
        MeetingReminderOverlay.shared.show()
        playSound()
    }

    private func endPreview() {
        isPreview = false
        shown = []
        MeetingReminderOverlay.shared.hide()
        if reader != nil { refresh(reread: false) }
    }

    func stop() {
        generation = UUID()
        task?.cancel(); task = nil
        timer?.invalidate(); timer = nil
        calendarReloadTimer?.invalidate(); calendarReloadTimer = nil
        observers.forEach { $0.0.removeObserver($0.1) }
        observers.removeAll()
        locked = false
        screenSaverRunning = false
        displaysSleeping = false
        onConsole = true
        permissionSubscription = nil
        reader = nil
        events = []
        readAt = nil
        if !isPreview {
            shown = []
            MeetingReminderOverlay.shared.hide()
        }
    }
}
