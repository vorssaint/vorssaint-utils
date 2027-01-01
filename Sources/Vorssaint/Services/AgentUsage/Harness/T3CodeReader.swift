// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Per-thread state for T3 Code turns read from `statev2.sqlite`.
struct T3CodeSessionState: Equatable {
    var project = ""
    var model = ""
    var activeTurnID = ""
    var turnOpen = false
    var turnStarted: Date?
    var lastActivity: Date?
}

/// Parses T3 Code turn metadata emitted by `AgentT3CodeReader`.
struct T3CodeReader: AgentHarnessReader {
    var provider: AgentProvider { .t3code }

    func parse(_ line: Data, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        guard let object = AgentLogObject(line),
              let type = object.string("type")
        else { return [] }

        if type == "reset" {
            state.t3CodeSessions.removeAll()
            state.turnOpen = false
            return [.reset(now)]
        }

        guard type == "turn",
              let turnID = object.string("id"), !turnID.isEmpty,
              let rawSession = object.string("session_id"), !rawSession.isEmpty
        else { return [] }

        let sessionID = AgentLogParser.native(rawSession)
        state.session = sessionID
        state.parentSession = object.string("parent_session_id").map(AgentLogParser.native) ?? ""

        var session = state.t3CodeSessions[sessionID] ?? T3CodeSessionState()
        if let directory = object.string("directory"), !directory.isEmpty {
            session.project = AgentLogParser.projectName(directory)
        }
        if let model = object.string("model"), !model.isEmpty {
            session.model = AgentLogParser.native(model)
        }

        let startedAt = AgentLogParser.timestamp(object.value("started_at"))
        let completedAt = AgentLogParser.timestamp(object.value("completed_at"))
        let status = (object.string("status") ?? "").lowercased()
        let active = isActive(status: status, completedAt: completedAt)
        let eventDate = completedAt ?? startedAt ?? now

        // Prune quiet historical sessions when a new thread appears.
        if state.t3CodeSessions[sessionID] == nil {
            state.t3CodeSessions = state.t3CodeSessions.filter { _, kept in
                kept.turnOpen || eventDate.timeIntervalSince(kept.lastActivity ?? eventDate) < NotchAgentSupport.idleTurn
            }
        }
        session.lastActivity = max(session.lastActivity ?? eventDate, eventDate)

        var entries: [AgentLogEntry] = []

        if active {
            let start = startedAt ?? now
            if session.turnOpen && session.activeTurnID == turnID {
                entries.append(.turnActive(now))
                if !session.model.isEmpty || !session.project.isEmpty {
                    entries.append(.turnContext(model: session.model, project: session.project))
                }
            } else {
                if session.turnOpen {
                    entries.append(.turnEnded(session.lastActivity, completed: false, duration: nil))
                }
                session.turnOpen = true
                session.activeTurnID = turnID
                session.turnStarted = start
                entries.append(.turnBegan(start))
                if !session.model.isEmpty || !session.project.isEmpty {
                    entries.append(.turnContext(model: session.model, project: session.project))
                }
            }
            if let usage = usageEntry(object: object, turnID: turnID, sessionID: sessionID,
                                      model: session.model, project: session.project, date: eventDate) {
                entries.append(usage)
            }
        } else {
            let completed = status == "completed"
            let end = completedAt ?? now
            let duration: TimeInterval? = startedAt.map { max(0, end.timeIntervalSince($0)) }
            let fastRecentTurn = !session.turnOpen && completed && startedAt != nil
                && now.timeIntervalSince(end) <= AgentUsageStore.lateEnd

            if fastRecentTurn, let start = startedAt {
                entries.append(.turnBegan(start))
                if !session.model.isEmpty || !session.project.isEmpty {
                    entries.append(.turnContext(model: session.model, project: session.project))
                }
            }
            if let usage = usageEntry(object: object, turnID: turnID, sessionID: sessionID,
                                      model: session.model, project: session.project, date: eventDate) {
                entries.append(usage)
            }
            if session.turnOpen && (session.activeTurnID == turnID || session.activeTurnID.isEmpty) {
                session.turnOpen = false
                session.activeTurnID = ""
                session.turnStarted = nil
                entries.append(.turnEnded(end, completed: completed, duration: duration))
            } else if fastRecentTurn {
                entries.append(.turnEnded(end, completed: completed, duration: duration))
            }
        }

        state.t3CodeSessions[sessionID] = session
        return entries
    }

    private func usageEntry(object: AgentLogObject, turnID: String, sessionID: String,
                            model: String, project: String, date: Date) -> AgentLogEntry? {
        let totalInput = max(0, AgentLogParser.int(object.value("input_tokens")))
        let cacheRead = max(0, AgentLogParser.int(object.value("cached_input_tokens")))
        let cacheWrite = max(0, AgentLogParser.int(object.value("cache_creation_tokens")))
        let output = max(0, AgentLogParser.int(object.value("output_tokens")))
        let reasoning = min(output, max(0, AgentLogParser.int(object.value("reasoning_tokens"))))
        // T3 Code's inputTokens includes cached input tokens; AgentTokens.input excludes cache traffic.
        let uncachedInput = max(0, totalInput - cacheRead - cacheWrite)
        let tokens = AgentTokens(input: uncachedInput, cacheWrite: cacheWrite, cacheRead: cacheRead,
                                 output: output, reasoning: reasoning)
        guard tokens.total > 0 else { return nil }
        let billable = AgentBillable(tokens: tokens)
        let priced = AgentPricing.cost(billable, model: model, at: date)
        let record = AgentUsageRecord(provider: .t3code, date: date, model: model,
                                      project: project, session: sessionID, tokens: tokens,
                                      cost: priced.cost, savings: priced.savings, reportedCost: false)
        return .usage(key: "t3code:\(turnID)", record: record, billable: billable)
    }

    private func isActive(status: String, completedAt: Date?) -> Bool {
        switch status {
        case "running", "starting", "preparing", "queued", "waiting":
            return true
        case "completed", "failed", "interrupted", "cancelled", "canceled", "aborted", "rolled_back", "error":
            return false
        default:
            return completedAt == nil
        }
    }
}
