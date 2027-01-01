// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Reads Antigravity's local `transcript.jsonl` files under
/// `~/.gemini/antigravity/brain/<conversation-id>/.system_generated/logs/`.
/// Only envelope fields (step type, status, timestamp, model, token counts, and
/// whether tool calls are present) are inspected; prompt, reply, and tool text
/// are never retained.
struct AntigravityReader: AgentHarnessReader {
    var provider: AgentProvider { .antigravity }

    func parse(_ line: Data, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        guard let object = AgentLogObject(line),
              let type = object.string("type"),
              ["USER_INPUT", "PLANNER_RESPONSE", "GENERIC"].contains(type)
        else { return [] }

        switch type {
        case "USER_INPUT":
            guard let date = AgentLogParser.timestamp(object.value("created_at")) else { return [] }
            if state.turnOpen { return [.turnActive(date)] }
            state.turnOpen = true
            return [.turnBegan(date), .turnContext(model: state.model, project: state.project)]

        case "PLANNER_RESPONSE":
            guard let date = AgentLogParser.timestamp(object.value("created_at")) else { return [] }
            var entries: [AgentLogEntry] = []
            if let model = object.string("model"), !model.isEmpty {
                state.model = AgentLogParser.native(model)
            }
            if let record = usageRecord(object: object, date: date, model: state.model, state: state) {
                entries.append(record)
            }
            guard state.turnOpen else { return entries }
            let status = object.string("status")?.uppercased()
            let failed = status == "ERROR" || status == "CANCELLED" || status == "ABORTED"
            let hasToolCalls = object.hasItems("tool_calls")
            if failed {
                state.turnOpen = false
                entries.append(.turnEnded(date, completed: false, duration: nil))
            } else if hasToolCalls {
                entries.append(.turnActive(date))
                if !state.model.isEmpty {
                    entries.append(.turnContext(model: state.model, project: state.project))
                }
            } else {
                state.turnOpen = false
                entries.append(.turnEnded(date, completed: true, duration: nil))
            }
            return entries

        case "GENERIC":
            guard state.turnOpen else { return [] }
            return [.turnActive(AgentLogParser.timestamp(object.value("created_at")))]

        default:
            return []
        }
    }

    /// Extracts the conversation UUID from
    /// `.../<conversation-id>/.system_generated/logs/transcript.jsonl`.
    static func sessionID(of path: String) -> String? {
        let url = URL(fileURLWithPath: path)
        guard url.lastPathComponent == "transcript.jsonl" else { return nil }
        let logs = url.deletingLastPathComponent()
        guard logs.lastPathComponent == "logs" else { return nil }
        let system = logs.deletingLastPathComponent()
        guard system.lastPathComponent == ".system_generated" else { return nil }
        let id = system.deletingLastPathComponent().lastPathComponent
        return id.isEmpty || id == "/" || id.hasPrefix(".") ? nil : id
    }

    private func usageRecord(object: AgentLogObject, date: Date, model: String, state: AgentLogState) -> AgentLogEntry? {
        let tokens = AgentTokens(input: AgentLogParser.int(object.value("input_tokens")),
                                 cacheWrite: AgentLogParser.int(object.value("cache_write_tokens")),
                                 cacheRead: AgentLogParser.int(object.value("cache_read_tokens")),
                                 output: AgentLogParser.int(object.value("output_tokens")))
        guard tokens.total > 0 else { return nil }
        let billable = AgentBillable(tokens: tokens)
        let priced = AgentPricing.cost(billable, model: model)
        let step = (object.value("step_index") as? NSNumber).map { String($0.intValue) }
            ?? String(Int(date.timeIntervalSince1970))
        let key = "antigravity:\(state.session):\(step)"
        let record = AgentUsageRecord(provider: .antigravity, date: date, model: model,
                                      project: state.project, session: state.session, tokens: tokens,
                                      cost: priced.cost, savings: priced.savings, reportedCost: false)
        return .usage(key: key, record: record, billable: billable)
    }
}
