// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import Combine
import AppKit

// MARK: - PomodoroService

public final class PomodoroService: ObservableObject {

    // MARK: Singleton

    public static let shared = PomodoroService()

    private init() {
        registerHotkey()
        syncWithPreferences()
    }

    // MARK: Published Properties

    @Published public private(set) var state: PomodoroState = .idle
    @Published public private(set) var currentPhase: PomodoroPhase = .focus
    @Published public private(set) var timeRemaining: TimeInterval = 25 * 60
    @Published public private(set) var totalPhaseDuration: TimeInterval = 25 * 60
    @Published public private(set) var completedCycles: Int = 0
    @Published public private(set) var shortcutRegistrationFailed = false

    // MARK: Utility Properties

    public var formattedTime: String {
        PomodoroSupport.formattedTime(timeRemaining)
    }

    public var progress: Double {
        PomodoroSupport.progress(remaining: timeRemaining, total: totalPhaseDuration)
    }

    public var menuBarTitle: String {
        guard isFeatureActive,
              UserDefaults.standard.bool(forKey: DefaultsKey.pomodoroShowInMenuBar)
        else { return "" }
        return PomodoroSupport.menuBarTitle(state: state, phase: currentPhase, remaining: timeRemaining)
    }

    // MARK: Private State

    private let origin = ContinuousClock.now
    private var session = PomodoroSession()
    private var timer: DispatchSourceTimer?
    private var pendingTransitionWorkItem: DispatchWorkItem?
    private var hotkey: QuickToolHotkey?
    private var cancellables = Set<AnyCancellable>()

    private var now: TimeInterval {
        CountdownClock.elapsedSeconds(since: origin)
    }

    private var isFeatureActive: Bool {
        AppFeature.pomodoro.isAvailable && pomodoroEnabled
    }

    private var currentConfiguration: PomodoroConfiguration {
        PomodoroConfiguration(
            focusMinutes: pomodoroFocusMinutes,
            shortBreakMinutes: pomodoroShortBreakMinutes,
            longBreakMinutes: pomodoroLongBreakMinutes,
            longBreakInterval: pomodoroLongBreakInterval,
            autoStartBreaks: pomodoroAutoStartBreaks,
            autoStartFocus: pomodoroAutoStartFocus
        )
    }

    // MARK: Preferences (DefaultsKey)

    private var pomodoroEnabled: Bool {
        UserDefaults.standard.bool(forKey: DefaultsKey.pomodoroEnabled)
    }

    private var pomodoroFocusMinutes: Int {
        let value = UserDefaults.standard.integer(forKey: DefaultsKey.pomodoroFocusMinutes)
        return value > 0 ? value : 25
    }

    private var pomodoroShortBreakMinutes: Int {
        let value = UserDefaults.standard.integer(forKey: DefaultsKey.pomodoroShortBreakMinutes)
        return value > 0 ? value : 5
    }

    private var pomodoroLongBreakMinutes: Int {
        let value = UserDefaults.standard.integer(forKey: DefaultsKey.pomodoroLongBreakMinutes)
        return value > 0 ? value : 15
    }

    private var pomodoroLongBreakInterval: Int {
        let value = UserDefaults.standard.integer(forKey: DefaultsKey.pomodoroLongBreakInterval)
        return value > 0 ? value : 4
    }

    private var pomodoroAutoStartBreaks: Bool {
        UserDefaults.standard.bool(forKey: DefaultsKey.pomodoroAutoStartBreaks)
    }

    private var pomodoroAutoStartFocus: Bool {
        UserDefaults.standard.bool(forKey: DefaultsKey.pomodoroAutoStartFocus)
    }

    private var pomodoroSoundEnabled: Bool {
        UserDefaults.standard.bool(forKey: DefaultsKey.pomodoroSoundEnabled)
    }

    // MARK: Hotkey Registration

    private func registerHotkey() {
        let key = QuickToolHotkey(id: 91)
        key.onPress = { [weak self] in
            self?.toggle()
        }
        hotkey = key
    }

    // MARK: Public Methods

    public func start() {
        guard isFeatureActive else { return }
        guard session.state != .running else { return }

        cancelPendingTransition()
        let currentNow = now
        session.start(at: currentNow, config: currentConfiguration)
        publishSession(at: currentNow)
        startTimer(at: currentNow)
    }

    public func pause() {
        guard session.state == .running else { return }
        stopTimer()
        let currentNow = now
        let completed = session.pause(at: currentNow)
        publishSession(at: currentNow)
        if completed {
            handlePhaseCompleted()
        }
    }

    public func toggle() {
        guard isFeatureActive else { return }
        switch session.state {
        case .idle, .completed:
            start()
        case .running:
            pause()
        case .paused:
            start()
        }
    }

    public func reset() {
        stopAndReset()
    }

    public func skip() {
        guard isFeatureActive else { return }
        stopTimer()
        cancelPendingTransition()
        advanceToNextPhase()
    }

    // MARK: Phase Advancement

    public func advanceToNextPhase() {
        stopTimer()
        cancelPendingTransition()
        guard isFeatureActive else {
            stopAndReset()
            return
        }

        let currentNow = now
        let autoStarted = session.advanceToNextPhase(config: currentConfiguration, at: currentNow)
        publishSession(at: currentNow)
        if autoStarted {
            startTimer(at: currentNow)
        }
    }

    // MARK: Timer

    private func startTimer(at currentNow: TimeInterval) {
        stopTimer()

        let initialDelay = max(0.05, session.clock.secondBoundaryOffset(at: currentNow))
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + initialDelay,
                       repeating: .seconds(1),
                       leeway: .milliseconds(50))
        timer.setEventHandler { [weak self] in
            self?.tick()
        }
        timer.resume()
        self.timer = timer
    }

    private func stopTimer() {
        timer?.cancel()
        timer = nil
    }

    private func cancelPendingTransition() {
        pendingTransitionWorkItem?.cancel()
        pendingTransitionWorkItem = nil
    }

    private func stopAndReset() {
        stopTimer()
        cancelPendingTransition()
        session.cancelAndReset(config: currentConfiguration)
        publishSession(at: now)
    }

    private func publishSession(at currentNow: TimeInterval) {
        state = session.state
        currentPhase = session.currentPhase
        totalPhaseDuration = session.totalPhaseDuration
        completedCycles = session.completedCycles
        timeRemaining = session.remaining(at: currentNow)
    }

    private func tick() {
        guard session.state == .running else { return }
        guard isFeatureActive else {
            stopAndReset()
            return
        }

        let currentNow = now
        let completed = session.tick(at: currentNow)
        publishSession(at: currentNow)
        if completed {
            handlePhaseCompleted()
        }
    }

    private func handlePhaseCompleted() {
        stopTimer()
        cancelPendingTransition()
        guard isFeatureActive else {
            stopAndReset()
            return
        }

        playCompletionSound()
        postCompletionAlert()

        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingTransitionWorkItem = nil
            guard self.isFeatureActive, self.session.hasPendingTransition, self.session.state == .completed else {
                return
            }
            self.advanceToNextPhase()
        }
        pendingTransitionWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: workItem)
    }

    // MARK: Preferences Sync

    public func syncWithPreferences() {
        let active = isFeatureActive
        let registered = hotkey?.sync(
            enabled: active,
            shortcut: GlobalShortcutRole.pomodoro.savedShortcut,
            storageKey: DefaultsKey.pomodoroShortcut
        ) ?? true
        shortcutRegistrationFailed = active && !registered

        guard active else {
            stopAndReset()
            return
        }

        session.syncDurations(config: currentConfiguration)
        publishSession(at: now)
    }

    // MARK: Sound & Alerts

    private func playCompletionSound() {
        guard isFeatureActive, pomodoroSoundEnabled else { return }
        if let sound = NSSound(contentsOfFile: "/System/Library/Sounds/Glass.aiff", byReference: false) {
            sound.play()
        } else {
            NSSound.beep()
        }
    }

    private func postCompletionAlert() {
        guard isFeatureActive else { return }
        let strings = FeatureStrings.pomodoro(L10n.shared.language)
        let title: String
        let body: String

        switch currentPhase {
        case .focus:
            title = strings.notificationFocusFinishedTitle
            body = strings.notificationFocusFinishedBody
        case .shortBreak, .longBreak:
            title = strings.notificationBreakFinishedTitle
            body = strings.notificationBreakFinishedBody
        }

        Notifier.post(title: title, body: body)
    }

    // MARK: Deinit

    deinit {
        stopTimer()
        cancelPendingTransition()
        hotkey?.unregister()
    }
}
