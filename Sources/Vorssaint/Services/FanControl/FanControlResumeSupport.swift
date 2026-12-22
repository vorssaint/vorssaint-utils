// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

// Kept apart from FanControlSupport.swift, which the protected helper also
// compiles: resuming is the app's own business, and code the helper never
// runs must not change its binary and force every Mac to register it again.
extension FanControlConfiguration {
    private struct ConfirmedRelease: Codable {
        let releasedConfiguration: FanControlConfiguration
    }

    // A speed with an end goes under its own keys: a version without timed
    // speeds cannot read it, so going back to one never lifts the limit.
    private struct TimedRelease: Codable {
        let timedConfiguration: FanControlConfiguration
        let timedManual: FanControlTimedManual
    }

    /// The control kept for a restart or wake. Only a valid manual speed or
    /// curve qualifies: System control has nothing to bring back.
    static func encodeResume(_ configuration: FanControlConfiguration,
                             timed: FanControlTimedManual? = nil) -> String? {
        guard configuration.mode != .system,
              FanControlPolicy.validConfiguration(configuration) else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data: Data?
        if let timed {
            data = try? encoder.encode(TimedRelease(timedConfiguration: configuration, timedManual: timed))
        } else {
            data = try? encoder.encode(ConfirmedRelease(releasedConfiguration: configuration))
        }
        return data.flatMap { String(data: $0, encoding: .utf8) }
    }

    static func decodeResume(_ value: String) -> FanControlConfiguration? {
        decodeRelease(value)?.configuration
    }

    /// When the kept manual speed ends, or nil for one without a limit.
    static func decodeTimedManual(_ value: String) -> FanControlTimedManual? {
        decodeRelease(value)?.timed
    }

    private static func decodeRelease(_ value: String)
        -> (configuration: FanControlConfiguration, timed: FanControlTimedManual?)? {
        guard let data = value.data(using: .utf8) else { return nil }
        let decoder = JSONDecoder()
        let timed = try? decoder.decode(TimedRelease.self, from: data)
        guard let configuration = timed?.timedConfiguration
                ?? (try? decoder.decode(ConfirmedRelease.self, from: data))?.releasedConfiguration,
              configuration.mode != .system,
              FanControlPolicy.validConfiguration(configuration) else { return nil }
        return (configuration, timed?.timedManual)
    }
}

/// A running timed manual speed: when it ends and the minutes picked for it.
/// Both travel together, so a stored end always has the duration that bounds it.
struct FanControlTimedManual: Codable, Equatable {
    let end: Date
    let minutes: Int
}

/// How long a manual speed holds before the fans go back to the system. Kept
/// with the resume rules for the same reason: the helper never sees it, since
/// the app ends a timed speed by releasing its own control.
enum FanControlManualDuration {
    /// Minutes offered beside the manual speed, in the order of the Keep
    /// awake chips: timed choices first, then 0, which keeps the speed until
    /// the user changes it, as manual control always did.
    static let choices = [5, 10, 15, 30, 60, 0]
    static let untilChanged = 0

    /// A value restored from another build or edited by hand falls back to
    /// the untimed behavior rather than inventing a duration.
    static func validated(_ minutes: Int) -> Int {
        choices.contains(minutes) ? minutes : untilChanged
    }

    /// The timed speed a manual speed applied at `now` starts, or nil when it
    /// stays until the user changes it.
    static func timed(minutes: Int, from now: Date) -> FanControlTimedManual? {
        let minutes = validated(minutes)
        guard minutes > 0 else { return nil }
        return FanControlTimedManual(end: now.addingTimeInterval(TimeInterval(minutes * 60)),
                                     minutes: minutes)
    }

    /// The wall clock keeps counting while the Mac sleeps and between
    /// launches, so an end that passed meanwhile has ended on wake or launch.
    /// An end further away than the picked minutes can only come from a
    /// clock moved back further than the speed has run; it has ended too.
    /// A smaller move back still stretches the speed by that move. Minutes
    /// that are not a timed choice bound nothing, so their end counts as
    /// ended.
    static func hasEnded(_ timed: FanControlTimedManual, now: Date) -> Bool {
        let picked = TimeInterval(validated(timed.minutes) * 60)
        return now >= timed.end || timed.end.timeIntervalSince(now) > picked
    }

    /// The end to count down to: only while the helper confirms the manual
    /// speed it belongs to is running.
    static func runningEnd(_ timed: FanControlTimedManual?, snapshot: FanControlSnapshot) -> Date? {
        guard snapshot.isCooling, snapshot.configuration?.mode == .manual else { return nil }
        return timed?.end
    }

    /// Whether the control the card describes ends on its own: the running
    /// timed speed, or, with nothing running, the timed speed Apply would
    /// start. A running curve or untimed speed stays until System.
    static func controlEndsOnItsOwn(runningEnd: Date?, isCooling: Bool,
                                    mode: FanControlMode, minutes: Int) -> Bool {
        if isCooling { return runningEnd != nil }
        return mode == .manual && validated(minutes) != untilChanged
    }
}

enum FanControlInterruption: Equatable {
    case stopped(FanControlStopReason?)
    case dismissed(FanControlStopReason?)
    case applyFailed
    case resumeFailed

    // Keep the manual-Apply requirement after retiring an acknowledged cause.
    static let acknowledgedStop = "dismissed"
    static let refusedApply = "applyFailed"

    init?(storedStop: String) {
        switch storedStop {
        case Self.acknowledgedStop: return nil
        case Self.refusedApply: self = .applyFailed
        default:
            // Raw reasons from older clients came from the shared helper snapshot.
            let prefix = "local."
            let reason = storedStop.hasPrefix(prefix)
                ? FanControlStopReason(rawValue: String(storedStop.dropFirst(prefix.count))) : nil
            self = .stopped(reason)
        }
    }
}

enum FanControlRequest {
    case read, apply, restore, prepareUnregister, replaceRegistration
}

enum FanControlResumePolicy {
    /// Right after a wake the SMC can refuse a curve for a moment, before the
    /// fans and temperature sensors answer again. A refused resume is tried
    /// again on this schedule, about two minutes in all, before the card
    /// reports that the fans stayed with the system.
    static let retryDelays: [TimeInterval] = [2, 3, 5, 8, 13, 20, 30, 30]

    /// The wait before the next attempt, or nil once every retry is spent.
    static func retryDelay(afterFailures failures: Int) -> TimeInterval? {
        retryDelays.indices.contains(failures) ? retryDelays[failures] : nil
    }

    /// The helper itself hands the fans back under serious thermal pressure,
    /// so a resume waits for it to ease instead of fighting that stop.
    static func defersResume(thermalState: ProcessInfo.ThermalState) -> Bool {
        thermalState == .serious || thermalState == .critical
    }
}
