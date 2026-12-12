// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import SQLite3

/// OpenCode Go's allowances: the answer its server gives, the schedule it is
/// asked on, and the sign-in read from OpenCode's own database.
enum AgentOpenCodeServerTests {
    static func run(_ suite: TestSuite) {
        parsing(suite)
        schedule(suite)
        signIn(suite)
    }

    // MARK: Answers

    private static func parsing(_ suite: TestSuite) {
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let payload: [String: Any] = ["usage": [
            "rolling": ["status": "ok", "percent": 42.5, "resetsAt": "2026-10-15T10:39:59.973389+00:00"],
            "weekly": ["percent": 9, "resetsAt": "2026-10-17T22:59:59Z"],
            "monthly": ["percent": 101],
        ]]
        let limits = AgentOpenCodeServer.limits(payload, observed: now)
        suite.expect(limits?.provider == .opencode && limits?.source == .opencodeAccount
                        && limits?.observedAt == now,
                     "OpenCode Go's answer names its own account source")
        suite.expect(limits?.windows.map(\.id) == ["rolling", "weekly", "monthly"]
                        && limits?.windows.map(\.kind) == [.session, .weekly, .other]
                        && limits?.windows.map(\.minutes) == [300, 10_080, 44_640]
                        && limits?.windows.map(\.usedPercent) == [42.5, 9, 100]
                        && limits?.windows.first?.resetsAt == AgentLogParser.timestamp("2026-10-15T10:39:59.973389Z"),
                     "OpenCode Go's rolling, weekly and monthly percentages become limit windows")

        let clamped = AgentOpenCodeServer.limits(["usage": ["rolling": ["percent": -4]]], observed: now)
        suite.expect(clamped?.windows.first?.usedPercent == 0,
                     "a percentage outside the range is kept inside it")

        for used: Any in [true, "42", NSNull(), Double.nan] {
            suite.expect(AgentOpenCodeServer.limits(["usage": ["rolling": ["percent": used]]], observed: now) == nil,
                         "a percentage that is not a finite number is not a limit")
        }
        suite.expect(AgentOpenCodeServer.limits(["usage": [:]], observed: now) == nil
                        && AgentOpenCodeServer.limits([:], observed: now) == nil,
                     "an answer without allowances invents none")
    }

    private static func schedule(_ suite: TestSuite) {
        suite.expect(AgentOpenCodeServer.interval(after: nil, pageVisible: true) == 60
                        && AgentOpenCodeServer.interval(after: nil, pageVisible: false) == 5 * 60,
                     "a reading is asked again in a minute on the page and every five otherwise")
        let waits = (1...5).map {
            AgentOpenCodeServer.interval(after: .unreachable, repeated: $0, pageVisible: false)
        }
        suite.expect(waits == [300, 600, 1_200, 1_800, 1_800],
                     "a server that never answers is asked less and less often, down to every half hour")
        suite.expect(AgentOpenCodeServer.interval(after: .expired, pageVisible: false) == 30 * 60
                        && AgentOpenCodeServer.interval(after: .missing, pageVisible: false) == 30 * 60
                        && AgentOpenCodeServer.interval(after: .badResponse, pageVisible: false) == 30 * 60,
                     "a sign-in or answer only the person can fix waits half an hour")
    }

    // MARK: Sign-in

    private static func signIn(_ suite: TestSuite) {
        let missing = home()
        defer { try? FileManager.default.removeItem(at: missing) }
        suite.expect(failure(AgentOpenCodeServer.accessToken(home: missing)) == .missing,
                     "a Mac without OpenCode's database has no sign-in to send")

        let empty = home()
        defer { try? FileManager.default.removeItem(at: empty) }
        guard createDatabase(at: database(empty), token: nil) else {
            suite.expect(false, "the OpenCode database fixture could be created")
            return
        }
        suite.expect(failure(AgentOpenCodeServer.accessToken(home: empty)) == .expired,
                     "a database without an active OpenCode sign-in is signed out")

        let signedIn = home()
        defer { try? FileManager.default.removeItem(at: signedIn) }
        guard createDatabase(at: database(signedIn), token: "test-token") else {
            suite.expect(false, "the OpenCode database fixture could be created")
            return
        }
        suite.expect((try? AgentOpenCodeServer.accessToken(home: signedIn).get()) == "test-token",
                     "the active OpenCode sign-in is read from its own database")

        // A writer holds the database while a check runs. That is a database
        // that cannot answer yet, not a sign-in the person removed.
        var lock: OpaquePointer?
        guard sqlite3_open(database(signedIn).path, &lock) == SQLITE_OK, let lock else {
            suite.expect(false, "the OpenCode database fixture could be locked")
            return
        }
        defer {
            sqlite3_exec(lock, "ROLLBACK", nil, nil, nil)
            sqlite3_close(lock)
        }
        guard sqlite3_exec(lock, "BEGIN EXCLUSIVE", nil, nil, nil) == SQLITE_OK else {
            suite.expect(false, "the OpenCode database fixture could be locked")
            return
        }
        suite.expect(failure(AgentOpenCodeServer.accessToken(home: signedIn, busyTimeout: 0)) == .unreachable,
                     "a busy OpenCode database keeps the last reading instead of signing out")
        sqlite3_exec(lock, "ROLLBACK", nil, nil, nil)
        suite.expect((try? AgentOpenCodeServer.accessToken(home: signedIn).get()) == "test-token",
                     "the same sign-in reads once the database is free")
    }

    private static func home() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "vorssaint-opencode-\(UUID())")
    }

    private static func database(_ home: URL) -> URL {
        home.appending(path: ".local/share/opencode/opencode.db")
    }

    private static func createDatabase(at url: URL, token: String?) -> Bool {
        guard (try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                        withIntermediateDirectories: true)) != nil else { return false }
        var db: OpaquePointer?
        guard sqlite3_open(url.path, &db) == SQLITE_OK, let db else { return false }
        defer { sqlite3_close(db) }
        guard sqlite3_exec(db, "CREATE TABLE credential (integration_id TEXT, active INTEGER, value TEXT)",
                           nil, nil, nil) == SQLITE_OK else { return false }
        guard let token else { return true }
        let value = #"{"access":"\#(token)"}"#
        return sqlite3_exec(db, "INSERT INTO credential (integration_id, active, value) VALUES ('opencode', 1, '\(value)')",
                            nil, nil, nil) == SQLITE_OK
    }

    private static func failure(_ result: Result<String, AgentOpenCodeServer.Failure>)
        -> AgentOpenCodeServer.Failure? {
        if case .failure(let failure) = result { return failure }
        return nil
    }
}
