// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import IOKit.ps

struct HomebrewSchedule: Equatable {
    enum Frequency: String { case interval, daily, weekly, custom }

    let frequency: Frequency
    let hours: Int
    let minutes: Int
    let days: Int

    init(_ defaults: UserDefaults) {
        frequency = Frequency(rawValue: defaults.string(forKey: DefaultsKey.homebrewAutoFrequency) ?? "") ?? .interval
        let interval = defaults.integer(forKey: DefaultsKey.homebrewAutoHours)
        // The original weekly interval was seven elapsed days.
        hours = (1...24).contains(interval) || interval == 168 ? interval : 24
        minutes = min(1439, max(0, defaults.integer(forKey: DefaultsKey.homebrewAutoTime)))
        switch frequency {
        case .interval, .daily: days = 0
        case .weekly: days = 1 << (min(7, max(1, defaults.integer(forKey: DefaultsKey.homebrewAutoWeekday))) - 1)
        case .custom:
            let mask = defaults.integer(forKey: DefaultsKey.homebrewAutoDays)
            days = (1...127).contains(mask) ? mask : 62
        }
    }

    /// Tie a saved deadline to the settings that produced it. A preference
    /// restore while the app was closed can otherwise leave a stale timer.
    var deadlineRule: String {
        if frequency == .interval { return "interval:\(hours)" }
        return "\(frequency.rawValue):\(minutes):\(days):\(TimeZone.current.identifier)"
    }

    func next(after date: Date, calendar: Calendar = .current) -> Date {
        if frequency == .interval { return date.addingTimeInterval(TimeInterval(hours * 3600)) }
        let weekdays = frequency == .daily ? [1] : (1...7).filter { days & (1 << ($0 - 1)) != 0 }
        return weekdays.compactMap {
            CleanerSchedule.nextFireDate(after: date, frequency: frequency == .daily ? .daily : .weekly,
                                         hour: minutes / 60, minute: minutes % 60, weekday: $0, calendar: calendar)
        }.min() ?? date.addingTimeInterval(86400)
    }

    static func onACPower() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return false }
        return source as String == kIOPSACPowerValue
    }
}

/// Main run loop only. A persisted deadline allows one catch-up across sleep
/// or relaunch without installing a helper or waking a sleeping Mac.
final class HomebrewAutoUpdateScheduler: ObservableObject {
    static let shared = HomebrewAutoUpdateScheduler(defaults: .standard, manager: .shared)

    struct LastRun {
        let date: Date
        let result: HomebrewOperationResult
        let summary: HomebrewRunSummary?
    }

    @Published private(set) var nextRun: Date?
    @Published private(set) var lastRun: LastRun?

    private let defaults: UserDefaults
    private let manager: HomebrewManager
    private var timer: Timer?
    private var terminating = false
    private var defaultsObserver: NSObjectProtocol?
    private var clockChanges: AnyCancellable?
    private var rule: HomebrewSchedule?
    private let onACPower: () -> Bool

    private var enabled: Bool {
        defaults.bool(forKey: DefaultsKey.homebrewAutoEnabled) && AppFeature.homebrew.isAvailable(in: defaults)
    }

    var powerAllowsRun: Bool {
        !defaults.bool(forKey: DefaultsKey.homebrewAutoACOnly) || onACPower()
    }

    init(defaults: UserDefaults, manager: HomebrewManager, onACPower: @escaping () -> Bool = HomebrewSchedule.onACPower) {
        self.onACPower = onACPower
        self.defaults = defaults
        self.manager = manager
        if let record = defaults.dictionary(forKey: DefaultsKey.homebrewAutoLastRun),
           let date = record["date"] as? Date, let raw = record["result"] as? String,
           let result = HomebrewOperationResult(rawValue: raw) {
            let summary = (record["updated"] as? Int).map {
                HomebrewRunSummary(updated: $0, skipped: record["skipped"] as? Int ?? 0,
                                   failed: record["failed"] as? Int ?? 0, result: result)
            }
            lastRun = LastRun(date: date, result: result, summary: summary)
        }
    }

    func start() {
        guard defaultsObserver == nil else { return }
        defaultsObserver = DefaultsChangeObserver.observe { [weak self] in self?.configure() }
        clockChanges = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .merge(with: NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.configure(force: true) }
        configure(force: true)
    }

    func stop() {
        if let defaultsObserver { NotificationCenter.default.removeObserver(defaultsObserver) }
        defaultsObserver = nil
        clockChanges = nil
        disarm()
    }

    private func disarm() {
        timer?.invalidate()
        timer = nil
        nextRun = nil
        manager.cancelAutomaticUpdate()
    }

    func beginTermination() -> Bool {
        terminating = true
        disarm()
        return manager.hasAutomaticUpdate
    }

    func finishBeforeTermination(_ completion: @escaping () -> Void) {
        manager.finishAutomaticWorkBeforeTermination(completion)
    }

    func cancelTermination() {
        terminating = false
        configure(force: true)
    }

    func configure(now: Date = Date(), force: Bool = false) {
        guard !terminating else { return }
        let next = enabled ? HomebrewSchedule(defaults) : nil
        guard force || rule != next else { return }
        let changed = rule != nil && rule != next
        rule = next
        guard let next else {
            disarm()
            defaults.removeObject(forKey: DefaultsKey.homebrewAutoDeadline)
            defaults.removeObject(forKey: DefaultsKey.homebrewAutoDeadlineRule)
            return
        }

        let fresh = next.next(after: now)
        let savedRule = defaults.string(forKey: DefaultsKey.homebrewAutoDeadlineRule)
        // Older versions saved only an interval deadline.
        let matches = savedRule.map { $0 == next.deadlineRule } ?? (next.frequency == .interval)
        guard !changed, matches, let saved = defaults.object(forKey: DefaultsKey.homebrewAutoDeadline) as? Date else {
            return schedule(fresh)
        }
        guard saved <= now else { return schedule(min(saved, fresh)) }
        let missed = now.timeIntervalSince(saved) > 60
        if missed && !defaults.bool(forKey: DefaultsKey.homebrewAutoCatchUp) {
            return schedule(fresh)
        }
        let started = powerAllowsRun && startRun(HomebrewAutoUpdateSettings(defaults: defaults))
        schedule(started ? fresh : now.addingTimeInterval(300))
    }

    /// Intervals restart on acceptance. Calendar rules stay anchored to local time.
    @discardableResult
    func runNow(now: Date = Date()) -> Bool {
        guard !terminating, enabled, powerAllowsRun, let rule, nextRun != nil else { return false }
        let settings = HomebrewAutoUpdateSettings(defaults: defaults)
        guard settings.mode != .customSelection || !settings.selectedIDs.isEmpty,
              startRun(settings) else { return false }
        schedule(rule.next(after: now))
        return true
    }

    private func startRun(_ settings: HomebrewAutoUpdateSettings) -> Bool {
        manager.startAutomaticUpdate(settings) { [weak self] summary in
            guard let self else { return }
            let date = Date()
            let result = summary.result
            self.lastRun = LastRun(date: date, result: result, summary: summary)
            self.defaults.set(["date": date, "result": result.rawValue, "updated": summary.updated,
                               "skipped": summary.skipped, "failed": summary.failed] as [String: Any],
                              forKey: DefaultsKey.homebrewAutoLastRun)
            guard settings.notify, result != .cancelled,
                  self.defaults.bool(forKey: DefaultsKey.homebrewAutoNotify),
                  Bundle.main.bundleIdentifier != nil else { return }
            let strings = FeatureStrings.homebrewAutoUpdate(L10n.shared.language)
            let message = strings.resultTitle(result, L10n.shared.s)
            Notifier.post(title: "Homebrew · " + strings.title, body: message + "\n" + summary.counts(strings))
        }
    }

    private func schedule(_ deadline: Date) {
        timer?.invalidate()
        defaults.set(rule?.deadlineRule, forKey: DefaultsKey.homebrewAutoDeadlineRule)
        defaults.set(deadline, forKey: DefaultsKey.homebrewAutoDeadline)
        let timer = Timer(fire: deadline, interval: 0, repeats: false) { [weak self] _ in
            self?.configure(force: true)
        }
        timer.tolerance = 15
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        nextRun = deadline
    }
}
