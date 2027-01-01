// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// What is known of one Grok session while its log lines interleave with
/// those of others.
struct GrokSessionState: Equatable {
    var project = ""
    /// Grok names a model only when a session picks one other than its default.
    var model = "grok"
    var turnOpen = false
}

/// Reads the Grok CLI's activity log, `~/.grok/logs/unified.jsonl`. Every
/// session writes to that one file, so each line names its own. Only folder
/// and model names, turn edges and token counters are taken; the log carries
/// no prompts or replies, and Grok's sign-in is never read.
struct GrokReader: AgentHarnessReader {
    var provider: AgentProvider { .grok }

    func parse(_ line: Data, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        guard Self.isRelevant(line), let json = AgentLogParser.object(line),
              let id = json["sid"] as? String, !id.isEmpty, let message = json["msg"] as? String else { return [] }
        let context = json["ctx"] as? [String: Any] ?? [:]
        let date = AgentLogParser.timestamp(json["ts"])
        // Names the turn the entries below belong to.
        state.session = AgentLogParser.native(id)
        var session = state.grokSessions[state.session] ?? GrokSessionState()
        defer { state.grokSessions[state.session] = session }

        switch message {
        case "session created":
            if let cwd = context["cwd"] as? String, !cwd.isEmpty { session.project = AgentLogParser.projectName(cwd) }
            return []
        case "model changed":
            guard let model = context["model"] as? String, !model.isEmpty else { return [] }
            session.model = AgentLogParser.native(model)
            return session.turnOpen ? [.turnContext(model: session.model, project: session.project)] : []
        case "shell.handle_prompt.start":
            session.turnOpen = true
            return [.turnBegan(date ?? now), .turnContext(model: session.model, project: session.project)]
        case "shell.turn.inference_start":
            return session.turnOpen ? [.turnActive(date)] : []
        case "shell.turn.inference_done":
            let prompt = AgentLogParser.int(context["prompt_tokens"])
            let cached = min(prompt, AgentLogParser.int(context["cached_prompt_tokens"]))
            // The completion count already contains the reasoning tokens.
            let tokens = AgentTokens(input: prompt - cached, cacheRead: cached,
                                     output: AgentLogParser.int(context["completion_tokens"]),
                                     reasoning: AgentLogParser.int(context["reasoning_tokens"]))
            guard tokens.total > 0, let date, let stamp = json["ts"] as? String else { return [] }
            let billable = AgentBillable(tokens: tokens)
            let priced = AgentPricing.cost(billable, model: session.model, at: date)
            let record = AgentUsageRecord(provider: .grok, date: date, model: session.model, project: session.project,
                                          session: state.session, tokens: tokens, cost: priced.cost, savings: priced.savings)
            return [.usage(key: "grok:\(state.session):\(stamp)", record: record, billable: billable)]
        case "shell.handle_prompt.done":
            guard session.turnOpen else { return [] }
            session.turnOpen = false
            let elapsed = (context["total_elapsed_ms"] as? NSNumber)?.doubleValue
            return [.turnEnded(date ?? now, completed: context["ok"] as? Bool ?? false, duration: elapsed.map { $0 / 1000 })]
        default:
            return []
        }
    }

    /// Most lines are diagnostics; these are the only ones worth decoding.
    private static func isRelevant(_ line: Data) -> Bool {
        AgentLogParser.contains(line, #""msg":"shell.turn.inference_"#)
            || AgentLogParser.contains(line, #""msg":"shell.handle_prompt."#)
            || AgentLogParser.contains(line, #""msg":"session created""#)
            || AgentLogParser.contains(line, #""msg":"model changed""#)
    }
}
