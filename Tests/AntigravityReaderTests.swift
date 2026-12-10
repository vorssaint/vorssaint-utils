// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum AntigravityReaderTests {
    static func run(_ suite: TestSuite) {
        let now = Date(timeIntervalSince1970: 1_800_000_100)
        var state = AgentLogState()
        let path = "/Users/test/.gemini/antigravity/brain/d3fdadff-e1b3-4707-98ab-7e438b0c144d/.system_generated/logs/transcript.jsonl"
        let cursor = AgentLogCursor(path: path, provider: .antigravity)
        suite.expect(cursor.state.session == "d3fdadff-e1b3-4707-98ab-7e438b0c144d" && cursor.tracksTurns,
                     "Antigravity cursor extracts its conversation ID and owns live turns")

        let root = AgentLogRoot(provider: .antigravity, url: URL(fileURLWithPath: "/Users/test/.gemini/antigravity/brain", isDirectory: true))
        suite.expect(root.accepts(path)
                        && !root.accepts("/Users/test/.gemini/antigravity/brain/d3fdadff/.system_generated/logs/transcript_full.jsonl")
                        && !root.accepts("/Users/test/.gemini/antigravity/brain/.hidden/.system_generated/logs/transcript.jsonl")
                        && !root.accepts("/Users/test/.gemini/antigravity/brain/d3fdadff/scratch/notes.jsonl"),
                     "Antigravity log root accepts only conversation transcript.jsonl files")

        let fakeHome = URL(fileURLWithPath: "/Users/test", isDirectory: true)
        let agyRoots = AgentLogRoot.all(home: fakeHome, providers: [.antigravity]).map(\.url.path)
        suite.expect(agyRoots == [
            "/Users/test/.gemini/antigravity/brain",
            "/Users/test/.gemini/antigravity-cli/brain",
            "/Users/test/.gemini/antigravity-ide/brain"
        ], "Antigravity discovers desktop app, CLI, and IDE brain directories")

        state.session = "conv-1"
        let reader = AntigravityReader()

        let user = Data(#"{"step_index":0,"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE","created_at":"2026-12-07T10:27:20Z","content":"private"}"#.utf8)
        let began = AgentLogParser.timestamp("2026-12-07T10:27:20Z")!
        suite.expect(reader.parse(user, state: &state, now: now) == [.turnBegan(began), .turnContext(model: "", project: "")]
                        && state.turnOpen,
                     "an Antigravity user prompt opens a live turn")

        let toolStep = Data(#"{"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-07T10:27:21Z","model":"gemini-4-neon-medium","input_tokens":18094,"cache_read_tokens":0,"output_tokens":210,"tool_calls":[{"name":"run_command"}]}"#.utf8)
        let stepEntries = reader.parse(toolStep, state: &state, now: now)
        let stepDate = AgentLogParser.timestamp("2026-12-07T10:27:21Z")!
        suite.expect(stepEntries.count == 3 && state.turnOpen && state.model == "gemini-4-neon-medium"
                        && stepEntries[1] == .turnActive(stepDate)
                        && stepEntries[2] == .turnContext(model: "gemini-4-neon-medium", project: ""),
                     "an Antigravity planner response with tool calls counts usage and keeps the turn open")
        guard case .usage(let key, let record, _)? = stepEntries.first else {
            suite.expect(false, "the Antigravity planner response produces a usage record")
            return
        }
        suite.expect(key == "antigravity:conv-1:1" && record.provider == .antigravity && record.session == "conv-1"
                        && record.model == "gemini-4-neon-medium"
                        && record.tokens == AgentTokens(input: 18_094, cacheWrite: 0, cacheRead: 0, output: 210),
                     "Antigravity usage preserves tokens, model, and session without storing prompt text")

        let toolResult = Data(#"{"step_index":2,"source":"MODEL","type":"GENERIC","status":"ERROR","created_at":"2026-12-07T10:27:25Z","content":"tool output"}"#.utf8)
        let resultDate = AgentLogParser.timestamp("2026-12-07T10:27:25Z")!
        suite.expect(reader.parse(toolResult, state: &state, now: now) == [.turnActive(resultDate)] && state.turnOpen,
                     "an Antigravity generic tool step keeps the turn open even when a tool errors")

        let finalReply = Data(#"{"step_index":3,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-07T10:27:30Z","model":"gemini-4-neon-medium","input_tokens":3956,"cache_read_tokens":32165,"output_tokens":1694,"content":"done"}"#.utf8)
        let finalDate = AgentLogParser.timestamp("2026-12-07T10:27:30Z")!
        let finalEntries = reader.parse(finalReply, state: &state, now: now)
        suite.expect(finalEntries.count == 2 && !state.turnOpen
                        && finalEntries.last == .turnEnded(finalDate, completed: true, duration: nil),
                     "an Antigravity final response without tool calls closes the turn as completed")

        // Cancelled or errored planner response closes turn without completion notice.
        let retry = Data(#"{"step_index":4,"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE","created_at":"2026-12-07T10:28:00Z"}"#.utf8)
        _ = reader.parse(retry, state: &state, now: now)
        let failed = Data(#"{"step_index":5,"source":"MODEL","type":"PLANNER_RESPONSE","status":"CANCELLED","created_at":"2026-12-07T10:28:05Z"}"#.utf8)
        let failDate = AgentLogParser.timestamp("2026-12-07T10:28:05Z")!
        suite.expect(reader.parse(failed, state: &state, now: now) == [.turnEnded(failDate, completed: false, duration: nil)]
                        && !state.turnOpen,
                     "a cancelled Antigravity planner response closes the turn without marking it completed")

        // IDE transcripts interleave non-envelope tool step types that are ignored while tool_calls keeps the turn open.
        var ideState = AgentLogState()
        ideState.session = "ide-conv-1"
        let idePrompt = Data(#"{"step_index":0,"type":"USER_INPUT","status":"DONE","created_at":"2026-12-07T11:00:00Z"}"#.utf8)
        let idePlan = Data(#"{"step_index":1,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-07T11:00:02Z","model":"gemini-4-neon-medium","input_tokens":500,"cache_read_tokens":1000,"output_tokens":120,"tool_calls":[{"name":"view_file"}]}"#.utf8)
        let ideSteps = [
            Data(#"{"step_index":2,"type":"VIEW_FILE","status":"DONE","created_at":"2026-12-07T11:00:03Z"}"#.utf8),
            Data(#"{"step_index":3,"type":"GREP_SEARCH","status":"DONE","created_at":"2026-12-07T11:00:04Z"}"#.utf8),
            Data(#"{"step_index":4,"type":"RUN_COMMAND","status":"DONE","created_at":"2026-12-07T11:00:05Z"}"#.utf8),
            Data(#"{"step_index":5,"type":"CODE_ACTION","status":"DONE","created_at":"2026-12-07T11:00:06Z"}"#.utf8)
        ]
        let ideFinal = Data(#"{"step_index":6,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-07T11:00:08Z","model":"gemini-4-neon-medium","input_tokens":200,"cache_read_tokens":1400,"output_tokens":80}"#.utf8)
        _ = reader.parse(idePrompt, state: &ideState, now: now)
        _ = reader.parse(idePlan, state: &ideState, now: now)
        let ignoredEntries = ideSteps.flatMap { reader.parse($0, state: &ideState, now: now) }
        let ideStillOpen = ideState.turnOpen
        let ideEndEntries = reader.parse(ideFinal, state: &ideState, now: now)
        let ideEndDate = AgentLogParser.timestamp("2026-12-07T11:00:08Z")!
        suite.expect(ignoredEntries.isEmpty && ideStillOpen && !ideState.turnOpen
                        && ideEndEntries.last == .turnEnded(ideEndDate, completed: true, duration: nil),
                     "IDE-style step types are ignored while tool_calls keeps the turn open until the final response")
    }
}
