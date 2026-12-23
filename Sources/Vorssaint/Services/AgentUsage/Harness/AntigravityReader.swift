// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Reads the transcripts Antigravity keeps for each conversation under
/// `<brain>/<conversation>/.system_generated/logs/transcript.jsonl`, one step
/// per line: the person's prompt, a planner response with its token counts,
/// or a tool's result. Prompts, replies, reasoning and tool arguments are
/// never decoded into anything kept.
struct AntigravityReader: AgentHarnessReader {
    var provider: AgentProvider { .antigravity }

    func parse(_ line: Data, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        guard let json = AgentLogParser.object(line), let type = json["type"] as? String else { return [] }
        let date = AgentLogParser.timestamp(json["created_at"]) ?? now
        let status = json["status"] as? String ?? "DONE"

        switch type {
        case "USER_INPUT":
            var entries: [AgentLogEntry] = []
            if state.turnOpen {
                let final = state.antigravityFinalDate
                entries.append(.turnEnded(final ?? date, completed: final != nil, duration: nil))
            }
            state.antigravityFinalDate = nil
            state.turnOpen = true
            entries.append(.turnBegan(date))
            return entries

        case "PLANNER_RESPONSE":
            if let model = json["model"] as? String, !model.isEmpty {
                state.model = AgentLogParser.native(model)
            }
            let read = usage(json, date: date, state: state)
            let calling = (json["tool_calls"] as? [Any])?.isEmpty == false
            state.antigravityFinalDate = nil
            if status == "DONE" || status == "RUNNING" {
                if calling || status == "RUNNING" {
                    // The planner is still working or asked for tools and the
                    // loop goes on, even if an earlier reply looked final.
                    var entries: [AgentLogEntry] = []
                    if state.turnOpen {
                        entries.append(.turnActive(date))
                    } else {
                        state.turnOpen = true
                        entries.append(.turnBegan(date))
                    }
                    if let read { entries.append(read) }
                    return entries
                }
                // A reply without tool calls may be the turn's answer, but its
                // transcript can still add a system message and another
                // planner step in the same prompt. Settle first, then finish
                // with a notice if nothing follows the quiet window.
                var entries: [AgentLogEntry] = []
                if !state.turnOpen {
                    state.turnOpen = true
                    entries.append(.turnBegan(date))
                }
                if let read { entries.append(read) }
                state.antigravityFinalDate = date
                entries.append(.turnSettled(date, finishes: true))
                return entries
            }
            // An error or a canceled response often retries at once in the
            // same prompt. Keep the turn alive for a quiet window instead of
            // splitting it; tokens already reported still count.
            var entries: [AgentLogEntry] = []
            if let read { entries.append(read) }
            if state.turnOpen { entries.append(.turnSettled(date, finishes: false)) }
            return entries

        case "CHECKPOINT":
            // Compaction is its own model call; its counts are kept, though
            // the transcript does not name the model that wrote it.
            state.antigravityFinalDate = nil
            let read = usage(json, date: date, state: state, named: false)
            var entries: [AgentLogEntry] = state.turnOpen ? [.turnActive(date)] : []
            if let read { entries.append(read) }
            return entries

        case "GENERIC":
            // A tool's result keeps a running turn alive; none starts a turn.
            state.antigravityFinalDate = nil
            return state.turnOpen ? [.turnActive(date)] : []

        case "SYSTEM_MESSAGE", "ERROR_MESSAGE":
            // These notices can follow a final-looking reply and then resume
            // the same prompt with another planner step. Only a pending final
            // reply needs to be kept alive; an unrelated notice changes nothing.
            guard state.antigravityFinalDate != nil else { return [] }
            state.antigravityFinalDate = nil
            return state.turnOpen ? [.turnActive(date)] : []

        default:
            return []
        }
    }

    /// One response's token counts, keyed by its step so a resumed read merges
    /// rather than repeats. The transcript reports uncached and cached input
    /// separately, as Claude Code does.
    private func usage(_ json: [String: Any], date: Date, state: AgentLogState,
                       named: Bool = true) -> AgentLogEntry? {
        let tokens = AgentTokens(input: AgentLogParser.int(json["input_tokens"]), cacheWrite: 0,
                                 cacheRead: AgentLogParser.int(json["cache_read_tokens"]),
                                 output: AgentLogParser.int(json["output_tokens"]), reasoning: 0)
        guard tokens.total > 0 else { return nil }
        let step: String
        if let number = json["step_index"] as? NSNumber { step = String(number.intValue) }
        else if let text = json["step_index"] as? String { step = text }
        else { step = String(date.timeIntervalSince1970) }
        let model = named ? state.model : ""
        let billable = AgentBillable(tokens: tokens)
        let priced = AgentPricing.cost(billable, model: model)
        let record = AgentUsageRecord(provider: .antigravity, date: date, model: model, project: state.project,
                                      session: state.session, tokens: tokens, cost: priced.cost, savings: priced.savings)
        return .usage(key: "antigravity:\(state.session):\(step)", record: record, billable: billable)
    }

    /// The conversation a transcript belongs to, named by its folder:
    /// `<brain>/<conversation>/.system_generated/logs/transcript.jsonl`.
    static func conversation(in path: String) -> String {
        var url = URL(fileURLWithPath: path)
        guard url.lastPathComponent == "transcript.jsonl",
              url.deletingLastPathComponent().lastPathComponent == "logs" else { return "" }
        for _ in 0..<3 { url.deleteLastPathComponent() }
        let id = url.lastPathComponent
        return id.isEmpty || id.hasPrefix(".") ? "" : AgentLogParser.native(id)
    }

    /// The session the path itself names, known before the first line is read.
    static func adopt(path: String, into state: inout AgentLogState) {
        if state.session.isEmpty {
            let id = conversation(in: path)
            if !id.isEmpty { state.session = id }
        }
    }
}
