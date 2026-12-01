// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
@preconcurrency import EventKit

private enum NotchRemindersError: Error {
    case noAccess, readFailed, noDefaultList, invalidTarget, readOnly, missingReminder
}

private actor NotchRemindersStore {
    private lazy var store = EKEventStore()

    func lists() throws -> [NotchReminderList] {
        try requireAccess()
        return store.calendars(for: .reminder).map(Self.list).sorted {
            $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
    }

    func reminders() async throws -> [NotchReminder] {
        try requireAccess()
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        return try await withCheckedThrowingContinuation { continuation in
            store.fetchReminders(matching: predicate) { reminders in
                guard let reminders else {
                    continuation.resume(throwing: NotchRemindersError.readFailed)
                    return
                }
                let rows = reminders.compactMap { item -> NotchReminder? in
                    guard !item.isCompleted, let calendar = item.calendar else { return nil }
                    return NotchReminder(id: item.calendarItemIdentifier, title: item.title ?? "",
                                         list: Self.list(calendar), due: item.dueDateComponents)
                }
                continuation.resume(returning: rows)
            }
        }
    }

    func add(_ draft: NotchReminderDraft) throws {
        try requireAccess()
        let target: EKCalendar
        if let id = draft.listID {
            guard let list = store.calendars(for: .reminder).first(where: { $0.calendarIdentifier == id }),
                  list.allowsContentModifications else { throw NotchRemindersError.invalidTarget }
            target = list
        } else {
            guard let list = store.defaultCalendarForNewReminders(), list.allowsContentModifications else {
                throw NotchRemindersError.noDefaultList
            }
            target = list
        }
        let item = EKReminder(eventStore: store)
        item.calendar = target
        item.title = draft.trimmedTitle
        if let date = draft.date {
            applyDateEdit(.day(NotchReminder.captureDate(date)), to: item)
        }
        try store.save(item, commit: true)
    }

    func edit(_ id: String, title: String?, date: NotchReminderDateEdit) throws -> NotchReminder {
        try requireAccess()
        guard let item = store.calendarItem(withIdentifier: id) as? EKReminder, item.refresh(), !item.isCompleted else {
            throw NotchRemindersError.missingReminder
        }
        guard let calendar = item.calendar, calendar.allowsContentModifications else {
            throw NotchRemindersError.readOnly
        }
        if let title, item.title != title { item.title = title }
        applyDateEdit(date, to: item)
        if item.hasChanges {
            do {
                try store.save(item, commit: true)
            } catch {
                item.rollback()
                throw error
            }
        }
        return NotchReminder(id: id, title: item.title ?? "", list: Self.list(calendar), due: item.dueDateComponents)
    }

    private func applyDateEdit(_ edit: NotchReminderDateEdit, to item: EKReminder) {
        if case .unchanged = edit { return }
        let due = edit.applying(to: item.dueDateComponents ?? item.startDateComponents)
        if item.startDateComponents != due { item.startDateComponents = due }
        if item.dueDateComponents != due { item.dueDateComponents = due }

        let alarms = item.alarms ?? []
        let scheduled = alarms.compactMap { $0.structuredLocation == nil ? $0.absoluteDate : nil }
        guard let first = scheduled.min() else { return }
        guard let due else {
            item.alarms = alarms.filter { $0.absoluteDate == nil || $0.structuredLocation != nil }
            return
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = due.timeZone ?? .autoupdatingCurrent
        guard let days = NotchReminderDateEdit.alarmDayShift(from: first, to: due, calendar: calendar),
              days != 0 else { return }
        // Absolute alarms do not follow the other dates. Move them by calendar
        // days so their wall-clock times survive daylight saving transitions.
        item.alarms = alarms.map { alarm in
            guard alarm.structuredLocation == nil, let oldDate = alarm.absoluteDate,
                  let newDate = calendar.date(byAdding: .day, value: days, to: oldDate),
                  let moved = alarm.copy() as? EKAlarm else { return alarm }
            moved.absoluteDate = newDate
            return moved
        }
    }

    func complete(_ id: String) throws {
        try requireAccess()
        guard let item = store.calendarItem(withIdentifier: id) as? EKReminder, !item.isCompleted else { return }
        guard item.calendar?.allowsContentModifications == true else { throw NotchRemindersError.readOnly }
        item.isCompleted = true
        try store.save(item, commit: true)
    }

    private func requireAccess() throws {
        guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else {
            throw NotchRemindersError.noAccess
        }
    }

    private static func list(_ calendar: EKCalendar) -> NotchReminderList {
        NotchReminderList(id: calendar.calendarIdentifier, title: calendar.title,
                          writable: calendar.allowsContentModifications)
    }
}

@MainActor
final class NotchRemindersService: ObservableObject {
    static let shared = NotchRemindersService()
    private let store = NotchRemindersStore()
    private var activePage: UUID?
    private var refreshTask: Task<Void, Never>?
    private var observers: Set<AnyCancellable> = []

    @Published private var operations = NotchReminderOperations()
    @Published private(set) var reminders: [NotchReminder] = []
    @Published private(set) var lists: [NotchReminderList]?
    @Published private(set) var loading = false
    @Published private(set) var readFailed = false

    enum WriteFailure: Equatable {
        case noDefaultList, invalidTarget, add, complete
    }
    @Published private(set) var writeFailure: WriteFailure?
    @Published private(set) var added = 0

    var draft: NotchReminderDraft {
        get { operations.draft }
        set {
            operations.draft = newValue
            if writeFailure != .complete { writeFailure = nil }
        }
    }

    var writing: Bool { operations.writing }

    func show(_ page: UUID) {
        activePage = page
        if observers.isEmpty {
            let center = NotificationCenter.default
            center.publisher(for: .EKEventStoreChanged)
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in self?.refresh(afterChange: true) }
                .store(in: &observers)
            center.publisher(for: NSApplication.didBecomeActiveNotification)
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in self?.refresh() }
                .store(in: &observers)
            Permissions.shared.$remindersAccess.removeDuplicates().dropFirst()
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in self?.refresh() }
                .store(in: &observers)
        }
        refresh()
    }

    func hide(_ page: UUID) {
        guard activePage == page else { return }
        activePage = nil
        observers.removeAll()
        clearReadState()
    }

    func availableLists() async throws -> [NotchReminderList] {
        try await store.lists()
    }

    private func clearReadState() {
        refreshTask?.cancel()
        refreshTask = nil
        operations.invalidateRead()
        reminders = []
        lists = nil
        loading = false
        readFailed = false
    }

    func refresh(afterChange: Bool = false) {
        guard activePage != nil else { return }
        guard NotchSupport.isEnabled(), NotchSupport.modules().contains(.reminders) else {
            clearReadState()
            return
        }
        Permissions.shared.refreshRemindersAccess()
        guard Permissions.shared.remindersAccess == .fullAccess else {
            clearReadState()
            writeFailure = nil
            return
        }
        guard !writing else { return }
        refreshTask?.cancel()
        let id = operations.beginRead()
        loading = true
        readFailed = false
        refreshTask = Task { [weak self, store] in
            do {
                if afterChange { try await Task.sleep(for: .milliseconds(150)) }
                let lists = try await store.lists()
                guard let self, self.acceptsRead(id) else { return }
                self.lists = lists
                let rows = try await store.reminders()
                guard self.acceptsRead(id) else { return }
                self.reminders = rows
                self.loading = false
            } catch {
                guard let self, !Task.isCancelled, self.acceptsRead(id) else { return }
                self.loading = false
                self.readFailed = true
            }
        }
    }

    private func acceptsRead(_ id: UUID) -> Bool {
        guard operations.read == id else { return false }
        Permissions.shared.refreshRemindersAccess()
        guard Permissions.shared.remindersAccess == .fullAccess else {
            clearReadState()
            return false
        }
        return true
    }

    func add() {
        let submitted = draft
        guard !submitted.trimmedTitle.isEmpty, beginWrite() else { return }
        Task {
            do {
                try await store.add(submitted)
                operations.finishWrite(savedDraft: submitted)
                added &+= 1
            } catch {
                operations.finishWrite()
                switch error {
                case NotchRemindersError.noDefaultList: writeFailure = .noDefaultList
                case NotchRemindersError.invalidTarget: writeFailure = .invalidTarget
                default: writeFailure = .add
                }
            }
            refresh()
        }
    }

    func edit(_ reminder: NotchReminder, title: String?, date: NotchReminderDateEdit) async -> Bool {
        let title = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard reminder.list.writable, title != "", beginWrite() else { return false }
        defer {
            operations.finishWrite()
            refresh()
        }
        do {
            let updated = try await store.edit(reminder.id, title: title, date: date)
            if let index = reminders.firstIndex(where: { $0.id == reminder.id }) {
                reminders[index] = updated
            }
            return true
        } catch {
            return false
        }
    }

    func complete(_ reminder: NotchReminder) {
        guard reminder.list.writable, beginWrite() else { return }
        Task {
            do {
                try await store.complete(reminder.id)
                reminders.removeAll { $0.id == reminder.id }
            } catch {
                writeFailure = .complete
            }
            operations.finishWrite()
            refresh()
        }
    }

    private func beginWrite() -> Bool {
        guard activePage != nil, NotchSupport.isEnabled(), NotchSupport.modules().contains(.reminders),
              operations.beginWrite() else { return false }
        refreshTask?.cancel()
        loading = false
        writeFailure = nil
        return true
    }
}
