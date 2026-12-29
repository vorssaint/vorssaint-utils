// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Reads Codex session logs. Token records and running-total events become
/// usage, task events open and close turns, and limit readings become the
/// account's allowance windows.
struct CodexReader: AgentHarnessReader {
    var provider: AgentProvider { .codex }

    func parse(_ line: Data, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        guard let kind = AgentLogParser.firstType(line) else { return [] }
        switch kind.name {
        case "token_usage_record", "turn_context", "session_meta": break
        case "event_msg":
            guard let event = AgentLogParser.firstType(line, from: kind.end), AgentLogParser.codexEvents.contains(event.name) else { return [] }
        case "response_item":
            guard AgentLogParser.contains(line, #""request_user_input""#)
                    || (!state.pendingAttention.isEmpty && AgentLogParser.contains(line, #""function_call_output""#)) else { return [] }
        default: return []
        }
        guard let json = AgentLogParser.object(line), let payload = json["payload"] as? [String: Any] else { return [] }
        let eventDate = AgentLogParser.timestamp(json["timestamp"])
        switch json["type"] as? String {
        case "session_meta":
            // History copied from another thread repeats that thread's
            // metadata; only the first line describes this log's own thread.
            let id = payload["id"] as? String ?? ""
            if !id.isEmpty { state.codexTotalsSession = AgentLogParser.native(id) }
            guard !state.codexHeaderRead else { return [] }
            state.codexHeaderRead = true
            if !id.isEmpty { state.session = AgentLogParser.native(id) }
            if let cwd = payload["cwd"] as? String, !cwd.isEmpty { state.project = AgentLogParser.projectName(cwd) }
            // Subagents, reviews and memory tasks Codex starts itself name
            // `subagent` or `internal`; a person's thread names its client.
            let source = payload["source"] as? [String: Any]
            state.codexSubagent = source?["subagent"] != nil || source?["internal"] != nil
            // A subagent's session is the thread a person started, however
            // deep it runs; its parent thread stands in when that is missing.
            let root = payload["session_id"] as? String ?? payload["parent_thread_id"] as? String ?? ""
            if state.codexSubagent, !root.isEmpty, root != state.session { state.codexRoot = AgentLogParser.native(root) }
            return []
        case "turn_context":
            if let model = payload["model"] as? String, !model.isEmpty { state.model = AgentLogParser.native(model) }
            if let cwd = payload["cwd"] as? String, !cwd.isEmpty { state.project = AgentLogParser.projectName(cwd) }
            if let tier = payload["service_tier"] as? String { state.serviceTier = AgentLogParser.serviceTier(tier) }
            return []
        case "token_usage_record":
            guard let usage = payload["usage"] as? [String: Any] else { return [] }
            state.sawUsageRecords = true
            if let session = payload["session_id"] as? String, !session.isEmpty, state.session.isEmpty {
                state.session = AgentLogParser.native(session)
            }
            let response = payload["response_id"] as? String ?? ""
            let date = eventDate ?? now
            let key = response.isEmpty ? "codex:\(state.session):\(date.timeIntervalSince1970)" : "codex:\(response)"
            return [codexUsage(AgentLogParser.codexTokens(usage), key: key, date: date, hasEventTimestamp: eventDate != nil,
                               responseTier: payload["service_tier"] as? String, state: state)]
        case "event_msg":
            return codexEvent(payload, eventDate: eventDate, now: now, state: &state)
        case "response_item":
            return codexResponseItem(payload, eventDate: eventDate, now: now, state: &state)
        default:
            return []
        }
    }

    private func codexResponseItem(_ payload: [String: Any], eventDate: Date?, now: Date, state: inout AgentLogState) -> [AgentLogEntry] {
        guard !state.codexSubagent else { return [] }
        let date = eventDate ?? now
        switch payload["type"] as? String {
        case "function_call":
            // Only the blocking request_user_input waits on the person; the
            // async variant returns immediately with a tool output.
            guard payload["name"] as? String == "request_user_input" else { return [] }
            let id = (payload["call_id"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "codex-input:\(date.timeIntervalSince1970)"
            state.pendingAttention[id] = .question
            return [.attentionNeeded(id: id, kind: .question, date: date)]
        case "function_call_output":
            guard let id = payload["call_id"] as? String, state.pendingAttention.removeValue(forKey: id) != nil else { return [] }
            return [.attentionResolved(id: id)]
        default:
            return []
        }
    }

    private func codexEvent(_ payload: [String: Any], eventDate: Date?, now: Date, state: inout AgentLogState) -> [AgentLogEntry] {
        let date = eventDate ?? now
        switch payload["type"] as? String {
        case "token_count":
            var entries: [AgentLogEntry] = []
            if let limits = payload["rate_limits"] as? [String: Any] {
                if AgentLogParser.isMainBucket(limits), let windows = AgentLogParser.codexWindows(limits, observed: date), !windows.isEmpty {
                    entries.append(.limits(AgentLimits(provider: .codex, windows: windows,
                                                       observedAt: date, source: .sessionLog)))
                }
                if let plan = limits["plan_type"] as? String, !plan.isEmpty {
                    entries.append(.plan(plan, observedAt: date))
                }
            }
            // Running totals repeat when only the limits changed; a response
            // is whatever the total grew by since the previous reading.
            if !state.sawUsageRecords, let info = payload["info"] as? [String: Any],
               let totalUsage = info["total_token_usage"] as? [String: Any] {
                let total = AgentLogParser.codexTokens(totalUsage)
                if total != state.lastTotal, total.total > (state.lastTotal?.total ?? 0) {
                    let delta: AgentTokens
                    if let last = info["last_token_usage"] as? [String: Any] {
                        delta = AgentLogParser.codexTokens(last)
                    } else {
                        let previous = state.lastTotal ?? AgentTokens()
                        delta = AgentTokens(input: max(0, total.input - previous.input),
                                            cacheWrite: max(0, total.cacheWrite - previous.cacheWrite),
                                            cacheRead: max(0, total.cacheRead - previous.cacheRead),
                                            output: max(0, total.output - previous.output),
                                            reasoning: max(0, total.reasoning - previous.reasoning))
                    }
                    let key = "codex:\(state.codexTotalsSession):total:\(total.total)"
                    entries.append(codexUsage(delta, key: key, date: date, hasEventTimestamp: eventDate != nil,
                                              responseTier: payload["service_tier"] as? String, state: state))
                }
                state.lastTotal = total
            }
            return entries
        case "thread_settings_applied":
            if let tier = (payload["thread_settings"] as? [String: Any])?["service_tier"] as? String {
                state.serviceTier = AgentLogParser.serviceTier(tier)
            }
            return []
        case "exec_approval_request":
            guard !state.codexSubagent else { return [] }
            let id = (payload["call_id"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "codex-exec-approval"
            state.pendingAttention[id] = .approval
            return [.attentionNeeded(id: id, kind: .approval, date: date)]
        case "apply_patch_approval_request":
            guard !state.codexSubagent else { return [] }
            let id = (payload["call_id"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "codex-patch-approval"
            state.pendingAttention[id] = .approval
            return [.attentionNeeded(id: id, kind: .approval, date: date)]
        case "request_user_input":
            guard !state.codexSubagent else { return [] }
            let id = (payload["call_id"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "codex-input"
            state.pendingAttention[id] = .question
            return [.attentionNeeded(id: id, kind: .question, date: date)]
        case "exec_command_begin", "patch_apply_begin":
            let fallback = payload["type"] as? String == "exec_command_begin" ? "codex-exec-approval" : "codex-patch-approval"
            let id = (payload["call_id"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            if let id, state.pendingAttention.removeValue(forKey: id) != nil {
                return [.attentionResolved(id: id)]
            }
            if state.pendingAttention.removeValue(forKey: fallback) != nil {
                return [.attentionResolved(id: fallback)]
            }
            return []
        case "task_started":
            state.turnOpen = true
            let hadAttention = !state.pendingAttention.isEmpty
            state.pendingAttention.removeAll()
            var entries: [AgentLogEntry] = hadAttention ? [.attentionResolved(id: "")] : []
            entries.append(.turnBegan(AgentLogParser.seconds(payload["started_at"]) ?? date))
            return entries
        case "task_complete", "turn_aborted":
            let open = state.turnOpen
            state.turnOpen = false
            let hadAttention = !state.pendingAttention.isEmpty
            state.pendingAttention.removeAll()
            guard open else { return hadAttention ? [.attentionResolved(id: "")] : [] }
            let duration = (payload["duration_ms"] as? NSNumber).map { $0.doubleValue / 1000 }
            var entries: [AgentLogEntry] = hadAttention ? [.attentionResolved(id: "")] : []
            entries.append(.turnEnded(AgentLogParser.seconds(payload["completed_at"]) ?? date,
                                      completed: payload["type"] as? String == "task_complete", duration: duration))
            return entries
        default:
            return []
        }
    }

    private func codexUsage(_ tokens: AgentTokens, key: String, date: Date, hasEventTimestamp: Bool,
                            responseTier: String?, state: AgentLogState) -> AgentLogEntry {
        let tier = responseTier.map(AgentLogParser.serviceTier) ?? state.serviceTier
        let billable = AgentBillable(tokens: tokens, serviceTier: tier ?? .standard, hasEventTimestamp: hasEventTimestamp,
                                     assumesStandardTier: tier == nil)
        let priced = AgentPricing.cost(billable, model: state.model, at: hasEventTimestamp ? date : nil)
        return .usage(key: key, record: AgentUsageRecord(
            provider: .codex, date: date, model: state.model, project: state.project, session: state.session,
            tokens: tokens, cost: priced.cost, savings: priced.savings), billable: billable)
    }
}
