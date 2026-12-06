// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine

final class NotchAlarmService: ObservableObject {
    static let shared = NotchAlarmService()

    @Published private(set) var alarms: [NotchAlarmItem] = []
    @Published private(set) var state: NotchAlarmState = .idle
    @Published private(set) var previewingSoundID: String?

    private let alert = NotchAlarmAlert()
    private var fireTimer: Timer?
    private var stateTimer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var loaded = false
    private var sleeping = false
    private var audioSuspendedForSleep = false
    private var pendingQueue: [NotchAlarmQueueEntry] = []
    private var snoozedQueue: [NotchAlarmQueueEntry] = []

    private init() {}

    func syncWithPreferences() {
        guard NotchTimerSupport.isEnabled() else {
            stop()
            return
        }
        if !loaded {
            loaded = true
            alarms = NotchAlarmSupport.sortedAlarms(NotchAlarmSupport.loadAlarms())
            installObservers()
        }
        reconcileNow()
    }

    func setSleeping(_ sleeping: Bool, at now: Date = Date()) {
        guard self.sleeping != sleeping else { return }
        self.sleeping = sleeping
        if sleeping {
            fireTimer?.invalidate(); fireTimer = nil
            stateTimer?.invalidate(); stateTimer = nil
            if state.isRinging {
                audioSuspendedForSleep = true
            }
            alert.stopRinging()
        } else {
            reconcileNow(at: now, wokeFromSleep: true)
        }
    }

    func addAlarm(hour: Int, minute: Int, label: String, sound: NotchAlarmSound,
                  ringDuration: TimeInterval = NotchAlarmSupport.defaultRingDuration,
                  snoozeEnabled: Bool = true, enabled: Bool = true,
                  at now: Date = Date(), calendar: Calendar = .current) {
        guard NotchTimerSupport.isEnabled() else { return }
        let target = enabled ? NotchAlarmSupport.nextOccurrence(hour: hour, minute: minute, after: now, calendar: calendar) : nil
        let zoneID = enabled ? calendar.timeZone.identifier : nil
        let item = NotchAlarmItem(hour: hour, minute: minute, label: label, enabled: enabled,
                                  nextFireDate: target, timeZoneIdentifier: zoneID, sound: sound,
                                  ringDuration: ringDuration, snoozeEnabled: snoozeEnabled)
        alarms = NotchAlarmSupport.sortedAlarms(alarms + [item])
        persist()
        scheduleNextAlarmTimer()
    }

    func updateAlarm(_ updated: NotchAlarmItem, at now: Date = Date(), calendar: Calendar = .current) {
        guard let index = alarms.firstIndex(where: { $0.id == updated.id }) else { return }
        var item = updated
        item.ringDuration = NotchAlarmSupport.sanitizedRingDuration(item.ringDuration)
        if item.enabled {
            item.nextFireDate = NotchAlarmSupport.nextOccurrence(hour: item.hour, minute: item.minute,
                                                                 after: now, calendar: calendar)
            item.timeZoneIdentifier = calendar.timeZone.identifier
        } else {
            item.nextFireDate = nil
            item.timeZoneIdentifier = nil
            removeQueuedAlarm(id: item.id)
            if state.alarmID == item.id { dismiss(at: now) }
        }
        alarms[index] = item
        alarms = NotchAlarmSupport.sortedAlarms(alarms)
        persist()
        scheduleNextAlarmTimer()
    }

    func setEnabled(_ id: UUID, enabled: Bool, at now: Date = Date(), calendar: Calendar = .current) {
        guard let index = alarms.firstIndex(where: { $0.id == id }) else { return }
        var item = alarms[index]
        item.enabled = enabled
        item.nextFireDate = enabled
            ? NotchAlarmSupport.nextOccurrence(hour: item.hour, minute: item.minute, after: now, calendar: calendar)
            : nil
        item.timeZoneIdentifier = enabled ? calendar.timeZone.identifier : nil
        if !enabled {
            removeQueuedAlarm(id: id)
            if state.alarmID == id {
                dismiss(at: now)
            }
        }
        alarms[index] = item
        persist()
        scheduleNextAlarmTimer()
    }

    func deleteAlarm(_ id: UUID) {
        removeQueuedAlarm(id: id)
        if state.alarmID == id {
            dismiss()
        }
        alarms.removeAll { $0.id == id }
        persist()
        scheduleNextAlarmTimer()
    }

    func snooze(at now: Date = Date()) {
        guard case let .ringing(id, label, timeText, snoozeCount, _, sound, ringDuration, true) = state else { return }
        alert.stopRinging()
        audioSuspendedForSleep = false
        stateTimer?.invalidate(); stateTimer = nil
        let resumeAt = now.addingTimeInterval(NotchAlarmSupport.snoozeDuration)
        let entry = NotchAlarmQueueEntry(alarmID: id, label: label, timeText: timeText,
                                         snoozeCount: min(NotchAlarmSupport.maxAutoSnoozes, snoozeCount + 1),
                                         sound: sound, ringDuration: ringDuration,
                                         snoozeEnabled: true, dueAt: resumeAt)
        enqueueSnoozed(entry)
        state = .idle
        presentNextPendingOrSnoozed(at: now)
    }

    func dismiss(at now: Date = Date()) {
        alert.stopRinging()
        audioSuspendedForSleep = false
        stateTimer?.invalidate(); stateTimer = nil
        if case let .snoozed(id, _, _, _, _, _, _, _) = state {
            snoozedQueue.removeAll { $0.alarmID == id }
        }
        state = .idle
        presentNextPendingOrSnoozed(at: now)
    }

    func previewSound(_ sound: NotchAlarmSound) {
        let key = sound.preferenceValue
        if previewingSoundID == key, alert.isPreviewing {
            stopPreview()
            return
        }
        previewingSoundID = key
        alert.preview(sound: sound, volume: NotchAlarmSupport.volume()) { [weak self] in
            if self?.previewingSoundID == key {
                self?.previewingSoundID = nil
            }
        }
    }

    func stopPreview() {
        alert.stopPreview()
        previewingSoundID = nil
    }

    func testRing(sound: NotchAlarmSound? = nil, label: String = "",
                  ringDuration: TimeInterval = NotchAlarmSupport.defaultRingDuration,
                  snoozeEnabled: Bool = true) {
        guard NotchTimerSupport.isEnabled() else { return }
        let now = Date()
        let chosenSound = sound ?? NotchAlarmSound.loadDefault()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: L10n.shared.language.rawValue)
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        let timeText = formatter.string(from: now)
        let title = label.trimmingCharacters(in: .whitespacesAndNewlines)
        startRinging(alarmID: UUID(), label: title, timeText: timeText, snoozeCount: 0,
                     sound: chosenSound, ringDuration: ringDuration, snoozeEnabled: snoozeEnabled, at: now)
    }

    func stop() {
        fireTimer?.invalidate(); fireTimer = nil
        stateTimer?.invalidate(); stateTimer = nil
        alert.stopRinging()
        alert.stopPreview()
        previewingSoundID = nil
        audioSuspendedForSleep = false
        pendingQueue.removeAll()
        snoozedQueue.removeAll()
        state = .idle
        removeObservers()
        loaded = false
    }

    // MARK: - Scheduling & Wall-Clock Reconciliation

    func handleTimeZoneChange(at now: Date = Date(), calendar: Calendar = .current) {
        reconcileNow(at: now, calendar: calendar, forceRescheduleFuture: true)
    }

    private func reconcileNow(at now: Date = Date(),
                              calendar: Calendar = .current,
                              forceRescheduleFuture: Bool = false,
                              wokeFromSleep: Bool = false) {
        guard !sleeping, NotchTimerSupport.isEnabled() else { return }
        if wokeFromSleep {
            pendingQueue.removeAll { now >= $0.dueAt.addingTimeInterval(NotchAlarmSupport.wakeTolerance) }
            snoozedQueue.removeAll { now >= $0.dueAt.addingTimeInterval(NotchAlarmSupport.wakeTolerance) }
        }

        // First reconcile any active ringing state against Mac's current time.
        if case .ringing = state {
            let stateAction = NotchAlarmSupport.reconcileState(state, at: now)
            switch stateAction {
            case .unchanged:
                if case let .ringing(_, _, _, _, ringEndsAt, sound, _, _) = state {
                    if audioSuspendedForSleep {
                        audioSuspendedForSleep = false
                        alert.startRinging(sound: sound, volume: NotchAlarmSupport.volume())
                        NotchService.shared.surfaceAlarmRinging()
                    }
                    scheduleActiveStateTimer(ringEndsAt: ringEndsAt)
                }
            case .startRinging(let nextState):
                audioSuspendedForSleep = false
                state = nextState
                if case let .ringing(_, _, _, _, ringEndsAt, sound, _, _) = nextState {
                    alert.startRinging(sound: sound, volume: NotchAlarmSupport.volume())
                    NotchService.shared.surfaceAlarmRinging()
                    scheduleActiveStateTimer(ringEndsAt: ringEndsAt)
                }
            case .enterSnooze(let nextState):
                alert.stopRinging()
                audioSuspendedForSleep = false
                if case let .snoozed(id, label, timeText, snoozeCount, resumeAt, sound, ringDuration, snoozeEnabled) = nextState {
                    enqueueSnoozed(NotchAlarmQueueEntry(alarmID: id, label: label, timeText: timeText,
                                                        snoozeCount: snoozeCount, sound: sound,
                                                        ringDuration: ringDuration, snoozeEnabled: snoozeEnabled,
                                                        dueAt: resumeAt))
                }
                state = .idle
            case .turnOff:
                alert.stopRinging()
                audioSuspendedForSleep = false
                state = .idle
            }
        } else if case let .snoozed(id, _, _, _, resumeAt, _, _, _) = state {
            if now >= resumeAt.addingTimeInterval(NotchAlarmSupport.wakeTolerance) {
                snoozedQueue.removeAll { $0.alarmID == id }
                state = .idle
            } else if now >= resumeAt {
                state = .idle
            }
        }

        // Move any snoozed alarms whose resume time has arrived into the pending queue.
        let dueSnoozes = snoozedQueue.filter { $0.dueAt <= now }
        if !dueSnoozes.isEmpty {
            snoozedQueue.removeAll { $0.dueAt <= now }
            for entry in dueSnoozes where now < entry.dueAt.addingTimeInterval(NotchAlarmSupport.wakeTolerance) {
                enqueuePending(entry)
            }
        }

        // Next reconcile scheduled alarms against Mac's current time and zone.
        let result = forceRescheduleFuture
            ? NotchAlarmSupport.rescheduleForTimeZoneChange(alarms, at: now, calendar: calendar)
            : NotchAlarmSupport.reconcileAlarms(alarms, at: now, calendar: calendar)
        if result.updated != alarms {
            alarms = result.updated
            persist()
        }
        if !result.dueAlarms.isEmpty {
            let locale = Locale(identifier: L10n.shared.language.rawValue)
            for due in result.dueAlarms {
                let entry = NotchAlarmQueueEntry(alarmID: due.id,
                                                 label: due.label,
                                                 timeText: due.formattedTime(locale: locale, calendar: calendar),
                                                 snoozeCount: 0,
                                                 sound: due.sound,
                                                 ringDuration: due.ringDuration,
                                                 snoozeEnabled: due.snoozeEnabled,
                                                 dueAt: due.nextFireDate ?? now)
                enqueuePending(entry)
            }
        }
        if !state.isRinging {
            presentNextPendingOrSnoozed(at: now)
        }
        scheduleNextAlarmTimer()
    }

    private func presentNextPendingOrSnoozed(at now: Date) {
        if !pendingQueue.isEmpty {
            let next = pendingQueue.removeFirst()
            startRinging(alarmID: next.alarmID,
                         label: next.label,
                         timeText: next.timeText,
                         snoozeCount: next.snoozeCount,
                         sound: next.sound,
                         ringDuration: next.ringDuration,
                         snoozeEnabled: next.snoozeEnabled,
                         at: now)
            return
        }
        if let nextSnoozed = snoozedQueue.min(by: { $0.dueAt < $1.dueAt }) {
            state = .snoozed(alarmID: nextSnoozed.alarmID,
                             label: nextSnoozed.label,
                             timeText: nextSnoozed.timeText,
                             snoozeCount: nextSnoozed.snoozeCount,
                             resumeAt: nextSnoozed.dueAt,
                             sound: nextSnoozed.sound,
                             ringDuration: nextSnoozed.ringDuration,
                             snoozeEnabled: nextSnoozed.snoozeEnabled)
            scheduleStateTimer(at: nextSnoozed.dueAt)
        } else {
            state = .idle
        }
    }

    private func enqueuePending(_ entry: NotchAlarmQueueEntry) {
        guard state.alarmID != entry.alarmID,
              !pendingQueue.contains(where: { $0.alarmID == entry.alarmID }) else { return }
        pendingQueue.append(entry)
    }

    private func enqueueSnoozed(_ entry: NotchAlarmQueueEntry) {
        snoozedQueue.removeAll { $0.alarmID == entry.alarmID }
        snoozedQueue.append(entry)
        snoozedQueue.sort { $0.dueAt < $1.dueAt }
    }

    private func removeQueuedAlarm(id: UUID) {
        pendingQueue.removeAll { $0.alarmID == id }
        snoozedQueue.removeAll { $0.alarmID == id }
    }

    private func startRinging(alarmID: UUID, label: String, timeText: String,
                              snoozeCount: Int, sound: NotchAlarmSound,
                              ringDuration: TimeInterval, snoozeEnabled: Bool, at now: Date) {
        stateTimer?.invalidate(); stateTimer = nil
        audioSuspendedForSleep = false
        let duration = NotchAlarmSupport.sanitizedRingDuration(ringDuration)
        let ringEndsAt = now.addingTimeInterval(duration)
        state = .ringing(alarmID: alarmID, label: label, timeText: timeText,
                         snoozeCount: snoozeCount, ringEndsAt: ringEndsAt, sound: sound,
                         ringDuration: duration, snoozeEnabled: snoozeEnabled)
        alert.startRinging(sound: sound, volume: NotchAlarmSupport.volume())
        NotchService.shared.surfaceAlarmRinging()
        scheduleActiveStateTimer(ringEndsAt: ringEndsAt)
    }

    private func scheduleActiveStateTimer(ringEndsAt: Date) {
        let nextWake = snoozedQueue.map(\.dueAt).min().map { min(ringEndsAt, $0) } ?? ringEndsAt
        scheduleStateTimer(at: nextWake)
    }

    private func scheduleNextAlarmTimer() {
        fireTimer?.invalidate(); fireTimer = nil
        guard !sleeping, NotchTimerSupport.isEnabled() else { return }
        let upcoming = alarms.compactMap { $0.enabled ? $0.nextFireDate : nil }.min()
        guard let fireDate = upcoming else { return }
        let timer = Timer(fireAt: fireDate, interval: 0, target: self,
                          selector: #selector(handleFireTimer), userInfo: nil, repeats: false)
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        fireTimer = timer
    }

    private func scheduleStateTimer(at date: Date) {
        stateTimer?.invalidate(); stateTimer = nil
        guard !sleeping, NotchTimerSupport.isEnabled() else { return }
        let timer = Timer(fireAt: date, interval: 0, target: self,
                          selector: #selector(handleStateTimer), userInfo: nil, repeats: false)
        timer.tolerance = 0.25
        RunLoop.main.add(timer, forMode: .common)
        stateTimer = timer
    }

    @objc private func handleFireTimer() {
        fireTimer = nil
        reconcileNow()
    }

    @objc private func handleStateTimer() {
        stateTimer = nil
        reconcileNow()
    }

    private func persist() {
        NotchAlarmSupport.saveAlarms(alarms)
    }

    private func installObservers() {
        guard observers.isEmpty else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        observers.append(workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.setSleeping(true)
        })
        observers.append(workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.setSleeping(false)
        })
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.handleTimeZoneChange()
        })
        for name: Notification.Name in [.NSSystemClockDidChange, .NSCalendarDayChanged] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.reconcileNow()
            })
        }
    }

    private func removeObservers() {
        let workspace = NSWorkspace.shared.notificationCenter
        let center = NotificationCenter.default
        for token in observers {
            workspace.removeObserver(token)
            center.removeObserver(token)
        }
        observers.removeAll()
    }
}
