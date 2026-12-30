// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import SQLite3

enum AntigravityAgentTests {
    static func run(_ suite: TestSuite) {
        rootsAndDiscovery(suite)
        parsingAndTurns(suite)
        streamingAndReset(suite)
        summaryReader(suite)
        limitsParsing(suite)
        serverBackoffAndLookup(suite)
        archiveRoundTrip(suite)
    }

    private static func line(_ json: String) -> Data { Data(json.utf8) }

    private static func tempDir(_ name: String) -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "vorssaint-antigravity-\(name)-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func rootsAndDiscovery(_ suite: TestSuite) {
        let home = tempDir("roots")
        defer { try? FileManager.default.removeItem(at: home) }

        let roots = AgentLogRoot.all(home: home, providers: [.antigravity])
        let suffixes = roots.map { $0.url.path.replacingOccurrences(of: home.path + "/", with: "") }
        suite.expect(roots.count == 3
                        && roots.allSatisfy { $0.provider == .antigravity }
                        && suffixes.contains(".gemini/antigravity-cli/brain")
                        && suffixes.contains(".gemini/antigravity/brain")
                        && suffixes.contains(".gemini/antigravity-ide/brain"),
                     "Antigravity watches CLI, desktop and IDE brain roots")

        let cliRoot = home.appending(path: ".gemini/antigravity-cli/brain", directoryHint: .isDirectory)
        let session = cliRoot.appending(path: "conv-1", directoryHint: .isDirectory)
        let logs = session.appending(path: ".system_generated/logs", directoryHint: .isDirectory)
        let chunks = logs.appending(path: "chunks", directoryHint: .isDirectory)
        let scratch = session.appending(path: "scratch", directoryHint: .isDirectory)
        let hidden = cliRoot.appending(path: ".hidden/.system_generated/logs", directoryHint: .isDirectory)
        for dir in [chunks, scratch, hidden] {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        let transcript = logs.appending(path: "transcript.jsonl")
        let full = logs.appending(path: "transcript_full.jsonl")
        let chunk = chunks.appending(path: "chunk-0.jsonl")
        let stray = scratch.appending(path: "transcript.jsonl")
        let hiddenLog = hidden.appending(path: "transcript.jsonl")
        for file in [transcript, full, chunk, stray, hiddenLog] {
            try? Data("{}".utf8).write(to: file)
        }

        let canonicalRoot = AgentLogRoot(provider: .antigravity, url: AgentLogRoot.canonical(cliRoot))
        suite.expect(canonicalRoot.accepts(AgentLogRoot.canonical(transcript).path)
                        && !canonicalRoot.accepts(AgentLogRoot.canonical(full).path)
                        && !canonicalRoot.accepts(AgentLogRoot.canonical(chunk).path)
                        && !canonicalRoot.accepts(AgentLogRoot.canonical(stray).path)
                        && !canonicalRoot.accepts(AgentLogRoot.canonical(hiddenLog).path),
                     "Antigravity accepts only canonical transcript.jsonl files")

        let discovered = AgentLogReader.discover([canonicalRoot], since: .distantPast)
        suite.expect(discovered.map(\.path) == [AgentLogRoot.canonical(transcript).path]
                        && discovered.first?.provider == .antigravity,
                     "Antigravity discovery skips chunks, transcript_full, scratch and hidden conversations")
    }

    private static func parsingAndTurns(_ suite: TestSuite) {
        let now = AgentTimestamp.parse("2026-12-30T10:00:00Z")!
        let path = "/Users/demo/.gemini/antigravity-cli/brain/conv-42/.system_generated/logs/transcript.jsonl"
        var state = AgentLogState()
        AntigravityReader.adopt(path: path, into: &state)
        let store = AgentUsageStore()
        store.reportsTransitions = true
        let reader = AntigravityReader()

        @discardableResult
        func feed(_ json: String, at date: Date) -> [AgentUsageEvent] {
            let entries = reader.parse(line(json), state: &state, now: date)
            return store.apply(entries, file: path, provider: .antigravity, tracksTurns: true, modified: date, now: date)
        }

        // Subagent transcripts begin with SYSTEM_MESSAGE and never emit USER_INPUT.
        var subState = AgentLogState()
        AntigravityReader.adopt(path: path, into: &subState)
        let subSys = reader.parse(line(#"{"step_index":0,"source":"SYSTEM","type":"SYSTEM_MESSAGE","status":"DONE","created_at":"2026-12-30T10:00:00Z","content":"hi"}"#),
                                  state: &subState, now: now)
        let subPlan = reader.parse(line(#"{"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-30T10:00:05Z","model":"gemini-helium-xhigh","input_tokens":1000,"cache_read_tokens":200,"output_tokens":50}"#),
                                   state: &subState, now: now)
        suite.expect(subSys.isEmpty && !subState.turnOpen && subPlan.count == 1,
                     "a subagent without USER_INPUT counts token usage without opening a live turn")

        feed(#"{"step_index":0,"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE","created_at":"2026-12-30T10:00:00Z","content":"work"}"#,
             at: now)
        suite.expect(state.turnOpen && store.live.count == 1, "USER_INPUT opens an Antigravity turn")

        // Tool step stays open and tracks measured tokens.
        feed(#"{"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-30T10:00:10Z","model":"gemini-helium-xhigh","input_tokens":2000,"cache_read_tokens":500,"output_tokens":100,"thinking":"ignored","tool_calls":[{"name":"run_command","args":{"type":"USER_INPUT","CommandLine":"echo"}}]}"#,
             at: now.addingTimeInterval(10))
        suite.expect(state.turnOpen && store.records.count == 1
                        && store.records[0].tokens == AgentTokens(input: 2000, cacheRead: 500, output: 100)
                        && store.records[0].model == "gemini-helium-xhigh"
                        && store.records[0].requests == 1,
                     "a tool-calling PLANNER_RESPONSE records tokens and keeps the turn open")

        // Checkpoint records tokens without inflating request count or closing the turn.
        feed(#"{"step_index":2,"source":"SYSTEM","type":"CHECKPOINT","status":"DONE","created_at":"2026-12-30T10:00:20Z","input_tokens":300,"cache_read_tokens":400,"output_tokens":80,"content":"summary"}"#,
             at: now.addingTimeInterval(20))
        suite.expect(state.turnOpen && store.records.count == 2
                        && store.records[1].requests == 0
                        && store.records[1].tokens == AgentTokens(input: 300, cacheRead: 400, output: 80),
                     "CHECKPOINT counts tokens without counting as a reply or closing the turn")

        // Replaying the same step deduplicates cleanly.
        feed(#"{"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-30T10:00:10Z","model":"gemini-helium-xhigh","input_tokens":2000,"cache_read_tokens":500,"output_tokens":100,"tool_calls":[{"name":"run_command"}]}"#,
             at: now.addingTimeInterval(25))
        suite.expect(store.records.count == 2, "replaying the same step index does not duplicate usage")

        // Tool result keeps turn open.
        feed(#"{"step_index":3,"source":"MODEL","type":"GENERIC","status":"DONE","created_at":"2026-12-30T10:00:30Z","content":"ok"}"#,
             at: now.addingTimeInterval(30))
        suite.expect(state.turnOpen, "GENERIC keeps an open Antigravity turn active")

        // Final reply closes turn and sends finish event.
        let finished = feed(#"{"step_index":4,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-30T10:01:05Z","model":"gemini-helium-xhigh","input_tokens":400,"cache_read_tokens":1000,"output_tokens":200,"content":"done"}"#,
                            at: now.addingTimeInterval(65))
        var duration: TimeInterval?
        if case .finished(.antigravity, let time, _, let tokens, _)? = finished.first {
            duration = time
            suite.expect(tokens == 2000 + 500 + 100 + 300 + 400 + 80 + 400 + 1000 + 200,
                         "finish event includes all turn tokens including checkpoint")
        }
        suite.expect(!state.turnOpen && duration == 65 && store.live.isEmpty,
                     "a final PLANNER_RESPONSE closes the turn with its duration")

        // ERROR with tool_calls must still close the turn without a finish notice.
        feed(#"{"step_index":5,"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE","created_at":"2026-12-30T10:02:00Z","content":"again"}"#,
             at: now.addingTimeInterval(120))
        let errored = feed(#"{"step_index":6,"source":"MODEL","type":"PLANNER_RESPONSE","status":"ERROR","created_at":"2026-12-30T10:02:10Z","model":"gemini-helium-xhigh","input_tokens":100,"cache_read_tokens":0,"output_tokens":10,"tool_calls":[{"name":"run_command"}]}"#,
                           at: now.addingTimeInterval(130))
        suite.expect(!state.turnOpen && errored.isEmpty && store.live.isEmpty,
                     "an ERROR PLANNER_RESPONSE closes the turn even if tool_calls are present")

        // CANCELED closes cleanly; undated usage is ignored; malformed lines are ignored.
        feed(#"{"step_index":7,"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE","created_at":"2026-12-30T10:03:00Z","content":"stop"}"#,
             at: now.addingTimeInterval(180))
        let before = store.records.count
        let canceled = feed(#"{"step_index":8,"source":"MODEL","type":"PLANNER_RESPONSE","status":"CANCELED","model":"gemini-helium-xhigh","input_tokens":50,"output_tokens":5}"#,
                            at: now.addingTimeInterval(185))
        suite.expect(!state.turnOpen && canceled.isEmpty && store.records.count == before,
                     "CANCELED closes the turn and undated usage is not invented")
        suite.expect(reader.parse(line("{not json"), state: &state, now: now).isEmpty,
                     "malformed JSON lines are ignored")

        // Oversized counters are clamped safely.
        let huge = reader.parse(line(#"{"step_index":9,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-30T10:04:00Z","input_tokens":99999999999999,"output_tokens":1}"#),
                                state: &state, now: now)
        if case .usage(_, let record, _)? = huge.first {
            suite.expect(record.tokens.input == 1_000_000_000_000,
                         "oversized Antigravity token counts are clamped")
        } else {
            suite.expect(false, "clamped usage record should still parse")
        }
    }

    private static func streamingAndReset(_ suite: TestSuite) {
        let dir = tempDir("stream")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appending(path: ".gemini/antigravity-cli/brain/stream-1/.system_generated/logs/transcript.jsonl")
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)

        let first = """
        {"step_index":0,"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE","created_at":"2026-12-30T10:00:00Z","content":"hi"}
        {"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-30T10:00:05Z","model":"gemini-4-hydrogen-high","input_tokens":500,"cache_read_tokens":0,"output_tokens":40,"tool_calls":[{"name":"read_file"}]}
        """
        try? Data((first + "\n").utf8).write(to: file)

        let now = AgentTimestamp.parse("2026-12-30T10:00:20Z")!
        let cursor = AgentLogCursor(path: file.path, provider: .antigravity)
        let store = AgentUsageStore()
        AgentLogReader.readAppended(cursor) { data in
            let entries = AntigravityReader().parse(data, state: &cursor.state, now: now)
            store.apply(entries, file: cursor.path, provider: .antigravity, tracksTurns: cursor.tracksTurns,
                        modified: cursor.modified, now: now)
        }
        suite.expect(cursor.state.session == "stream-1" && cursor.state.turnOpen && store.records.count == 1,
                     "streaming read initializes Antigravity session ID and keeps turn open")

        // Resetting the cursor preserves the path-derived session ID.
        cursor.startOver(identity: cursor.identity)
        suite.expect(cursor.state.session == "stream-1",
                     "cursor startOver preserves the Antigravity session ID from its path")

        let second = """
        {"step_index":2,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-30T10:00:15Z","model":"gemini-4-hydrogen-high","input_tokens":600,"cache_read_tokens":400,"output_tokens":60}
        """
        try? Data((first + "\n" + second + "\n").utf8).write(to: file)
        AgentLogReader.readAppended(cursor) { data in
            let entries = AntigravityReader().parse(data, state: &cursor.state, now: now)
            store.apply(entries, file: cursor.path, provider: .antigravity, tracksTurns: cursor.tracksTurns,
                        modified: cursor.modified, now: now)
        }
        suite.expect(!cursor.state.turnOpen && store.records.count == 2 && store.live.isEmpty,
                     "incremental Antigravity read closes the turn without duplicating prior steps")
    }

    private static func summaryReader(_ suite: TestSuite) {
        let dir = tempDir("summary")
        defer { try? FileManager.default.removeItem(at: dir) }
        let dbURL = dir.appending(path: ".gemini/antigravity-cli/conversation_summaries.db")
        let transcript = dir.appending(path: ".gemini/antigravity-cli/brain/conv-db/.system_generated/logs/transcript.jsonl")
        try? FileManager.default.createDirectory(at: transcript.deletingLastPathComponent(), withIntermediateDirectories: true)

        var db: OpaquePointer?
        guard sqlite3_open(dbURL.path, &db) == SQLITE_OK else {
            suite.expect(false, "creates temporary summary database")
            return
        }
        let sql = """
        CREATE TABLE conversation_summaries (conversation_id TEXT PRIMARY KEY, workspace_uris TEXT NOT NULL);
        INSERT INTO conversation_summaries VALUES ('conv-db', '["file:///Users/demo/Projects/vorssaint-utils"]');
        INSERT INTO conversation_summaries VALUES ('conv-empty', '[]');
        """
        let ok = sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK
        sqlite3_close(db)
        suite.expect(ok, "populates temporary summary database")

        suite.expect(AntigravitySummaryReader.project(for: "conv-db", transcriptPath: transcript.path) == "vorssaint-utils"
                        && AntigravitySummaryReader.project(for: "conv-empty", transcriptPath: transcript.path) == nil
                        && AntigravitySummaryReader.project(for: "missing", transcriptPath: transcript.path) == nil
                        && AntigravitySummaryReader.project(for: "conv-db", databaseURL: dir.appending(path: "missing.db")) == nil,
                     "summary reader extracts workspace folder names and tolerates empty or missing rows")
    }

    private static func limitsParsing(_ suite: TestSuite) {
        let observed = AgentTimestamp.parse("2026-12-30T10:00:00Z")!
        let single = Data(#"""
        {"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[
          {"id":"gemini-weekly","window":"weekly","remaining_fraction":0.65,"reset_time":"2026-12-30T19:00:00Z"},
          {"id":"gemini-5h","window":"5h","remaining_fraction":0.75,"reset_time":"2026-12-30T13:00:00Z"}
        ]}]}}}
        """#.utf8)
        let parsed = AgentAntigravityServer.limits(single, observed: observed)
        suite.expect(parsed?.provider == .antigravity
                        && parsed?.source == .account
                        && parsed?.windows.map(\.id) == ["antigravity.gemini-5h", "antigravity.gemini-weekly"]
                        && parsed?.windows.map(\.kind) == [.session, .weekly]
                        && parsed?.windows.allSatisfy { $0.scope == nil } == true
                        && abs((parsed?.windows.first?.usedPercent ?? 0) - 25) < 0.001
                        && abs((parsed?.windows.last?.usedPercent ?? 0) - 35) < 0.001,
                     "single-group agy usage maps 5h and weekly buckets with nil scope")

        let multi = Data(#"""
        {"status":"SUCCESS","command":{"name":"usage","data":{"groups":[
          {"name":"Gemini Models","buckets":[{"id":"g-5h","window":"5h","remaining_fraction":0.5,"reset_time":"2026-12-30T13:00:00Z"}]},
          {"name":"Claude and GPT","buckets":[{"id":"c-5h","window":"5h","remaining_fraction":0.2,"reset_time":"2026-12-30T13:00:00Z"}]}
        ]}}}
        """#.utf8)
        let multiParsed = AgentAntigravityServer.limits(multi, observed: observed)
        suite.expect(multiParsed?.windows.map(\.scope) == ["Claude and GPT", "Gemini"],
                     "multi-group agy usage keeps a short scope per group")

        let invalid = Data(#"""
        {"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini","buckets":[
          {"id":"bool","window":"5h","remaining_fraction":true,"reset_time":"2026-12-30T13:00:00Z"},
          {"id":"expired","window":"5h","remaining_fraction":0.5,"reset_time":"2026-12-30T09:00:00Z"},
          {"id":"over","window":"5h","remaining_fraction":1.5,"reset_time":"2026-12-30T13:00:00Z"},
          {"id":"bad-date","window":"5h","remaining_fraction":0.5,"reset_time":"not-a-date"}
        ]}]}}}
        """#.utf8)
        suite.expect(AgentAntigravityServer.limits(invalid, observed: observed) == nil,
                     "malformed, boolean, out-of-range and expired agy buckets are rejected")

        if case .failure(.needsSignIn) = AgentAntigravityServer.parseResponse(
            Data(#"{"status":"ERROR","error":"Please sign in to continue"}"#.utf8), observed: observed) {
            suite.expect(true, "auth error status maps to needsSignIn")
        } else {
            suite.expect(false, "auth error status maps to needsSignIn")
        }

        let afterSession = observed.addingTimeInterval(4 * 3600)
        let current = AgentAntigravityServer.current(parsed, now: afterSession)
        suite.expect(current?.windows.map(\.id) == ["antigravity.gemini-weekly"],
                     "expired agy windows drop without inventing zero usage")
    }

    private static func serverBackoffAndLookup(_ suite: TestSuite) {
        let dir = tempDir("bin")
        defer { try? FileManager.default.removeItem(at: dir) }
        let localBin = dir.appending(path: ".local/bin", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: localBin, withIntermediateDirectories: true)
        let agy = localBin.appending(path: "agy")
        try? Data("#!/bin/sh\nexit 0\n".utf8).write(to: agy)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: agy.path)

        suite.expect(AgentAntigravityServer.executable(home: dir, searchPath: "") == agy,
                     "finds executable agy under ~/.local/bin")
        suite.expect(AgentAntigravityServer.interval(after: nil, pageVisible: true) == 60
                        && AgentAntigravityServer.interval(after: nil, pageVisible: false) == 300
                        && AgentAntigravityServer.interval(after: .missing, pageVisible: true) == 1800
                        && AgentAntigravityServer.interval(after: .unreachable, repeated: 2, pageVisible: true) == 600,
                     "agy quota polling follows visibility and backoff intervals")
        suite.expect(AgentAntigravityServer.classify("unknown command 'usage'") == .outdated
                        && AgentAntigravityServer.classify("not logged in") == .needsSignIn
                        && AgentAntigravityServer.classify("network timeout") == .unreachable,
                     "agy CLI errors classify into outdated, needsSignIn and unreachable")
    }

    private static func archiveRoundTrip(_ suite: TestSuite) {
        let now = AgentTimestamp.parse("2026-12-30T10:00:00Z")!
        let limits = AgentLimits(provider: .antigravity, windows: [
            AgentLimitWindow(id: "antigravity.gemini-5h", kind: .session, minutes: 300, scope: nil,
                             usedPercent: 30, resetsAt: now.addingTimeInterval(3600))
        ], observedAt: now, source: .account)
        let store = AgentUsageStore()
        store.setLimits(limits)
        let contents = AgentUsageArchive.Contents(providers: [.antigravity], store: store.saved, cursors: [])
        let decoded = AgentUsageArchive.decode(AgentUsageArchive.encode(contents, build: "test"), build: "test")
        suite.expect(decoded == contents, "Antigravity provider and account limits round-trip through the archive")
    }
}
