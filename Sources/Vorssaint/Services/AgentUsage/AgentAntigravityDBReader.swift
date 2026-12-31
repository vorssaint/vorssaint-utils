// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation
import SQLite3

/// Reads Antigravity CLI and desktop conversation metadata from
/// `conversation_summaries.db` (opened read-only) so the Dynamic Island can
/// show the live elapsed strip, Now card, and finished-turn notices. Titles,
/// previews, prompts, replies and full-text search tables are never queried.
enum AgentAntigravityDBReader {
    static let database = "conversation_summaries.db"

    struct Row: Equatable {
        let id: String
        let status: String
        let notFullyIdle: Bool
        let killed: Bool
        let hasWaitingSteps: Bool
        let isSubagent: Bool
        let project: String
        let started: Date?
        let lastModified: Date
    }

    struct SessionState: Equatable {
        var open = false
        var project = ""
    }

    /// When the database or its write-ahead log last changed; nil when absent.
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

    /// Finds Antigravity CLI, desktop app, and ACP provider data folders
    /// (`~/.gemini/antigravity-cli`, `~/.gemini/antigravity`, and T3 Code's
    /// `~/.t3/userdata/providers/antigravity/*/antigravity-acp`).
    static func roots(home: URL) -> [URL] {
        var candidates: [URL] = [
            home.appending(path: ".gemini/antigravity-cli", directoryHint: .isDirectory),
            home.appending(path: ".gemini/antigravity", directoryHint: .isDirectory),
        ]
        let t3Root = home.appending(path: ".t3/userdata/providers/antigravity", directoryHint: .isDirectory)
        if let children = try? FileManager.default.contentsOfDirectory(
            at: t3Root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        ) {
            for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                candidates.append(child.appending(path: "antigravity-acp", directoryHint: .isDirectory))
            }
        }
        return candidates
    }

    /// Reads non-subagent conversation metadata rows changed since `horizon`,
    /// or still marked active/not idle. Returns nil if the database cannot be
    /// opened or lacks the expected table.
    static func readRows(at path: String, since horizon: Date = .distantPast) -> [Row]? {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK else {
            return nil
        }
        sqlite3_busy_timeout(db, 2000)
        guard tableExists(db, name: "conversation_summaries") else { return nil }

        // Select metadata columns only; never query title, preview, raw_summary or FTS tables.
        let sql = """
        SELECT conversation_id, status, not_fully_idle, killed, has_waiting_steps,
               parent_conversation_id, nesting_depth, workspace_uris,
               last_user_input_time, last_modified_time
        FROM conversation_summaries
        WHERE killed = 0
        ORDER BY last_modified_time ASC
        """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(statement) }

        var rows: [Row] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let id = text(statement, column: 0), !id.isEmpty else { continue }
            let status = text(statement, column: 1) ?? ""
            let notFullyIdle = sqlite3_column_int64(statement, 2) != 0
            let killed = sqlite3_column_int64(statement, 3) != 0
            let hasWaiting = sqlite3_column_int64(statement, 4) != 0
            let parentID = text(statement, column: 5) ?? ""
            let depth = sqlite3_column_int64(statement, 6)
            let workspaces = text(statement, column: 7) ?? ""
            let started = text(statement, column: 8).flatMap(parseDate)
            let modified = text(statement, column: 9).flatMap(parseDate) ?? .distantPast
            let isSubagent = depth > 0 || !parentID.isEmpty
            if isSubagent { continue }
            let active = isRunning(status: status, notFullyIdle: notFullyIdle, killed: killed)
            guard active || modified >= horizon else { continue }
            rows.append(Row(id: AgentLogParser.native(id), status: AgentLogParser.native(status),
                            notFullyIdle: notFullyIdle, killed: killed, hasWaitingSteps: hasWaiting,
                            isSubagent: false, project: projectName(from: workspaces),
                            started: started, lastModified: modified))
        }
        return rows
    }

    /// Computes live-turn entries by diffing `rows` against `previous` session states.
    static func events(for rows: [Row], previous: inout [String: SessionState],
                       now: Date = Date()) -> [(session: String, entries: [AgentLogEntry])] {
        var output: [(session: String, entries: [AgentLogEntry])] = []
        var seen = Set<String>()

        for row in rows {
            seen.insert(row.id)
            var state = previous[row.id] ?? SessionState()
            var entries: [AgentLogEntry] = []
            let running = isRunning(status: row.status, notFullyIdle: row.notFullyIdle, killed: row.killed)
            let moment = row.lastModified > .distantPast ? row.lastModified : now

            if running {
                if !state.open {
                    let started = row.started.flatMap { $0.timeIntervalSince1970 > 86_400 ? $0 : nil } ?? moment
                    entries.append(.turnBegan(started))
                }
                entries.append(.turnContext(model: "", project: row.project))
                entries.append(.turnActive(moment))
                state.open = true
                state.project = row.project
            } else if state.open {
                let completed = !row.killed && !isFailed(status: row.status)
                entries.append(.turnEnded(moment, completed: completed, duration: nil))
                state.open = false
                state.project = row.project
            }

            previous[row.id] = state
            if !entries.isEmpty { output.append((row.id, entries)) }
        }

        // Conversations removed from the DB stop showing without a finish notice.
        for (id, state) in previous where !seen.contains(id) {
            if state.open {
                output.append((id, [.turnEnded(now, completed: false, duration: nil)]))
            }
            previous[id] = nil
        }

        return output
    }

    static func isRunning(status: String, notFullyIdle: Bool, killed: Bool) -> Bool {
        guard !killed else { return false }
        let upper = status.uppercased()
        if isTerminal(upper: upper) { return false }
        if upper.contains("RUNNING") || upper.contains("EXECUTING")
            || upper.contains("WORKING") || upper.contains("ACTIVE")
            || upper.contains("IN_PROGRESS") || upper.contains("GENERATING") {
            return true
        }
        return notFullyIdle
    }

    private static func isTerminal(upper: String) -> Bool {
        upper.contains("IDLE") || upper.contains("DONE") || upper.contains("COMPLETE")
            || upper.contains("CANCEL") || upper.contains("FAILED") || upper.contains("ERROR")
            || upper.contains("ABORT")
    }

    private static func isFailed(status: String) -> Bool {
        let upper = status.uppercased()
        return upper.contains("CANCEL") || upper.contains("FAILED") || upper.contains("ERROR") || upper.contains("ABORT")
    }

    /// Parses `workspace_uris` (a JSON array of `file://` URIs, or a bare URI/path)
    /// into just the project folder name.
    static func projectName(from raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let first: String
        if trimmed.hasPrefix("["), let data = trimmed.data(using: .utf8),
           let array = (try? JSONSerialization.jsonObject(with: data)) as? [String],
           let entry = array.first(where: { !$0.isEmpty }) {
            first = entry
        } else {
            first = trimmed
        }
        if first.hasPrefix("file://"), let url = URL(string: first) {
            return AgentLogParser.projectName(url.path)
        }
        return AgentLogParser.projectName(first)
    }

    static func parseDate(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let iso = AgentTimestamp.parse(trimmed) { return iso }
        // Go/SQLite `datetime` columns can omit `T` and trailing `Z`.
        var normalized = trimmed.replacingOccurrences(of: " ", with: "T")
        if !normalized.hasSuffix("Z") && !normalized.contains("+") {
            // Strip trailing timezone offset format like "-08:00" check by checking after index 10.
            let tail = normalized.dropFirst(min(normalized.count, 10))
            if !tail.contains("-") { normalized.append("Z") }
        }
        return AgentTimestamp.parse(normalized)
    }

    private static func tableExists(_ db: OpaquePointer?, name: String) -> Bool {
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(db, "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?", -1, &statement, nil) == SQLITE_OK else {
            return false
        }
        sqlite3_bind_text(statement, 1, name, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        return sqlite3_step(statement) == SQLITE_ROW
    }

    private static func text(_ statement: OpaquePointer?, column: Int32) -> String? {
        guard let raw = sqlite3_column_text(statement, column) else { return nil }
        return String(cString: raw)
    }
}
