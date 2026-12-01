// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum KeepAwakeAutomationCondition: String, CaseIterable, Hashable {
    case externalDisplay
    case power
    case runningApps
    case agentsWorking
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
                                   selectedAppsRunning: Bool,
                                   agentWorkEnabled: Bool = false,
                                   agentsWorking: Bool = false) -> Set<KeepAwakeAutomationCondition> {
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
        if agentWorkEnabled, agentsWorking {
            matches.insert(.agentsWorking)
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
    /// with no sign of why. AI agents are the same while AI Agents is off:
    /// nothing reads their logs then.
    static func enabledConditions(externalDisplayEnabled: Bool,
                                  powerEnabled: Bool,
                                  runningAppsEnabled: Bool,
                                  hasSelectedApps: Bool = true,
                                  agentWorkEnabled: Bool = false,
                                  agentWorkAvailable: Bool = true) -> Set<KeepAwakeAutomationCondition> {
        var enabled = Set<KeepAwakeAutomationCondition>()
        if externalDisplayEnabled { enabled.insert(.externalDisplay) }
        if powerEnabled { enabled.insert(.power) }
        if runningAppsEnabled, hasSelectedApps { enabled.insert(.runningApps) }
        if agentWorkEnabled, agentWorkAvailable { enabled.insert(.agentsWorking) }
        return enabled
    }

    /// The agents count as working while one is, and for `grace` after one
    /// last was, so a follow-up prompt a moment later finds the Mac awake.
    static func agentWorkHolds(working: Bool, lastWorking: Date?, now: Date, grace: TimeInterval) -> Bool {
        if working { return true }
        guard let lastWorking else { return false }
        return now.timeIntervalSince(lastWorking) < grace
    }

    /// Whether the grace period is what keeps the session open: without the
    /// agents the other matches would no longer satisfy the automation.
    static func agentGraceHolds(matching: Set<KeepAwakeAutomationCondition>,
                                enabled: Set<KeepAwakeAutomationCondition>,
                                requireAll: Bool) -> Bool {
        guard matching.contains(.agentsWorking) else { return false }
        return !conditionsSatisfied(matching: matching.subtracting([.agentsWorking]),
                                    enabled: enabled, requireAll: requireAll)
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
