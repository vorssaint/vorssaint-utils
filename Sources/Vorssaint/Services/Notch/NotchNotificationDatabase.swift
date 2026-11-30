// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import SQLite3

/// Reads notifications from the database macOS keeps for them, so a message
/// reaches the island even when its banner is switched off, hidden by a Focus
/// or gone before the island looked. Opt-in, read-only, and it needs Full Disk
/// Access. Only mail and chat apps are returned; everything else in the
/// database is never decoded.
enum NotchNotificationDatabase {
    struct Record: Equatable {
        let id: Int64
        let bundleIdentifier: String
        let title: String
        let subtitle: String
        let body: String
        let date: Date
    }

    static var url: URL {
        URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Group Containers/group.com.apple.usernoted/db2/db")
    }

    /// Bundle identifiers of the apps the island follows from the database.
    static func isFollowed(_ bundleIdentifier: String) -> Bool {
        let id = bundleIdentifier.lowercased()
        return id == "com.apple.mail" || id.hasPrefix("net.whatsapp.whatsapp")
            || id.contains("mimestream") || id.contains("gmail")
    }

    /// The newest record number, or nil while the database cannot be read.
    static func latestID(at url: URL = url) -> Int64? {
        withDatabase(at: url) { db in
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, "SELECT COALESCE(MAX(rec_id), 0) FROM record", -1, &statement, nil) == SQLITE_OK
            else { return nil }
            defer { sqlite3_finalize(statement) }
            return sqlite3_step(statement) == SQLITE_ROW ? sqlite3_column_int64(statement, 0) : nil
        }
    }

    /// Followed records after `id`, oldest first, with the last record number
    /// scanned, followed or not. Nil while the database cannot be read.
    static func read(after id: Int64, limit: Int = 50, at url: URL = url) -> (records: [Record], lastID: Int64)? {
        withDatabase(at: url) { db in
            let sql = """
                SELECT r.rec_id, a.identifier, r.data FROM record r
                JOIN app a ON a.app_id = r.app_id
                WHERE r.rec_id > ?1 ORDER BY r.rec_id LIMIT ?2
                """
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
            defer { sqlite3_finalize(statement) }
            sqlite3_bind_int64(statement, 1, id)
            sqlite3_bind_int(statement, 2, Int32(limit))
            var found: [Record] = []
            var last = id
            while sqlite3_step(statement) == SQLITE_ROW {
                let recordID = sqlite3_column_int64(statement, 0)
                last = recordID
                guard let text = sqlite3_column_text(statement, 1) else { continue }
                let identifier = String(cString: text)
                guard isFollowed(identifier), let bytes = sqlite3_column_blob(statement, 2) else { continue }
                let data = Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, 2)))
                if let record = decode(id: recordID, bundleIdentifier: identifier, data: data) { found.append(record) }
            }
            return (found, last)
        }
    }

    static func decode(id: Int64, bundleIdentifier: String, data: Data) -> Record? {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)
                as? [String: Any],
              let request = plist["req"] as? [String: Any] else { return nil }
        let title = clean(request["titl"] as? String), subtitle = clean(request["subt"] as? String)
        let body = clean(request["body"] as? String)
        guard !(title.isEmpty && subtitle.isEmpty && body.isEmpty) else { return nil }
        let seconds = plist["date"] as? Double
        return Record(id: id, bundleIdentifier: bundleIdentifier, title: title, subtitle: subtitle, body: body,
                      date: seconds.map { Date(timeIntervalSinceReferenceDate: $0) } ?? Date())
    }

    /// Chat apps wrap names in direction marks that are not part of the text.
    private static func clean(_ text: String?) -> String {
        let marks: Set<UInt32> = [0x061C, 0x200E, 0x200F, 0x202A, 0x202B, 0x202C, 0x202D, 0x202E,
                                  0x2066, 0x2067, 0x2068, 0x2069]
        let scalars = (text ?? "").unicodeScalars.filter { !marks.contains($0.value) }
        return String(String.UnicodeScalarView(scalars)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func withDatabase<T>(at url: URL, _ body: (OpaquePointer) -> T?) -> T? {
        var db: OpaquePointer?
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
            sqlite3_close(db)
            return nil
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 250)
        return body(db)
    }
}
