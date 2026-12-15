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

extension KeepAwakeAutomationSupport {
    /// How long no agent may work before a session waiting for agents ends.
    static let agentsQuietGrace: TimeInterval = 5 * 60

    /// Whether the work a session waits for goes on: any agent's turn, or
    /// only the one it follows. A turn the island stopped showing after a
    /// silent stretch has not ended, since a long command may print nothing,
    /// so it counts until its log ends it or its process is gone.
    static func agentsWorking(live: [String], quiet: [String], following id: String?) -> Bool {
        let ids = live + quiet
        return id.map(ids.contains) ?? !ids.isEmpty
    }

    /// The turns a session waits on that it saw at work: the followed task,
    /// or every turn seen working or quiet since it started.
    static func agentsSeen(_ seen: Set<String>, live: [String], quiet: [String],
                           following id: String?) -> Set<String> {
        id.map { seen.union([$0]) } ?? seen.union(live).union(quiet)
    }

    /// The turns the session saw that stopped showing with nothing ending
    /// them, as a command silent for hours, with when. While one is left its
    /// work never counts as finished, so the Mac is not shut down; an end
    /// found later in its log clears it.
    static func agentsUnproven(seen: Set<String>, unproven: [String: Date]) -> [String: Date] {
        unproven.filter { seen.contains($0.key) }
    }

    /// How long such a turn keeps the session waiting.
    static let unprovenWait: TimeInterval = 24 * 3600

    static func agentsAwaited(_ unproven: [String: Date], now: Date) -> [String] {
        unproven.filter { now.timeIntervalSince($0.value) < unprovenWait }.map(\.key)
    }

    /// Whether the agents a session waits for are still being read: the
    /// followed task's provider, or any provider. Without readings nothing
    /// can say the work ended, so the session neither ends nor shuts down.
    static func agentsMonitored(_ providers: Set<AgentProvider>, following provider: AgentProvider?) -> Bool {
        provider.map(providers.contains) ?? !providers.isEmpty
    }

    /// Moves `quietSince` to now while an agent works or the readings have not
    /// loaded, and says whether the quiet has lasted the grace. A reader that
    /// never loaded, as with the AI section off, counts as busy, so it can
    /// never end the session or shut the Mac down.
    static func agentWait(quietSince: Date, loaded: Bool, working: Bool,
                          now: Date) -> (quietSince: Date, finished: Bool) {
        let quiet = loaded && !working ? quietSince : now
        return (quiet, now.timeIntervalSince(quiet) >= agentsQuietGrace)
    }
}
