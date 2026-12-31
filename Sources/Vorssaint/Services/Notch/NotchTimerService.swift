// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine

/// Session state is intentionally memory-only: a settings restore or relaunch
/// must never resurrect a timer from a different day or another Mac.
final class NotchTimerService: ObservableObject {
    static let shared = NotchTimerService()
    @Published private(set) var session = NotchTimerSession()
    private let origin = ContinuousClock.now
    private var completionTask: Task<Void, Never>?
    /// Wakes for the last seconds of a countdown, which the companion watches.
    private var countdownTask: Task<Void, Never>?
    private var suspended = true
    /// The sleep the finished sleep timer is waiting to request; cancelling
    /// the timer withdraws it.
    private var sleepRequest: UUID?
    private let alert = NotchTimerAlert()
    private init() {}

    var now: TimeInterval {
        let parts = origin.duration(to: .now).components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }

    func syncWithPreferences() {
        guard NotchTimerSupport.isEnabled() else { stop(); return }
        suspended = false
        finishIfDue()
        if session.completed, session.phase != .sleep { alert.start(enabled: NotchTimerSupport.isSoundEnabled()) }
        scheduleCompletion()
    }

    func start(mode: NotchTimerMode, minutes: Int) {
        guard !suspended, NotchTimerSupport.isEnabled() else { return }
        guard !session.hasSession else { return }
        alert.stop()
        session.start(mode: mode, minutes: minutes, now: now, configuration: .load())
        scheduleCompletion()
        NotchService.shared.reactMascot(.ready)
    }

    func pauseOrResume() {
        guard !suspended, NotchTimerSupport.isEnabled() else { return }
        finishIfDue()
        if session.isRunning { session.pause(at: now) }
        else if session.isPaused { session.resume(at: now) }
        scheduleCompletion()
    }

    func startNext() {
        guard !suspended, NotchTimerSupport.isEnabled() else { return }
        guard session.canStartNext else { return }
        alert.stop()
        session.startNext(at: now)
        scheduleCompletion()
        NotchService.shared.reactMascot(.ready)
    }

    func cancel() {
        alert.stop()
        sleepRequest = nil
        completionTask?.cancel(); completionTask = nil
        countdownTask?.cancel(); countdownTask = nil
        NotchService.shared.endMascotCountdown(retreating: false)
        session.cancel()
    }

    func suspend() {
        suspended = true
        alert.suspend()
        completionTask?.cancel(); completionTask = nil
        countdownTask?.cancel(); countdownTask = nil
        NotchService.shared.endMascotCountdown(retreating: false)
    }

    func stop() { suspend(); cancel() }

    private func finishIfDue() {
        let deadline = session.deadline
        guard session.finishIfDue(at: now) else { return }
        alert.stop()
        if session.phase == .sleep {
            // A Mac woken long after the deadline slept on its own; it must
            // not fall straight back asleep.
            if let deadline, now - deadline < NotchTimerSupport.sleepGrace { sleepMac() } else { session.cancel() }
            return
        }
        // The notice takes the strip it watched from.
        NotchService.shared.endMascotCountdown(retreating: false)
        let text = FeatureStrings.notchActivities(L10n.shared.language)
        let reaction = NotchMascotSupport.timerReaction(finishing: session.phase)
        NotchService.shared.show(NotchNotice(event: .timer,
            title: session.cycleFinished ? text.pomodoroFinished : text.finished,
            detail: text.phase(session.phase), symbol: "timer", mascot: reaction))
        // It takes the news in the notice, or where it is when the notice cannot show.
        NotchService.shared.reactMascot(reaction)
        alert.start(enabled: NotchTimerSupport.isSoundEnabled())
    }

    /// A sleep timer never rings and leaves nothing to dismiss on waking.
    /// What is playing pauses first, so it waits where it was rather than
    /// playing on once the Mac wakes. Keep awake ends too: its closed-lid
    /// mode turns system sleep off, and `pmset` cannot sleep the Mac until
    /// that restore has landed, however long its authorization takes. The
    /// finished timer stays until then, and stays with a notice if the Mac
    /// still cannot sleep.
    private func sleepMac() {
        NotchService.shared.endMascotCountdown(retreating: false)
        let request = UUID()
        sleepRequest = request
        let music = NotchMusicService.shared
        // Only a reading that is playing toggles, so nothing paused can start.
        let pauses = music.playback?.isPlaying == true && music.canPerform(.toggle) && music.send(.toggle)
        var restoredNow = true
        KeepAwakeManager.shared.endForSleep { [weak self] allowed in
            guard let self, self.sleepRequest == request else { return }
            guard allowed else { self.sleepFailed(); return }
            // powerd hands a cleared override to the kernel a moment after
            // `pmset` returns, and the player gets a moment to pause.
            let delay: TimeInterval = pauses || !restoredNow ? 1 : 0
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + delay) {
                // Cancelling withdraws the request, so it is read again right
                // before each `pmset` call rather than only once at the start.
                let pending = { DispatchQueue.main.sync { self.sleepRequest == request } }
                guard pending() else { return }
                let report = Shell.run("/usr/bin/pmset", ["-g"])
                let ready = report.status == 0 && !SudoersSupport.sleepDisabled(inPmsetOutput: report.output)
                guard !ready || pending() else { return }
                let slept = ready && Shell.run("/usr/bin/pmset", ["sleepnow"]).status == 0
                DispatchQueue.main.async {
                    guard self.sleepRequest == request else { return }
                    guard slept else { self.sleepFailed(); return }
                    self.sleepRequest = nil
                    self.session.cancel()
                }
            }
        }
        restoredNow = false
    }

    private func sleepFailed() {
        sleepRequest = nil
        let text = FeatureStrings.notchActivities(L10n.shared.language)
        NotchService.shared.show(NotchNotice(event: .timer, title: text.sleepFailed,
            detail: text.sleep, symbol: "moon.zzz"))
    }

    private func scheduleCompletion() {
        completionTask?.cancel(); completionTask = nil
        scheduleCountdown()
        guard !suspended, let deadline = session.deadline else { return }
        let remaining = max(0, deadline - now)
        completionTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(remaining), clock: .continuous) }
            catch { return }
            guard let self, !Task.isCancelled, !self.suspended, NotchTimerSupport.isEnabled() else { return }
            self.completionTask = nil
            self.finishIfDue()
        }
    }

    /// The companion comes out for a countdown's last seconds. Paused, the
    /// countdown sends it back behind the camera.
    private func scheduleCountdown() {
        countdownTask?.cancel(); countdownTask = nil
        guard !suspended, let deadline = session.deadline else {
            NotchService.shared.endMascotCountdown(retreating: true)
            return
        }
        let remaining = deadline - now
        guard remaining > 1.5 else { return }
        let wait = max(0, remaining - NotchMascotMotion.countdownLead)
        countdownTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(wait), clock: .continuous) }
            catch { return }
            guard let self, !Task.isCancelled, !self.suspended, let deadline = self.session.deadline else { return }
            self.countdownTask = nil
            NotchService.shared.watchMascotCountdown(remaining: deadline - self.now)
        }
    }
}
