// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation
import SQLite3

/// The token counts Antigravity's command line keeps in a conversation's own
/// database, `conversations/<id>.db`, for transcripts that leave them out.
/// A transcript's step index is the step's primary key there. Only the
/// asked step's description is read, for its counters; the columns that hold
/// prompts, replies and tool output never are.
final class AntigravityStepUsage {
    /// The kind of step that is a model's response.
    private static let response = 15
    /// A step's row describes it in a few hundred bytes.
    private static let longest = 65_536

    private let path: String?
    private var database: OpaquePointer?
    private var statement: OpaquePointer?
    private var opened = false

    init(transcript: String) { path = Self.databasePath(for: transcript) }

    deinit {
        sqlite3_finalize(statement)
        sqlite3_close(database)
    }

    static func databasePath(for transcript: String) -> String? {
        let parts = transcript.components(separatedBy: "/")
        guard parts.count > 5, parts.suffix(3) == [".system_generated", "logs", "transcript.jsonl"],
              parts[parts.count - 5] == "brain", !parts[parts.count - 4].isEmpty else { return nil }
        return (parts.dropLast(5) + ["conversations", parts[parts.count - 4] + ".db"]).joined(separator: "/")
    }

    /// nil when the step, or counters this understands, are not there.
    func tokens(step: Int) -> AgentTokens? {
        open()
        guard let statement else { return nil }
        defer { sqlite3_reset(statement) }
        guard sqlite3_bind_int64(statement, 1, Int64(step)) == SQLITE_OK, sqlite3_step(statement) == SQLITE_ROW,
              let bytes = sqlite3_column_blob(statement, 0) else { return nil }
        return Self.tokens(in: Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, 0))))
    }

    /// Opened at the first response without counters, so a transcript that
    /// has them costs nothing more.
    private func open() {
        guard !opened, let path else { return }
        opened = true
        var info = stat()
        guard stat(path, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else { return }
        // Closing the last connection removes the write-ahead log, and SQLite
        // would then have to create one to read. Nothing writes to such a
        // database, so it is read as it stands and no file is left beside it.
        var log = stat()
        let closed = stat(path + "-wal", &log) != 0
        let address = URL(fileURLWithPath: path).absoluteString + (closed ? "?immutable=1" : "")
        guard sqlite3_open_v2(address, &database, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX | SQLITE_OPEN_URI,
                              nil) == SQLITE_OK else { return }
        sqlite3_busy_timeout(database, 1000)
        let query = "SELECT metadata FROM steps WHERE idx = ? AND step_type = \(Self.response) AND length(metadata) <= \(Self.longest)"
        if sqlite3_prepare_v2(database, query, -1, &statement, nil) != SQLITE_OK { statement = nil }
    }

    /// Reads the usage message in a step's description. Its layout is not
    /// documented, so anything unexpected leaves the counts unknown: a
    /// repeated or oversized counter, one this does not know, or an output
    /// that is not the sum of the two parts recorded beside it.
    static func tokens(in description: Data) -> AgentTokens? {
        guard let fields = AntigravityMessage.fields(in: description) else { return nil }
        let usages = fields.filter { $0.number == 9 }
        guard usages.count == 1, case .bytes(let usage) = usages[0].value,
              let counters = AntigravityMessage.fields(in: usage) else { return nil }
        var counts: [Int: Int] = [:]
        for field in counters where [2, 3, 4, 5, 9, 10].contains(field.number) {
            guard case .number(let value) = field.value, value <= 1_000_000_000,
                  counts.updateValue(Int(value), forKey: field.number) == nil else { return nil }
        }
        let output = counts[3] ?? 0
        // Never seen with a value, so what the fourth counts is not known.
        guard counts[4] ?? 0 == 0, (counts[9] ?? 0) + (counts[10] ?? 0) == output else { return nil }
        let tokens = AgentTokens(input: counts[2] ?? 0, cacheRead: counts[5] ?? 0, output: output)
        return tokens.total > 0 ? tokens : nil
    }
}

/// The fields of one protobuf message; nil when it is cut short or malformed.
private enum AntigravityMessage {
    enum Value {
        case number(UInt64)
        case bytes(Data)
        case other
    }

    static func fields(in data: Data) -> [(number: Int, value: Value)]? {
        let bytes = [UInt8](data)
        var at = 0
        func number() -> UInt64? {
            var value: UInt64 = 0
            for shift in stride(from: UInt64(0), to: 70, by: 7) {
                guard at < bytes.count else { return nil }
                let byte = bytes[at]
                at += 1
                // The tenth byte has room for one more bit.
                if shift == 63, byte > 1 { return nil }
                value |= UInt64(byte & 0x7F) << shift
                if byte < 0x80 { return value }
            }
            return nil
        }
        var fields: [(number: Int, value: Value)] = []
        while at < bytes.count {
            guard let key = number(), key >> 3 > 0, key >> 3 < 1 << 29 else { return nil }
            let value: Value
            switch key & 7 {
            case 0:
                guard let read = number() else { return nil }
                value = .number(read)
            case 2:
                guard let length = number(), length <= UInt64(bytes.count - at) else { return nil }
                value = .bytes(Data(bytes[at..<(at + Int(length))]))
                at += Int(length)
            case 1, 5:
                let length = key & 7 == 1 ? 8 : 4
                guard length <= bytes.count - at else { return nil }
                value = .other
                at += length
            default:
                return nil
            }
            fields.append((Int(key >> 3), value))
        }
        return fields
    }
}
