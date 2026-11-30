// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Reads Muse session logs, one event record per line. Session metadata,
/// run boundaries and the token counts of each model call and automated
/// approval review are kept; prompts, replies, reasoning and tool output
/// are never read from the lines that hold them.
struct MuseReader: AgentHarnessReader {
    var provider: AgentProvider { .muse }

    func parse(_ line: Data, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        // A run's start carries the prompt, and tool records their output.
        // Fields are indexed in place wherever they sit and however they are
        // spaced, and only the small ones named here are decoded, so neither
        // is ever read. A record of any other kind changes nothing.
        guard let envelope = AgentLogObject(line), let payload = envelope.object("payload"),
              let kind = payload.string("kind", maxBytes: 32), Self.kinds.contains(kind) else { return [] }
        // Usage and turns are filed under the time Muse recorded. A record
        // without a readable one, or with one well past the clock, is skipped
        // rather than filed under the time of the read or out of every
        // period, so a replayed call never lands on the wrong day. Session
        // details need no time.
        let recorded = Self.date(envelope.value("recorded_at")).flatMap {
            $0 <= now.addingTimeInterval(Self.clockSlack) ? $0 : nil
        }
        if state.session.isEmpty, let stream = envelope.object("stream"), let id = stream.string("id"), !id.isEmpty {
            state.session = AgentLogParser.native(id)
        }
        switch kind {
        case "metadata":
            guard let record = payload.object("record") else { return [] }
            if let root = record.string("workspace_root"), !root.isEmpty { state.project = AgentLogParser.projectName(root) }
            if let model = record.string("model_id"), !model.isEmpty { state.model = AgentLogParser.native(model) }
            return []
        case "run_model":
            guard let model = payload.object("record")?.string("model_id"), !model.isEmpty else { return [] }
            state.model = AgentLogParser.native(model)
            return state.turnOpen ? [.turnContext(model: state.model, project: state.project)] : []
        case "run":
            guard let date = recorded, let event = payload.object("event") else { return [] }
            return runEvent(event, run: payload.string("run_id", maxBytes: 128), id: envelope.string("id"),
                            date: date, state: &state)
        case "approval":
            // A reviewer model checks a risky action. Its own log beside the
            // session is never read, so these calls are counted once, here.
            guard let date = recorded, let event = payload.object("event"),
                  event.string("kind") == "automated_review_completed",
                  let usage = event.value("usage") as? [String: Any] else { return [] }
            let model = event.object("model")?.string("model_id").flatMap { $0.isEmpty ? nil : AgentLogParser.native($0) }
            return call(usage, model: model ?? state.model, id: envelope.string("id"), date: date, state: state)
        default:
            return []
        }
    }

    /// The record kinds that carry session details, run boundaries or tokens.
    private static let kinds: Set<String> = ["metadata", "run_model", "run", "approval"]
    /// How far past the clock a record may be stamped and still be read.
    private static let clockSlack: TimeInterval = 600

    /// Each run opens its own turn and only its own end closes it. A run that
    /// never wrote its end, as when Muse was killed, leaves its turn to the
    /// next run rather than adding to it, and a stray end from an earlier run
    /// leaves the working one open.
    private func runEvent(_ event: AgentLogObject, run: String?, id: String?, date: Date,
                          state: inout AgentLogState) -> [AgentLogEntry] {
        switch event.string("kind") {
        case "started":
            let same = state.turnOpen && run != nil && run == state.museRunID
            state.turnOpen = true
            state.museRunID = run
            return [same ? .turnActive(date) : .turnBegan(date), .turnContext(model: state.model, project: state.project)]
        case "model_completed":
            guard let usage = event.value("usage") as? [String: Any] else { return [] }
            if let model = event.string("model"), !model.isEmpty { state.model = AgentLogParser.native(model) }
            return call(usage, model: state.model, id: id, date: date, state: state)
        case "terminal":
            guard state.turnOpen else { return [] }
            if let open = state.museRunID, let run, run != open { return [] }
            state.turnOpen = false
            state.museRunID = nil
            let duration = (event.value("turn_duration_ms") as? NSNumber).map { $0.doubleValue / 1000 }
            return [.turnEnded(date, completed: event.string("terminal") == "completed", duration: duration)]
        default:
            return []
        }
    }

    private func call(_ usage: [String: Any], model: String, id: String?, date: Date,
                      state: AgentLogState) -> [AgentLogEntry] {
        let tokens = Self.tokens(usage)
        let billable = AgentBillable(tokens: tokens)
        let priced = AgentPricing.cost(billable, model: model)
        // Every record has its own id; one written twice is one call.
        let key = "muse:" + (id.flatMap { $0.isEmpty ? nil : AgentLogParser.native($0) }
                             ?? "\(state.session):\(date.timeIntervalSince1970)")
        var entries: [AgentLogEntry] = [.usage(key: key, record: AgentUsageRecord(
            provider: .muse, date: date, model: model, project: state.project, session: state.session,
            tokens: tokens, cost: priced.cost, savings: priced.savings), billable: billable)]
        if state.turnOpen { entries.append(.turnActive(date)) }
        return entries
    }

    /// Input counts include what came from the cache, which model calls
    /// name `cached_tokens` and approval reviews `cached_input_tokens`.
    static func tokens(_ usage: [String: Any]) -> AgentTokens {
        let input = AgentLogParser.int(usage["input_tokens"])
        let cached = ["cache_read_tokens", "cached_tokens", "cached_input_tokens"].map { AgentLogParser.int(usage[$0]) }.max() ?? 0
        let read = min(input, cached)
        let written = min(input - read, AgentLogParser.int(usage["cache_write_tokens"]))
        return AgentTokens(input: input - read - written, cacheWrite: written, cacheRead: read,
                           output: AgentLogParser.int(usage["output_tokens"]),
                           reasoning: AgentLogParser.int(usage["reasoning_tokens"]))
    }

    /// Muse stamps records in microseconds since 1970. Nil for anything else,
    /// a true or false included.
    static func date(_ value: Any?) -> Date? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let raw = number.doubleValue
        guard raw.isFinite, raw > 0 else { return nil }
        return Date(timeIntervalSince1970: raw / 1_000_000)
    }
}
