// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The coding agents whose session logs the island reads. Their names are
/// product names and stay untranslated.
enum AgentProvider: String, CaseIterable, Identifiable, Codable {
    case claude, codex, opencode, copilot, cursor, antigravity

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .claude: return "Claude"
        case .codex: return "Codex"
        case .opencode: return "OpenCode"
        case .copilot: return "GitHub Copilot"
        case .cursor: return "Cursor"
        case .antigravity: return "Antigravity"
        }
    }

    var symbol: String {
        switch self {
        case .claude: return "sparkle"
        case .codex: return "chevron.left.forwardslash.chevron.right"
        case .opencode: return "terminal"
        case .copilot: return "infinity"
        case .cursor: return "cursorarrow"
        case .antigravity: return "sparkles"
        }
    }

    /// Whether the provider records a plan allowance in its local logs.
    var reportsLimits: Bool { self != .copilot && self != .cursor }
}

/// Token counts in the shape both logs can be reduced to. `input` excludes
/// cache traffic, and `output` already contains the reasoning tokens.
struct AgentTokens: Equatable {
    var input = 0
    var cacheWrite = 0
    var cacheRead = 0
    var output = 0
    var reasoning = 0

    var total: Int { input + cacheWrite + cacheRead + output }
    /// Everything the model read, cached or not.
    var prompt: Int { input + cacheWrite + cacheRead }
    var cacheHitRate: Double? { prompt > 0 ? Double(cacheRead) / Double(prompt) : nil }

    static func += (lhs: inout AgentTokens, rhs: AgentTokens) {
        lhs.input += rhs.input
        lhs.cacheWrite += rhs.cacheWrite
        lhs.cacheRead += rhs.cacheRead
        lhs.output += rhs.output
        lhs.reasoning += rhs.reasoning
    }

    /// Streamed replies are logged once per content block, and the earlier
    /// blocks carry the output counted so far. The largest reading is final.
    func merged(with other: AgentTokens) -> AgentTokens {
        AgentTokens(input: max(input, other.input), cacheWrite: max(cacheWrite, other.cacheWrite),
                    cacheRead: max(cacheRead, other.cacheRead), output: max(output, other.output),
                    reasoning: max(reasoning, other.reasoning))
    }
}

/// One billed model response.
struct AgentUsageRecord: Equatable {
    let provider: AgentProvider
    var date: Date
    var model: String
    let project: String
    let session: String
    /// Model requests represented by this record; checkpoints may hold several.
    let requests: Int
    var tokens: AgentTokens
    /// What the response would cost at API list prices, in US dollars. Nil
    /// when the model has no known price.
    var cost: Double?
    /// What cache reads saved against paying the full input price.
    var savings: Double
    /// Whether cost was reported directly by the provider rather than derived from list pricing.
    var reportedCost: Bool = false

    init(provider: AgentProvider, date: Date, model: String, project: String, session: String,
         requests: Int = 1, tokens: AgentTokens, cost: Double?, savings: Double, reportedCost: Bool = false) {
        self.provider = provider
        self.date = date
        self.model = model
        self.project = project
        self.session = session
        self.requests = requests
        self.tokens = tokens
        self.cost = cost
        self.savings = savings
        self.reportedCost = reportedCost
    }
}

/// A usage allowance and how much of it is spent, as the provider reports it.
struct AgentLimitWindow: Equatable, Identifiable {
    enum Kind: String {
        case session, weekly, other
    }

    let id: String
    let kind: Kind
    /// How long the window lasts, when the provider says so.
    let minutes: Int?
    /// A model the allowance applies to; nil when it covers everything.
    let scope: String?
    let usedPercent: Double
    let resetsAt: Date?
    /// A presentation estimate, never a deadline for clearing usage or alerts.
    var estimatedResetsAt: Date? = nil

    var usedFraction: Double { min(1, max(0, usedPercent / 100)) }
    var remainingFraction: Double { 1 - usedFraction }
}

struct AgentLimits: Equatable {
    enum Source: Equatable {
        /// Saved on this Mac by the Claude app, which checks them itself.
        case claudeApp
        /// Copied by the agent into its session log with each response.
        case sessionLog
        /// Asked of the agent on request, which checks the account itself.
        case account
    }

    let provider: AgentProvider
    var windows: [AgentLimitWindow]
    let observedAt: Date
    let source: Source
}

/// The subscription an account is on, when the agent's local files say.
struct AgentPlan: Equatable {
    let name: String
    /// Monthly list price in US dollars, used only to compare API value.
    let monthlyPrice: Double?
}

/// A turn an agent is working on right now, from its session log.
struct AgentLiveSession: Equatable, Identifiable {
    let id: String
    let provider: AgentProvider
    let started: Date
    var lastActivity: Date
    var model: String
    var project: String
    var tokens: AgentTokens
    var cost: Double
    /// Counts of responses applied to this turn, so streamed updates and
    /// repricing can clear partial/unmetered states when a cost resolves.
    var pricedResponses: Int
    var unpricedResponses: Int
    var unmeteredResponses: Int

    var hasKnownCost: Bool { pricedResponses > 0 }
    var hasUnknownCost: Bool { unpricedResponses > 0 || unmeteredResponses > 0 }
    var hasUnmeteredTokens: Bool { unmeteredResponses > 0 }

    init(id: String, provider: AgentProvider, started: Date, lastActivity: Date,
         model: String, project: String, tokens: AgentTokens, cost: Double,
         pricedResponses: Int, unpricedResponses: Int, unmeteredResponses: Int) {
        self.id = id
        self.provider = provider
        self.started = started
        self.lastActivity = lastActivity
        self.model = model
        self.project = project
        self.tokens = tokens
        self.cost = cost
        self.pricedResponses = pricedResponses
        self.unpricedResponses = unpricedResponses
        self.unmeteredResponses = unmeteredResponses
    }

    init(id: String, provider: AgentProvider, started: Date, lastActivity: Date,
         model: String, project: String, tokens: AgentTokens, cost: Double,
         hasKnownCost: Bool? = nil, hasUnknownCost: Bool = false, hasUnmeteredTokens: Bool = false) {
        self.init(id: id, provider: provider, started: started, lastActivity: lastActivity,
                  model: model, project: project, tokens: tokens, cost: cost,
                  pricedResponses: (hasKnownCost ?? (cost > 0)) ? 1 : 0,
                  unpricedResponses: hasUnknownCost && !hasUnmeteredTokens ? 1 : 0,
                  unmeteredResponses: hasUnmeteredTokens ? 1 : 0)
    }
}

/// Something worth a moment in the closed island.
enum AgentUsageEvent: Equatable {
    case finished(provider: AgentProvider, duration: TimeInterval, cost: Double, tokens: Int, project: String)
    case limitWarning(provider: AgentProvider, window: AgentLimitWindow)
    case limitReset(provider: AgentProvider, window: AgentLimitWindow)
    case budgetReached(spent: Double, budget: Double, partial: Bool)
}
