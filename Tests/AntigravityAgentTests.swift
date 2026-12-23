// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Antigravity: its brain transcripts, roots, the quota CLI report and the
/// settings a provider brings.
enum AntigravityAgentTests {
    private static func line(_ json: String) -> Data { Data(json.utf8) }

    private final class Log {
        let now = AgentTimestamp.parse("2026-12-22T10:00:00Z")!
        var state = AgentLogState()
        let store = AgentUsageStore()
        let path = "/Users/me/.gemini/antigravity/brain/conv-1/.system_generated/logs/transcript.jsonl"

        init() { store.reportsTransitions = true }

        @discardableResult
        func feed(_ json: String) -> [AgentUsageEvent] {
            let entries = AgentLogParser.parseAntigravity(line(json), state: &state, now: now)
            return store.apply(entries, file: path, provider: .antigravity, tracksTurns: true, modified: now, now: now)
        }
    }

    static func run(_ suite: TestSuite) {
        roots(suite)
        parsing(suite)
        turns(suite)
        archive(suite)
        quota(suite)
        settings(suite)
    }

    private static func roots(_ suite: TestSuite) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "antigravity-roots-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let relative = [".gemini/antigravity/brain", ".gemini/antigravity-ide/brain", ".gemini/antigravity-cli/brain"]
        // The three brain folders exist before discovery, as they do on a Mac
        // that has Antigravity installed.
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

    private static func parsing(_ suite: TestSuite) {
        let now = Date(timeIntervalSince1970: 0)
        var state = AgentLogState()
        state.session = "conv-1"
        let reader = AgentProvider.antigravity.reader
        suite.expect(reader.provider == .antigravity && !reader.readsFullHistoryFirst,
                     "Antigravity resolves to its own reader without a filtered history pass")

        let user = line("""
        {"step_index":0,"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE","created_at":"2026-12-22T05:05:45Z","content":"<USER_REQUEST>\\nhi\\n</USER_REQUEST>"}
        """)
        let began = Date(timeIntervalSince1970: 1_797_915_945)
        suite.expect(reader.parse(user, state: &state, now: now) == [.turnBegan(began)] && state.turnOpen,
                     "an Antigravity prompt opens its turn")

        let reply = line("""
        {"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-22T05:05:46Z","model":"gemini-4-hydrogen-high","input_tokens":19395,"cache_read_tokens":1200,"output_tokens":14,"content":"Hello","tool_calls":[{"name":"run_command","args":{}}]}
        """)
        let entries = reader.parse(reply, state: &state, now: now)
        suite.expect(entries.count == 2 && entries[0] == .turnActive(Date(timeIntervalSince1970: 1_797_915_946))
                        && state.model == "gemini-4-hydrogen-high" && state.turnOpen,
                     "a planner response that asks for tools counts as activity")
        guard case .usage(let key, let record, let billable) = entries.last else {
            suite.expect(false, "a planner response yields its usage"); return
        }
        suite.expect(key == "antigravity:conv-1:1" && record.provider == .antigravity
                        && record.tokens == AgentTokens(input: 19395, cacheWrite: 0, cacheRead: 1200, output: 14, reasoning: 0)
                        && record.model == "gemini-4-hydrogen-high" && record.session == "conv-1"
                        && record.date == Date(timeIntervalSince1970: 1_797_915_946)
                        && billable.tokens == record.tokens,
                     "a planner response keeps its uncached input, cached input and output tokens")
        suite.expect(record.cost == nil, "a model missing from the price list carries no list cost")

        let tool = line("""
        {"step_index":2,"source":"MODEL","type":"GENERIC","status":"DONE","created_at":"2026-12-22T05:05:47Z","content":"Created At: ..."}
        """)
        suite.expect(reader.parse(tool, state: &state, now: now) == [.turnActive(Date(timeIntervalSince1970: 1_797_915_947))],
                     "a tool result keeps the turn alive")

        let checkpoint = line("""
        {"step_index":3,"source":"SYSTEM","type":"CHECKPOINT","status":"DONE","created_at":"2026-12-22T05:05:48Z","input_tokens":40000,"cache_read_tokens":160,"output_tokens":1700,"content":"# Resuming"}
        """)
        let checkpointEntries = reader.parse(checkpoint, state: &state, now: now)
        guard case .usage(let checkpointKey, let checkpointRecord, _) = checkpointEntries.last else {
            suite.expect(false, "a checkpoint yields its usage"); return
        }
        suite.expect(checkpointKey == "antigravity:conv-1:3"
                        && checkpointRecord.tokens == AgentTokens(input: 40000, cacheWrite: 0, cacheRead: 160, output: 1700, reasoning: 0)
                        && checkpointRecord.model.isEmpty,
                     "a compaction checkpoint keeps its counts without claiming a model")

        let final = line("""
        {"step_index":4,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-22T05:05:49Z","model":"gemini-4-hydrogen-high","input_tokens":100,"cache_read_tokens":0,"output_tokens":9,"content":"Done"}
        """)
        let finalEntries = reader.parse(final, state: &state, now: now)
        suite.expect(finalEntries.count == 2
                        && finalEntries.contains { if case .usage = $0 { return true } else { return false } }
                        && finalEntries.last == .turnSettled(Date(timeIntervalSince1970: 1_797_915_949), finishes: true)
                        && state.turnOpen && state.antigravityFinalDate == Date(timeIntervalSince1970: 1_797_915_949),
                     "a planner response without tool calls settles a final-looking turn until it stays quiet")

        let lateTool = line("""
        {"step_index":5,"source":"MODEL","type":"GENERIC","status":"DONE","created_at":"2026-12-22T05:05:50Z"}
        """)
        let system = line("""
        {"step_index":6,"source":"SYSTEM","type":"SYSTEM_MESSAGE","status":"DONE","created_at":"2026-12-22T05:05:51Z"}
        """)
        suite.expect(reader.parse(lateTool, state: &state, now: now) == [.turnActive(Date(timeIntervalSince1970: 1_797_915_950))]
                        && state.antigravityFinalDate == nil && state.turnOpen
                        && reader.parse(system, state: &state, now: now).isEmpty,
                     "a tool result or system message after a final-looking reply keeps the turn alive")

        let error = line("""
        {"step_index":7,"source":"MODEL","type":"PLANNER_RESPONSE","status":"ERROR","created_at":"2026-12-22T05:05:52Z","model":"gemini-4-hydrogen-high","error":"stream reading error"}
        """)
        _ = reader.parse(user, state: &state, now: now)
        suite.expect(reader.parse(error, state: &state, now: now)
                        == [.turnSettled(Date(timeIntervalSince1970: 1_797_915_952), finishes: false)] && state.turnOpen,
                     "an errored planner response waits for a retry instead of ending its turn at once")

        let subagent = line("""
        {"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-22T05:05:53Z","model":"gemini-4-hydrogen-high","input_tokens":50,"cache_read_tokens":0,"output_tokens":5,"tool_calls":[{"name":"generate_image","args":{}}]}
        """)
        var child = AgentLogState()
        child.session = "sub-1"
        let childEntries = reader.parse(subagent, state: &child, now: now)
        suite.expect(childEntries.first == .turnBegan(Date(timeIntervalSince1970: 1_797_915_953)) && child.turnOpen
                        && childEntries.contains { if case .usage = $0 { return true } else { return false } },
                     "a subagent transcript, which begins without a prompt, still opens its turn")

        let ignored = line(#"{"step_index":9,"source":"SYSTEM","type":"ERROR_MESSAGE","status":"DONE","created_at":"2026-12-22T05:05:54Z","error":"API error"}"#)
        suite.expect(reader.parse(ignored, state: &child, now: now).isEmpty && child.turnOpen,
                     "an error notice neither starts nor ends a turn")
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
        suite.expect(log.feed(#"{"step_index":0,"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE","created_at":"2026-12-22T09:59:00Z"}"#).isEmpty
                        && log.store.records.count == 2,
                     "re-reading a step merges instead of repeating its usage")
        fragmentedTurns(suite)
        normalCompletion(suite)
        errorRetry(suite)
    }

    private static func fragmentedTurns(_ suite: TestSuite) {
        let log = Log()
        log.feed(#"{"step_index":0,"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE","created_at":"2026-12-22T09:59:00Z"}"#)
        log.feed(#"{"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-22T09:59:05Z","model":"gemini-4-hydrogen-high","input_tokens":1000,"cache_read_tokens":200,"output_tokens":50,"tool_calls":[{"name":"run_command","args":{}}]}"#)
        log.feed(#"{"step_index":2,"source":"MODEL","type":"GENERIC","status":"DONE","created_at":"2026-12-22T09:59:10Z"}"#)
        log.feed(#"{"step_index":3,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-22T09:59:15Z","model":"gemini-4-hydrogen-high","input_tokens":800,"cache_read_tokens":300,"output_tokens":20}"#)
        suite.expect(log.store.live.count == 1 && log.store.live.first?.tokens.total == 2370,
                     "a final-looking reply keeps the turn live while its quiet window runs")
        log.feed(#"{"step_index":4,"source":"SYSTEM","type":"SYSTEM_MESSAGE","status":"DONE","created_at":"2026-12-22T09:59:20Z"}"#)
        let continued = log.feed(#"{"step_index":5,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-22T09:59:21Z","model":"gemini-4-hydrogen-high","input_tokens":500,"cache_read_tokens":100,"output_tokens":10,"tool_calls":[{"name":"run_command","args":{}}]}"#)
        suite.expect(continued.isEmpty && log.store.live.count == 1 && log.store.live.first?.tokens.total == 2980,
                     "a system message and continuation planner stay in the same turn")
        log.feed(#"{"step_index":6,"source":"MODEL","type":"GENERIC","status":"DONE","created_at":"2026-12-22T09:59:25Z"}"#)
        let finishedEvents = log.feed(#"{"step_index":7,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-22T09:59:30Z","model":"gemini-4-hydrogen-high","input_tokens":400,"cache_read_tokens":50,"output_tokens":5}"#)
        suite.expect(finishedEvents.isEmpty && log.store.live.count == 1
                        && log.store.live.first?.tokens.total == 3435 && log.store.records.count == 4,
                     "the fragmented transcript accumulates all planner responses in one turn")
        suite.expect(log.store.finishSettledAntigravityTurns(now: log.now.addingTimeInterval(-1)).isEmpty
                        && log.store.live.count == 1,
                     "the settled turn stays live until its quiet window passes")
        let reported = log.store.finishSettledAntigravityTurns(now: log.now)
        suite.expect(reported == [.finished(provider: .antigravity, duration: 30, cost: 0, tokens: 3435, project: "")]
                        && log.store.live.isEmpty && log.store.waiting.count == 1,
                     "one quiet-window completion reports the whole fragmented turn")
        log.feed(#"{"step_index":8,"source":"SYSTEM","type":"SYSTEM_MESSAGE","status":"DONE","created_at":"2026-12-22T10:00:05Z"}"#)
        let resumed = log.feed(#"{"step_index":9,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-22T10:00:05Z","model":"gemini-4-hydrogen-high","input_tokens":50,"output_tokens":5}"#)
        suite.expect(resumed.isEmpty && log.store.live.count == 1 && log.store.live.first?.tokens.total == 3490,
                     "a late system-message continuation resumes the same turn without notifying again")
        suite.expect(log.store.finishSettledAntigravityTurns(now: log.now.addingTimeInterval(35)).isEmpty
                        && log.store.live.isEmpty && log.store.waiting.count == 1,
                     "a resumed turn after a reported finish does not send a duplicate completion notice")
        suite.expect(log.feed(#"{"step_index":10,"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE","created_at":"2026-12-22T10:00:40Z"}"#).isEmpty
                        && log.store.live.count == 1 && log.store.waiting.isEmpty,
                     "the next prompt clears the finished turn without a second completion notice")
    }

    private static func normalCompletion(_ suite: TestSuite) {
        let log = Log()
        log.feed(#"{"step_index":0,"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE","created_at":"2026-12-22T09:59:00Z"}"#)
        let events = log.feed(#"{"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-22T09:59:10Z","model":"gemini-4-hydrogen-high","input_tokens":100,"output_tokens":10}"#)
        suite.expect(events.isEmpty && log.store.live.count == 1,
                     "a normal single final answer keeps the live turn until it stays quiet")
        suite.expect(log.store.finishSettledAntigravityTurns(now: Date(timeIntervalSince1970: 1_797_933_579)).isEmpty
                        && log.store.live.count == 1,
                     "the settled turn stays live until its quiet window passes")
        let reported = log.store.finishSettledAntigravityTurns(now: Date(timeIntervalSince1970: 1_797_933_580))
        suite.expect(reported.count == 1 && log.store.live.isEmpty,
                     "a normal single final answer reports one completion after its quiet window")
        if case .finished(let provider, let duration, _, let tokens, _) = reported.first {
            suite.expect(provider == .antigravity && duration == 10 && tokens == 110,
                         "the normal completion carries the prompt's duration and tokens")
        } else { suite.expect(false, "the normal completion produces a finished event") }
    }

    private static func errorRetry(_ suite: TestSuite) {
        let log = Log()
        log.feed(#"{"step_index":0,"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE","created_at":"2026-12-22T09:59:00Z"}"#)
        let error = log.feed(#"{"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"ERROR","created_at":"2026-12-22T09:59:05Z","model":"gemini-4-hydrogen-high","input_tokens":100,"output_tokens":5,"error":"stream reading error"}"#)
        suite.expect(error.isEmpty && log.store.live.count == 1 && log.store.live.first?.tokens.total == 105,
                     "an errored planner response keeps its tokens and waits for the CLI retry")
        log.feed(#"{"step_index":2,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-22T09:59:06Z","model":"gemini-4-hydrogen-high","input_tokens":200,"output_tokens":10}"#)
        let reported = log.store.finishSettledAntigravityTurns(now: Date(timeIntervalSince1970: 1_797_933_576))
        suite.expect(reported.count == 1 && log.store.records.count == 2,
                     "a retry after an error finishes the same turn once")
        if case .finished(_, _, _, let tokens, _) = reported.first {
            suite.expect(tokens == 315, "the retry turn counts both the errored and completed responses")
        } else { suite.expect(false, "the retried turn reports completion") }
    }

    private static func archive(_ suite: TestSuite) {
        let log = Log()
        log.feed(#"{"step_index":0,"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE","created_at":"2026-12-22T09:59:00Z"}"#)
        log.feed(#"{"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-22T09:59:10Z","model":"gemini-4-hydrogen-high","input_tokens":100,"output_tokens":10}"#)
        guard log.store.finishSettledAntigravityTurns(now: log.now).count == 1 else {
            suite.expect(false, "the Antigravity archive fixture finishes its turn")
            return
        }
        let final = Date(timeIntervalSince1970: 1_797_933_570)
        let cursor = AgentLogCursor(path: log.path, provider: .antigravity)
        cursor.state.antigravityFinalDate = final
        let contents = AgentUsageArchive.Contents(providers: [.antigravity], store: log.store.saved,
                                                  cursors: [cursor.saved])
        let build = "antigravity-archive-test"
        guard let decoded = AgentUsageArchive.decode(AgentUsageArchive.encode(contents, build: build), build: build) else {
            suite.expect(false, "the Antigravity archive round trips")
            return
        }
        suite.expect(decoded.cursors.first?.state.antigravityFinalDate == final
                        && decoded.store.notified == contents.store.notified && !decoded.store.notified.isEmpty
                        && decoded.store.waiting == contents.store.waiting,
                     "Antigravity's pending final reply and notified prompt survive the usage archive")
    }

    private static func quota(_ suite: TestSuite) {
        suite.expect(AgentAntigravityServer.failure(for: "You are not logged into Antigravity.") == .needsSignIn
                        && AgentAntigravityServer.failure(for: "RESOURCE_EXHAUSTED: rate limit") == .rateLimited
                        && AgentAntigravityServer.failure(for: "HTTP 429: too many requests") == .rateLimited
                        && AgentAntigravityServer.failure(for: "unknown variant") == .outdated,
                     "the CLI's failures are told apart for their different waits")
        suite.expect(AgentAntigravityServer.interval(after: nil, pageVisible: true) == 60
                        && AgentAntigravityServer.interval(after: nil, pageVisible: false) == 300
                        && AgentAntigravityServer.interval(after: .needsSignIn, pageVisible: true) == 1800
                        && AgentAntigravityServer.interval(after: .unreachable, repeated: 3, pageVisible: true) == 1200,
                     "quota checks follow the same visible, background and backoff cadences as Claude's")

        let failed = Data(#"{"conversation_id":"","status":"ERROR","response":"","error":"not signed in","finished_reason":"error"}"#.utf8)
        if case .failure(let failure) = AgentAntigravityServer.parse(failed) {
            suite.expect(failure == .needsSignIn, "an unauthenticated CLI answer is reported as needing sign-in")
        } else { suite.expect(false, "an error envelope never parses as limits") }
        let garbage = Data("Eligibility check failed: Proxy Authentication Required".utf8)
        suite.expect(AgentAntigravityServer.limits(fromResponse: "   ", observed: Date()).isFailure
                        && AgentAntigravityServer.limits(fromResponse: "nothing here", observed: Date()).isFailure,
                     "an unreadable usage answer is refused instead of producing windows")
        _ = garbage

        let observed = Date(timeIntervalSince1970: 1_797_967_800)
        let json = #"{"status":"OK","response":"{\"groups\":[{\"display_name\":\"Gemini Models\",\"buckets\":[{\"bucket_id\":\"gemini-5h\",\"display_name\":\"5-hour limit\",\"remaining_fraction\":0.72,\"reset_time\":\"2026-12-22T15:00:00Z\"},{\"bucket_id\":\"gemini-week\",\"display_name\":\"Weekly limit\",\"remaining_fraction\":0.4,\"reset_time\":\"2026-12-29T00:00:00Z\"}]}]}"}"#
        if case .success(let summary) = AgentAntigravityServer.parse(Data(json.utf8), observed: observed) {
            let windows = summary.limits.windows
            suite.expect(summary.limits.provider == .antigravity && summary.limits.source == .account
                            && summary.limits.observedAt == observed && windows.count == 2,
                         "a JSON quota report becomes an account reading")
            suite.expect(windows.first?.kind == .session && abs((windows.first?.usedPercent ?? 0) - 28) < 0.001
                            && windows.last?.kind == .weekly && abs((windows.last?.usedPercent ?? 0) - 60) < 0.001
                            && windows.first?.minutes == 300 && windows.last?.minutes == 10_080
                            && windows.first?.resetsAt == AgentTimestamp.parse("2026-12-22T15:00:00Z"),
                         "each quota bucket carries its window, share used and renewal time")
        } else { suite.expect(false, "a JSON quota envelope parses") }

        let text = "Gemini Models\n5-hour limit  72% remaining  resets in 3h 12m\nWeekly limit  40% used  resets at 2026-12-29T00:00:00Z\n"
        if case .success(let reading) = AgentAntigravityServer.limits(fromResponse: text, observed: observed) {
            let windows = reading.windows
            suite.expect(windows.count == 2 && windows.first?.kind == .session
                            && abs((windows.first?.usedPercent ?? 0) - 28) < 0.001
                            && windows.last?.kind == .weekly && abs((windows.last?.usedPercent ?? 0) - 40) < 0.001,
                         "a text usage report keeps remaining and used shares apart")
        } else { suite.expect(false, "a text usage report parses") }

        let changedText = "Gemini Models\n5-hour limit  55% remaining  resets in 1h 4m\nWeekly limit  63% used  resets at 2026-12-29T00:00:00Z\n"
        if case .success(let first) = AgentAntigravityServer.limits(fromResponse: text, observed: observed),
           case .success(let second) = AgentAntigravityServer.limits(fromResponse: changedText, observed: observed.addingTimeInterval(60)) {
            suite.expect(first.windows.map(\.id) == second.windows.map(\.id) && first.windows.map(\.id).allSatisfy { $0.contains("antigravity.") }
                            && abs((second.windows.first?.usedPercent ?? 0) - 45) < 0.001
                            && abs((second.windows.last?.usedPercent ?? 0) - 63) < 0.001,
                         "text quota IDs stay stable when percentages and countdowns change while values update")
        } else { suite.expect(false, "two refreshed text usage reports parse") }

        let longWindows = "15-hour limit  30% used  resets in 2h 30m\n15h limit  20% used  resets in 1h\n"
        if case .success(let long) = AgentAntigravityServer.limits(fromResponse: longWindows, observed: observed) {
            suite.expect(long.windows.count == 2 && long.windows.allSatisfy { $0.kind == .other && $0.minutes == 900 },
                         "15h and 15-hour windows are not misclassified as the 5-hour session")
        } else { suite.expect(false, "a 15-hour usage report parses") }

        let usedPercent = #"{"buckets":[{"bucket_id":"long","display_name":"15h limit","usedPercent":42}]}"#
        if case .success(let reading) = AgentAntigravityServer.limits(fromResponse: usedPercent, observed: observed) {
            suite.expect(reading.windows.count == 1 && abs((reading.windows.first?.usedPercent ?? 0) - 42) < 0.001
                            && reading.windows.first?.kind == .other && reading.windows.first?.minutes == 900,
                         "usedPercent is recognized and parsed as a used share")
        } else { suite.expect(false, "a usedPercent bucket parses") }

        let amount = #"{"buckets":[{"bucket_id":"amount","display_name":"5-hour limit","remaining_amount":75,"total_amount":100}]}"#
        if case .success(let reading) = AgentAntigravityServer.limits(fromResponse: amount, observed: observed) {
            suite.expect(reading.windows.count == 1 && abs((reading.windows.first?.usedPercent ?? 0) - 25) < 0.001
                            && reading.windows.first?.kind == .session,
                         "a remaining_amount bucket is parsed against its total")
        } else { suite.expect(false, "a remaining_amount bucket parses") }

        let duplicate = #"{"buckets":[{"bucket_id":"gemini-5h","used_percentage":10},{"bucket_id":"gemini-5h","used_percentage":20}]}"#
        if case .success(let reading) = AgentAntigravityServer.limits(fromResponse: duplicate, observed: observed) {
            let ids = reading.windows.map(\.id)
            suite.expect(reading.windows.count == 2 && Set(ids).count == 2 && reading.windows.map(\.usedPercent) == [10, 20],
                         "JSON buckets with the same ID get distinct stable IDs")
        } else { suite.expect(false, "duplicate JSON buckets parse with distinct IDs") }

        let arrayEnvelope = Data(#"{"status":"SUCCESS","response":[{"id":"gemini-5h","name":"Five Hour Limit Remaining","window":"5h","remaining_fraction":0.8}]}"#.utf8)
        if case .success(let summary) = AgentAntigravityServer.parse(arrayEnvelope, observed: observed) {
            suite.expect(summary.limits.windows.count == 1 && abs((summary.limits.windows.first?.usedPercent ?? 0) - 20) < 0.001
                            && summary.limits.windows.first?.kind == .session,
                         "an array-shaped response envelope parses its quota buckets")
        } else { suite.expect(false, "an array-shaped response envelope parses") }

        let objectError = Data(#"{"status":"ERROR","error":{"message":"You are not signed in"}}"#.utf8)
        if case .failure(let failure) = AgentAntigravityServer.parse(objectError, observed: observed) {
            suite.expect(failure == .needsSignIn, "an object-shaped error payload keeps its sign-in reason")
        } else { suite.expect(false, "an object-shaped error envelope never parses as limits") }

        let commandEnvelope = Data(#"{"status":"SUCCESS","num_turns":0,"command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-weekly","name":"Weekly Limit Remaining","window":"weekly","remaining_fraction":0.75,"reset_time":"2026-10-23T00:00:00Z"},{"id":"gemini-5h","name":"Five Hour Limit Remaining","window":"5h","remaining_fraction":1.0}]}]}}}"#.utf8)
        if case .success(let summary) = AgentAntigravityServer.parse(commandEnvelope, observed: observed) {
            suite.expect(summary.limits.windows.count == 2 && summary.limits.windows.first?.kind == .weekly
                            && abs((summary.limits.windows.first?.usedPercent ?? 0) - 25) < 0.001
                            && summary.limits.windows.last?.kind == .session
                            && abs((summary.limits.windows.last?.usedPercent ?? 0)) < 0.001,
                         "the CLI's command.data.groups envelope parses into quota windows")
        } else { suite.expect(false, "the CLI's command envelope parses") }

        let liveShape = Data(#"{"status":"SUCCESS","num_turns":0,"response":"Gemini Models\tWeekly Limit Remaining\t75%\t2026-12-29T00:00:00Z\n","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-weekly","name":"Weekly Limit Remaining","window":"weekly","remaining_fraction":0.75,"reset_time":"2026-12-29T00:00:00Z"}]}]}}}"#.utf8)
        if case .success(let summary) = AgentAntigravityServer.parse(liveShape, observed: observed) {
            suite.expect(summary.limits.windows.count == 1 && summary.limits.windows.first?.kind == .weekly
                            && abs((summary.limits.windows.first?.usedPercent ?? 0) - 25) < 0.001
                            && summary.limits.windows.first?.resetsAt == AgentTimestamp.parse("2026-12-29T00:00:00Z"),
                         "the CLI envelope with both response text and command data parses into one weekly window")
        } else { suite.expect(false, "the CLI's real response shape parses") }

        let environment = AgentAntigravityServer.environment(
            for: URL(fileURLWithPath: "/tmp/agy"),
            base: ["HOME": "/Users/me", "PATH": "/usr/bin:/bin", "GEMINI_API_KEY": "secret",
                   "ANTIGRAVITY_OAUTH_TOKEN": "secret", "HTTPS_PROXY": "http://proxy"])
        suite.expect(environment["GEMINI_API_KEY"] == nil && environment["ANTIGRAVITY_OAUTH_TOKEN"] == nil
                        && environment["HOME"] == "/Users/me" && environment["HTTPS_PROXY"] == "http://proxy",
                     "a quota check inherits no credentials or provider overrides, only the user's home and network")

        let folder = FileManager.default.temporaryDirectory.appending(path: "antigravity-bin-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        suite.expect(AgentAntigravityServer.executable(home: folder) == nil, "a Mac without Antigravity has no CLI to ask")
        let bin = folder.appending(path: ".local/bin")
        let cli = bin.appending(path: "agy")
        do {
            try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
            try Data("#!/bin/sh\nprintf '%s' '{\"status\":\"OK\",\"response\":\"5-hour limit 80% remaining resets in 2h\"}'\n".utf8)
                .write(to: cli)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)
        } catch { suite.expect(false, "the fake Antigravity CLI is written: \(error)"); return }
        suite.expect(AgentAntigravityServer.executable(home: folder)?.path == cli.path,
                     "the CLI is found where its installer puts it")
        let request = AgentAntigravityServer.Request()
        let result = request.run(cli, environment: AgentAntigravityServer.environment(for: cli))
        if case .success(let summary) = result {
            suite.expect(summary.limits.windows.count == 1 && summary.limits.windows.first?.kind == .session
                            && abs((summary.limits.windows.first?.usedPercent ?? 0) - 20) < 0.001,
                         "a check runs the CLI and keeps the reported window")
        } else { suite.expect(false, "the fake CLI answers the usage command") }
    }

    private static func settings(_ suite: TestSuite) {
        suite.expect(AgentProvider.antigravity.displayName == "Antigravity"
                        && AgentProvider.antigravity.reportsLimits
                        && AgentProvider.antigravity.symbol == "sparkles",
                     "Antigravity is a metered provider with its own name and mark")
        suite.expect(NotchAgentSupport.key(for: .antigravity) == DefaultsKey.notchAgentsAntigravity
                        && Defaults.registeredDefaults[DefaultsKey.notchAgentsAntigravity] as? Bool == true,
                     "Antigravity is on by default and has its own preference")

        let domain = "com.vorssaint.tests.antigravity-settings"
        let defaults = UserDefaults(suiteName: domain)!
        defaults.removePersistentDomain(forName: domain)
        defer { defaults.removePersistentDomain(forName: domain) }
        for (key, value) in Defaults.registeredDefaults where key.hasPrefix("notch") { defaults.set(value, forKey: key) }
        suite.expect(NotchAgentSupport.providers(in: defaults).contains(.antigravity),
                     "the default provider list includes Antigravity")
        defaults.set(false, forKey: DefaultsKey.notchAgentsAntigravity)
        suite.expect(!NotchAgentSupport.providers(in: defaults).contains(.antigravity),
                     "turning Antigravity off leaves it out of the providers")

        let tiles = NotchAgentSupport.tiles(cards: [.limits, .live], providers: [.antigravity])
        suite.expect(tiles.first == NotchAgentTile(card: .limits, provider: .antigravity) && tiles.count == 2,
                     "a metered Antigravity gets a limits card beside the Now card")
    }
}

private extension Result {
    var isFailure: Bool {
        if case .failure = self { return true }
        return false
    }
}
