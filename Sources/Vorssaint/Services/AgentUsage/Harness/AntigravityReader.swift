// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Reads the append-only `transcript.jsonl` session logs shared by Antigravity
/// and Antigravity IDE. Only step metadata, timestamps, model names and token
/// counters are decoded; prompts, replies, thinking and tool arguments are
/// ignored.
struct AntigravityReader: AgentHarnessReader {
    var provider: AgentProvider { .antigravity }

    /// Extracts the conversation identifier from
    /// `<brain>/<conversation-id>/.system_generated/logs/transcript.jsonl`.
    static func adopt(path: String, into state: inout AgentLogState) {
        let components = URL(fileURLWithPath: path).pathComponents
        if components.count >= 4,
           components[components.count - 1] == "transcript.jsonl",
           components[components.count - 2] == "logs",
           components[components.count - 3] == ".system_generated" {
            let session = components[components.count - 4]
            if !session.isEmpty, !session.hasPrefix(".") {
                state.session = AgentLogParser.native(session)
            }
        }
    }

    func parse(_ line: Data, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        guard let envelope = AgentLogObject(line),
              let type = envelope.string("type", maxBytes: 64) else { return [] }
        let date = envelope.string("created_at", maxBytes: 64).flatMap { AgentLogParser.timestamp($0) } ?? now
        switch type {
        case "USER_INPUT":
            let entry: AgentLogEntry = state.turnOpen ? .turnActive(date) : .turnBegan(date)
            state.turnOpen = true
            return [entry, .turnContext(model: state.model, project: state.project)]

        case "PLANNER_RESPONSE":
            if let model = envelope.string("model", maxBytes: 128), !model.isEmpty {
                state.model = AgentLogParser.native(model)
            }
            var entries: [AgentLogEntry] = []
            let input = nonNegativeInt(envelope.value("input_tokens"))
            let cacheRead = nonNegativeInt(envelope.value("cache_read_tokens"))
            let output = nonNegativeInt(envelope.value("output_tokens"))
            let tokens = AgentTokens(input: input, cacheWrite: 0, cacheRead: cacheRead, output: output)
            if tokens.total > 0 {
                let step = envelope.value("step_index").map { AgentLogParser.int($0) } ?? 0
                let sessionKey = state.session.isEmpty ? "unknown" : state.session
                let key = "antigravity:\(sessionKey):\(step)"
                let billable = AgentBillable(tokens: tokens,
                                             hasEventTimestamp: envelope.string("created_at", maxBytes: 64) != nil)
                let priced = AgentPricing.cost(billable, model: state.model)
                entries.append(.usage(key: key, record: AgentUsageRecord(
                    provider: .antigravity, date: date, model: state.model, project: state.project,
                    session: state.session, tokens: tokens, cost: priced.cost, savings: priced.savings),
                    billable: billable))
            }

            let status = envelope.string("status", maxBytes: 32)
            let hasTools = envelope.hasItems("tool_calls")
            if hasTools || status == "RUNNING" {
                let turnEntry: AgentLogEntry = state.turnOpen ? .turnActive(date) : .turnBegan(date)
                state.turnOpen = true
                entries.append(turnEntry)
                entries.append(.turnContext(model: state.model, project: state.project))
            } else if status == "DONE", state.turnOpen {
                state.turnOpen = false
                entries.append(.turnEnded(date, completed: true, duration: nil))
            } else if state.turnOpen {
                entries.append(.turnActive(date))
            }
            return entries

        case "GENERIC", "SYSTEM_MESSAGE":
            return state.turnOpen ? [.turnActive(date)] : []

        default:
            return []
        }
    }

    private func nonNegativeInt(_ value: Any?) -> Int {
        max(0, AgentLogParser.int(value))
    }
}
