// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine

/// Runs the safe part of the cleanup on a schedule the user picked: daily or
/// weekly at a chosen time. Only ever cleans what a manual scan would start
/// with already checked (the safe groups), everything still goes to the
/// Trash, and an optional notification reports the outcome. Nothing exists
/// while the schedule is off: no timer, no observers, no cost.
final class CleanerScheduler: ObservableObject {
    static let shared = CleanerScheduler()

    /// When the next automatic pass fires; the interface shows this line so
    /// arming the schedule gives visible confirmation on the spot.
    @Published private(set) var nextFire: Date?

    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var clockObservers: [NSObjectProtocol] = []
    private var runObserver: (token: UUID, subscription: AnyCancellable)?
    var isRunning: Bool { runObserver != nil }

    private init() {}

    private var isEnabled: Bool {
        AppFeature.cleaner.isAvailable && settings.frequency != .off
    }

    func syncWithPreferences() {
        guard isEnabled else {
            stop()
            return
        }
        installWakeObserver()
        scheduleNext()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        wakeObserver = nil
        for observer in clockObservers { NotificationCenter.default.removeObserver(observer) }
        clockObservers = []
        if let token = runObserver?.token {
            runObserver = nil
            // A stop can arrive inside a @Published change, before its new
            // value is stored. Recheck ownership after that change settles.
            DispatchQueue.main.async {
                JunkCleaner.shared.discardUnseenScan(token)
            }
        }
        if nextFire != nil { nextFire = nil }
    }

    private func installWakeObserver() {
        guard wakeObserver == nil else { return }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil, queue: .main) { [weak self] _ in
            // A fire date that passed during sleep never triggers its timer;
            // recomputing catches the miss within a couple of minutes.
            self?.scheduleNext()
        }
        // The chosen time means the user's wall clock: when the time zone
        // or the system clock changes, the armed fire date is stale and the
        // schedule recomputes against the new local time.
        clockObservers = [NSNotification.Name.NSSystemTimeZoneDidChange,
                          NSNotification.Name.NSSystemClockDidChange].map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil,
                                                   queue: .main) { [weak self] _ in
                self?.scheduleNext()
            }
        }
    }

    private var settings: (frequency: CleanerSchedule.Frequency, hour: Int, minute: Int, weekday: Int) {
        let defaults = UserDefaults.standard
        return (CleanerSchedule.Frequency.sanitized(
                    defaults.string(forKey: DefaultsKey.cleanerScheduleFrequency) ?? "off"),
                defaults.integer(forKey: DefaultsKey.cleanerScheduleHour),
                defaults.integer(forKey: DefaultsKey.cleanerScheduleMinute),
                defaults.integer(forKey: DefaultsKey.cleanerScheduleWeekday))
    }

    private func scheduleNext() {
        let current = settings
        guard current.frequency != .off else { return }

        let defaults = UserDefaults.standard
        let lastRunStamp = defaults.double(forKey: DefaultsKey.cleanerLastAutoRun)
        let lastRun = lastRunStamp > 0 ? Date(timeIntervalSince1970: lastRunStamp) : nil

        let fireDate: Date
        if CleanerSchedule.missedRun(now: Date(), lastRun: lastRun,
                                     frequency: current.frequency,
                                     hour: current.hour, minute: current.minute,
                                     weekday: current.weekday) {
            // Missed while the Mac was off: run soon, not the instant the
            // app comes up, so launch stays snappy.
            fireDate = Date().addingTimeInterval(120)
        } else if let next = CleanerSchedule.nextFireDate(after: Date(),
                                                          frequency: current.frequency,
                                                          hour: current.hour, minute: current.minute,
                                                          weekday: current.weekday) {
            fireDate = next
        } else {
            return
        }
        schedule(at: fireDate)
    }

    private func schedule(at fireDate: Date) {
        timer?.invalidate()
        let timer = Timer(fire: fireDate, interval: 0, repeats: false) { [weak self] _ in
            self?.runAutomaticCleanup()
        }
        // Tight tolerance: one shot a day costs nothing, and a schedule that
        // fires a minute late reads as broken to anyone testing it.
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        if nextFire != fireDate { nextFire = fireDate }
    }

    /// One automatic pass: scan, clean exactly what the scan pre checked
    /// (the safe groups), record the outcome, leave the tool idle again.
    private func runAutomaticCleanup() {
        guard isEnabled else { stop(); return }
        let cleaner = JunkCleaner.shared
        cleaner.presentations.dismissUnseenSuccess(cleaner.endHostedSession)
        guard cleaner.phase == .idle, runObserver == nil else {
            // The user is in the middle of a manual session: their review
            // wins. Try again in ten minutes instead of losing the day.
            schedule(at: Date().addingTimeInterval(600))
            return
        }

        // dropFirst: a published property replays its CURRENT value (.idle)
        // to every new subscriber, and that echo must not be read as "the
        // user interrupted the pass" before the pass even started.
        let token = UUID()
        // A page left open on its start screen has nothing under review, and
        // it can stay open for days. Only a view that arrives during the pass
        // is someone coming to look at it.
        let visitsAtStart = cleaner.presentations.visitCount
        let subscription = cleaner.$phase
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] phase in
                guard let self, self.runObserver?.token == token else { return }
                switch phase {
                case .results:
                    // A viewer may have taken over while these results waited
                    // on the main queue. Leave their review and choices intact.
                    guard self.isEnabled else { self.stop(); return }
                    guard cleaner.scanToken == token, cleaner.phase == .results,
                          !cleaner.presentations.hasViewers || cleaner.presentations.visitCount == visitsAtStart,
                          cleaner.items.allSatisfy({ $0.include == $0.recommended }) else {
                        self.runObserver = nil
                        self.schedule(at: Date().addingTimeInterval(600))
                        return
                    }
                    // The scan pre checks exactly the safe groups; an
                    // automatic run takes that selection as is.
                    if cleaner.selectedCount > 0 {
                        cleaner.cleanSelected(escalate: false)
                    } else {
                        self.finishRun(freed: 0, failed: 0)
                    }
                case let .done(freed, failed) where cleaner.scanToken == token:
                    self.finishRun(freed: freed, failed: failed)
                case .idle, .done:
                    // The user (or a reset) interrupted the automatic pass.
                    self.runObserver = nil
                    self.scheduleNext()
                default:
                    break
                }
            }
        runObserver = (token, subscription)
        cleaner.scan(attended: false, token: token)
    }

    private func finishRun(freed: Int64, failed: Int) {
        runObserver = nil
        JunkCleaner.shared.reset()
        let defaults = UserDefaults.standard
        defaults.set(Date().timeIntervalSince1970, forKey: DefaultsKey.cleanerLastAutoRun)
        defaults.set(freed, forKey: DefaultsKey.cleanerLastAutoFreed)
        defaults.set(failed, forKey: DefaultsKey.cleanerLastAutoFailed)
        notifyIfWanted(freed: freed, failed: failed)
        scheduleNext()
    }

    /// Reports the outcome when the user asked to be told, through the
    /// app's regular notifier (which drops the note quietly if macOS
    /// notifications are not allowed). Even a run that found nothing posts,
    /// so a fresh schedule gives proof of life on its first pass.
    private func notifyIfWanted(freed: Int64, failed: Int) {
        guard UserDefaults.standard.bool(forKey: DefaultsKey.cleanerScheduleNotify) else { return }
        let strings = L10n.shared.s
        var sentences: [String] = []
        if freed > 0 {
            sentences.append(String(format: strings.cleanerAutoNotificationFormat,
                                    ByteCountFormatter.string(fromByteCount: freed, countStyle: .file)))
        }
        // An unattended pass never escalates, so what it left behind has to
        // be said or a deferred find reads like one that was never there.
        if failed > 0 {
            sentences.append(strings.uninstallerSomeFailed)
        }
        if sentences.isEmpty { sentences.append(strings.cleanerNothingFound) }
        Notifier.post(title: strings.cleanerScheduleTitle, body: sentences.joined(separator: " "))
    }
}
