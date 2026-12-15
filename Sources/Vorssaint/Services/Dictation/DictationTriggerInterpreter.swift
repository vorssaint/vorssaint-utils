// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// One thing that happened to the Dictation shortcut. Times are seconds on
/// one monotonic clock (system uptime), the clock Carbon stamps hot key
/// events with.
enum DictationTriggerEvent: Equatable, Sendable {
    case keyDown(at: TimeInterval)
    case keyUp(at: TimeInterval)
    /// Escape, while a recording or its processing is under way.
    case escape
    /// The hold threshold has passed since the last press, fired by a timer
    /// so a long press shows as push to talk before the key is let go.
    case tick(at: TimeInterval)
}

/// What the controller should do about an event.
enum DictationTriggerAction: Equatable, Sendable {
    case none
    /// Start recording in this mode.
    case start(DictationRecordingMode)
    /// The recording in progress now knows how it will end.
    case resolve(DictationRecordingMode)
    /// End the recording and process what was said.
    case stop
    /// End the recording and throw it away.
    case cancel
}

/// Turns shortcut presses and releases into start, stop and cancel, for each
/// activation mode. Pure and clock-free: the caller supplies timestamps.
///
/// - Hold or tap: a press starts. Letting go after `holdThreshold` stops (push
///   to talk); letting go sooner latches the recording, and the next press
///   stops it.
/// - Hold only: a press starts and letting go stops. A press shorter than
///   `minimumHoldDuration` cancels instead, so a slip of the finger never
///   types junk.
/// - Tap only: each press toggles.
///
/// Key auto-repeat never counts as a press: a press only counts after the
/// key was let go. Escape cancels any recording.
struct DictationTriggerInterpreter: Equatable, Sendable {
    var activationMode: DictationActivationMode
    var holdThreshold: TimeInterval
    var minimumHoldDuration: TimeInterval

    /// How the recording in progress will end, or nil when not recording.
    private(set) var recording: DictationRecordingMode?
    /// Whether the shortcut key is physically down, tracked even while idle
    /// so the release of a stopping press and auto-repeat are both ignored.
    private(set) var isKeyDown = false
    private var pressedAt: TimeInterval = 0

    init(activationMode: DictationActivationMode,
         holdThreshold: TimeInterval = DictationActivationMode.holdThreshold,
         minimumHoldDuration: TimeInterval = DictationAudio.minimumDuration) {
        self.activationMode = activationMode
        self.holdThreshold = holdThreshold
        self.minimumHoldDuration = minimumHoldDuration
    }

    var isRecording: Bool { recording != nil }

    /// - Parameter canStart: false while an earlier dictation is still being
    ///   processed; a press then starts nothing.
    mutating func handle(_ event: DictationTriggerEvent, canStart: Bool = true) -> DictationTriggerAction {
        switch event {
        case .keyDown(let time):
            // A key that is already down is repeating, not pressing again.
            guard !isKeyDown else { return .none }
            isKeyDown = true
            guard recording != nil else {
                guard canStart else { return .none }
                pressedAt = time
                let mode = Self.initialMode(for: activationMode)
                recording = mode
                return .start(mode)
            }
            // A latched recording ends on the next press. A pending or held
            // one can only see a new press if its release went missing; the
            // press still means "done", never "start another".
            recording = nil
            return .stop

        case .keyUp(let time):
            guard isKeyDown else { return .none }
            isKeyDown = false
            guard let current = recording else { return .none }
            let held = time - pressedAt
            switch current {
            case .pending:
                if held >= holdThreshold {
                    recording = nil
                    return .stop
                }
                recording = .toggle
                return .resolve(.toggle)
            case .hold:
                recording = nil
                if activationMode == .holdOnly && held < minimumHoldDuration { return .cancel }
                return .stop
            case .toggle:
                // The release of the press that started (tap only) or
                // latched the recording.
                return .none
            }

        case .tick(let time):
            guard recording == .pending, isKeyDown, time - pressedAt >= holdThreshold else { return .none }
            recording = .hold
            return .resolve(.hold)

        case .escape:
            guard recording != nil else { return .none }
            recording = nil
            return .cancel
        }
    }

    /// Forgets the recording when it ended for another reason (time limit,
    /// error, Settings). The key state is kept, so the release of a key that
    /// is still down is not mistaken for anything.
    mutating func reset() {
        recording = nil
    }

    /// Forgets the recording and the key: the shortcut was unregistered, so
    /// the release of a key that is down will never arrive.
    mutating func releaseKey() {
        recording = nil
        isKeyDown = false
    }

    private static func initialMode(for activationMode: DictationActivationMode) -> DictationRecordingMode {
        switch activationMode {
        case .holdOrTap: return .pending
        case .holdOnly: return .hold
        case .tapOnly: return .toggle
        }
    }
}
