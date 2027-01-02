// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Reads Antigravity `.system_generated/logs/transcript.jsonl` files.
/// Only step metadata, model identifiers, timestamps and token counters are
/// inspected; prompts, thoughts and response bodies are never decoded.
struct AntigravityReader: AgentHarnessReader {
    var provider: AgentProvider { .antigravity }

    func parse(_ line: Data, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        guard let obj = AgentLogObject(line),
              let type = obj.string("type"),
              let date = AgentLogParser.timestamp(obj.value("created_at")) else { return [] }
        let status = obj.string("status") ?? ""
        let stepIndex = obj.unsignedInteger("step_index")

        switch type {
        case "USER_INPUT":
            state.turnOpen = true
            var entries: [AgentLogEntry] = [.turnBegan(date)]
            if !state.model.isEmpty || !state.project.isEmpty {
                entries.append(.turnContext(model: state.model, project: state.project))
            }
            return entries

        case "PLANNER_RESPONSE":
            if let rawModel = obj.string("model"), !rawModel.isEmpty {
                state.model = AgentLogParser.native(rawModel)
            }
            var entries: [AgentLogEntry] = []
            if let entry = Self.usageEntry(obj: obj, stepIndex: stepIndex, date: date,
                                           checkpoint: false, state: &state) {
                entries.append(entry)
            }
            if !state.turnOpen && status != "DONE" && status != "ERROR" {
                state.turnOpen = true
                entries.append(.turnBegan(date))
            }
            if state.turnOpen && (!state.model.isEmpty || !state.project.isEmpty) {
                entries.append(.turnContext(model: state.model, project: state.project))
            }
            let hasToolCalls = obj.hasItems("tool_calls")
            if status == "ERROR" {
                if state.turnOpen {
                    state.turnOpen = false
                    entries.append(.turnEnded(date, completed: false, duration: nil))
                }
            } else if status == "DONE" && !hasToolCalls {
                if state.turnOpen {
                    state.turnOpen = false
                    entries.append(.turnEnded(date, completed: true, duration: nil))
                }
            } else if state.turnOpen {
                entries.append(.turnActive(date))
            }
            return entries

        case "CHECKPOINT":
            var entries: [AgentLogEntry] = []
            if let entry = Self.usageEntry(obj: obj, stepIndex: stepIndex, date: date,
                                           checkpoint: true, state: &state) {
                entries.append(entry)
            }
            if state.turnOpen {
                entries.append(.turnActive(date))
            }
            return entries

        case "ERROR_MESSAGE":
            if state.turnOpen {
                state.turnOpen = false
                return [.turnEnded(date, completed: false, duration: nil)]
            }
            return []

        case "GENERIC", "SYSTEM_MESSAGE", "EPHEMERAL_MESSAGE":
            return state.turnOpen ? [.turnActive(date)] : []

        default:
            return []
        }
    }

    private static func usageEntry(obj: AgentLogObject, stepIndex: Int?, date: Date,
                                   checkpoint: Bool, state: inout AgentLogState) -> AgentLogEntry? {
        let tokens = Self.tokens(from: obj)
        guard tokens.total > 0 else { return nil }
        let model = state.model
        let billable = AgentBillable(tokens: tokens)
        let priced = AgentPricing.cost(billable, model: model)
        let sessionKey = state.session.isEmpty ? "session" : state.session
        let prefix = checkpoint ? "cp:" : ""
        let key: String
        if let stepIndex {
            key = "ag:\(sessionKey):\(prefix)\(stepIndex)"
        } else {
            state.antigravityFallbackStep += 1
            let scaledMillis = (date.timeIntervalSince1970 * 1000).rounded()
            let stamp: String
            if let millis = Int64(exactly: scaledMillis) {
                stamp = String(millis)
            } else {
                stamp = "raw-\(String(date.timeIntervalSince1970.bitPattern, radix: 16))"
            }
            key = "ag:\(sessionKey):\(prefix)u:\(stamp):\(state.antigravityFallbackStep)"
        }
        let record = AgentUsageRecord(
            provider: .antigravity,
            date: date,
            model: model,
            project: state.project,
            session: state.session,
            requests: checkpoint ? 0 : 1,
            tokens: tokens,
            cost: priced.cost,
            savings: priced.savings
        )
        return .usage(key: key, record: record, billable: billable)
    }

    private static func tokens(from obj: AgentLogObject) -> AgentTokens {
        AgentTokens(
            input: AgentLogParser.int(obj.value("input_tokens")),
            cacheWrite: 0,
            cacheRead: AgentLogParser.int(obj.value("cache_read_tokens")),
            output: AgentLogParser.int(obj.value("output_tokens")),
            reasoning: 0
        )
    }
}

extension AgentLogParser {
    static func parseAntigravity(_ line: Data, state: inout AgentLogState, now: Date = Date()) -> [AgentLogEntry] {
        AntigravityReader().parse(line, state: &state, now: now)
    }
}
