// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Darwin
import Foundation
import SQLite3

/// Reads Antigravity's local summary database (`~/.gemini/antigravity/conversation_summaries.db`)
/// read-only for active sessions and recent activity. Only session IDs,
/// timestamps, run status, and workspace folder names leave the database;
/// titles, previews, prompts, and replies are never read.
enum AgentAntigravityReader {
    static let folder = ".gemini/antigravity"
    static let database = "conversation_summaries.db"

    struct Summary: Equatable {
        var live: [AgentLiveSession] = []
        var lastActivity: Date?
    }

    static func databaseURL(home: URL) -> URL {
        home.appending(path: folder, directoryHint: .isDirectory)
            .appending(path: database, directoryHint: .notDirectory)
    }

    /// True when the Antigravity desktop app, `agy` CLI, or local data folder
    /// is present on this Mac.
    static func isInstalled(home: URL, searchPath: String? = ProcessInfo.processInfo.environment["PATH"]) -> Bool {
        if modified(databaseURL(home: home).path) != nil { return true }
        var directory: ObjCBool = false
        let dataFolder = home.appending(path: folder, directoryHint: .isDirectory).path
        if FileManager.default.fileExists(atPath: dataFolder, isDirectory: &directory), directory.boolValue {
            return true
        }
        if NSWorkspace.shared.urlForApplication(withBundleIdentifier: AgentAntigravityServer.appBundleIdentifier) != nil {
            return true
        }
        return AgentAntigravityServer.executable(home: home, searchPath: searchPath) != nil
    }

    /// When `conversation_summaries.db` or its write-ahead log last changed;
    /// nil when no database exists.
    static func modified(_ path: String) -> Date? {
        var info = stat()
        guard stat(path, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else { return nil }
        var wal = stat()
        let walModified = stat(path + "-wal", &wal) == 0 && (wal.st_mode & S_IFMT) == S_IFREG
            ? date(wal.st_mtimespec) : .distantPast
        return max(date(info.st_mtimespec), walModified)
    }

    private static func date(_ time: timespec) -> Date {
        Date(timeIntervalSince1970: TimeInterval(time.tv_sec) + TimeInterval(time.tv_nsec) / 1_000_000_000)
    }

    static func read(at path: String, since horizon: Date = .distantPast, now: Date = Date()) -> Summary {
        var info = stat()
        guard stat(path, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else { return Summary() }

        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK else {
            return Summary()
        }
        sqlite3_busy_timeout(db, 2000)

        guard tableExists(db, "conversation_summaries") else { return Summary() }
        let cols = columns(of: db, table: "conversation_summaries")
        guard cols.contains("conversation_id"), cols.contains("last_modified_time") else { return Summary() }

        let colUserInput = cols.contains("last_user_input_time") ? "last_user_input_time" : "''"
        let colWorkspace = cols.contains("workspace_uris") ? "workspace_uris" : "''"
        let colStatus = cols.contains("status") ? "status" : "''"
        let colNotIdle = cols.contains("not_fully_idle") ? "not_fully_idle" : "0"
        let colKilled = cols.contains("killed") ? "killed" : "0"
        let colParent = cols.contains("parent_conversation_id") ? "parent_conversation_id" : "''"

        let query = """
            SELECT conversation_id, last_modified_time, \(colUserInput),
                   \(colWorkspace), \(colStatus), \(colNotIdle), \(colKilled), \(colParent)
            FROM conversation_summaries
            ORDER BY CASE
                WHEN typeof(last_modified_time) IN ('integer', 'real') THEN
                    (CASE WHEN last_modified_time > 100000000000 THEN last_modified_time / 1000.0 ELSE last_modified_time END) / 86400.0 + 2440587.5
                ELSE coalesce(julianday(last_modified_time), 0)
            END DESC
            LIMIT 256
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &statement, nil) == SQLITE_OK else { return Summary() }
        defer { sqlite3_finalize(statement) }

        var summary = Summary()
        while sqlite3_step(statement) == SQLITE_ROW {
            let id = columnText(statement, 0)
            guard !id.isEmpty,
                  let modified = columnTimestamp(statement, 1),
                  modified >= horizon else { continue }

            if summary.lastActivity.map({ modified > $0 }) ?? true {
                summary.lastActivity = modified
            }

            let parentID = columnText(statement, 7)
            let killed = sqlite3_column_int(statement, 6) != 0
            let notFullyIdle = sqlite3_column_int(statement, 5) != 0
            let status = columnText(statement, 4)
            let isRunning = status == "CASCADE_RUN_STATUS_RUNNING" || notFullyIdle

            guard parentID.isEmpty, !killed, isRunning,
                  now.timeIntervalSince(modified) < NotchAgentSupport.idleTurn else { continue }

            let started = columnTimestamp(statement, 2) ?? modified
            let project = projectName(from: columnText(statement, 3))
            summary.live.append(AgentLiveSession(id: "antigravity:\(id)",
                                                 provider: .antigravity,
                                                 started: min(started, modified),
                                                 lastActivity: modified,
                                                 model: "",
                                                 project: project,
                                                 tokens: AgentTokens(),
                                                 cost: 0))
        }
        summary.live.sort { $0.lastActivity > $1.lastActivity }
        return summary
    }

    private static func tableExists(_ db: OpaquePointer?, _ name: String) -> Bool {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ? LIMIT 1",
                                 -1, &statement, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_text(statement, 1, name, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        return sqlite3_step(statement) == SQLITE_ROW
    }

    private static func columns(of db: OpaquePointer?, table: String) -> Set<String> {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT name FROM pragma_table_info(?)", -1, &statement, nil) == SQLITE_OK else {
            return []
        }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_text(statement, 1, table, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        var names: Set<String> = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let name = columnText(statement, 0)
            if !name.isEmpty { names.insert(name) }
        }
        return names
    }

    private static func columnTimestamp(_ statement: OpaquePointer?, _ index: Int32) -> Date? {
        switch sqlite3_column_type(statement, index) {
        case SQLITE_INTEGER, SQLITE_FLOAT:
            let raw = sqlite3_column_double(statement, index)
            guard raw.isFinite, raw > 0 else { return nil }
            return Date(timeIntervalSince1970: raw > 100_000_000_000 ? raw / 1000 : raw)
        case SQLITE_TEXT:
            return parseTimestamp(columnText(statement, index))
        default:
            return nil
        }
    }

    static func parseTimestamp(_ raw: String) -> Date? {
        guard !raw.isEmpty else { return nil }
        var normalized = raw
        if normalized.count >= 19 {
            let spaceIndex = normalized.index(normalized.startIndex, offsetBy: 10)
            if normalized[spaceIndex] == " " {
                normalized.replaceSubrange(spaceIndex...spaceIndex, with: "T")
            }
        }
        if let parsed = AgentTimestamp.parse(normalized) { return parsed }
        // Fallback for naive SQLite datetime strings without timezone suffix.
        if normalized.count >= 19, !normalized.hasSuffix("Z"),
           !normalized.dropFirst(10).contains("+"), !normalized.dropFirst(10).contains("-") {
            return AgentTimestamp.parse(normalized + "Z")
        }
        return nil
    }

    static func projectName(from workspaceURIsJSON: String) -> String {
        guard let data = workspaceURIsJSON.data(using: .utf8),
              let uris = (try? JSONSerialization.jsonObject(with: data)) as? [String],
              let first = uris.first, !first.isEmpty else { return "" }
        if let url = URL(string: first), url.isFileURL {
            return AgentLogParser.projectName(url.path)
        }
        return AgentLogParser.projectName(first)
    }

    private static func columnText(_ statement: OpaquePointer?, _ index: Int32) -> String {
        guard let raw = sqlite3_column_text(statement, index) else { return "" }
        return String(cString: raw)
    }
}
