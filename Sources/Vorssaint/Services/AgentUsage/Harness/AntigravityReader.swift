// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Reads the append-only `transcript.jsonl` session logs shared by Antigravity,
/// Antigravity IDE and Antigravity CLI. Only step metadata, timestamps, model
/// names, token counters and workspace folder names leave a line; prompts,
/// replies, thinking and tool arguments are never kept.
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
        let hasTimestamp = envelope.string("created_at", maxBytes: 64) != nil
        let date = envelope.string("created_at", maxBytes: 64).flatMap { AgentLogParser.timestamp($0) } ?? now
        switch type {
        case "USER_INPUT":
            if state.project.isEmpty, let project = workspaceProject(from: envelope) {
                state.project = project
            }
            var entries: [AgentLogEntry] = []
            if state.turnOpen {
                entries.append(.turnEnded(date, completed: false, duration: nil))
            }
            state.turnOpen = true
            entries.append(.turnBegan(date))
            entries.append(.turnContext(model: state.model, project: state.project))
            return entries

        case "PLANNER_RESPONSE":
            if let model = envelope.string("model", maxBytes: 128), !model.isEmpty {
                state.model = AgentLogParser.native(model)
            }
            var entries: [AgentLogEntry] = []
            let tokens = readTokens(envelope)
            if tokens.total > 0 {
                let step = envelope.value("step_index").map { AgentLogParser.int($0) } ?? 0
                let sessionKey = state.session.isEmpty ? "unknown" : state.session
                let key = "antigravity:\(sessionKey):\(step)"
                let billable = AgentBillable(tokens: tokens, hasEventTimestamp: hasTimestamp)
                let priced = AgentPricing.cost(billable, model: state.model)
                entries.append(.usage(key: key, record: AgentUsageRecord(
                    provider: .antigravity, date: date, model: state.model, project: state.project,
                    session: state.session, tokens: tokens, cost: priced.cost, savings: priced.savings),
                    billable: billable))
            }

            let status = envelope.string("status", maxBytes: 32)?.uppercased() ?? ""
            let hasTools = envelope.hasItems("tool_calls")
            if ["ERROR", "CANCELED", "CANCELLED", "INVALID"].contains(status) {
                if state.turnOpen {
                    state.turnOpen = false
                    entries.append(.turnEnded(date, completed: false, duration: nil))
                }
            } else if hasTools || status == "RUNNING" {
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

        case "CHECKPOINT":
            if let model = envelope.string("model", maxBytes: 128), !model.isEmpty {
                state.model = AgentLogParser.native(model)
            }
            let tokens = readTokens(envelope)
            guard tokens.total > 0 else {
                return state.turnOpen ? [.turnActive(date)] : []
            }
            let step = envelope.value("step_index").map { AgentLogParser.int($0) } ?? 0
            let sessionKey = state.session.isEmpty ? "unknown" : state.session
            let key = "antigravity:\(sessionKey):checkpoint:\(step)"
            let billable = AgentBillable(tokens: tokens, isAggregate: true, hasEventTimestamp: hasTimestamp)
            let priced = AgentPricing.cost(billable, model: state.model)
            var entries: [AgentLogEntry] = [.usage(key: key, record: AgentUsageRecord(
                provider: .antigravity, date: date, model: state.model, project: state.project,
                session: state.session, requests: 0, tokens: tokens, cost: priced.cost, savings: priced.savings),
                billable: billable)]
            if state.turnOpen { entries.append(.turnActive(date)) }
            return entries

        case "ERROR_MESSAGE":
            guard state.turnOpen else { return [] }
            state.turnOpen = false
            return [.turnEnded(date, completed: false, duration: nil)]

        case "GENERIC", "SYSTEM_MESSAGE":
            if state.project.isEmpty, let cwd = envelope.string("cwd", maxBytes: 512), !cwd.isEmpty {
                state.project = AgentLogParser.projectName(cwd)
            }
            return state.turnOpen ? [.turnActive(date)] : []

        default:
            return []
        }
    }

    private func readTokens(_ envelope: AgentLogObject) -> AgentTokens {
        let input = nonNegativeInt(envelope.value("input_tokens"))
        let cacheWrite = nonNegativeInt(envelope.value("cache_write_tokens"))
        let cacheRead = nonNegativeInt(envelope.value("cache_read_tokens"))
        let output = nonNegativeInt(envelope.value("output_tokens"))
        let reasoning = nonNegativeInt(envelope.value("thinking_tokens"))
        return AgentTokens(input: input, cacheWrite: cacheWrite, cacheRead: cacheRead,
                           output: output, reasoning: reasoning)
    }

    /// Reads only structured workspace metadata (`cwd`, `workspace_path`,
    /// `workspace_uri`) without keeping user prompt text.
    private func workspaceProject(from envelope: AgentLogObject) -> String? {
        for key in ["cwd", "workspace_path", "workspace_uri"] {
            guard let raw = envelope.string(key, maxBytes: 512), !raw.isEmpty else { continue }
            let path = raw.hasPrefix("file://") ? (URL(string: raw)?.path ?? raw) : raw
            let name = AgentLogParser.projectName(path)
            if !name.isEmpty { return name }
        }
        return nil
    }

    private func nonNegativeInt(_ value: Any?) -> Int {
        max(0, AgentLogParser.int(value))
    }
}
