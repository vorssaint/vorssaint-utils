// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import SQLite3

struct OpenCodeDesktopSessionMetadata: Equatable {
    let title: String
    let turn: OpenCodeDesktopTurn?
    var isSubagent = false
}

struct OpenCodeDesktopTurn: Equatable {
    let messageID: String // The v1 user message or v2 execution start, stable across assistant steps.
    let started: Date
    let completed: Date?
    var interrupted = false
}

/// The caller supplies the ID of an open OpenCode Desktop page.
/// Never enumerate the project database to infer which conversations are open.
enum OpenCodeDesktopTurnReader {
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    static var defaultDatabase: URL? {
        databaseURL(environment: ProcessInfo.processInfo.environment, home: FileManager.default.homeDirectoryForCurrentUser)
    }

    static func databaseURL(environment: [String: String], home: URL) -> URL? {
        let data = environment["XDG_DATA_HOME"]
            .flatMap { $0.hasPrefix("/") ? URL(fileURLWithPath: $0, isDirectory: true) : nil }
            ?? home.appendingPathComponent(".local/share")
        let name = environment["OPENCODE_DB"] ?? "opencode.db"
        guard !name.isEmpty, name != ":memory:" else { return nil }
        return name.hasPrefix("/") ? URL(fileURLWithPath: name) : data.appendingPathComponent("opencode").appendingPathComponent(name)
    }

    static func snapshot(sessionID: String, database: URL? = defaultDatabase) -> OpenCodeDesktopSessionMetadata? {
        guard let database, OpenCodeDesktopJump.validID(sessionID) else { return nil }
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(database.path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK else { return nil }
        sqlite3_busy_timeout(db, 25)
        sqlite3_limit(db, SQLITE_LIMIT_LENGTH, 2 * 1024 * 1024)
        guard sqlite3_exec(db, "BEGIN", nil, nil, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_exec(db, "ROLLBACK", nil, nil, nil) }
        guard let v2Parent = subagentColumn(db, table: "session_v2") else { return nil }
        let v2 = """
            SELECT CASE WHEN length(CAST(title AS BLOB)) <= 256 THEN title ELSE '' END,
                revert IS NOT NULL, time_busy, time_idle, idle_outcome, \(v2Parent)
            FROM session_v2 WHERE id = ?
            """
        if let session = prepare(db, v2, id: sessionID) {
            defer { sqlite3_finalize(session) }
            guard sqlite3_step(session) == SQLITE_ROW else { return nil }
            let title = text(session, 0) ?? ""
            return .init(title: title, turn: executionV2(session), isSubagent: sqlite3_column_int(session, 5) != 0)
        }
        // OpenCode 2 may retain old v1 tables. Never report those archived rows.
        guard let parent = subagentColumn(db, table: "session") else { return nil }
        let query = """
            SELECT CASE WHEN length(CAST(title AS BLOB)) <= 256 THEN title ELSE '' END, revert IS NOT NULL, \(parent)
            FROM session WHERE id = ? AND NOT EXISTS (SELECT 1 FROM sqlite_schema WHERE name = 'session_v2')
            """
        guard let session = prepare(db, query, id: sessionID) else { return nil }
        defer { sqlite3_finalize(session) }
        guard sqlite3_step(session) == SQLITE_ROW else { return nil }
        let title = text(session, 0) ?? ""
        let isSubagent = sqlite3_column_int(session, 2) != 0
        func metadata(_ turn: OpenCodeDesktopTurn? = nil) -> OpenCodeDesktopSessionMetadata {
            .init(title: title, turn: turn, isSubagent: isSubagent)
        }
        guard sqlite3_column_int(session, 1) == 0 else { return metadata() }
        // The compound index orders only this session's messages. A long tool
        // loop beyond this window stays unclassified until a hook confirms it.
        let rows = """
            SELECT id, json_extract(data, '$.role'), coalesce(json_extract(data, '$.time.created'), time_created),
                json_extract(data, '$.parentID'),
                json_extract(data, '$.time.completed'), json_extract(data, '$.finish'),
                json_type(data, '$.error') IS NOT NULL AND json_type(data, '$.error') != 'null',
                json_extract(data, '$.summary'), time_updated
            FROM message INDEXED BY message_session_time_created_id_idx
            WHERE session_id = ? ORDER BY time_created DESC, id DESC LIMIT 128
            """
        guard let messages = prepare(db, rows, id: sessionID) else { return metadata() }
        defer { sqlite3_finalize(messages) }
        var reply: (id: String, parent: String, end: Date?, finish: String?, error: Bool, summary: Bool)?
        while true {
            switch sqlite3_step(messages) {
            case SQLITE_DONE: return metadata()
            case SQLITE_ROW: break
            default: return nil
            }
            guard let id = text(messages, 0), validMessageID(id) else { return metadata() }
            switch text(messages, 1) {
            case "assistant":
                if reply == nil {
                    let failed = sqlite3_column_int(messages, 6) != 0
                    reply = (id, text(messages, 3) ?? "", date(messages, 4) ?? (failed ? date(messages, 8) : nil),
                             text(messages, 5), failed, sqlite3_column_int(messages, 7) != 0)
                }
            case "user":
                guard let start = date(messages, 2) else { return metadata() }
                let working = metadata(.init(messageID: id, started: start, completed: nil))
                guard let reply, reply.parent == id, let end = reply.end, end >= start else { return working }
                if reply.error || ["error", "content-filter"].contains(reply.finish ?? "") {
                    return metadata(.init(messageID: id, started: start, completed: end, interrupted: true))
                }
                // V1 may store a completed assistant step with finish="stop"
                // before executing its tool. Generated compaction summaries are
                // also followed by further work. Neither is a final answer.
                guard !reply.summary, ["stop", "length"].contains(reply.finish ?? "") else { return working }
                guard let terminal = hasNoLocalTools(db, message: reply.id) else { return nil }
                guard terminal else { return working }
                return metadata(.init(messageID: id, started: start, completed: end))
            default: return metadata()
            }
        }
    }

    /// Old schemas omit parent_id. A fork alone is not a delegated session.
    private static func subagentColumn(_ db: OpaquePointer?, table: String) -> String? {
        guard let columns = prepare(db, "SELECT 1 FROM pragma_table_info(?) WHERE name = 'parent_id'", id: table) else { return nil }
        defer { sqlite3_finalize(columns) }
        switch sqlite3_step(columns) {
        case SQLITE_ROW: return "typeof(parent_id) = 'text' AND parent_id != '' AND parent_id != id"
        case SQLITE_DONE: return "0"
        default: return nil
        }
    }

    /// OpenCode 2.5.1's session projector records each execution start in
    /// time_busy. A new start leaves the preceding time_idle and outcome in
    /// place until this execution ends. Its messages, tools and steps can
    /// change throughout without completing the execution.
    private static func executionV2(_ session: OpaquePointer) -> OpenCodeDesktopTurn? {
        guard sqlite3_column_int(session, 1) == 0, let start = date(session, 2) else { return nil }
        let id = "execution:\(sqlite3_column_int64(session, 2))"
        let idle = date(session, 3)
        guard sqlite3_column_type(session, 3) == SQLITE_NULL || idle != nil else { return nil }
        guard let idle, idle >= start else { return .init(messageID: id, started: start, completed: nil) }
        switch text(session, 4) {
        case "succeeded": return .init(messageID: id, started: start, completed: idle)
        case "failed", "interrupted": return .init(messageID: id, started: start, completed: idle, interrupted: true)
        default: return nil
        }
    }

    private static func hasNoLocalTools(_ db: OpaquePointer?, message: String) -> Bool? {
        // Match AgentOpenCodeReader's v1 tool continuation rules. Only the
        // marker is returned by SQLite, never part text, tool input or output.
        let query = """
            SELECT CASE WHEN json_extract(data, '$.type') = 'tool'
                AND coalesce(json_extract(data, '$.metadata.providerExecuted'), 0) = 0
                AND NOT (coalesce(json_extract(data, '$.state.status'), '') = 'error'
                    AND coalesce(json_extract(data, '$.state.metadata.interrupted'), 0) = 1)
                THEN 1 ELSE 0 END
            FROM part INDEXED BY part_message_id_id_idx WHERE message_id = ? LIMIT 65
            """
        guard let parts = prepare(db, query, id: message) else { return nil }
        defer { sqlite3_finalize(parts) }
        for _ in 0..<65 {
            switch sqlite3_step(parts) {
            case SQLITE_DONE: return true
            case SQLITE_ROW: if sqlite3_column_int(parts, 0) != 0 { return false }
            default: return nil
            }
        }
        return false // More parts than inspected. A final step is unproven.
    }

    private static func prepare(_ db: OpaquePointer?, _ query: String, id: String) -> OpaquePointer? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK,
              sqlite3_bind_text(stmt, 1, id, -1, transient) == SQLITE_OK else { sqlite3_finalize(stmt); return nil }
        return stmt
    }
    private static func text(_ stmt: OpaquePointer?, _ column: Int32) -> String? {
        guard sqlite3_column_type(stmt, column) == SQLITE_TEXT, sqlite3_column_bytes(stmt, column) <= 256,
              let value = sqlite3_column_text(stmt, column) else { return nil }
        let bytes = UnsafeBufferPointer(start: value, count: Int(sqlite3_column_bytes(stmt, column)))
        guard !bytes.contains(0) else { return nil }
        return String(bytes: bytes, encoding: .utf8)
    }
    private static func date(_ stmt: OpaquePointer?, _ column: Int32) -> Date? {
        guard sqlite3_column_type(stmt, column) == SQLITE_INTEGER else { return nil }
        let milliseconds = sqlite3_column_int64(stmt, column)
        guard (1...7_258_118_400_000).contains(milliseconds) else { return nil }
        return Date(timeIntervalSince1970: Double(milliseconds) / 1000)
    }
    private static func validMessageID(_ id: String) -> Bool {
        id.hasPrefix("msg_") && id.utf8.count > 4 && id.utf8.dropFirst(4).allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
        }
    }
}
