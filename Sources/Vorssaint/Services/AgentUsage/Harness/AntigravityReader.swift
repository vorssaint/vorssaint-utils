// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import SQLite3

/// Reads Google Antigravity (`agy` CLI, desktop app and IDE) transcripts at
/// `<root>/<conversation-id>/.system_generated/logs/transcript.jsonl`.
/// Only token counts, model names, timestamps, step indexes and turn
/// boundaries are decoded; prompts, replies, thinking text, tool arguments
/// and error text are ignored.
struct AntigravityReader: AgentHarnessReader {
    var provider: AgentProvider { .antigravity }

    private static let maximumTokens = 1_000_000_000_000

    func parse(_ line: Data, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        guard let envelope = AgentLogObject(line),
              let type = envelope.string("type", maxBytes: 32) else { return [] }
        let timestamp = envelope.string("created_at", maxBytes: 64).flatMap(AgentTimestamp.parse)
        let moment = timestamp ?? now

        switch type {
        case "USER_INPUT":
            var entries: [AgentLogEntry] = []
            if state.turnOpen {
                entries.append(.turnEnded(moment, completed: false, duration: nil))
            }
            state.turnOpen = true
            entries.append(.turnBegan(moment))
            entries.append(.turnContext(model: state.model, project: state.project))
            return entries

        case "PLANNER_RESPONSE":
            if let model = envelope.string("model", maxBytes: 128), !model.isEmpty {
                state.model = AgentLogParser.native(model)
            }
            var entries: [AgentLogEntry] = []
            if let timestamp, let usage = Self.usageEntry(envelope, requests: 1, date: timestamp, state: state) {
                entries.append(usage)
            }
            guard state.turnOpen else { return entries }
            let status = envelope.string("status", maxBytes: 32)
            if status == "ERROR" || status == "CANCELED" {
                state.turnOpen = false
                entries.append(.turnEnded(moment, completed: false, duration: nil))
            } else if status == "DONE" && !envelope.hasItems("tool_calls") {
                state.turnOpen = false
                entries.append(.turnEnded(moment, completed: true, duration: nil))
            } else {
                entries.append(.turnContext(model: state.model, project: state.project))
                entries.append(.turnActive(moment))
            }
            return entries

        case "CHECKPOINT":
            var entries: [AgentLogEntry] = []
            if let timestamp, let usage = Self.usageEntry(envelope, requests: 0, date: timestamp, state: state) {
                entries.append(usage)
            }
            if state.turnOpen { entries.append(.turnActive(moment)) }
            return entries

        case "GENERIC", "SYSTEM_MESSAGE", "ERROR_MESSAGE":
            return state.turnOpen ? [.turnActive(moment)] : []

        default:
            return []
        }
    }

    private static func usageEntry(_ envelope: AgentLogObject, requests: Int, date: Date,
                                   state: AgentLogState) -> AgentLogEntry? {
        guard !state.session.isEmpty,
              let stepIndex = envelope.unsignedInteger("step_index") else { return nil }
        let tokens = AgentTokens(
            input: min(envelope.unsignedInteger("input_tokens") ?? 0, maximumTokens),
            cacheRead: min(envelope.unsignedInteger("cache_read_tokens") ?? 0, maximumTokens),
            output: min(envelope.unsignedInteger("output_tokens") ?? 0, maximumTokens))
        guard tokens.total > 0 else { return nil }
        let billable = AgentBillable(tokens: tokens)
        let priced = AgentPricing.cost(billable, model: state.model)
        let key = "antigravity:\(state.session):\(stepIndex)"
        let record = AgentUsageRecord(provider: .antigravity, date: date, model: state.model,
                                      project: state.project, session: state.session,
                                      requests: requests, tokens: tokens,
                                      cost: priced.cost, savings: priced.savings)
        return .usage(key: key, record: record, billable: billable)
    }

    /// Conversation ID and workspace project from the transcript path and
    /// sibling `conversation_summaries.db`, preserved across cursor resets.
    static func adopt(path: String, into state: inout AgentLogState) {
        if state.session.isEmpty, let session = sessionID(from: path) {
            state.session = AgentLogParser.native(session)
        }
        if state.project.isEmpty, !state.session.isEmpty,
           let project = AntigravitySummaryReader.project(for: state.session, transcriptPath: path) {
            state.project = project
        }
    }

    static func sessionID(from path: String) -> String? {
        let logs = URL(fileURLWithPath: path, isDirectory: false).deletingLastPathComponent()
        let generated = logs.deletingLastPathComponent()
        let session = generated.deletingLastPathComponent()
        guard logs.lastPathComponent == "logs",
              generated.lastPathComponent == ".system_generated",
              !session.lastPathComponent.isEmpty,
              !session.lastPathComponent.hasPrefix(".") else { return nil }
        return session.lastPathComponent
    }
}

/// Read-only lookup for a conversation's workspace folder inside
/// `<data-dir>/conversation_summaries.db`. Titles, previews, search indexes
/// and conversation text are never queried.
enum AntigravitySummaryReader {
    static let database = "conversation_summaries.db"

    static func project(for session: String, transcriptPath: String) -> String? {
        let dbURL = URL(fileURLWithPath: transcriptPath, isDirectory: false)
            .deletingLastPathComponent() // logs
            .deletingLastPathComponent() // .system_generated
            .deletingLastPathComponent() // <conversation-id>
            .deletingLastPathComponent() // brain
            .deletingLastPathComponent() // <data-dir>
            .appending(path: database, directoryHint: .notDirectory)
        return project(for: session, databaseURL: dbURL)
    }

    static func project(for session: String, databaseURL: URL) -> String? {
        guard !session.isEmpty else { return nil }
        var info = stat()
        guard stat(databaseURL.path, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else { return nil }
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(databaseURL.path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK else {
            return nil
        }
        sqlite3_busy_timeout(db, 500)
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        let sql = "SELECT workspace_uris FROM conversation_summaries WHERE conversation_id = ?1 LIMIT 1"
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        guard sqlite3_bind_text(statement, 1, session, -1, transient) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_ROW,
              let raw = sqlite3_column_text(statement, 0) else { return nil }
        return projectName(fromWorkspaceURIs: String(cString: raw))
    }

    static func projectName(fromWorkspaceURIs json: String) -> String? {
        guard let data = json.data(using: .utf8),
              let uris = (try? JSONSerialization.jsonObject(with: data)) as? [String],
              let first = uris.first(where: { !$0.isEmpty }) else { return nil }
        let path: String
        if let url = URL(string: first), url.isFileURL {
            path = url.path
        } else if first.hasPrefix("/") {
            path = first
        } else {
            return nil
        }
        let name = AgentLogParser.projectName(path)
        return name.isEmpty ? nil : name
    }
}
