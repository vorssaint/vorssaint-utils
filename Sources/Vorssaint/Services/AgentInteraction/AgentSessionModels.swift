// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Elapsed hours since the end of the last turn, independent of calendar days.
enum AgentSessionHideDelay: Int, CaseIterable {
    case oneHour = 1, sixHours = 6, twelveHours = 12, oneDay = 24, twoDays = 48, oneWeek = 168, never = 0

    static func saved(in defaults: UserDefaults = .standard) -> Self {
        guard let hours = defaults.object(forKey: DefaultsKey.notchAgentHideFinishedAfterHours) as? Int else { return .oneDay }
        return Self(rawValue: hours) ?? .oneDay
    }

    func title(in language: AppLanguage) -> String {
        if self == .never { return FeatureStrings.agentSessions(language).never }
        return Duration.seconds(rawValue * 3600).formatted(.units(
            allowed: [rawValue > 24 ? .days : .hours], width: .wide).locale(language.formattingLocale()))
    }
}

/// Native session IDs are meaningful only within their provider. They are
/// deliberately unrelated to the log paths used by usage accounting.
struct AgentSessionKey: Hashable, Identifiable {
    let provider: AgentProvider
    let sessionID: String
    var id: String { provider.rawValue + ":" + sessionID }
}

enum AgentSessionActivity: Equatable {
    case opened, working, waiting, idle, completed, newCompletedTurn, unverified, ended
    case claudeBackgroundWork
    case codexApproval(sessionID: String)
}

enum AgentSessionStatus: Equatable {
    case working, waiting, idle, completed, unknown
}

/// A lifecycle event proves observation, not that a process remains alive.
enum AgentSessionPresence: Equatable {
    case observed, verified, stale
}

/// The process that owns an agent session, not its terminal GUI. A PID alone
/// cannot verify liveness because macOS may have reused it after an exit.
struct AgentSessionProcessIdentity: Equatable {
    let pid: Int32
    let startedAt: TimeInterval

    var isValid: Bool { pid > 0 && startedAt.isFinite && startedAt > 0 }
}

enum AgentSessionProcessStatus {
    case running, ended, unknown
}

/// An integration supplies only metadata that it actually observed. Aliases
/// must come from an explicit native ID mapping, never a shared project name.
struct AgentSessionUpdate {
    let provider: AgentProvider
    let sessionID: String
    let state: AgentSessionActivity
    var title: String? = nil
    var project: String? = nil
    var detail: String? = nil
    var origin: AgentPromptOrigin? = nil
    var process: AgentSessionProcessIdentity? = nil
    var aliases: [String] = []
    var startedAt: Date? = nil
    var fromOpenCodeDesktop = false
    var isSubagent = false
    /// A permission check can resolve without a prompt. Questions are always actionable.
    var permissionOnly = false

    var key: AgentSessionKey { AgentSessionKey(provider: provider, sessionID: sessionID) }
}

/// Memory-only metadata. A completed session stays available for the next turn.
struct AgentSessionSnapshot: Equatable, Identifiable {
    let key: AgentSessionKey
    var title: String
    var project: String
    var detail: String
    var origin: AgentPromptOrigin
    var process: AgentSessionProcessIdentity?
    var startedAt: Date
    var updatedAt: Date
    var presence: AgentSessionPresence
    var phase: AgentSessionStatus
    /// Assigned only to the displayed projection of an exact Claude Code UUID match.
    var claudeCodeWindowID: String? = nil
    /// A Claude Stop reported tasks that can wake the same request again.
    var claudeBackgroundWork = false
    var attentionDate: Date? = nil
    var needsAttention: Bool { attentionDate != nil }
    var lastConfirmedPhase: AgentSessionStatus = .unknown
    /// The end of the last turn survives acknowledgements, heartbeats and uncertain reads.
    var finishedAt: Date?
    /// While the usage reader is the sole source, identifies its most recent turn.
    var logTurnStart: Date? = nil
    var fromOpenCodeDesktop = false
    var isSubagent = false
    var pendingPermissionSince: Date?

    func isVisible(at now: Date, hideAfter delay: AgentSessionHideDelay) -> Bool {
        guard delay != .never, let finishedAt else { return true }
        return now.timeIntervalSince(finishedAt) < TimeInterval(delay.rawValue) * 3600
    }

    mutating func confirmPhase(at date: Date, newTurn: Bool = false) {
        guard phase != .unknown, phase != lastConfirmedPhase || newTurn else { return }
        lastConfirmedPhase = phase
        attentionDate = phase == .waiting || phase == .completed ? date : nil
        if phase == .completed { finishedAt = date }
        if phase == .working || phase == .waiting { finishedAt = nil }
    }

    mutating func recordSubagent(_ child: Bool) {
        if child { isSubagent = true }
        // A child can request input, but only the parent announces completion.
        if isSubagent && lastConfirmedPhase == .completed { attentionDate = nil }
    }

    var id: AgentSessionKey { key }
    var provider: AgentProvider { key.provider }
    var sessionID: String { key.sessionID }
    var sourceLabel: String {
        guard provider == .opencode else { return provider.displayName }
        if process != nil, origin.canFocus {
            return origin.terminal == "Apple_Terminal" ? "OpenCode · Terminal" : "OpenCode · iTerm2"
        }
        return fromOpenCodeDesktop ? "OpenCode Desktop" : provider.displayName
    }
    var displayTitle: String {
        if !title.isEmpty { return title }
        return project.isEmpty ? provider.displayName : project
    }
    var status: AgentSessionStatus { phase }
    var canFocus: Bool { origin.canFocus }
}
