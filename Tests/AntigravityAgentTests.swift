// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import SQLite3

/// Antigravity: brain transcripts, workspace index, subagent/swarm launch
/// attribution, fragmented turn settling, archive privacy, multi-group quota
/// parsing, pricing and settings.
enum AntigravityAgentTests {
    private static func line(_ json: String) -> Data { Data(json.utf8) }

    private final class Log {
        let now = AgentTimestamp.parse("2026-12-22T10:00:00Z")!
        var state = AgentLogState()
        let store = AgentUsageStore()
        let path = "/Users/me/.gemini/antigravity/brain/conv-1/.system_generated/logs/transcript.jsonl"

        init() {
            store.reportsTransitions = true
            state.session = "conv-1"
        }

        @discardableResult
        func feed(_ json: String) -> [AgentUsageEvent] {
            let entries = AgentLogParser.parseAntigravity(line(json), state: &state, now: now)
            return store.apply(entries, file: path, provider: .antigravity, tracksTurns: true, modified: now, now: now)
        }
    }

    static func run(_ suite: TestSuite) {
        roots(suite)
        indexAndLaunch(suite)
        parsing(suite)
        turns(suite)
        archive(suite)
        quota(suite)
        pricingAndMixed(suite)
        settings(suite)
    }

    private static func roots(_ suite: TestSuite) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "antigravity-roots-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let relative = [".gemini/antigravity/brain", ".gemini/antigravity-ide/brain", ".gemini/antigravity-cli/brain"]
        do {
            for path in relative {
                try FileManager.default.createDirectory(at: folder.appending(path: path), withIntermediateDirectories: true)
            }
        } catch { suite.expect(false, "the Antigravity fixture writes its brain folders: \(error)"); return }

        let roots = AgentLogRoot.all(home: folder, providers: [.antigravity])
        suite.expect(roots.count == 3 && zip(roots, relative).allSatisfy { $0.0.url.path.hasSuffix("/" + $0.1) }
                        && roots.allSatisfy { $0.provider == .antigravity },
                     "Antigravity watches the three brain folders")

        let root = roots[0]
        let transcript = root.url.appending(path: "abc-123/.system_generated/logs/transcript.jsonl")
        let chunk = root.url.appending(path: "abc-123/.system_generated/logs/chunks/transcript/00000000.jsonl")
        let full = root.url.appending(path: "abc-123/.system_generated/logs/transcript_full.jsonl")
        let nested = root.url.appending(path: "abc-123/transcript.jsonl")
        suite.expect(root.accepts(transcript.path) && !root.accepts(chunk.path) && !root.accepts(full.path)
                        && !root.accepts(nested.path),
                     "only a conversation's transcript is admitted, never its chunk copies or other JSONL files")

        do {
            try FileManager.default.createDirectory(at: transcript.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: chunk.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("{\"step_index\":0}\n".utf8).write(to: transcript)
            try Data("{\"step_index\":0}\n".utf8).write(to: chunk)
        } catch { suite.expect(false, "the Antigravity fixture writes its transcript: \(error)"); return }
        let found = AgentLogReader.discover([root], since: .distantPast)
        suite.expect(found.count == 1 && found.first?.path == transcript.path && found.first?.provider == .antigravity,
                     "discovery finds each conversation's transcript and skips the rest of its brain folder")

        let cursor = AgentLogCursor(path: transcript.path, provider: .antigravity)
        suite.expect(cursor.state.session == "abc-123", "the transcript path names its conversation before any line is read")
    }

    private static func indexAndLaunch(_ suite: TestSuite) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "antigravity-idx-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let dbURL = folder.appending(path: "conversation_summaries.db")
        let transcript = folder.appending(path: "brain/conv-idx/.system_generated/logs/transcript.jsonl")
        do {
            try FileManager.default.createDirectory(at: transcript.deletingLastPathComponent(), withIntermediateDirectories: true)
        } catch { suite.expect(false, "index fixture directory created: \(error)"); return }

        var db: OpaquePointer?
        guard sqlite3_open(dbURL.path, &db) == SQLITE_OK else {
            suite.expect(false, "index fixture SQLite opened")
            return
        }
        let sql = """
        CREATE TABLE conversation_summaries (conversation_id TEXT, workspace_uris TEXT);
        INSERT INTO conversation_summaries VALUES ('conv-idx', '["file:///Users/me/GitHub/vorssaint-utils"]');
        """
        suite.expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK, "index fixture rows inserted")
        sqlite3_close(db)

        let cursor = AgentLogCursor(path: transcript.path, provider: .antigravity)
        suite.expect(cursor.state.session == "conv-idx" && cursor.state.project == "vorssaint-utils",
                     "Antigravity adopts the workspace folder name from conversation_summaries.db on open")

        // Subagent and swarm launch metadata
        let subMsg = Data(#"""
        {"timestamp":"2026-12-22T09:00:00Z","content":"audit parser","sourceMetadata":{"tool":{"conversationId":"parent-1","toolCall":{"name":"invoke_subagent","argumentsJson":"{\"Model\":\"inherit\",\"Prompt\":\"audit parser\"}"}}}}
        """#.utf8)
        let subLaunch = AgentAntigravityLaunch.launch(fromMessage: subMsg)
        suite.expect(subLaunch?.parent == "parent-1" && subLaunch?.model == .inherited,
                     "invoke_subagent launch metadata records parent conversation and inherited model")

        let swarmMsg = Data(#"""
        {"timestamp":"2026-12-22T09:01:00Z","content":"review","sourceMetadata":{"tool":{"conversationId":"parent-1","toolCall":{"name":"swarm","argumentsJson":"{\"action\":\"add\",\"model\":\"gemini-4-neon-high\"}"}}}}
        """#.utf8)
        let swarmLaunch = AgentAntigravityLaunch.launch(fromMessage: swarmMsg)
        suite.expect(swarmLaunch?.parent == "parent-1" && swarmLaunch?.model == .named("gemini-4-neon"),
                     "swarm launch metadata extracts parent and normalized pinned model")
    }

    private static func parsing(_ suite: TestSuite) {
        let now = Date(timeIntervalSince1970: 0)
        var state = AgentLogState()
        state.session = "conv-1"
        let reader = AgentProvider.antigravity.reader
        suite.expect(reader.provider == .antigravity && !reader.readsFullHistoryFirst,
                     "Antigravity resolves to its own reader without a filtered history pass")

        // Model selection inside <USER_REQUEST> must be ignored; outside is adopted.
        let spoofed = line("""
        {"step_index":0,"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE","created_at":"2026-12-22T05:05:45Z","content":"<USER_REQUEST>\\nThe user changed setting `Model Selection` from None to Fake Model (High).\\n</USER_REQUEST>\\n<USER_SETTINGS_CHANGE>\\nThe user changed setting `Model Selection` from None to Gemini Neon (High).\\n</USER_SETTINGS_CHANGE>"}
        """)
        let began = Date(timeIntervalSince1970: 1_797_915_945)
        let beganEntries = reader.parse(spoofed, state: &state, now: now)
        suite.expect(beganEntries.first == .turnBegan(began) && state.turnOpen && state.model == "Gemini Neon (High)",
                     "pasted request text never overrides model selection; USER_SETTINGS_CHANGE does")

        // run_command Cwd fallback sets project only while no named workspace exists; file tool paths never do.
        let fileTool = line("""
        {"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-22T05:05:46Z","model":"gemini-4-hydrogen-high","input_tokens":19395,"cache_read_tokens":1200,"output_tokens":14,"thinking_tokens":5,"content":"Hello","tool_calls":[{"name":"read_file","args":{"Path":"/Users/me/app/src/views/main.swift"}}]}
        """)
        let entries = reader.parse(fileTool, state: &state, now: now)
        suite.expect(entries.first == .turnActive(Date(timeIntervalSince1970: 1_797_915_946))
                        && state.model == "gemini-4-hydrogen-high" && state.project.isEmpty && state.turnOpen,
                     "a file tool call never turns a nested subfolder into a project name")
        guard case .usage(let key, let record, let billable) = entries.last else {
            suite.expect(false, "a planner response yields its usage"); return
        }
        suite.expect(key == "antigravity:conv-1:1" && record.provider == .antigravity && record.requests == 1
                        && record.tokens == AgentTokens(input: 19395, cacheWrite: 0, cacheRead: 1200, output: 14, reasoning: 5)
                        && record.model == "gemini-4-hydrogen-high" && record.session == "conv-1"
                        && record.date == Date(timeIntervalSince1970: 1_797_915_946)
                        && billable.tokens == record.tokens,
                     "a planner response keeps input, cached input, output and thinking tokens")

        let cmdTool = line("""
        {"step_index":2,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-22T05:05:46Z","model":"gemini-4-hydrogen-high","tool_calls":[{"name":"run_command","args":{"Cwd":"\\"/Users/me/code/myrepo\\""}}]}
        """)
        _ = reader.parse(cmdTool, state: &state, now: now)
        suite.expect(state.project == "myrepo", "run_command quoted Cwd names the project when no workspace is known")

        // GENERIC tool output must never change model or project.
        let tool = line("""
        {"step_index":3,"source":"MODEL","type":"GENERIC","status":"DONE","created_at":"2026-12-22T05:05:47Z","content":"The user changed setting `Model Selection` from None to Poisoned Model"}
        """)
        suite.expect(reader.parse(tool, state: &state, now: now) == [.turnActive(Date(timeIntervalSince1970: 1_797_915_947))]
                        && state.model == "gemini-4-hydrogen-high",
                     "a tool result keeps the turn alive without decoding its content")

        // CHECKPOINT keeps tokens with requests == 0 so response counts are not inflated.
        let checkpoint = line("""
        {"step_index":4,"source":"SYSTEM","type":"CHECKPOINT","status":"DONE","created_at":"2026-12-22T05:05:48Z","input_tokens":40000,"cache_read_tokens":160,"output_tokens":1700,"content":"# Resuming"}
        """)
        let checkpointEntries = reader.parse(checkpoint, state: &state, now: now)
        guard case .usage(let checkpointKey, let checkpointRecord, _) = checkpointEntries.last else {
            suite.expect(false, "a checkpoint yields its usage"); return
        }
        suite.expect(checkpointKey == "antigravity:conv-1:checkpoint:4"
                        && checkpointRecord.requests == 0
                        && checkpointRecord.tokens == AgentTokens(input: 40000, cacheWrite: 0, cacheRead: 160, output: 1700, reasoning: 0)
                        && checkpointRecord.model.isEmpty,
                     "a compaction checkpoint keeps its counts with zero requests and without claiming a model")

        let final = line("""
        {"step_index":5,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-22T05:05:49Z","model":"gemini-4-hydrogen-high","input_tokens":100,"cache_read_tokens":0,"output_tokens":9,"content":"Done"}
        """)
        let finalEntries = reader.parse(final, state: &state, now: now)
        suite.expect(finalEntries.contains { if case .usage = $0 { return true } else { return false } }
                        && finalEntries.last == .turnSettled(Date(timeIntervalSince1970: 1_797_915_949), finishes: true)
                        && state.turnOpen && state.antigravityFinalDate == Date(timeIntervalSince1970: 1_797_915_949),
                     "a planner response without tool calls settles a final-looking turn until it stays quiet")

        // A new prompt while a previous turn was left open WITHOUT a final response closes it uncompleted.
        let openTool = line("""
        {"step_index":6,"source":"MODEL","type":"GENERIC","status":"DONE","created_at":"2026-12-22T05:05:50Z"}
        """)
        _ = reader.parse(openTool, state: &state, now: now)
        suite.expect(state.antigravityFinalDate == nil && state.turnOpen, "activity clears pending final date")
        let nextPrompt = line("""
        {"step_index":7,"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE","created_at":"2026-12-22T05:06:00Z"}
        """)
        let nextEntries = reader.parse(nextPrompt, state: &state, now: now)
        suite.expect(nextEntries.first == .turnEnded(Date(timeIntervalSince1970: 1_797_915_960), completed: false, duration: nil),
                     "a new prompt while a previous turn never replied closes it uncompleted")

        let error = line("""
        {"step_index":8,"source":"MODEL","type":"PLANNER_RESPONSE","status":"ERROR","created_at":"2026-12-22T05:06:02Z","model":"gemini-4-hydrogen-high","error":"stream reading error"}
        """)
        suite.expect(reader.parse(error, state: &state, now: now)
                        == [.turnSettled(Date(timeIntervalSince1970: 1_797_915_962), finishes: false)] && state.turnOpen,
                     "an errored planner response waits for a retry instead of ending its turn at once")
    }

    private static func turns(_ suite: TestSuite) {
        let log = Log()
        log.feed(#"{"step_index":0,"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE","created_at":"2026-12-22T09:59:00Z"}"#)
        suite.expect(log.store.live.count == 1 && log.store.live.first?.started == log.now.addingTimeInterval(-60),
                     "an Antigravity prompt shows as a live session")
        log.feed(#"{"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-22T09:59:10Z","model":"gemini-4-hydrogen-high","input_tokens":1000,"cache_read_tokens":200,"output_tokens":50,"tool_calls":[{"name":"run_command","args":{}}]}"#)
        suite.expect(log.store.live.first?.tokens.total == 1250 && log.store.live.first?.model == "gemini-4-hydrogen-high",
                     "planner tokens accumulate on the live turn")
        log.feed(#"{"step_index":2,"source":"MODEL","type":"GENERIC","status":"RUNNING","created_at":"2026-12-22T09:59:20Z"}"#)
        suite.expect(log.store.live.first?.lastActivity == log.now.addingTimeInterval(-40),
                     "a running tool advances the live turn's activity")
        let events = log.feed(#"{"step_index":3,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-22T09:59:30Z","model":"gemini-4-hydrogen-high","input_tokens":800,"cache_read_tokens":300,"output_tokens":20}"#)
        suite.expect(events.isEmpty && log.store.live.count == 1 && log.store.live.first?.tokens.total == 2370,
                     "a final-looking reply settles the live turn without ending it at once")
        suite.expect(!log.feed(#"{"step_index":4,"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE","created_at":"2026-12-22T09:59:40Z"}"#).isEmpty && log.store.live.count == 1,
                     "a new prompt closes a settled Antigravity turn with one completion notice")
        fragmentedTurns(suite)
        errorRetry(suite)
    }

    private static func fragmentedTurns(_ suite: TestSuite) {
        let log = Log()
        log.feed(#"{"step_index":0,"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE","created_at":"2026-12-22T09:59:00Z"}"#)
        log.feed(#"{"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-22T09:59:05Z","model":"gemini-3.5-flash","input_tokens":1000,"cache_read_tokens":200,"output_tokens":50,"tool_calls":[{"name":"run_command","args":{}}]}"#)
        log.feed(#"{"step_index":2,"source":"MODEL","type":"GENERIC","status":"DONE","created_at":"2026-12-22T09:59:10Z"}"#)
        log.feed(#"{"step_index":3,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-22T09:59:15Z","model":"gemini-3.5-flash","input_tokens":800,"cache_read_tokens":300,"output_tokens":20}"#)
        log.feed(#"{"step_index":4,"source":"SYSTEM","type":"SYSTEM_MESSAGE","status":"DONE","created_at":"2026-12-22T09:59:20Z"}"#)
        let continued = log.feed(#"{"step_index":5,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-22T09:59:21Z","model":"gemini-3.5-flash","input_tokens":500,"cache_read_tokens":100,"output_tokens":10,"tool_calls":[{"name":"run_command","args":{}}]}"#)
        suite.expect(continued.isEmpty && log.store.live.count == 1 && log.store.live.first?.tokens.total == 2980,
                     "a system message and continuation planner stay in the same turn")
        log.feed(#"{"step_index":6,"source":"MODEL","type":"GENERIC","status":"DONE","created_at":"2026-12-22T09:59:25Z"}"#)
        log.feed(#"{"step_index":7,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-22T09:59:30Z","model":"gemini-3.5-flash","input_tokens":400,"cache_read_tokens":50,"output_tokens":5}"#)
        suite.expect(log.store.finishSettledAntigravityTurns(now: log.now.addingTimeInterval(-1)).isEmpty
                        && log.store.live.count == 1,
                     "the settled turn stays live until its quiet window passes")
        let reported = log.store.finishSettledAntigravityTurns(now: log.now)
        suite.expect(reported == [.finished(provider: .antigravity, duration: 30, cost: 0, tokens: 3435, project: "")]
                        && log.store.live.isEmpty && log.store.waiting.count == 1,
                     "one quiet-window completion reports the whole fragmented turn")
        log.feed(#"{"step_index":8,"source":"SYSTEM","type":"SYSTEM_MESSAGE","status":"DONE","created_at":"2026-12-22T10:00:05Z"}"#)
        log.feed(#"{"step_index":9,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-22T10:00:05Z","model":"gemini-3.5-flash","input_tokens":50,"output_tokens":5}"#)
        suite.expect(log.store.finishSettledAntigravityTurns(now: log.now.addingTimeInterval(35)).isEmpty,
                     "a resumed turn after a reported finish does not send a duplicate completion notice")
    }

    private static func errorRetry(_ suite: TestSuite) {
        let log = Log()
        log.feed(#"{"step_index":0,"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE","created_at":"2026-12-22T09:59:00Z"}"#)
        let error = log.feed(#"{"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"ERROR","created_at":"2026-12-22T09:59:05Z","model":"gemini-3.5-flash","input_tokens":100,"output_tokens":5,"error":"stream reading error"}"#)
        suite.expect(error.isEmpty && log.store.live.count == 1 && log.store.live.first?.tokens.total == 105,
                     "an errored planner response keeps its tokens and waits for the CLI retry")
        log.feed(#"{"step_index":2,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-22T09:59:06Z","model":"gemini-3.5-flash","input_tokens":200,"output_tokens":10}"#)
        let reported = log.store.finishSettledAntigravityTurns(now: Date(timeIntervalSince1970: 1_797_933_576))
        if case .finished(_, _, _, let tokens, _) = reported.first {
            suite.expect(tokens == 315 && log.store.records.count == 2,
                         "a retry after an error finishes the same turn once with all tokens")
        } else { suite.expect(false, "the retried turn reports completion") }
    }

    private static func archive(_ suite: TestSuite) {
        let log = Log()
        log.feed(#"{"step_index":0,"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE","created_at":"2026-12-22T09:59:00Z"}"#)
        log.feed(#"{"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-22T09:59:10Z","model":"gemini-4-neon-high","input_tokens":100,"output_tokens":10}"#)
        guard log.store.finishSettledAntigravityTurns(now: log.now).count == 1 else {
            suite.expect(false, "the Antigravity archive fixture finishes its turn")
            return
        }
        // Antigravity quota limits must stay in memory only and never be archived.
        let reading = AgentLimits(provider: .antigravity, windows: [
            AgentLimitWindow(id: "antigravity.gemini-weekly", kind: .weekly, minutes: 10_080,
                             scope: nil, usedPercent: 79.5, resetsAt: log.now.addingTimeInterval(3600))
        ], observedAt: log.now, source: .account)
        log.store.updateLimits(reading)
        suite.expect(log.store.limits[.antigravity] != nil && log.store.saved.limits.isEmpty,
                     "Antigravity account limits remain in memory and are excluded from the archive")

        let final = Date(timeIntervalSince1970: 1_797_933_570)
        let cursor = AgentLogCursor(path: log.path, provider: .antigravity)
        cursor.state.antigravityFinalDate = final
        cursor.state.antigravityNamedWorkspace = "vorssaint-utils"
        cursor.state.antigravitySubagent = true
        cursor.state.antigravityRoot = "parent-1"
        cursor.state.adoptAntigravityModel("gemini-4-neon-high", at: final)
        let contents = AgentUsageArchive.Contents(providers: [.antigravity], store: log.store.saved,
                                                  cursors: [cursor.saved])
        let build = "antigravity-archive-test"
        guard let decoded = AgentUsageArchive.decode(AgentUsageArchive.encode(contents, build: build), build: build) else {
            suite.expect(false, "the Antigravity archive round trips")
            return
        }
        let restored = decoded.cursors.first?.state
        suite.expect(restored?.antigravityFinalDate == final
                        && restored?.antigravityNamedWorkspace == "vorssaint-utils"
                        && restored?.antigravitySubagent == true
                        && restored?.antigravityRoot == "parent-1"
                        && restored?.antigravityModels.count == 1
                        && decoded.store.notified == contents.store.notified && !decoded.store.notified.isEmpty
                        && decoded.store.limits.isEmpty,
                     "Antigravity turn/subagent state survives the archive while quota limits stay out of disk")
    }

    private static func quota(_ suite: TestSuite) {
        suite.expect(AgentAntigravityServer.failure(for: "You are not logged into Antigravity.") == .needsSignIn
                        && AgentAntigravityServer.failure(for: "Authentication required. Please visit the URL to log in:") == .needsSignIn
                        && AgentAntigravityServer.failure(for: "RESOURCE_EXHAUSTED: rate limit") == .rateLimited
                        && AgentAntigravityServer.failure(for: "HTTP 429: too many requests") == .rateLimited
                        && AgentAntigravityServer.failure(for: "unknown flag --print-timeout") == .outdated
                        && AgentAntigravityServer.failure(for: "flags provided but not defined: -gemini_dir") == .outdated,
                     "the CLI's failures are told apart for their different waits")
        suite.expect(AgentAntigravityServer.parseVersion("1.5.9") == [1, 5, 9]
                        && AgentAntigravityServer.parseVersion("Antigravity CLI v1.1.11 (abc)") == [1, 1, 11]
                        && AgentAntigravityServer.isSupportedVersion([1, 1, 11])
                        && !AgentAntigravityServer.isSupportedVersion([1, 1, 10]),
                     "CLI version gating enforces 1.1.11 minimum")
        suite.expect(AgentAntigravityServer.interval(after: nil, pageVisible: true) == 60
                        && AgentAntigravityServer.interval(after: nil, pageVisible: false) == 300
                        && AgentAntigravityServer.interval(after: .needsSignIn, pageVisible: true) == 1800
                        && AgentAntigravityServer.interval(after: .unreachable, repeated: 3, pageVisible: true) == 1200,
                     "quota checks follow the same visible, background and backoff cadences as Claude's")

        let observed = Date(timeIntervalSince1970: 1_797_967_800) // 2026-12-22T19:30:00Z
        // Live multi-group CLI shape containing BOTH response text AND command.data.groups
        let liveMultiGroup = Data(#"""
        {"conversation_id":"","status":"SUCCESS","response":"Gemini Models\tWeekly Limit Remaining\t20%\t2026-12-25T03:39:15Z\nGemini Models\tFive Hour Limit Remaining\t97%\t2026-12-23T19:05:13Z\nClaude and GPT models\tWeekly Limit Remaining\t0%\t2026-12-24T13:24:58Z\nClaude and GPT models\tFive Hour Limit Remaining\tdisabled\t\n","num_turns":0,"command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-weekly","name":"Weekly Limit Remaining","window":"weekly","remaining_fraction":0.2045,"reset_time":"2026-12-25T03:39:15Z"},{"id":"gemini-5h","name":"Five Hour Limit Remaining","window":"5h","remaining_fraction":0.9715,"reset_time":"2026-12-23T19:05:13Z"}]},{"name":"Claude and GPT models","buckets":[{"id":"3p-weekly","name":"Weekly Limit Remaining","window":"weekly","remaining_fraction":0,"reset_time":"2026-12-24T13:24:58Z"},{"id":"3p-5h","name":"Five Hour Limit Remaining","window":"5h","disabled":true,"remaining_fraction":1}]}]}}}
        """#.utf8)
        if case .success(let summary) = AgentAntigravityServer.parse(liveMultiGroup, observed: observed) {
            let windows = summary.limits.windows
            suite.expect(windows.count == 3, "disabled 3p-5h bucket is skipped leaving 3 live windows")
            let gemWeek = windows.first { $0.kind == .weekly && $0.scope == nil }
            let gem5h = windows.first { $0.kind == .session && $0.scope == nil }
            let claudeWeek = windows.first { $0.kind == .weekly && $0.scope == "Claude/GPT" }
            suite.expect(gemWeek != nil && abs((gemWeek?.usedPercent ?? 0) - 79.55) < 0.01
                            && gem5h != nil && abs((gem5h?.usedPercent ?? 0) - 2.85) < 0.01
                            && claudeWeek != nil && abs((claudeWeek?.usedPercent ?? 0) - 100) < 0.01,
                         "structured command.data.groups wins over flat text, preserving precision and per-group scopes")
            // Chosen weekly focus stays on plan-wide Gemini; binding picks tighter Claude/GPT.
            let chosen = NotchAgentSupport.focusedLimit(summary.limits, focus: .weekly, now: observed)
            let tightest = NotchAgentSupport.focusedLimit(summary.limits, focus: .mostUsed, now: observed)
            suite.expect(chosen?.scope == nil && abs((chosen?.usedPercent ?? 0) - 79.55) < 0.01
                            && tightest?.scope == "Claude/GPT" && abs((tightest?.usedPercent ?? 0) - 100) < 0.01,
                         "weekly focus selects Gemini while most-used highlights the scoped Claude/GPT pool")
        } else { suite.expect(false, "the live multi-group CLI response parses") }

        // Tab-separated text fallback also preserves per-group scopes
        let tabText = "Gemini Models\tWeekly Limit Remaining\t20%\t2026-12-25T03:39:15Z\nClaude and GPT models\tWeekly Limit Remaining\t0%\t2026-12-24T13:24:58Z\n"
        if case .success(let reading) = AgentAntigravityServer.limits(fromResponse: tabText, observed: observed) {
            suite.expect(reading.windows.count == 2
                            && reading.windows.first?.scope == nil
                            && reading.windows.last?.scope == "Claude/GPT",
                         "tab-separated text fallback preserves group scopes")
        } else { suite.expect(false, "tab-separated text fallback parses") }

        // Huge duration values are bounded and cannot overflow Int
        let huge = "999999999999999999h limit  10% used  resets in 999999999999h\n15-hour limit  30% used  resets in 2h 30m\n"
        if case .success(let bounded) = AgentAntigravityServer.limits(fromResponse: huge, observed: observed) {
            suite.expect(bounded.windows.count == 2 && bounded.windows[0].minutes == nil
                            && bounded.windows[1].kind == .other && bounded.windows[1].minutes == 900,
                         "oversized durations stay bounded without overflow and 15h is not misclassified as 5h")
        } else { suite.expect(false, "bounded duration report parses") }

        // Expired reset_time is filtered out
        let expired = Data(#"{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"old","window":"5h","remaining_fraction":0.5,"reset_time":"2026-12-22T18:00:00Z"},{"id":"fresh","window":"weekly","remaining_fraction":0.7,"reset_time":"2026-12-29T00:00:00Z"}]}]}}}"#.utf8)
        if case .success(let summary) = AgentAntigravityServer.parse(expired, observed: observed) {
            suite.expect(summary.limits.windows.count == 1 && summary.limits.windows.first?.kind == .weekly,
                         "already-expired quota buckets are dropped")
        } else { suite.expect(false, "mixed expired/fresh quota parses") }

        // Environment sanitization and ~/.gemini/bin/agy + fake CLI end-to-end check
        let environment = AgentAntigravityServer.environment(
            for: URL(fileURLWithPath: "/tmp/agy"),
            home: URL(fileURLWithPath: "/Users/me"),
            base: ["HOME": "/Users/me", "PATH": "/usr/bin:/bin", "GEMINI_API_KEY": "secret",
                   "ANTIGRAVITY_OAUTH_TOKEN": "secret", "HTTPS_PROXY": "http://proxy"])
        suite.expect(environment["GEMINI_API_KEY"] == nil && environment["ANTIGRAVITY_OAUTH_TOKEN"] == nil
                        && environment["HOME"] == "/Users/me" && environment["HTTPS_PROXY"] == "http://proxy"
                        && environment["AGY_CLI_DISABLE_AUTO_UPDATE"] == "true",
                     "a quota check strips credentials, disables auto-update, and keeps HOME and proxy")

        let folder = FileManager.default.temporaryDirectory.appending(path: "antigravity-bin-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let paths = AgentAntigravityServer.candidates(home: folder, searchPath: "", appURLs: []).map(\.path)
        suite.expect(paths.first == folder.appending(path: ".gemini/bin/agy").standardizedFileURL.path
                        && paths.contains(folder.appending(path: ".local/bin/agy").standardizedFileURL.path)
                        && paths.contains("/opt/homebrew/bin/agy"),
                     "CLI discovery checks ~/.gemini/bin/agy and ~/.local/bin/agy ahead of Homebrew")
        let geminiBin = folder.appending(path: ".gemini/bin")
        let cli = geminiBin.appending(path: "agy")
        let capture = folder.appending(path: "captured-args.txt")
        do {
            try FileManager.default.createDirectory(at: geminiBin, withIntermediateDirectories: true)
            let script = """
            #!/bin/sh
            if [ "$1" = "--version" ]; then
              printf '%s\\n' 'agy 1.5.9'
              exit 0
            fi
            printf '%s\\n' "$PWD" > "\(capture.path)"
            printf '%s\\n' "$@" >> "\(capture.path)"
            printf '%s\\n' '{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-5h","window":"5h","remaining_fraction":0.8}]}]}}}'
            """
            try Data(script.utf8).write(to: cli)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)
        } catch { suite.expect(false, "fake Antigravity CLI written: \(error)"); return }
        suite.expect(AgentAntigravityServer.executable(home: folder, searchPath: "", appURLs: [])?.path == cli.path,
                     "the CLI is discovered in ~/.gemini/bin/agy")
        let request = AgentAntigravityServer.Request()
        let result = request.run(cli, environment: AgentAntigravityServer.environment(for: cli, home: folder))
        if case .success(let summary) = result {
            suite.expect(summary.limits.windows.count == 1 && summary.limits.windows.first?.kind == .session
                            && abs((summary.limits.windows.first?.usedPercent ?? 0) - 20) < 0.001,
                         "version-gated check runs the CLI and keeps the reported window")
        } else { suite.expect(false, "fake CLI passes version gate and answers /usage") }
        let capturedRaw = (try? String(contentsOf: capture, encoding: .utf8)) ?? ""
        let capturedLines = capturedRaw.split(whereSeparator: \.isNewline).map(String.init)
        func canonical(_ path: String) -> String {
            let trimmed = path.hasPrefix("/private/") ? String(path.dropFirst("/private".count)) : path
            return URL(fileURLWithPath: trimmed).standardizedFileURL.path
        }
        let isolatedPath = capturedLines.first ?? ""
        let canonicalArgDir = capturedLines.count > 2 ? canonical(capturedLines[2]) : ""
        let canonicalPwd = canonical(isolatedPath)
        suite.expect(capturedLines.count >= 8
                        && capturedLines[1] == "--gemini_dir"
                        && capturedLines[3] == "--app_data_dir" && capturedLines[4] == "isolated"
                        && capturedLines[5] == "--log-file",
                     "the quota check passes --gemini_dir, --app_data_dir isolated and --log-file")
        suite.expect(canonicalArgDir == canonicalPwd
                        && !canonicalPwd.isEmpty
                        && !canonicalPwd.hasPrefix(canonical(folder.path))
                        && !FileManager.default.fileExists(atPath: isolatedPath),
                     "the quota check runs inside the isolated temp dir and deletes it when finished")
    }

    private static func pricingAndMixed(_ suite: TestSuite) {
        let shipped = AgentPricing.list
        suite.expect(!shipped.gemini.isEmpty,
                     "the bundled price list ships with Google Gemini model rates")
        let neonPrice = AgentPricing.price(for: "gemini-4-neon-high", in: shipped)
        let pickerPrice = AgentPricing.price(for: "Gemini Neon (High)", in: shipped)
        suite.expect(neonPrice?.input == 3 && neonPrice?.output == 15 && pickerPrice == neonPrice,
                     "Gemini 4 Neon prices from both transcript IDs and picker labels")
        let unpriced = AgentPricing.price(for: "gemini-3.5-flash", in: shipped)
        suite.expect(unpriced == nil, "models with no published price stay unpriced")
        suite.expect(AgentPricing.displayName("gemini-4-neon-high") == "Gemini 4 Neon High"
                        && AgentPricing.displayName("gemini-2.5-pro") == "Gemini 2.5 Pro"
                        && AgentPricing.displayName("gemini-3.5-flash-lite") == "Gemini 3.5 Flash-Lite",
                     "Gemini model identifiers format cleanly for the Models card")

        // Unpriced live Gemini turn shows unavailable/partial cost in strip readout instead of $0.00.
        let now = Date(timeIntervalSince1970: 1_797_933_600)
        var unpricedSnap = AgentUsageSnapshot(loaded: true)
        unpricedSnap.live = [
            AgentLiveSession(id: "g1", provider: .gemini, started: now.addingTimeInterval(-30), lastActivity: now,
                             model: "gemini-3.5-flash", project: "app",
                             tokens: AgentTokens(input: 1000, output: 100), cost: 0)
        ]
        let alone = NotchAgentSupport.stripReading(unpricedSnap, readout: .cost, display: .remaining, now: now)
        suite.expect(alone == "—", "an unpriced live Gemini turn shows a dash rather than $0.00")
        unpricedSnap.live.append(
            AgentLiveSession(id: "c1", provider: .claude, started: now.addingTimeInterval(-20), lastActivity: now,
                             model: "claude-sonnet-5-5", project: "app",
                             tokens: AgentTokens(input: 1000, output: 100), cost: 0.25)
        )
        let combined = NotchAgentSupport.stripReading(unpricedSnap, readout: .cost, display: .remaining, now: now)
        suite.expect(combined.hasPrefix("≥ "), "an unpriced live turn alongside a priced turn marks the strip cost partial")
    }

    private static func settings(_ suite: TestSuite) {
        suite.expect(AgentProvider.antigravity.displayName == "Antigravity"
                        && AgentProvider.antigravity.reportsLimits
                        && AgentProvider.gemini.displayName == "Gemini CLI"
                        && !AgentProvider.gemini.reportsLimits,
                     "Antigravity is metered with limits and Gemini CLI is local-only without limits")
        suite.expect(NotchAgentSupport.key(for: .antigravity) == DefaultsKey.notchAgentsAntigravity
                        && NotchAgentSupport.key(for: .gemini) == DefaultsKey.notchAgentsGemini
                        && Defaults.registeredDefaults[DefaultsKey.notchAgentsAntigravity] as? Bool == true
                        && Defaults.registeredDefaults[DefaultsKey.notchAgentsGemini] as? Bool == true,
                     "both Antigravity and Gemini CLI are on by default with dedicated preference keys")

        let tiles = NotchAgentSupport.tiles(cards: [.limits, .live], providers: [.antigravity, .gemini])
        suite.expect(tiles.count == 2 && tiles.first == NotchAgentTile(card: .limits, provider: .antigravity),
                     "Antigravity gets a limits card while Gemini CLI shares the activity/usage cards")
    }
}
