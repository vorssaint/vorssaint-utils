// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum KeepAwakeAutomationCondition: String, CaseIterable, Hashable {
    case externalDisplay
    case power
    case runningApps
}

enum KeepAwakeAutomationAction: Equatable {
    case none
    case activate
    case deactivate
}

struct KeepAwakePowerDisconnectGrace {
    private var disconnectedAt: ContinuousClock.Instant?

    mutating func deadline(powerEnabled: Bool,
                           wasOnPower: Bool,
                           onPower: Bool,
                           delaySeconds: Int,
                           now: ContinuousClock.Instant = .now) -> ContinuousClock.Instant? {
        guard powerEnabled, !onPower, delaySeconds > 0 else {
            disconnectedAt = nil
            return nil
        }
        if wasOnPower { disconnectedAt = now }
        guard let disconnectedAt else { return nil }
        let deadline = disconnectedAt + .seconds(delaySeconds)
        guard now < deadline else {
            self.disconnectedAt = nil
            return nil
        }
        return deadline
    }
}

enum KeepAwakeAutomationSupport {
    private static let screenLockedKey = "CGSSessionScreenIsLocked"

    static func hasExternalDisplay(builtInFlags: [Bool]) -> Bool {
        builtInFlags.contains(false)
    }

    /// The published lid policy can lag behind a temporary assertion, so both
    /// must permit sleep. Ordinary idle-sleep assertions (including media)
    /// must not defeat a closed-lid session's battery cutoff. A Mac with an
    /// external display on AC power can report `AppleClamshellCausesSleep = Yes`
    /// while docked. On confirmed battery power the cutoff needs no display list.
    static func lidSleepIsAllowed(systemAllowsSleep: Bool?, externalDisplayConnected: Bool?,
                                  connectedToPower: Bool?, assertions: [[String: Any]]?) -> Bool {
        guard systemAllowsSleep == true, let assertions,
              connectedToPower == false || externalDisplayConnected == false else { return false }
        return !assertions.contains { assertion in
            switch assertion["AssertType"] as? String {
            case "UserIsActive", "DisplayWake", "PreventSystemSleep", nil: break
            default: return false
            }
            let appliesToLid = assertion["AppliesOnLidClose"] as? Bool == true
                || assertion["ProcessingHotPlug"] as? Bool == true
            // Missing levels on a lid-specific assertion are not proof that
            // the protection is inactive. Released assertions have level zero.
            return appliesToLid && assertion["AssertLevel"] as? Int != 0
        }
    }

    /// Whether a running session lets the display follow its normal sleep
    /// timer. "Only when locked" narrows the permission; on its own it does
    /// nothing, so turning display sleep off keeps the display on everywhere.
    static func allowsDisplaySleep(allowDisplaySleep: Bool, onlyWhenLocked: Bool,
                                   screenLocked: Bool) -> Bool {
        guard allowDisplaySleep else { return false }
        return !onlyWhenLocked || screenLocked
    }

    /// The screen-lock observers are needed by either option that reacts to
    /// the lock: pausing the session, or display sleep limited to the lock.
    static func needsScreenLockMonitoring(pauseWhenLocked: Bool, allowDisplaySleep: Bool,
                                          displaySleepOnlyWhenLocked: Bool) -> Bool {
        pauseWhenLocked || (allowDisplaySleep && displaySleepOnlyWhenLocked)
    }

    static func isScreenLocked(sessionDictionary: [String: Any]?) -> Bool {
        guard let value = sessionDictionary?[screenLockedKey] else { return false }
        if let locked = value as? Bool { return locked }
        return (value as? NSNumber)?.boolValue ?? false
    }

    static func selectedAppsAreRunning(selectedBundleIDs: [String],
                                       runningBundleIDs: [String]) -> Bool {
        guard !selectedBundleIDs.isEmpty else { return false }
        let selected = Set(selectedBundleIDs)
        return runningBundleIDs.contains(where: selected.contains)
    }

    static func matchingConditions(externalDisplayEnabled: Bool,
                                   externalDisplayConnected: Bool,
                                   powerEnabled: Bool,
                                   connectedToPower: Bool,
                                   runningAppsEnabled: Bool,
                                   selectedAppsRunning: Bool) -> Set<KeepAwakeAutomationCondition> {
        var matches = Set<KeepAwakeAutomationCondition>()
        if externalDisplayEnabled, externalDisplayConnected {
            matches.insert(.externalDisplay)
        }
        if powerEnabled, connectedToPower {
            matches.insert(.power)
        }
        if runningAppsEnabled, selectedAppsRunning {
            matches.insert(.runningApps)
        }
        return matches
    }

    /// The conditions a person switched on, whether or not they hold right
    /// now. `matchingConditions` returns "enabled and satisfied", so the two
    /// sets are equal exactly when every enabled condition holds.
    ///
    /// A condition that cannot be evaluated does not count as enabled. The
    /// app list is the only one of the three that can be switched on and left
    /// unconfigured, and `matchingConditions` never reports it while the list
    /// is empty, so counting it here would leave All permanently unsatisfiable
    /// with no sign of why.
    static func enabledConditions(externalDisplayEnabled: Bool,
                                  powerEnabled: Bool,
                                  runningAppsEnabled: Bool,
                                  hasSelectedApps: Bool = true) -> Set<KeepAwakeAutomationCondition> {
        var enabled = Set<KeepAwakeAutomationCondition>()
        if externalDisplayEnabled { enabled.insert(.externalDisplay) }
        if powerEnabled { enabled.insert(.power) }
        if runningAppsEnabled, hasSelectedApps { enabled.insert(.runningApps) }
        return enabled
    }

    /// Whether the automation should hold a session open. Any (the default,
    /// and the only behaviour before issue #1587) needs one matching
    /// condition; All needs every enabled one, which is also what ends a
    /// session when one of them goes away: with Any, an app that is still
    /// running keeps the Mac up after its AC power is gone.
    static func conditionsSatisfied(matching: Set<KeepAwakeAutomationCondition>,
                                    enabled: Set<KeepAwakeAutomationCondition>,
                                    requireAll: Bool) -> Bool {
        guard !matching.isEmpty else { return false }
        return requireAll ? matching == enabled : true
    }

    /// Maps the wall-clock time of `picked` onto the next occurrence after
    /// `now`, so a time already past today lands on tomorrow.
    static func resolvedUntilDate(picked: Date, now: Date) -> Date {
        let calendar = Calendar.current
        let components = calendar.dateComponents([.hour, .minute], from: picked)
        guard let candidate = calendar.nextDate(after: now.addingTimeInterval(-60),
                                                matching: components,
                                                matchingPolicy: .nextTime) else {
            return picked
        }
        if candidate > now { return candidate }
        return calendar.date(byAdding: .day, value: 1, to: candidate) ?? candidate.addingTimeInterval(24 * 3600)
    }

    /// Whether the Power rule follows a running session that is not automatic.
    /// A manual session is saved and restored on relaunch (issue #4501), and
    /// an open-ended one has no end time, so without this the rule could never
    /// stop it and an Infinite session would outlive the cable forever. It
    /// follows only once the session has seen power: unplugging ends it, but a
    /// session started on battery on purpose is left alone. A timed session
    /// keeps the end the person chose. A Mac with no readable battery never
    /// reports power as matching, so the rule cannot speak for it.
    static func powerRuleFollowsSession(sessionActive: Bool,
                                        automatic: Bool,
                                        openEnded: Bool,
                                        sawPower: Bool,
                                        powerRuleEnabled: Bool) -> Bool {
        sessionActive && !automatic && openEnded && sawPower && powerRuleEnabled
    }

    static func action(featureAvailable: Bool,
                       matchingConditions: Set<KeepAwakeAutomationCondition>,
                       enabledConditions: Set<KeepAwakeAutomationCondition> = [],
                       requireAll: Bool = false,
                       sessionActive: Bool,
                       automaticSessionActive: Bool) -> KeepAwakeAutomationAction {
        guard featureAvailable,
              conditionsSatisfied(matching: matchingConditions,
                                  enabled: enabledConditions,
                                  requireAll: requireAll) else {
            return automaticSessionActive ? .deactivate : .none
        }
        return sessionActive ? .none : .activate
    }
}
