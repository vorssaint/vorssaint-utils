// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Reads Kimi Code session wires. Each session's main agent appends one line
/// per event to its own `wire.jsonl`. A prompt opens a turn, each request's
/// usage record keeps it busy and counts its tokens, and the turn's own
/// ending closes it again. Prompts, replies and tool output are never read.
struct KimiReader: AgentHarnessReader {
    var provider: AgentProvider { .kimi }

    func parse(_ line: Data, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        // The byte match only skips lines that cannot matter: a tool result
        // can hold any of these tags. The envelope's own type decides.
        guard AgentLogParser.contains(line, #""type":"usage.record""#)
                || AgentLogParser.contains(line, #""type":"turn.prompt""#)
                || AgentLogParser.contains(line, #""type":"turn.ended""#)
                || AgentLogParser.contains(line, #""type":"context.append_loop_event""#)
                || AgentLogParser.contains(line, #""type":"changeNotifier.snapshot""#),
              let envelope = AgentLogObject(line) else { return [] }
        switch envelope.string("type", maxBytes: 64) {
        case "usage.record": return usage(envelope, state: &state)
        case "turn.prompt": return prompt(envelope, state: &state, now: now)
        case "turn.ended": return ended(envelope, state: &state, now: now)
        case "context.append_loop_event": return loopEvent(envelope, state: &state, now: now)
        case "changeNotifier.snapshot": return adoptWorkspace(envelope, into: &state)
        default: return []
        }
    }

    /// The person's own prompt opens the turn; injected reminders and tool
    /// results arrive as plain context messages instead.
    private func prompt(_ envelope: AgentLogObject, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        guard envelope.object("origin")?.string("kind", maxBytes: 64) == "user" else { return [] }
        let date = Self.date(envelope) ?? now
        // A new prompt closes the turn before it unfinished, as after one
        // that was stopped or failed without its own ending.
        let unfinished: [AgentLogEntry] = state.turnOpen ? [.turnEnded(date, completed: false, duration: nil)] : []
        return unfinished + begin(date, state: &state)
    }

    /// Opens the turn under the project's name, so it can be told apart
    /// before its first response.
    private func begin(_ date: Date, state: inout AgentLogState) -> [AgentLogEntry] {
        state.turnOpen = true
        return [.turnBegan(date)] + context(state)
    }

    private func context(_ state: AgentLogState) -> [AgentLogEntry] {
        state.project.isEmpty ? [] : [.turnContext(model: "", project: state.project)]
    }

    /// Steps, and the content and tool events inside them, tell the loop is
    /// alive. Only an event's type and time are read, never what it carries.
    private func loopEvent(_ envelope: AgentLogObject, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        guard let event = envelope.object("event") else { return [] }
        switch event.string("type", maxBytes: 64) {
        case "step.begin":
            // A read that starts inside a turn still shows it working.
            let date = Self.date(envelope) ?? now
            return state.turnOpen ? [.turnActive(date)] : begin(date, state: &state)
        case "step.end":
            // Its other endings are announced by `turn.ended`.
            guard state.turnOpen, event.string("finishReason", maxBytes: 64) == "tool_use" else { return [] }
            return [.turnActive(Self.date(envelope) ?? now)]
        case "content.part", "tool.call", "tool.result":
            // One arriving late never reopens a turn, and without its own
            // time it says nothing about when the work happened.
            guard state.turnOpen, let date = Self.date(envelope) else { return [] }
            return [.turnActive(date)]
        default:
            return []
        }
    }

    /// The turn's own ending, written however it finished: completed, failed
    /// or cancelled. A duration is recorded once it is done.
    private func ended(_ envelope: AgentLogObject, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        guard state.turnOpen else { return [] }
        let date = Self.date(envelope) ?? now
        let milliseconds = envelope.unsignedInteger("durationMs")
        state.turnOpen = false
        return [.turnEnded(date, completed: envelope.string("reason", maxBytes: 64) == "completed",
                           duration: milliseconds.map { Double($0) / 1000 })]
    }

    /// One model request's counters. `step.end` repeats the same usage, so
    /// only these records count. A zero reading never does, nor one without
    /// the time that identifies it.
    private func usage(_ envelope: AgentLogObject, state: inout AgentLogState) -> [AgentLogEntry] {
        guard let usage = envelope.object("usage"), let moment = envelope.unsignedInteger("time"),
              let date = AgentLogParser.seconds(moment) else { return [] }
        let tokens = AgentTokens(input: Self.count("inputOther", in: usage),
                                 cacheWrite: Self.count("inputCacheCreation", in: usage),
                                 cacheRead: Self.count("inputCacheRead", in: usage),
                                 output: Self.count("output", in: usage), reasoning: 0)
        guard tokens.total > 0 else { return [] }
        let model = envelope.string("model", maxBytes: 128).map(AgentLogParser.native) ?? ""
        if !model.isEmpty { state.model = model }
        // The wire counts cache writes without their retention time.
        let billable = AgentBillable(tokens: tokens, cacheWriteTierUnknown: true)
        let priced = AgentPricing.cost(billable, model: model)
        let key = Self.usageKey(moment: moment, model: model,
                                scope: envelope.string("usageScope", maxBytes: 64) ?? "",
                                tokens: tokens, state: &state)
        let record = AgentUsageRecord(provider: .kimi, date: date, model: model, project: state.project,
                                      session: state.session, tokens: tokens, cost: priced.cost,
                                      savings: priced.savings)
        return [.usage(key: key, record: record, billable: billable)]
    }

    /// Identifies a request by what its record says. A fork copies its
    /// parent's records unchanged under a new session id and names no parent,
    /// so the session is left out: both copies give the same key. Records
    /// written in the same millisecond differ in their readings, and
    /// identical ones in their order, which a fork and a reread both keep.
    private static func usageKey(moment: Int, model: String, scope: String, tokens: AgentTokens,
                                 state: inout AgentLogState) -> String {
        if state.kimiUsageMoment != moment {
            state.kimiUsageMoment = moment
            state.kimiUsageRepeats = [:]
        }
        let reading = "\(model):\(scope):\(tokens.input):\(tokens.cacheWrite):\(tokens.cacheRead):\(tokens.output)"
        let order = state.kimiUsageRepeats[reading, default: 0]
        state.kimiUsageRepeats[reading] = order + 1
        return "kimi:\(moment):\(reading):\(order)"
    }

    /// The workspace snapshot names the folders the session works in, so the
    /// project is usually known before any turn starts.
    private func adoptWorkspace(_ envelope: AgentLogObject, into state: inout AgentLogState) -> [AgentLogEntry] {
        guard state.project.isEmpty,
              let workspaces = envelope.object("workspacePrimaryByWorkspace"),
              let primary = workspaces.keys.compactMap({ workspaces.string($0, maxBytes: 4096) }).min() else { return [] }
        state.project = AgentLogParser.projectName(primary)
        return state.turnOpen ? context(state) : []
    }

    /// The session id comes from the wire's path, so usage is attributed
    /// before any line is decoded.
    static func adopt(path: String, into state: inout AgentLogState) {
        guard state.session.isEmpty else { return }
        let session = (path as NSString).pathComponents.first { $0.hasPrefix("session_") } ?? ""
        if !session.isEmpty { state.session = AgentLogParser.native(session) }
    }

    private static func date(_ envelope: AgentLogObject) -> Date? {
        envelope.unsignedInteger("time").flatMap(AgentLogParser.seconds)
    }

    private static func count(_ field: String, in usage: AgentLogObject) -> Int {
        min(usage.unsignedInteger(field) ?? 0, 1_000_000_000_000)
    }
}
