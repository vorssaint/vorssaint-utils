// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import SQLite3

enum AntigravityAgentTests {
    static func run(_ suite: TestSuite) {
        let root = AgentLogRoot.canonical(URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true))
            .appending(path: "vorssaint-antigravity-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }

        do {
            let brain = root.appending(path: ".gemini/antigravity/brain", directoryHint: .isDirectory)
            let sessionDir = brain.appending(path: "conv-123", directoryHint: .isDirectory)
            let logsDir = sessionDir.appending(path: ".system_generated/logs", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: logsDir, withIntermediateDirectories: true)

            let transcript = logsDir.appending(path: "transcript.jsonl")
            let fullTranscript = logsDir.appending(path: "transcript_full.jsonl")
            let scratch = sessionDir.appending(path: "scratch/temp.jsonl")
            try FileManager.default.createDirectory(at: scratch.deletingLastPathComponent(), withIntermediateDirectories: true)

            try Data("{\"step_index\":0,\"type\":\"USER_INPUT\",\"status\":\"DONE\",\"created_at\":\"2026-11-19T12:00:00Z\"}\n".utf8)
                .write(to: transcript)
            try Data("{}".utf8).write(to: fullTranscript)
            try Data("{}".utf8).write(to: scratch)

            let dbURL = root.appending(path: ".gemini/antigravity/conversation_summaries.db")
            try createDatabase(at: dbURL, conversationID: "conv-123", workspaceURI: "file:///Users/demo/work/vorssaint-utils")

            let roots = AgentLogRoot.all(home: root).filter { $0.provider == .antigravity }
            suite.expect(roots.count == 1 && roots[0].exists, "Antigravity log root resolves under .gemini/antigravity/brain")

            let agRoot = roots[0]
            suite.expect(agRoot.accepts(transcript.path), "accepts compact transcript.jsonl")
            suite.expect(!agRoot.accepts(fullTranscript.path), "rejects transcript_full.jsonl")
            suite.expect(!agRoot.accepts(scratch.path), "rejects scratch files")
            suite.expect(!AgentLogReader.isLog(fullTranscript.path), "isLog skips transcript_full.jsonl")

            let discovered = AgentLogReader.discover(roots, since: .distantPast)
            suite.expect(discovered.count == 1 && discovered[0].path == transcript.path && discovered[0].provider == .antigravity,
                         "discover locates only transcript.jsonl for Antigravity")

            let cursor = AgentLogCursor(path: transcript.path, provider: .antigravity)
            suite.expect(cursor.state.session == "conv-123" && cursor.state.project == "vorssaint-utils",
                         "cursor resolves Antigravity session ID and project from read-only SQLite database")

            var state = cursor.state
            let now = Date(timeIntervalSince1970: 1_790_000_000)
            let store = AgentUsageStore()
            let u1 = Data(#"{"step_index":0,"type":"USER_INPUT","status":"DONE","created_at":"2026-09-21T16:00:00Z","content":"ignored"}"#.utf8)
            let r1 = Data(#"{"step_index":1,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-09-21T16:00:05Z","model":"gemini-4-neon-medium","input_tokens":1200,"cache_read_tokens":300,"output_tokens":80,"tool_calls":[{"name":"bash"}]}"#.utf8)
            let r2 = Data(#"{"step_index":2,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-09-21T16:00:10Z","model":"gemini-4-neon-medium","input_tokens":400,"cache_read_tokens":500,"output_tokens":60}"#.utf8)
            var entries: [AgentLogEntry] = []
            entries += AntigravityReader().parse(u1, state: &state, now: now)
            entries += AntigravityReader().parse(r1, state: &state, now: now)
            entries += AntigravityReader().parse(r2, state: &state, now: now)

            store.apply(entries, file: transcript.path, provider: .antigravity, tracksTurns: true, modified: now, now: now)
            let summary = store.snapshot(plans: [:], providers: [.antigravity], now: now)
            let total = store.records.reduce(0) { $0 + $1.tokens.total }
            suite.expect(store.records.count == 2 && total == 1200 + 300 + 80 + 400 + 500 + 60,
                         "Antigravity aggregates input, cache_read, and output tokens across planner steps")
            suite.expect(store.turns.isEmpty && !state.turnOpen && summary.seen.contains(.antigravity)
                            && store.records.contains { $0.project == "vorssaint-utils" },
                         "finished Antigravity session retains project attribution and closes live turn")

            runUndatedAndStepIndexTests(suite, transcriptPath: transcript.path)
            try runSQLiteErrorHandlingTests(suite, root: root)
        } catch {
            suite.expect(false, "Antigravity fixture failed: \(error)")
        }
    }

    private static func runUndatedAndStepIndexTests(_ suite: TestSuite, transcriptPath: String) {
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        var state = AgentLogState()
        state.session = "conv-edge"
        state.project = "demo"
        let reader = AntigravityReader()

        let undatedLines = [
            #"{"step_index":0,"type":"USER_INPUT","status":"DONE"}"#,
            #"{"step_index":1,"type":"PLANNER_RESPONSE","status":"RUNNING","model":"gemini-4-neon-medium","input_tokens":500,"output_tokens":20,"tool_calls":[{"name":"bash"}]}"#,
            #"{"step_index":2,"type":"CHECKPOINT","created_at":"not-a-date","input_tokens":300,"output_tokens":10}"#,
            #"{"step_index":3,"type":"ERROR_MESSAGE","status":"ERROR"}"#,
            #"{"step_index":4,"type":"GENERIC","created_at":0}"#
        ]
        var undatedEntries: [AgentLogEntry] = []
        for raw in undatedLines {
            undatedEntries += reader.parse(Data(raw.utf8), state: &state, now: now)
        }
        suite.expect(undatedEntries.isEmpty && !state.turnOpen,
                     "undated or unparseable Antigravity events emit no usage and do not open live turns")

        let datedPrompt = Data(#"{"type":"USER_INPUT","status":"DONE","created_at":"2026-09-21T16:00:00Z"}"#.utf8)
        let stepZero = Data(#"{"step_index":0,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-09-21T16:00:05Z","model":"gemini-4-neon-medium","input_tokens":100,"output_tokens":10,"tool_calls":[{"name":"bash"}]}"#.utf8)
        let unindexedA = Data(#"{"type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-09-21T16:00:05Z","model":"gemini-4-neon-medium","input_tokens":200,"output_tokens":20,"tool_calls":[{"name":"bash"}]}"#.utf8)
        let nonNumericB = Data(#"{"step_index":"bad","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-09-21T16:00:05Z","model":"gemini-4-neon-medium","input_tokens":300,"output_tokens":30}"#.utf8)
        let negativeCP = Data(#"{"step_index":-1,"type":"CHECKPOINT","created_at":"2026-09-21T16:00:10Z","input_tokens":400,"output_tokens":40}"#.utf8)
        let indexedZeroCP = Data(#"{"step_index":0,"type":"CHECKPOINT","created_at":"2026-09-21T16:00:10Z","input_tokens":50,"output_tokens":5}"#.utf8)

        let store = AgentUsageStore()
        var parseState = AgentLogState()
        parseState.session = "conv-idx"
        var batch: [AgentLogEntry] = []
        for raw in [datedPrompt, stepZero, unindexedA, nonNumericB, negativeCP, indexedZeroCP] {
            batch += reader.parse(raw, state: &parseState, now: now)
        }
        store.apply(batch, file: transcriptPath, provider: .antigravity, tracksTurns: true, modified: now, now: now)
        let expectedTokens = 110 + 220 + 330 + 440 + 55
        suite.expect(store.records.count == 5
                        && store.records.reduce(0) { $0 + $1.tokens.total } == expectedTokens
                        && store.records.reduce(0) { $0 + $1.requests } == 3,
                     "real step 0 and multiple unindexed or nonnumeric Antigravity records all keep distinct keys and sum")

        var replayState = AgentLogState()
        replayState.session = "conv-idx"
        var replayBatch: [AgentLogEntry] = []
        for raw in [datedPrompt, stepZero, unindexedA, nonNumericB, negativeCP, indexedZeroCP] {
            replayBatch += reader.parse(raw, state: &replayState, now: now)
        }
        store.apply(replayBatch, file: transcriptPath, provider: .antigravity, tracksTurns: true, modified: now, now: now)
        suite.expect(store.records.count == 5 && store.records.reduce(0) { $0 + $1.tokens.total } == expectedTokens,
                     "replaying unindexed Antigravity transcript lines stays idempotent")

        let savedCursor = AgentLogCursor.Saved(path: transcriptPath, provider: .antigravity, offset: 512,
                                               identity: 1, discarding: false, modified: now,
                                               state: parseState, fingerprint: 1, cursorSample: nil)
        let contents = AgentUsageArchive.Contents(providers: [.antigravity], store: store.saved, cursors: [savedCursor])
        let decoded = AgentUsageArchive.decode(AgentUsageArchive.encode(contents, build: "1.0-1"), build: "1.0-1")
        if var restoredState = decoded?.cursors.first?.state {
            let unindexedC = Data(#"{"type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-09-21T16:00:05Z","model":"gemini-4-neon-medium","input_tokens":70,"output_tokens":7}"#.utf8)
            let restoredStore = AgentUsageStore(saved: decoded!.store)
            restoredStore.apply(reader.parse(unindexedC, state: &restoredState, now: now),
                                file: transcriptPath, provider: .antigravity, tracksTurns: true, modified: now, now: now)
            suite.expect(restoredStore.records.count == 6
                            && restoredStore.records.reduce(0) { $0 + $1.tokens.total } == expectedTokens + 77,
                         "restoring Antigravity archive state keeps unindexed fallback keys distinct")
        } else {
            suite.expect(false, "Antigravity archive round-trip preserves fallback step state")
        }

        // Extreme numeric created_at values outside Int64 millisecond range must not trap.
        let extremeRows = [
            #"{"type":"PLANNER_RESPONSE","status":"DONE","created_at":1e20,"model":"gemini-4-neon-medium","input_tokens":11,"output_tokens":1}"#,
            #"{"type":"PLANNER_RESPONSE","status":"DONE","created_at":1e30,"model":"gemini-4-neon-medium","input_tokens":22,"output_tokens":2}"#,
            #"{"type":"PLANNER_RESPONSE","status":"DONE","created_at":1e308,"model":"gemini-4-neon-medium","input_tokens":33,"output_tokens":3}"#,
            #"{"type":"PLANNER_RESPONSE","status":"DONE","created_at":-1e20,"model":"gemini-4-neon-medium","input_tokens":44,"output_tokens":4}"#
        ]
        let extremeStore = AgentUsageStore()
        var extremeState = AgentLogState()
        extremeState.session = "conv-extreme"
        var extremeBatch: [AgentLogEntry] = []
        for raw in extremeRows {
            extremeBatch += reader.parse(Data(raw.utf8), state: &extremeState, now: now)
        }
        extremeStore.apply(extremeBatch, file: transcriptPath, provider: .antigravity, tracksTurns: true, modified: now, now: now)
        let expectedExtremeTokens = (11 + 1) + (22 + 2) + (33 + 3)
        suite.expect(extremeStore.records.count == 3
                        && extremeStore.records.reduce(0) { $0 + $1.tokens.total } == expectedExtremeTokens,
                     "extreme numeric created_at values outside Int64 ms range produce distinct fallback records without trapping")

        var extremeReplayState = AgentLogState()
        extremeReplayState.session = "conv-extreme"
        var extremeReplayBatch: [AgentLogEntry] = []
        for raw in extremeRows {
            extremeReplayBatch += reader.parse(Data(raw.utf8), state: &extremeReplayState, now: now)
        }
        extremeStore.apply(extremeReplayBatch, file: transcriptPath, provider: .antigravity, tracksTurns: true, modified: now, now: now)
        suite.expect(extremeStore.records.count == 3
                        && extremeStore.records.reduce(0) { $0 + $1.tokens.total } == expectedExtremeTokens,
                     "replaying extreme numeric created_at rows remains idempotent")
    }

    private static func runSQLiteErrorHandlingTests(_ suite: TestSuite, root: URL) throws {
        // 1. No prior snapshot + mid-scan error must return nil (not row 1) and must not cache the error mtime.
        let freshDB = root.appending(path: "partial-error.db")
        try createMidScanErrorDatabase(at: freshDB, firstID: "conv-row1", firstURI: "file:///Users/demo/work/partial-alpha")
        let errorMTime = try FileManager.default.attributesOfItem(atPath: freshDB.path)[.modificationDate] as? Date
        suite.expect(AgentAntigravityDatabase.projectName(for: "conv-row1", databasePath: freshDB.path) == nil,
                     "mid-scan SQLite error discards partial rows when SQLITE_DONE is not reached")

        try? FileManager.default.removeItem(at: freshDB)
        try createDatabase(at: freshDB, conversationID: "conv-row1", workspaceURI: "file:///Users/demo/work/recovered-repo")
        if let errorMTime {
            try FileManager.default.setAttributes([.modificationDate: errorMTime], ofItemAtPath: freshDB.path)
        }
        suite.expect(AgentAntigravityDatabase.projectName(for: "conv-row1", databasePath: freshDB.path) == "recovered-repo",
                     "failed SQLite scan is not cached against mtime so subsequent valid reads recover")

        // 2. Existing cached snapshot must be preserved when a newer mtime fails mid-scan.
        let cachedDB = root.appending(path: "preserve-cached.db")
        try createDatabase(at: cachedDB, conversationID: "conv-keep", workspaceURI: "file:///Users/demo/work/cached-repo")
        suite.expect(AgentAntigravityDatabase.projectName(for: "conv-keep", databasePath: cachedDB.path) == "cached-repo",
                     "initial valid Antigravity DB lookup populates snapshot cache")

        let newerMTime = Date().addingTimeInterval(2)
        try? FileManager.default.removeItem(at: cachedDB)
        try createMidScanErrorDatabase(at: cachedDB, firstID: "conv-other", firstURI: "file:///Users/demo/work/partial-beta")
        try FileManager.default.setAttributes([.modificationDate: newerMTime], ofItemAtPath: cachedDB.path)
        suite.expect(AgentAntigravityDatabase.projectName(for: "conv-keep", databasePath: cachedDB.path) == "cached-repo"
                        && AgentAntigravityDatabase.projectName(for: "conv-other", databasePath: cachedDB.path) == nil,
                     "mid-scan SQLite error retains previous cached snapshot without leaking partial results")

        try? FileManager.default.removeItem(at: cachedDB)
        try createDatabase(at: cachedDB, conversationID: "conv-new", workspaceURI: "file:///Users/demo/work/final-repo")
        try FileManager.default.setAttributes([.modificationDate: newerMTime], ofItemAtPath: cachedDB.path)
        suite.expect(AgentAntigravityDatabase.projectName(for: "conv-new", databasePath: cachedDB.path) == "final-repo",
                     "cache retries and picks up new data after transient mid-scan failure even at same mtime")
    }

    private static func createMidScanErrorDatabase(at url: URL, firstID: String, firstURI: String) throws {
        var db: OpaquePointer?
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK,
              let db else {
            throw NSError(domain: "AntigravityAgentTests", code: 10)
        }
        defer { sqlite3_close(db) }
        let setup = """
        CREATE TABLE raw_summaries (ord INTEGER PRIMARY KEY, conversation_id TEXT, workspace_uris TEXT);
        CREATE VIEW conversation_summaries AS
        SELECT conversation_id,
               CASE WHEN ord = 1 THEN workspace_uris ELSE CAST(json('[invalid') AS TEXT) END AS workspace_uris
        FROM raw_summaries;
        """
        guard sqlite3_exec(db, setup, nil, nil, nil) == SQLITE_OK else {
            throw NSError(domain: "AntigravityAgentTests", code: 11)
        }
        let insert = "INSERT INTO raw_summaries (ord, conversation_id, workspace_uris) VALUES (?, ?, ?);"
        for (ord, cid, uris) in [(1, firstID, "[\"\(firstURI)\"]"), (2, "conv-boom", "[\"unused\"]")] {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, insert, -1, &stmt, nil) == SQLITE_OK, let stmt else {
                throw NSError(domain: "AntigravityAgentTests", code: 12)
            }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int(stmt, 1, Int32(ord))
            _ = cid.withCString { sqlite3_bind_text(stmt, 2, $0, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
            _ = uris.withCString { sqlite3_bind_text(stmt, 3, $0, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
            guard sqlite3_step(stmt) == SQLITE_DONE else {
                throw NSError(domain: "AntigravityAgentTests", code: 13)
            }
        }
    }

    private static func createDatabase(at url: URL, conversationID: String, workspaceURI: String) throws {
        var db: OpaquePointer?
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK,
              let db else {
            throw NSError(domain: "AntigravityAgentTests", code: 1)
        }
        defer { sqlite3_close(db) }
        let ddl = "CREATE TABLE conversation_summaries (conversation_id TEXT PRIMARY KEY, workspace_uris TEXT);"
        guard sqlite3_exec(db, ddl, nil, nil, nil) == SQLITE_OK else {
            throw NSError(domain: "AntigravityAgentTests", code: 2)
        }
        var stmt: OpaquePointer?
        let sql = "INSERT INTO conversation_summaries (conversation_id, workspace_uris) VALUES (?, ?);"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw NSError(domain: "AntigravityAgentTests", code: 3)
        }
        defer { sqlite3_finalize(stmt) }
        let jsonArray = "[\"\(workspaceURI)\"]"
        _ = conversationID.withCString { sqlite3_bind_text(stmt, 1, $0, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        _ = jsonArray.withCString { sqlite3_bind_text(stmt, 2, $0, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw NSError(domain: "AntigravityAgentTests", code: 4)
        }
    }
}
