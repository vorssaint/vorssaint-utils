// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation
import SQLite3

/// Reads Antigravity transcript logs. A user prompt opens a turn, replies
/// and tool steps keep it active, and terminal planner responses or errors
/// close the turn. Planner responses and checkpoints record measured token
/// counts where available; for older transcripts without them, a planner
/// response's come from the conversation's database, or stay unknown.
struct AntigravityReader: AgentHarnessReader {
    var steps: AntigravityStepUsage? = nil

    var provider: AgentProvider { .antigravity }

    func parse(_ line: Data, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        let response = AgentLogParser.contains(line, #""type":"PLANNER_RESPONSE""#)
        let checkpoint = AgentLogParser.contains(line, #""type":"CHECKPOINT""#)
        guard response || checkpoint || AgentLogParser.contains(line, #""type":"USER_INPUT""#) else {
            // Other steps carry tool output such as file contents and command
            // results; while a turn is open they only say that work goes on.
            return state.turnOpen && AgentLogParser.contains(line, #""type":""#) ? [.turnActive(nil)] : []
        }
        guard let json = AgentLogParser.object(line), let type = json["type"] as? String else { return [] }
        let date = AgentLogParser.timestamp(json["created_at"]) ?? now

        switch type {
        case "USER_INPUT":
            var entries: [AgentLogEntry] = []
            // The previous turn never wrote its final response, as after
            // stopping the agent: it ends without finishing.
            if state.turnOpen {
                entries.append(.turnEnded(date, completed: false, duration: nil))
            }
            state.turnOpen = true
            if let content = json["content"] as? String {
                let metadata = metadataRegion(in: content)
                if let model = antigravityModel(metadata) { state.model = AgentLogParser.native(model) }
                if let workspace = antigravityWorkspace(metadata) {
                    state.project = workspace
                    state.namedWorkspace = true
                }
                if state.session.isEmpty, let session = antigravitySession(metadata) {
                    state.session = AgentLogParser.native(session)
                }
            }
            entries.append(.turnBegan(date))
            if !state.model.isEmpty || !state.project.isEmpty {
                entries.append(.turnContext(model: state.model, project: state.project))
            }
            return entries

        case "PLANNER_RESPONSE":
            if let model = json["model"] as? String, !model.isEmpty {
                state.model = AgentLogParser.native(model)
            }
            let toolCalls = json["tool_calls"] as? [[String: Any]] ?? []
            // A command's working folder stands in only until the person's
            // message names the workspace; a file's folder never does.
            if !state.namedWorkspace {
                for tool in toolCalls {
                    guard let cwd = (tool["args"] as? [String: Any])?["Cwd"] as? String else { continue }
                    let folder = cwd.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                    if !folder.isEmpty { state.project = AgentLogParser.projectName(folder) }
                }
            }

            let step = json["step_index"] as? Int ?? 0
            var tokens = antigravityTokens(json)
            if tokens.total == 0, let index = json["step_index"] as? Int, let recorded = steps?.tokens(step: index) {
                tokens = recorded
            }
            let (billable, cost, savings) = pricedUsage(tokens: tokens, model: state.model)
            let record = AgentUsageRecord(
                provider: .antigravity, date: date, model: state.model, project: state.project,
                session: state.session, tokens: tokens, cost: cost, savings: savings
            )
            var entries: [AgentLogEntry] = []
            if !state.turnOpen {
                state.turnOpen = true
                entries.append(.turnBegan(date))
            }
            entries.append(.usage(key: "antigravity:\(state.session):\(step)", record: record, billable: billable))

            let status = json["status"] as? String
            // agy 1.5.9 saves every planner response as DONE, a stopped one
            // too; the next message ends that turn. Only an ERROR status
            // ends it here, without announcing completion. API errors come
            // as separate ERROR_MESSAGE steps that are usually retried, so
            // they keep the turn active and the idle check closes it.
            if status == "ERROR" {
                state.turnOpen = false
                entries.append(.turnEnded(date, completed: false, duration: nil))
            } else if toolCalls.isEmpty && (status == "DONE" || status == nil) {
                state.turnOpen = false
                entries.append(.turnEnded(date, completed: true, duration: nil))
            } else {
                entries.append(.turnActive(date))
            }
            return entries

        case "CHECKPOINT":
            let tokens = antigravityTokens(json)
            var entries: [AgentLogEntry] = []
            if tokens.total > 0 {
                let step = json["step_index"] as? Int ?? 0
                let (billable, cost, savings) = pricedUsage(tokens: tokens, model: state.model)
                let record = AgentUsageRecord(
                    provider: .antigravity, date: date, model: state.model, project: state.project,
                    session: state.session, requests: 0, tokens: tokens, cost: cost, savings: savings
                )
                entries.append(.usage(key: "antigravity:\(state.session):checkpoint:\(step)", record: record, billable: billable))
            }
            if state.turnOpen { entries.append(.turnActive(date)) }
            return entries

        default:
            return []
        }
    }

    private func antigravityTokens(_ json: [String: Any]) -> AgentTokens {
        AgentTokens(
            input: AgentLogParser.int(json["input_tokens"]),
            cacheWrite: AgentLogParser.int(json["cache_write_tokens"]),
            cacheRead: AgentLogParser.int(json["cache_read_tokens"]),
            output: AgentLogParser.int(json["output_tokens"]),
            reasoning: AgentLogParser.int(json["thinking_tokens"])
        )
    }

    private func pricedUsage(tokens: AgentTokens, model: String) -> (AgentBillable, Double?, Double) {
        guard tokens.total > 0 else { return (AgentBillable(), nil, 0) }
        let billable = AgentBillable(tokens: tokens)
        let priced = AgentPricing.cost(billable, model: model)
        return (billable, priced.cost, priced.savings)
    }

    /// Searches outside the `<USER_REQUEST>` wrapper so prompt text cannot
    /// spoof Antigravity's settings, workspace, or conversation metadata,
    /// while preserving pre-wrapper transcripts that have no wrapper tag.
    private func metadataRegion(in content: String) -> Substring {
        if let close = content.range(of: "</USER_REQUEST>", options: .backwards) {
            return content[close.upperBound...]
        }
        if let open = content.range(of: "<USER_REQUEST>") {
            return content[..<open.lowerBound]
        }
        return content[...]
    }

    /// The model the person picked, from the settings change Antigravity
    /// adds to their message.
    private func antigravityModel(_ content: Substring) -> String? {
        guard let change = content.range(of: "<USER_SETTINGS_CHANGE>"),
              let range = content[change.upperBound...].range(of: "Model Selection`") else { return nil }
        let tail = content[range.upperBound...]
        guard let toRange = tail.range(of: " to ") else { return nil }
        let afterTo = tail[toRange.upperBound...]
        var endIndex = afterTo.endIndex
        for candidate in [". No need", ". If reporting", ".</USER_SETTINGS_CHANGE>", "</USER_SETTINGS_CHANGE>", ".\n", "\n"] {
            if let found = afterTo.range(of: candidate), found.lowerBound < endIndex { endIndex = found.lowerBound }
        }
        let model = String(afterTo[..<endIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
        return model.isEmpty ? nil : model
    }

    private func antigravityWorkspace(_ content: Substring) -> String? {
        guard let range = content.range(of: "[URI] -> [CorpusName]:\n") else { return nil }
        let tail = content[range.upperBound...]
        guard let lineEnd = tail.firstIndex(of: "\n"),
              let arrow = tail[..<lineEnd].range(of: " -> ") else { return nil }
        let name = AgentLogParser.projectName(String(tail[..<arrow.lowerBound]))
        return name.isEmpty ? nil : name
    }

    private func antigravitySession(_ content: Substring) -> String? {
        guard let range = content.range(of: "Conversation ID: ") else { return nil }
        let session = content[range.upperBound...].prefix(while: { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
        return session.isEmpty ? nil : String(session)
    }

    // MARK: Workspace fallback (conversation_summaries.db)

    /// Looks up the conversation's workspace folder name in the sibling
    /// `conversation_summaries.db` (read-only, primary-key lookup of `workspace_uris`
    /// only—never titles, previews, or prompts) when modern transcripts omit
    /// `[URI] -> [CorpusName]:` metadata.
    static func adoptWorkspace(path: String, session: String, roots: [AgentLogRoot]? = nil,
                               into state: inout AgentLogState) {
        guard state.project.isEmpty, !session.isEmpty,
              let dbPath = summariesDatabasePath(for: path, roots: roots),
              let name = workspaceFromDatabase(at: dbPath, session: session) else { return }
        state.project = name
        state.namedWorkspace = true
    }

    static func summariesDatabasePath(for transcriptPath: String, roots: [AgentLogRoot]? = nil) -> String? {
        if let root = roots?.first(where: { $0.provider == .antigravity && transcriptPath.hasPrefix($0.url.path + "/") }) {
            return root.url.deletingLastPathComponent().appending(path: "conversation_summaries.db").path
        }
        guard let range = transcriptPath.range(of: "/brain/") else { return nil }
        let base = String(transcriptPath[..<range.lowerBound])
        return base.isEmpty ? nil : base + "/conversation_summaries.db"
    }

    static func workspaceFromDatabase(at dbPath: String, session: String) -> String? {
        var info = stat()
        guard stat(dbPath, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else { return nil }
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
        if let found = workspaceLookup(dbPath, flags: flags, session: session) { return found }
        // agy keeps this database in WAL mode and deletes its -wal and -shm
        // files when it exits. A read-only connection cannot create them, so
        // SQLite refuses the file while agy is closed. With no -wal file every
        // change is already in the main file, which can then be read as is.
        guard access(dbPath + "-wal", F_OK) != 0 else { return nil }
        let immutable = URL(fileURLWithPath: dbPath).absoluteString + "?immutable=1"
        return workspaceLookup(immutable, flags: flags | SQLITE_OPEN_URI, session: session) ?? nil
    }

    /// Nil when the database cannot be read; `.some(nil)` when it holds no
    /// workspace for the conversation.
    private static func workspaceLookup(_ filename: String, flags: Int32, session: String) -> String?? {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(filename, &db, flags, nil) == SQLITE_OK else { return nil }
        sqlite3_busy_timeout(db, 1000)

        let sql = "SELECT workspace_uris FROM conversation_summaries WHERE conversation_id = ? LIMIT 1"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }

        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        guard sqlite3_bind_text(stmt, 1, session, -1, transient) == SQLITE_OK else { return nil }
        switch sqlite3_step(stmt) {
        case SQLITE_ROW:
            return .some(sqlite3_column_text(stmt, 0).flatMap { workspaceName(fromURIs: String(cString: $0)) })
        case SQLITE_DONE:
            return .some(nil)
        default:
            return nil
        }
    }

    static func workspaceName(fromURIs raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var candidates: [String] = []
        if let data = trimmed.data(using: .utf8),
           let array = (try? JSONSerialization.jsonObject(with: data)) as? [String] {
            candidates = array
        } else {
            candidates = [trimmed]
        }
        for entry in candidates {
            let value = entry.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty else { continue }
            let path: String
            if value.hasPrefix("file://"), let url = URL(string: value) {
                path = url.path
            } else {
                path = value
            }
            let name = AgentLogParser.projectName(path)
            if !name.isEmpty { return name }
        }
        return nil
    }
}
