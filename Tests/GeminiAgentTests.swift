// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Gemini CLI: chat transcripts, `.project_root`, subagent attribution,
/// rewritten messages, compressed history, sandbox roots and mixed-provider
/// archive/totals alongside Cursor and Antigravity.
enum GeminiAgentTests {
    private static func line(_ json: String) -> Data { Data(json.utf8) }

    static func run(_ suite: TestSuite) {
        rootsAndProject(suite)
        parsingAndTokens(suite)
        turnsAndSubagents(suite)
        mixedProviderWithCursor(suite)
    }

    private static func rootsAndProject(_ suite: TestSuite) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "gemini-roots-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let normal = folder.appending(path: ".gemini/tmp/proj-a/chats")
        let subFolder = normal.appending(path: "sess-1")
        let sandbox = folder.appending(path: ".cache/.gemini/tmp/proj-b/chats")
        let ignored = folder.appending(path: ".gemini/tmp/proj-a/checkpoints")
        do {
            try FileManager.default.createDirectory(at: subFolder, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: sandbox, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: ignored, withIntermediateDirectories: true)
            try Data("/Users/me/code/alpha-app\n".utf8).write(to: folder.appending(path: ".gemini/tmp/proj-a/.project_root"))
            try Data("{\"sessionId\":\"sess-1\"}\n".utf8).write(to: normal.appending(path: "session-1.jsonl"))
            try Data("{\"sessionId\":\"sub-1\"}\n".utf8).write(to: subFolder.appending(path: "sub.jsonl"))
            try Data("{\"sessionId\":\"sb-1\"}\n".utf8).write(to: sandbox.appending(path: "sb.jsonl"))
            try Data("{\"ignored\":true}\n".utf8).write(to: ignored.appending(path: "cp.jsonl"))
        } catch { suite.expect(false, "Gemini CLI fixture written: \(error)"); return }

        let roots = AgentLogRoot.all(home: folder, providers: [.gemini])
        suite.expect(roots.count == 2 && roots.allSatisfy { $0.provider == .gemini },
                     "Gemini CLI watches ~/.gemini/tmp and the macOS sandbox ~/.cache/.gemini/tmp")
        let found = AgentLogReader.discover(roots, since: .distantPast)
        suite.expect(found.count == 3 && found.last?.path.hasSuffix("/sess-1/sub.jsonl") == true,
                     "discovery finds chats and sandbox chats, skips checkpoints, and sorts subagents after parents")

        let cursor = AgentLogCursor(path: normal.appending(path: "session-1.jsonl").path, provider: .gemini)
        suite.expect(cursor.state.project == "alpha-app" && cursor.tracksTurns,
                     "Gemini CLI reads .project_root for the project name")
        let subCursor = AgentLogCursor(path: subFolder.appending(path: "sub.jsonl").path, provider: .gemini)
        suite.expect(!subCursor.tracksTurns && GeminiReader.parentSession(of: subCursor.path) == "sess-1",
                     "a Gemini CLI subagent log identifies its parent session and does not own a turn")
    }

    private static func parsingAndTokens(_ suite: TestSuite) {
        let now = Date(timeIntervalSince1970: 1_790_088_000)
        var state = AgentLogState()
        state.project = "demo"
        let reader = AgentProvider.gemini.reader

        suite.expect(reader.parse(line(#"{"sessionId":"s1"}"#), state: &state, now: now).isEmpty && state.session == "s1",
                     "the session header records sessionId")
        let ctx = line(#"{"id":"u0","type":"user","timestamp":1790088000,"content":[{"text":"<session_context>hi"}]}"#)
        suite.expect(reader.parse(ctx, state: &state, now: now).isEmpty && !state.turnOpen,
                     "session_context wrapper never opens a turn")

        let prompt = line(#"{"id":"u1","type":"user","timestamp":1790088001,"content":"build"}"#)
        suite.expect(reader.parse(prompt, state: &state, now: now).first == .turnBegan(Date(timeIntervalSince1970: 1_790_088_001)),
                     "a user prompt opens a turn")

        // Prompt includes cached tokens; thoughts bill as output; tool prompts add to input.
        let reply = line(#"{"id":"m1","type":"gemini","timestamp":1790088005,"model":"gemini-2.5-pro","content":"ok","tokens":{"input":10000,"cached":4000,"output":200,"thoughts":50,"tool":300}}"#)
        let entries = reader.parse(reply, state: &state, now: now)
        if case .usage(let key, let record, _) = entries.first {
            let expectedTokens = AgentTokens(input: 6300, cacheWrite: 0, cacheRead: 4000, output: 250, reasoning: 50)
            let inputDollars = 6300.0 * 1.25 / 1_000_000.0
            let cacheDollars = 4000.0 * 0.125 / 1_000_000.0
            let outputDollars = 250.0 * 10.0 / 1_000_000.0
            let expectedCost = inputDollars + cacheDollars + outputDollars
            suite.expect(key == "gemini:s1:m1" && record.tokens == expectedTokens
                            && abs((record.cost ?? 0) - expectedCost) < 1e-9,
                         "Gemini token split separates cached input, adds tool input, and bills thoughts as output")
        } else { suite.expect(false, "Gemini reply emits usage") }

        // Long-context > 200K on gemini-2.5-pro doubles input and 1.5x output
        let big = line(#"{"id":"m2","type":"gemini","timestamp":1790088010,"model":"gemini-2.5-pro","content":"big","tokens":{"input":250000,"cached":50000,"output":1000,"thoughts":0,"tool":0}}"#)
        if case .usage(_, let bigRecord, _) = reader.parse(big, state: &state, now: now).first {
            let inCost = 200_000.0 * 1.25 * 2.0 / 1_000_000.0
            let cacheCost = 50_000.0 * 0.125 * 2.0 / 1_000_000.0
            let outCost = 1_000.0 * 10.0 * 1.5 / 1_000_000.0
            let total = inCost + cacheCost + outCost
            suite.expect(abs((bigRecord.cost ?? 0) - total) < 1e-9,
                         "prompts above 200K apply Gemini 2.5 Pro long-context multipliers")
        } else { suite.expect(false, "long-context Gemini reply emits usage") }

        // Compressed history rewrite with null tokens leaves turn active; binary info keeps turn active
        state.turnOpen = true
        let compressed = line(#"{"id":"m3","type":"gemini","timestamp":1790088015,"content":"summary","tokens":null}"#)
        suite.expect(reader.parse(compressed, state: &state, now: now).isEmpty && state.turnOpen,
                     "compressed history with null tokens does not close the turn")
        let binaryInfo = line(#"{"id":"i1","type":"info","timestamp":1790088016,"content":[{"inlineData":{}}]}"#)
        suite.expect(reader.parse(binaryInfo, state: &state, now: now) == [.turnActive(Date(timeIntervalSince1970: 1_790_088_016))]
                        && state.turnOpen,
                     "binary tool output carried in an info message keeps the turn active")
    }

    private static func turnsAndSubagents(_ suite: TestSuite) {
        let store = AgentUsageStore()
        store.reportsTransitions = true
        let now = Date(timeIntervalSince1970: 1_790_088_000)
        var state = AgentLogState()
        state.session = "s1"
        let path = "/tmp/.gemini/tmp/p/chats/s1.jsonl"
        let reader = AgentProvider.gemini.reader

        _ = store.apply(reader.parse(line(#"{"id":"u1","type":"user","timestamp":1790088000,"content":"go"}"#),
                                     state: &state, now: now),
                        file: path, provider: .gemini, tracksTurns: true, modified: now, now: now)
        _ = store.apply(reader.parse(line(#"{"id":"m1","type":"gemini","timestamp":1790088005,"model":"gemini-2.5-flash","content":"running","tokens":{"input":100,"cached":0,"output":10}}"#),
                                     state: &state, now: now),
                        file: path, provider: .gemini, tracksTurns: true, modified: now, now: now)
        suite.expect(store.live.count == 1, "settled Gemini reply stays live during the 30s settle window")
        suite.expect(store.closeSettledTurns(now: now.addingTimeInterval(40)) && store.live.isEmpty && store.waiting.count == 1,
                     "after 30s quiet, the Gemini turn moves to waiting without a spurious notice")
        // Late tool call finishes and resumes the waiting turn
        _ = store.apply(reader.parse(line(#"{"id":"m1","type":"gemini","timestamp":1790088005,"model":"gemini-2.5-flash","content":"running","toolCalls":[{"name":"shell"}],"tokens":{"input":100,"cached":0,"output":10}}"#),
                                     state: &state, now: now),
                        file: path, provider: .gemini, tracksTurns: true, modified: now.addingTimeInterval(45), now: now.addingTimeInterval(45))
        suite.expect(store.live.count == 1 && store.records.count == 1,
                     "a rewritten reply with finished tool calls resumes the waiting turn and deduplicates usage by message id")
    }

    /// Mixed-provider coverage combining Cursor, Antigravity and an unpriced
    /// Gemini CLI model across totals and archive save/restore.
    private static func mixedProviderWithCursor(_ suite: TestSuite) {
        let now = Date(timeIntervalSince1970: 1_797_933_600)
        let store = AgentUsageStore()

        // 1. Cursor metered reply (priced Claude model)
        let cursorPath = "/Users/me/.cursor/projects/Users-me-code-app/agent-transcripts/c1/c1.jsonl"
        let cursorRecord = AgentUsageRecord(provider: .cursor, date: now, model: "claude-sonnet-5-5",
                                            project: "app", session: "c1",
                                            tokens: AgentTokens(input: 1000, output: 100),
                                            cost: 0.01, savings: 0)
        store.apply([.usage(key: "cursor-transcript:c1:r1", record: cursorRecord,
                            billable: AgentBillable(tokens: cursorRecord.tokens))],
                    file: cursorPath, provider: .cursor, tracksTurns: true, modified: now, now: now)

        // 2. Gemini CLI reply on an unpriced model (gemini-3.5-flash)
        let gemPath = "/Users/me/.gemini/tmp/app/chats/g1.jsonl"
        var gemState = AgentLogState()
        gemState.session = "g1"
        gemState.project = "app"
        let gemLine = line(#"{"id":"gm1","type":"gemini","timestamp":1797933600,"model":"gemini-3.5-flash","content":"hi","tokens":{"input":2000,"cached":0,"output":200}}"#)
        store.apply(AgentLogParser.parseGemini(gemLine, state: &gemState, now: now),
                    file: gemPath, provider: .gemini, tracksTurns: true, modified: now, now: now)

        // 3. Antigravity reply on a priced model (gemini-4-neon-high)
        let agyPath = "/Users/me/.gemini/antigravity/brain/a1/.system_generated/logs/transcript.jsonl"
        var agyState = AgentLogState()
        agyState.session = "a1"
        agyState.project = "app"
        let agyLine = line(#"{"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-22T10:00:00Z","model":"gemini-4-neon-high","input_tokens":1000,"cache_read_tokens":0,"output_tokens":100}"#)
        store.apply(AgentLogParser.parseAntigravity(agyLine, state: &agyState, now: now),
                    file: agyPath, provider: .antigravity, tracksTurns: true, modified: now, now: now)

        let snap = store.snapshot(plans: [:], providers: [.cursor, .gemini, .antigravity], now: now)
        let totals = snap.usage(.today).total
        suite.expect(snap.seen == [.cursor, .gemini, .antigravity]
                        && totals.unpriced == 1
                        && totals.hasPartialCost
                        && totals.cost > 0.01,
                     "mixed Cursor, Antigravity and unpriced Gemini CLI usage preserves partial-cost indication and all providers")

        // Archive round-trip preserves all three providers without losing activity or partial cost.
        let contents = AgentUsageArchive.Contents(providers: [.cursor, .gemini, .antigravity],
                                                  store: store.saved, cursors: [])
        let build = "mixed-provider-test"
        guard let decoded = AgentUsageArchive.decode(AgentUsageArchive.encode(contents, build: build), build: build) else {
            suite.expect(false, "mixed-provider archive round trips")
            return
        }
        let restored = AgentUsageStore(saved: decoded.store)
        let restoredSnap = restored.snapshot(plans: [:], providers: [.cursor, .gemini, .antigravity], now: now)
        suite.expect(restoredSnap.seen == [.cursor, .gemini, .antigravity]
                        && restoredSnap.usage(.today).total.hasPartialCost
                        && restoredSnap.usage(.today).total.unpriced == 1,
                     "mixed-provider archive restore keeps Cursor, Antigravity and unpriced Gemini CLI intact")
    }
}
