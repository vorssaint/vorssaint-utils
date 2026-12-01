// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Pure, stateless helpers for the Pomodoro timer service.
///
/// All logic here is deterministic and side-effect free, making it trivially
/// unit-testable without any dependency on `Timer`, `Date`, or UI layers.
public enum PomodoroSupport {

    // MARK: - Default Constants

    /// Default focus (work) duration in minutes.
    public static let defaultFocusMinutes: Int = 25

    /// Default short-break duration in minutes.
    public static let defaultShortBreakMinutes: Int = 5

    /// Default long-break duration in minutes.
    public static let defaultLongBreakMinutes: Int = 15

    /// Number of focus cycles before a long break is scheduled.
    public static let defaultLongBreakInterval: Int = 4

    // MARK: - Sanitization

    /// Returns `minutes` when it falls within `range`; otherwise returns `fallback`.
    ///
    /// - Parameters:
    ///   - minutes: The raw value to validate.
    ///   - fallback: The value to use when `minutes` is out of bounds.
    ///   - range: The inclusive range of acceptable values (default `1...120`).
    /// - Returns: A sanitized `Int` duration in minutes.
    public static func sanitizedDuration(
        _ minutes: Int,
        fallback: Int = defaultFocusMinutes,
        range: ClosedRange<Int> = 1...120
    ) -> Int {
        guard range.contains(minutes) else {
            return range.contains(fallback) ? fallback : range.lowerBound
        }
        return minutes
    }

    public static func sanitizedDuration(_ minutes: Double) -> Int {
        guard minutes.isFinite else {
            return minutes.sign == .minus ? 1 : 120
        }
        return sanitizedDuration(Int(minutes))
    }

    // MARK: - Phase Duration

    /// Resolves the `TimeInterval` (in seconds) for a given phase.
    public static func duration(
        for phase: PomodoroPhase,
        focusMinutes: Int = defaultFocusMinutes,
        shortBreakMinutes: Int = defaultShortBreakMinutes,
        longBreakMinutes: Int = defaultLongBreakMinutes
    ) -> TimeInterval {
        let minutes: Int
        switch phase {
        case .focus:
            minutes = sanitizedDuration(focusMinutes, fallback: defaultFocusMinutes, range: 1...120)
        case .shortBreak:
            minutes = sanitizedDuration(shortBreakMinutes, fallback: defaultShortBreakMinutes, range: 1...60)
        case .longBreak:
            minutes = sanitizedDuration(longBreakMinutes, fallback: defaultLongBreakMinutes, range: 1...90)
        }
        return TimeInterval(minutes * 60)
    }

    // MARK: - Phase Transition

    /// Computes the next phase and the updated completed-cycle count.
    ///
    /// Transition rules:
    /// - After `.focus` → increment `completedCycles`; if the new count is a
    ///   multiple of `longBreakInterval`, go to `.longBreak`, otherwise `.shortBreak`.
    /// - After `.shortBreak` or `.longBreak` → go to `.focus` (cycles unchanged).
    ///
    /// - Parameters:
    ///   - current: The phase that just finished.
    ///   - completedCycles: How many focus cycles have been completed so far.
    ///   - longBreakInterval: How many focus cycles trigger a long break.
    /// - Returns: A tuple of `(nextPhase, updatedCycles)`.
    public static func nextPhase(
        after current: PomodoroPhase,
        completedCycles: Int,
        longBreakInterval: Int
    ) -> (phase: PomodoroPhase, cycles: Int) {
        let safeInterval = max(1, longBreakInterval)

        switch current {
        case .focus:
            let newCycles = completedCycles + 1
            let phase: PomodoroPhase =
                (newCycles % safeInterval == 0) ? .longBreak : .shortBreak
            return (phase, newCycles)

        case .shortBreak, .longBreak:
            return (.focus, completedCycles)

        @unknown default:
            return (.focus, completedCycles)
        }
    }

    public static func nextPhase(from current: PomodoroPhase, focusCount: Int) -> PomodoroPhase {
        nextPhase(after: current, completedCycles: focusCount, longBreakInterval: defaultLongBreakInterval).phase
    }

    // MARK: - Formatting

    /// Formats a `TimeInterval` as `mm:ss`, guarding against non-finite values.
    ///
    /// - Parameter seconds: The remaining time in seconds.
    /// - Returns: A zero-padded `mm:ss` string. Returns `"00:00"` for NaN,
    ///   negative, or infinite inputs.
    public static func formattedTime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else {
            return "00:00"
        }

        let totalSeconds = Int(seconds.rounded(.up))
        let minutes = totalSeconds / 60
        let secs = totalSeconds % 60

        return String(format: "%02d:%02d", minutes, secs)
    }

    // MARK: - Progress

    /// Computes elapsed progress as a fraction between `0.0` and `1.0`.
    ///
    /// - Parameters:
    ///   - remaining: Seconds remaining in the current phase.
    ///   - total: Total duration of the current phase in seconds.
    /// - Returns: A `Double` in `[0.0, 1.0]`. Returns `0.0` when `total <= 0`
    ///   or when either argument is non-finite.
    public static func progress(remaining: TimeInterval, total: TimeInterval) -> Double {
        guard total.isFinite, remaining.isFinite, total > 0 else {
            return 0.0
        }

        let fraction = (total - remaining) / total
        return min(max(fraction, 0.0), 1.0)
    }

    // MARK: - Menu Bar Title

    /// Builds the string displayed in the macOS menu bar for the current state.
    ///
    /// - Parameters:
    ///   - phase: The active `PomodoroPhase`.
    ///   - remaining: Seconds remaining in the current phase.
    ///   - isRunningOrPaused: `true` when the timer is active (running or paused);
    ///     `false` when idle / stopped.
    /// - Returns: A compact title such as `"🍅 24:59"` or `"☕ 04:59"`.
    public static func menuBarTitle(
        state: PomodoroState,
        phase: PomodoroPhase,
        remaining: TimeInterval
    ) -> String {
        guard state == .running || state == .paused else { return "" }
        return "\(phase.emoji) \(formattedTime(remaining))"
    }

    public static func menuBarTitle(
        phase: PomodoroPhase,
        remaining: TimeInterval,
        isRunningOrPaused: Bool
    ) -> String {
        guard isRunningOrPaused else { return "" }
        return "\(phase.emoji) \(formattedTime(remaining))"
    }
}

/// Sanitized configuration snapshot for a Quick Tools Pomodoro session.
public struct PomodoroConfiguration: Equatable {
    public let focusMinutes: Int
    public let shortBreakMinutes: Int
    public let longBreakMinutes: Int
    public let longBreakInterval: Int
    public let autoStartBreaks: Bool
    public let autoStartFocus: Bool

    public init(
        focusMinutes: Int = PomodoroSupport.defaultFocusMinutes,
        shortBreakMinutes: Int = PomodoroSupport.defaultShortBreakMinutes,
        longBreakMinutes: Int = PomodoroSupport.defaultLongBreakMinutes,
        longBreakInterval: Int = PomodoroSupport.defaultLongBreakInterval,
        autoStartBreaks: Bool = false,
        autoStartFocus: Bool = false
    ) {
        self.focusMinutes = PomodoroSupport.sanitizedDuration(
            focusMinutes, fallback: PomodoroSupport.defaultFocusMinutes, range: 1...120)
        self.shortBreakMinutes = PomodoroSupport.sanitizedDuration(
            shortBreakMinutes, fallback: PomodoroSupport.defaultShortBreakMinutes, range: 1...60)
        self.longBreakMinutes = PomodoroSupport.sanitizedDuration(
            longBreakMinutes, fallback: PomodoroSupport.defaultLongBreakMinutes, range: 1...90)
        self.longBreakInterval = max(1, longBreakInterval)
        self.autoStartBreaks = autoStartBreaks
        self.autoStartFocus = autoStartFocus
    }

    public func duration(for phase: PomodoroPhase) -> TimeInterval {
        PomodoroSupport.duration(
            for: phase,
            focusMinutes: focusMinutes,
            shortBreakMinutes: shortBreakMinutes,
            longBreakMinutes: longBreakMinutes
        )
    }

    public func shouldAutoStart(_ phase: PomodoroPhase) -> Bool {
        switch phase {
        case .focus: return autoStartFocus
        case .shortBreak, .longBreak: return autoStartBreaks
        }
    }
}

/// Pure, deadline-backed state machine for the Quick Tools Pomodoro timer.
///
/// Shares `CountdownClock` with Dynamic Island's timer so delayed or coalesced
/// ticks always compute actual remaining time, and tracks `hasPendingTransition`
/// so disabling or resetting cancels both the active countdown and any queued
/// phase transition deterministically.
public struct PomodoroSession: Equatable {
    public private(set) var clock: CountdownClock
    public private(set) var state: PomodoroState = .idle
    public private(set) var currentPhase: PomodoroPhase = .focus
    public private(set) var totalPhaseDuration: TimeInterval
    public private(set) var completedCycles: Int = 0
    public private(set) var hasPendingTransition: Bool = false

    public init(config: PomodoroConfiguration = PomodoroConfiguration()) {
        let focusDuration = config.duration(for: .focus)
        self.totalPhaseDuration = focusDuration
        self.clock = CountdownClock(duration: focusDuration)
    }

    public func remaining(at now: TimeInterval) -> TimeInterval {
        clock.remaining(at: now)
    }

    public mutating func start(at now: TimeInterval, config: PomodoroConfiguration) {
        guard state != .running else { return }
        hasPendingTransition = false
        if state == .paused {
            clock.resume(at: now)
        } else {
            totalPhaseDuration = config.duration(for: currentPhase)
            clock.start(duration: totalPhaseDuration, at: now)
        }
        state = .running
    }

    /// Pauses a running session. Returns `true` if the deadline had already
    /// elapsed at `now` and the phase completed instead of pausing.
    @discardableResult
    public mutating func pause(at now: TimeInterval) -> Bool {
        guard state == .running else { return false }
        if clock.finishIfDue(at: now) {
            state = .completed
            hasPendingTransition = true
            return true
        }
        clock.pause(at: now)
        state = .paused
        return false
    }

    /// Evaluates the deadline at `now`. Returns `true` when the active phase
    /// just finished and queued its delayed phase transition.
    @discardableResult
    public mutating func tick(at now: TimeInterval) -> Bool {
        guard state == .running else { return false }
        if clock.finishIfDue(at: now) {
            state = .completed
            hasPendingTransition = true
            return true
        }
        return false
    }

    /// Advances to the next phase (from a completed phase or an explicit skip).
    /// Returns `true` when auto-start immediately starts the new phase.
    @discardableResult
    public mutating func advanceToNextPhase(
        config: PomodoroConfiguration,
        at now: TimeInterval,
        allowAutoStart: Bool = true
    ) -> Bool {
        hasPendingTransition = false
        let transition = PomodoroSupport.nextPhase(
            after: currentPhase,
            completedCycles: completedCycles,
            longBreakInterval: config.longBreakInterval
        )
        currentPhase = transition.phase
        completedCycles = transition.cycles
        totalPhaseDuration = config.duration(for: currentPhase)
        clock.reset(duration: totalPhaseDuration)
        state = .idle

        if allowAutoStart, config.shouldAutoStart(currentPhase) {
            start(at: now, config: config)
            return true
        }
        return false
    }

    /// Cancels any active countdown and pending phase transition, returning
    /// the session to idle focus. Used by both Reset and feature disable/removal.
    public mutating func cancelAndReset(config: PomodoroConfiguration) {
        hasPendingTransition = false
        state = .idle
        completedCycles = 0
        currentPhase = .focus
        totalPhaseDuration = config.duration(for: .focus)
        clock.reset(duration: totalPhaseDuration)
    }

    /// Updates phase duration from preferences when the user adjusts steppers.
    public mutating func syncDurations(config: PomodoroConfiguration) {
        totalPhaseDuration = config.duration(for: currentPhase)
        if state == .idle {
            clock.reset(duration: totalPhaseDuration)
        }
    }
}
