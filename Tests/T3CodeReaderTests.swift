// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import SQLite3

enum T3CodeReaderTests {
    static func run(_ suite: TestSuite) {
        let fakeHome = URL(fileURLWithPath: "/Users/test", isDirectory: true)
        let roots = AgentLogRoot.all(home: fakeHome, providers: [.t3code])
        suite.expect(roots.map(\.url.path) == ["/Users/test/.t3/userdata"],
                     "T3 Code discovers its userdata directory")
        let root = roots[0]
        suite.expect(root.accepts("/Users/test/.t3/userdata/statev2.sqlite")
                        && !root.accepts("/Users/test/.t3/userdata/server-owner.sqlite")
                        && !root.accepts("/Users/test/.t3/userdata/logs/server.jsonl"),
                     "T3 Code log root accepts only statev2.sqlite")
        suite.expect(AgentLogReader.isLog("/Users/test/.t3/userdata/statev2.sqlite")
                        && AgentLogReader.isLog("/Users/test/.t3/userdata/statev2.sqlite-wal"),
                     "AgentLogReader watches both T3 Code's SQLite database and its WAL")

        let folder = FileManager.default.temporaryDirectory.appending(path: "vorssaint-t3code-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let dbURL = folder.appending(path: AgentT3CodeReader.database, directoryHint: .notDirectory)

        guard let db = openWritable(dbURL.path) else {
            suite.expect(false, "creates a temporary T3 Code SQLite database")
            return
        }
        defer { sqlite3_close(db) }

        exec(db, """
        CREATE TABLE projection_projects (
            project_id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            workspace_root TEXT NOT NULL
        );
        CREATE TABLE orchestration_v2_projection_threads (
            thread_id TEXT PRIMARY KEY,
            project_id TEXT NOT NULL,
            payload_json TEXT NOT NULL
        );
        CREATE TABLE orchestration_v2_projection_runs (
            run_id TEXT PRIMARY KEY,
            thread_id TEXT NOT NULL,
            provider TEXT NOT NULL,
            status TEXT NOT NULL,
            payload_json TEXT NOT NULL
        );
        CREATE TABLE orchestration_v2_projection_run_attempts (
            attempt_id TEXT PRIMARY KEY,
            thread_id TEXT NOT NULL,
            run_id TEXT NOT NULL,
            provider_turn_id TEXT
        );
        CREATE TABLE orchestration_v2_projection_provider_turns (
            provider_turn_id TEXT PRIMARY KEY,
            thread_id TEXT NOT NULL,
            run_attempt_id TEXT,
            status TEXT NOT NULL,
            started_at TEXT,
            completed_at TEXT,
            payload_json TEXT NOT NULL
        );
        """)

        exec(db, """
        INSERT INTO projection_projects VALUES ('proj-1', 'vorssaint', '/Users/test/Projects/vorssaint');
        INSERT INTO orchestration_v2_projection_threads VALUES ('thread-1', 'proj-1', '{"title":"secret prompt"}');
        INSERT INTO orchestration_v2_projection_threads VALUES ('thread-sub', 'proj-1',
            '{"lineage":{"relationshipToParent":"subagent","parentThreadId":"thread-1"}}');
        INSERT INTO orchestration_v2_projection_runs VALUES ('run-1', 'thread-1', 'antigravity', 'running',
            '{"modelSelection":{"model":"gemini-4-neon"}}');
        INSERT INTO orchestration_v2_projection_run_attempts VALUES ('attempt-1', 'thread-1', 'run-1', 'turn-1');
        INSERT INTO orchestration_v2_projection_provider_turns VALUES (
            'turn-1', 'thread-1', 'attempt-1', 'running',
            '2026-12-10T05:57:00.000Z', NULL,
            '{"id":"turn-1","status":"running"}'
        );
        """)

        let found = AgentLogReader.discover([AgentLogRoot(provider: .t3code, url: AgentLogRoot.canonical(folder))],
                                            since: .distantPast)
        suite.expect(found.count == 1 && found[0].provider == .t3code && found[0].path.hasSuffix(AgentT3CodeReader.database),
                     "T3 Code discovery finds statev2.sqlite")

        let store = AgentUsageStore()
        store.reportsTransitions = true
        let cursor = AgentLogCursor(path: dbURL.path, provider: .t3code)
        let now = AgentLogParser.timestamp("2026-12-10T05:58:00.000Z")!

        func drain(at moment: Date) -> [AgentUsageEvent] {
            var events: [AgentUsageEvent] = []
            AgentT3CodeReader.readAppended(cursor, since: moment.addingTimeInterval(-3600)) { line in
                let entries = T3CodeReader().parse(line, state: &cursor.state, now: moment)
                guard !entries.isEmpty else { return }
                let isSubagent = !cursor.state.parentSession.isEmpty
                let turnFile = "\(dbURL.path)#\(cursor.state.session)"
                let parent = isSubagent ? "\(dbURL.path)#\(cursor.state.parentSession)" : nil
                events += store.apply(entries, file: turnFile, provider: .t3code,
                                      tracksTurns: !isSubagent, parent: parent,
                                      modified: cursor.modified, now: moment)
            }
            return events
        }

        let startEvents = drain(at: now)
        suite.expect(startEvents.isEmpty && store.live.count == 1
                        && store.live[0].provider == .t3code
                        && store.live[0].model == "gemini-4-neon"
                        && store.live[0].project == "vorssaint",
                     "a running T3 Code turn opens a live session with run model and project name")

        // Subagent turn contributes usage to parent thread without opening a second live session.
        exec(db, """
        INSERT INTO orchestration_v2_projection_provider_turns VALUES (
            'turn-sub-1', 'thread-sub', NULL, 'completed',
            '2026-12-10T05:57:10.000Z', '2026-12-10T05:57:20.000Z',
            '{"id":"turn-sub-1","status":"completed","model":"claude-sonnet-4-6","turnTokenUsage":{"inputTokens":1500,"cachedInputTokens":500,"cacheCreationTokens":0,"outputTokens":200,"reasoningTokens":50}}'
        );
        """)
        let subEvents = drain(at: now)
        suite.expect(subEvents.isEmpty && store.live.count == 1 && store.live[0].tokens.output == 200,
                     "a T3 Code subagent turn adds tokens to its parent live session without opening a separate turn")

        // Complete the main running turn with token usage.
        exec(db, """
        UPDATE orchestration_v2_projection_provider_turns
        SET status = 'completed',
            completed_at = '2026-12-10T05:57:45.000Z',
            payload_json = '{"id":"turn-1","status":"completed","model":"gemini-4-neon-low","turnTokenUsage":{"inputTokens":71119,"cachedInputTokens":46234,"cacheCreationTokens":0,"outputTokens":800,"reasoningTokens":323}}'
        WHERE provider_turn_id = 'turn-1';
        """)

        let endEvents = drain(at: now)
        let mainRecord = store.records.first { $0.session == "thread-1" }
        suite.expect(store.live.isEmpty
                        && mainRecord?.provider == .t3code
                        && mainRecord?.model == "gemini-4-neon-low"
                        && mainRecord?.tokens == AgentTokens(input: 24_885, cacheWrite: 0, cacheRead: 46_234,
                                                             output: 800, reasoning: 323),
                     "completing a T3 Code turn closes the live session and subtracts cached input from input tokens")
        if case .finished(let provider, let duration, _, let tokens, let project)? = endEvents.first {
            suite.expect(provider == .t3code && duration == 45 && tokens == 73_619 && project == "vorssaint",
                         "completing a T3 Code turn emits a finished event with duration, total tokens, and project")
        } else {
            suite.expect(false, "completing a T3 Code turn emits a finished event")
        }

        // Database records are kept in memory only, never persisted to the usage archive.
        suite.expect(store.saved.records.isEmpty && store.saved.turns.isEmpty,
                     "T3 Code database records and turns are excluded from the saved archive")

        // Interrupted turn closes without a finished notice.
        exec(db, """
        INSERT INTO orchestration_v2_projection_provider_turns VALUES (
            'turn-2', 'thread-1', NULL, 'running',
            '2026-12-10T05:58:10.000Z', NULL,
            '{"id":"turn-2","status":"running","model":"gemini-4-neon"}'
        );
        """)
        let later = AgentLogParser.timestamp("2026-12-10T05:58:20.000Z")!
        _ = drain(at: later)
        suite.expect(store.live.count == 1, "a second running T3 Code turn opens cleanly")
        exec(db, """
        UPDATE orchestration_v2_projection_provider_turns
        SET status = 'interrupted', completed_at = '2026-12-10T05:58:15.000Z'
        WHERE provider_turn_id = 'turn-2';
        """)
        let cancelEvents = drain(at: later)
        suite.expect(store.live.isEmpty && cancelEvents.isEmpty,
                     "an interrupted T3 Code turn closes without emitting a completion notice")

        // Unpriced T3 Code models mark cost partial without flipping the Activity card to tokens.
        var totals = AgentTotals()
        totals.add(AgentUsageRecord(provider: .codex, date: now, model: "m", project: "p", session: "s",
                                    tokens: AgentTokens(input: 10, output: 5), cost: 2, savings: 0, reportedCost: false))
        totals.add(AgentUsageRecord(provider: .t3code, date: now, model: "gemini-4-neon-low", project: "p", session: "s",
                                    tokens: AgentTokens(input: 10, output: 5), cost: nil, savings: 0, reportedCost: false))
        var merged = AgentTotals()
        merged += totals
        suite.expect(totals.unpriced == 0 && totals.cost == 2 && totals.hasPartialCost
                        && merged.unpriced == 0 && merged.hasPartialCost,
                     "an unpriced T3 Code response keeps money totals and marks the cost partial")
    }

    private static func openWritable(_ path: String) -> OpaquePointer? {
        var db: OpaquePointer?
        guard sqlite3_open(path, &db) == SQLITE_OK else {
            sqlite3_close(db)
            return nil
        }
        return db
    }

    private static func exec(_ db: OpaquePointer, _ sql: String) {
        sqlite3_exec(db, sql, nil, nil, nil)
    }
}
