// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import SQLite3

/// How far reading one T3 Code database has got, beside the last rowid
/// read that `AgentLogCursor.offset` holds.
struct AgentT3CodeProgress {
    /// Turns still running, by provider_turn_id, with the thread they belong to
    /// and a lightweight change fingerprint.
    var open: [String: (threadID: String, status: String, length: Int64, changed: Date)] = [:]
    /// The rows read last, oldest first, to notice truncation or deletion.
    var tail: [(rowid: Int64, id: String)] = []
}

/// Reads T3 Code sessions and turns from its SQLite database
/// (`~/.t3/userdata/statev2.sqlite`). Only envelope metadata (turn status,
/// timestamps, model name, token counts, workspace path, and subagent parent
/// thread) is extracted in SQL; prompts, replies, titles and tool output never
/// leave the database.
enum AgentT3CodeReader {
    /// The SQLite database T3 Code keeps in `~/.t3/userdata`.
    static let database = "statev2.sqlite"

    /// Rows read last, newest last, to notice when the newest were deleted.
    static let tailLength = 64
    /// A running turn that has not changed for this long is no longer active.
    static let abandoned: TimeInterval = 86_400

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    /// When the database or its write-ahead log last changed; nil when there
    /// is no database.
    static func modified(_ path: String) -> Date? {
        var info = stat()
        guard stat(path, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else { return nil }
        var wal = stat()
        let walModified = stat(path + "-wal", &wal) == 0 ? date(wal.st_mtimespec) : .distantPast
        return max(date(info.st_mtimespec), walModified)
    }

    private static func date(_ time: timespec) -> Date {
        Date(timeIntervalSince1970: TimeInterval(time.tv_sec) + TimeInterval(time.tv_nsec) / 1_000_000_000)
    }

    /// Reads turns saved since the last read, or since `horizon` on a first
    /// read, plus any previously running turns whose state changed.
    static func readAppended(_ cursor: AgentLogCursor, since horizon: Date = .distantPast,
                             shouldContinue: () -> Bool = { true }, line: (Data) -> Void) {
        guard shouldContinue() else { return }
        var info = stat()
        guard stat(cursor.path, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else { return }
        let identity = UInt64(info.st_ino)

        if identity != cursor.identity {
            let replaced = cursor.identity != 0
            cursor.identity = identity
            restart(cursor, announce: replaced, line: line)
        }
        cursor.modified = modified(cursor.path) ?? date(info.st_mtimespec)

        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(cursor.path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK else {
            return
        }
        sqlite3_busy_timeout(db, 2000)

        guard exists(db, "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'orchestration_v2_projection_provider_turns'") else {
            return
        }

        if !resumes(db, cursor) {
            restart(cursor, announce: true, line: line)
        }

        let horizonISO = iso8601(horizon)
        if cursor.offset == 0 {
            cursor.offset = UInt64(firstRow(db, since: horizonISO))
        }

        let hasAttempts = exists(db, "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'orchestration_v2_projection_run_attempts'")
        let hasRuns = hasAttempts && exists(db, "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'orchestration_v2_projection_runs'")
        let hasThreads = exists(db, "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'orchestration_v2_projection_threads'")
        let hasProjects = hasThreads && exists(db, "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'projection_projects'")

        let runModelExpr = hasRuns
            ? "CASE WHEN json_valid(r.payload_json) THEN json_extract(r.payload_json, '$.modelSelection.model') END"
            : "NULL"
        let parentThreadExpr = hasThreads
            ? """
            CASE WHEN json_valid(t.payload_json)
                AND json_extract(t.payload_json, '$.lineage.relationshipToParent') = 'subagent'
            THEN json_extract(t.payload_json, '$.lineage.parentThreadId') END
            """
            : "NULL"
        let worktreeExpr = hasThreads
            ? "CASE WHEN json_valid(t.payload_json) THEN json_extract(t.payload_json, '$.worktreePath') END"
            : "NULL"
        let directoryExpr = hasProjects
            ? "COALESCE(\(worktreeExpr), p.workspace_root)"
            : worktreeExpr

        var joins = ""
        if hasRuns {
            joins += "\nLEFT JOIN orchestration_v2_projection_run_attempts ra ON pt.run_attempt_id = ra.attempt_id"
            joins += "\nLEFT JOIN orchestration_v2_projection_runs r ON ra.run_id = r.run_id"
        }
        if hasThreads {
            joins += "\nLEFT JOIN orchestration_v2_projection_threads t ON pt.thread_id = t.thread_id"
        }
        if hasProjects {
            joins += "\nLEFT JOIN projection_projects p ON t.project_id = p.project_id"
        }

        let select = """
        SELECT pt.rowid, pt.provider_turn_id, pt.thread_id, pt.status, pt.started_at, pt.completed_at,
            length(pt.payload_json),
            CASE WHEN json_valid(pt.payload_json) THEN json_extract(pt.payload_json, '$.model') END,
            \(runModelExpr),
            CASE WHEN json_valid(pt.payload_json) THEN json_extract(pt.payload_json, '$.turnTokenUsage.models[0]') END,
            CASE WHEN json_valid(pt.payload_json) THEN json_extract(pt.payload_json, '$.turnTokenUsage.inputTokens') END,
            CASE WHEN json_valid(pt.payload_json) THEN json_extract(pt.payload_json, '$.turnTokenUsage.cachedInputTokens') END,
            CASE WHEN json_valid(pt.payload_json) THEN json_extract(pt.payload_json, '$.turnTokenUsage.cacheCreationTokens') END,
            CASE WHEN json_valid(pt.payload_json) THEN json_extract(pt.payload_json, '$.turnTokenUsage.outputTokens') END,
            CASE WHEN json_valid(pt.payload_json) THEN json_extract(pt.payload_json, '$.turnTokenUsage.reasoningTokens') END,
            \(parentThreadExpr),
            \(directoryExpr)
        FROM orchestration_v2_projection_provider_turns pt\(joins)
        """

        let now = Date()

        // Re-check turns that were still running on the previous read.
        let open = Array(cursor.t3Code.open.keys)
        if !open.isEmpty {
            let marks = Array(repeating: "?", count: open.count).joined(separator: ", ")
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, select + " WHERE pt.provider_turn_id IN (\(marks)) ORDER BY pt.rowid", -1, &stmt, nil) == SQLITE_OK
            else { return }
            defer { sqlite3_finalize(stmt) }
            for (index, id) in open.enumerated() {
                sqlite3_bind_text(stmt, Int32(index + 1), id, -1, transient)
            }
            var found = Set<String>()
            while shouldContinue() && sqlite3_step(stmt) == SQLITE_ROW {
                guard let id = text(stmt, 1), let known = cursor.t3Code.open[id] else { continue }
                found.insert(id)
                let status = text(stmt, 3) ?? ""
                let length = sqlite3_column_int64(stmt, 6)
                if status == known.status && length == known.length {
                    if now.timeIntervalSince(known.changed) > abandoned {
                        cursor.t3Code.open[id] = nil
                    }
                    continue
                }
                handOver(stmt, cursor: cursor, now: now, line: line)
            }
            guard shouldContinue() else { return }
            for id in open where !found.contains(id) {
                if let removed = cursor.t3Code.open.removeValue(forKey: id) {
                    emitSyntheticEnd(id: id, threadID: removed.threadID, line: line)
                }
            }
        }

        // Read newly inserted turns since the last rowid.
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, select + " WHERE pt.rowid > ? ORDER BY pt.rowid", -1, &stmt, nil) == SQLITE_OK
        else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, Int64(cursor.offset))
        while shouldContinue() && sqlite3_step(stmt) == SQLITE_ROW {
            let rowid = sqlite3_column_int64(stmt, 0)
            cursor.offset = UInt64(max(0, rowid))
            if let id = text(stmt, 1) {
                cursor.t3Code.tail.append((rowid, id))
                if cursor.t3Code.tail.count > tailLength { cursor.t3Code.tail.removeFirst() }
            }
            handOver(stmt, cursor: cursor, now: now, line: line)
        }
    }

    private static func handOver(_ stmt: OpaquePointer?, cursor: AgentLogCursor, now: Date, line: (Data) -> Void) {
        guard let id = text(stmt, 1), let threadID = text(stmt, 2), !threadID.isEmpty else { return }
        let status = text(stmt, 3) ?? ""
        let startedAt = text(stmt, 4)
        let completedAt = text(stmt, 5)
        let length = sqlite3_column_int64(stmt, 6)

        if isActive(status: status, completedAt: completedAt) {
            cursor.t3Code.open[id] = (threadID: threadID, status: status, length: length, changed: now)
        } else {
            cursor.t3Code.open[id] = nil
        }

        var json: [String: Any] = [
            "type": "turn",
            "id": id,
            "session_id": threadID,
            "status": status
        ]
        if let startedAt, !startedAt.isEmpty { json["started_at"] = startedAt }
        if let completedAt, !completedAt.isEmpty { json["completed_at"] = completedAt }

        let model = nonEmpty(text(stmt, 7)) ?? nonEmpty(text(stmt, 8)) ?? nonEmpty(text(stmt, 9))
        if let model { json["model"] = model }

        if let input = int64(stmt, 10) { json["input_tokens"] = input }
        if let cached = int64(stmt, 11) { json["cached_input_tokens"] = cached }
        if let cacheWrite = int64(stmt, 12) { json["cache_creation_tokens"] = cacheWrite }
        if let output = int64(stmt, 13) { json["output_tokens"] = output }
        if let reasoning = int64(stmt, 14) { json["reasoning_tokens"] = reasoning }

        if let parent = nonEmpty(text(stmt, 15)) { json["parent_session_id"] = parent }
        if let directory = nonEmpty(text(stmt, 16)) { json["directory"] = directory }

        guard let data = try? JSONSerialization.data(withJSONObject: json) else { return }
        line(data)
    }

    private static func emitSyntheticEnd(id: String, threadID: String, line: (Data) -> Void) {
        let json: [String: Any] = [
            "type": "turn",
            "id": id,
            "session_id": threadID,
            "status": "interrupted"
        ]
        if let data = try? JSONSerialization.data(withJSONObject: json) {
            line(data)
        }
    }

    private static func isActive(status: String, completedAt: String?) -> Bool {
        switch status.lowercased() {
        case "running", "starting", "preparing", "queued", "waiting":
            return true
        case "completed", "failed", "interrupted", "cancelled", "canceled", "aborted", "rolled_back", "error":
            return false
        default:
            return completedAt == nil || completedAt?.isEmpty == true
        }
    }

    private static func restart(_ cursor: AgentLogCursor, announce: Bool, line: (Data) -> Void) {
        cursor.offset = 0
        cursor.t3Code = AgentT3CodeProgress()
        cursor.state = AgentLogState()
        if announce, let data = try? JSONSerialization.data(withJSONObject: ["type": "reset"]) {
            line(data)
        }
    }

    private static func resumes(_ db: OpaquePointer?, _ cursor: AgentLogCursor) -> Bool {
        guard cursor.offset > 0, !cursor.t3Code.tail.isEmpty else { return true }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT provider_turn_id FROM orchestration_v2_projection_provider_turns WHERE rowid = ?", -1, &stmt, nil) == SQLITE_OK
        else { return true }
        defer { sqlite3_finalize(stmt) }
        for (rowid, id) in cursor.t3Code.tail.reversed() {
            sqlite3_reset(stmt)
            sqlite3_bind_int64(stmt, 1, rowid)
            if sqlite3_step(stmt) == SQLITE_ROW, text(stmt, 0) == id {
                return true
            }
        }
        return false
    }

    private static func firstRow(_ db: OpaquePointer?, since horizonISO: String) -> Int64 {
        guard !horizonISO.isEmpty else { return 0 }
        var stmt: OpaquePointer?
        let sql = """
        SELECT COALESCE(
            (SELECT MIN(rowid) - 1 FROM orchestration_v2_projection_provider_turns
             WHERE COALESCE(started_at, completed_at) >= ? OR status IN ('running', 'starting', 'preparing', 'queued', 'waiting')),
            (SELECT COALESCE(MAX(rowid), 0) FROM orchestration_v2_projection_provider_turns)
        )
        """
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return 0 }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, horizonISO, -1, transient)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
        return max(0, sqlite3_column_int64(stmt, 0))
    }

    private static func exists(_ db: OpaquePointer?, _ sql: String) -> Bool {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(stmt) }
        return sqlite3_step(stmt) == SQLITE_ROW
    }

    private static func text(_ stmt: OpaquePointer?, _ col: Int32) -> String? {
        guard sqlite3_column_type(stmt, col) != SQLITE_NULL, let ptr = sqlite3_column_text(stmt, col) else { return nil }
        return String(cString: ptr)
    }

    private static func int64(_ stmt: OpaquePointer?, _ col: Int32) -> Int64? {
        guard sqlite3_column_type(stmt, col) != SQLITE_NULL else { return nil }
        return sqlite3_column_int64(stmt, col)
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        return value
    }

    private static func iso8601(_ date: Date) -> String {
        guard date > .distantPast else { return "" }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}
