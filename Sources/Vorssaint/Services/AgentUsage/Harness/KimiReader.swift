// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Reads the wire logs Kimi Code keeps for each agent of a session, under
/// `<KIMI_CODE_HOME>/sessions/<workspace>/<session>/agents/<agent>/wire.jsonl`.
/// Only usage records, model names and turn edges are decoded; prompts,
/// replies, context and tool output are skipped in place.
struct KimiReader: AgentHarnessReader {
    var provider: AgentProvider { .kimi }

    /// The only record types worth indexing. Most lines carry conversation
    /// content and are rejected by their type before any field is read.
    static let events: Set<String> = [
        "usage.record", "llm.request", "agent.turn.started", "agent.turn.ended", "turn.ended",
    ]

    /// The agent a person talks to; others are subagents it started.
    static let mainAgent = "main"

    func parse(_ line: Data, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        guard let kind = AgentLogParser.firstType(line), Self.events.contains(kind.name),
              let envelope = AgentLogObject(line), envelope.string("type") == kind.name else { return [] }
        let time = envelope.value("time")
        let eventDate = AgentLogParser.seconds(time)
        let date = eventDate ?? now
        let agent = envelope.string("agentId", maxBytes: 128).flatMap { $0.isEmpty ? nil : $0 }
        // Subagents share the session; their responses count, but only the
        // main agent's turns are the person's.
        let main = agent == nil || agent == Self.mainAgent
        switch kind.name {
        case "llm.request":
            guard main else { return state.turnOpen ? [.turnActive(date)] : [] }
            if let model = envelope.string("model", maxBytes: 256), !model.isEmpty {
                state.model = AgentLogParser.native(model)
            }
            return state.turnOpen ? [.turnContext(model: state.model, project: state.project), .turnActive(date)] : []
        case "usage.record":
            guard let usage = envelope.object("usage") else { return [] }
            let tokens = AgentTokens(input: AgentLogParser.int(usage.value("inputOther")),
                                     cacheWrite: AgentLogParser.int(usage.value("inputCacheCreation")),
                                     cacheRead: AgentLogParser.int(usage.value("inputCacheRead")),
                                     output: AgentLogParser.int(usage.value("output")))
            guard tokens.total > 0 else { return [] }
            let model = envelope.string("model", maxBytes: 256).flatMap { $0.isEmpty ? nil : AgentLogParser.native($0) }
                ?? (main ? state.model : "")
            if main, !model.isEmpty { state.model = model }
            // A response is written once, stamped to the millisecond.
            let stamp = (time as? NSNumber).map { String($0.int64Value) } ?? String(date.timeIntervalSince1970)
            let scope = envelope.string("usageScope", maxBytes: 32) ?? ""
            let key = "kimi:\(state.session):\(agent ?? Self.mainAgent):\(scope):\(stamp)"
            let billable = AgentBillable(tokens: tokens, hasEventTimestamp: eventDate != nil)
            let priced = AgentPricing.cost(billable, model: model, at: eventDate)
            var entries: [AgentLogEntry] = [.usage(key: key, record: AgentUsageRecord(
                provider: .kimi, date: date, model: model, project: state.project, session: state.session,
                tokens: tokens, cost: priced.cost, savings: priced.savings), billable: billable)]
            if state.turnOpen { entries.append(.turnActive(date)) }
            return entries
        case "agent.turn.started":
            guard main else { return [] }
            let entry: AgentLogEntry = state.turnOpen ? .turnActive(date) : .turnBegan(date)
            state.turnOpen = true
            return [entry, .turnContext(model: state.model, project: state.project)]
        case "turn.ended", "agent.turn.ended":
            // Both close the same turn; whichever comes first ends it.
            guard main, state.turnOpen else { return [] }
            state.turnOpen = false
            let outcome = envelope.string("reason", maxBytes: 32) ?? envelope.string("outcome", maxBytes: 32) ?? ""
            let duration = (envelope.value("durationMs") as? NSNumber).map { $0.doubleValue / 1000 }
            return [.turnEnded(date, completed: outcome == "completed" || outcome == "done", duration: duration)]
        default:
            return []
        }
    }

    /// The session and the folder it works in come from the log's path and
    /// the session's `state.json`, which the wire log does not repeat.
    static func adopt(path: String, into state: inout AgentLogState) {
        let agentDirectory = URL(fileURLWithPath: path).deletingLastPathComponent()
        let session = agentDirectory.deletingLastPathComponent().deletingLastPathComponent()
        if state.session.isEmpty, !session.lastPathComponent.isEmpty {
            state.session = AgentLogParser.native(session.lastPathComponent)
        }
        guard state.project.isEmpty else { return }
        if let project = project(sessionDirectory: session) { state.project = project }
    }

    /// The folder named by the session's metadata, else the name Kimi Code
    /// gave its workspace, `wd_<name>_<hash>`.
    static func project(sessionDirectory: URL) -> String? {
        let metadata = sessionDirectory.appending(path: "state.json", directoryHint: .notDirectory)
        if let handle = try? FileHandle(forReadingFrom: metadata) {
            defer { try? handle.close() }
            // The metadata is small; anything larger is not what it should be.
            if let data = try? handle.read(upToCount: 256 * 1024), let object = AgentLogObject(data),
               let cwd = object.string("cwd", maxBytes: 4096), !cwd.isEmpty {
                return AgentLogParser.projectName(cwd)
            }
        }
        let workspace = sessionDirectory.deletingLastPathComponent().lastPathComponent
        guard workspace.hasPrefix("wd_") else { return nil }
        var name = workspace.dropFirst(3)
        if let hash = name.lastIndex(of: "_") { name = name[..<hash] }
        return name.isEmpty ? nil : AgentLogParser.native(String(name))
    }
}
