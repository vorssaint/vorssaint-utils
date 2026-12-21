// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Every provider resolves to the reader for its own harness, and each reader
/// parses its harness's lines into the entries the island keeps.
enum HarnessReaderContractTests {
    static func run(_ suite: TestSuite) {
        readersCoverProviders(suite)
        claudeGolden(suite)
        codexGolden(suite)
        openCodeGolden(suite)
        copilotGolden(suite)
        cursorGolden(suite)
        antigravityGolden(suite)
    }

    private static func line(_ json: String) -> Data { Data(json.utf8) }

    private static func readersCoverProviders(_ suite: TestSuite) {
        for provider in AgentProvider.allCases {
            let reader = provider.reader
            suite.expect(reader.provider == provider,
                         "\(provider.rawValue) resolves to its own harness reader")
            suite.expect(reader.readsFullHistoryFirst == (provider == .copilot),
                         "only the Copilot reader rereads history on its first pass")
        }
    }

    private static func claudeGolden(_ suite: TestSuite) {
        let now = Date(timeIntervalSince1970: 0)
        var state = AgentLogState()
        let reader = AgentProvider.claude.reader
        let began = Date(timeIntervalSince1970: 1_790_088_000)
        let prompt = line(#"{"type":"user","timestamp":1790088000,"sessionId":"s","cwd":"/Users/me/code/app","message":{"content":"work"}}"#)
        suite.expect(reader.parse(prompt, state: &state, now: now) == [.turnBegan(began)],
                     "a Claude prompt opens its turn")
        let interrupted = line(#"{"type":"user","timestamp":1790088010,"sessionId":"s","message":{"content":"[Request interrupted by user for now"}}"#)
        suite.expect(reader.parse(interrupted, state: &state, now: now)
                        == [.turnEnded(nil, completed: false, duration: nil)],
                     "an interrupted Claude prompt ends its turn unfinished")
        let sidechain = line(#"{"type":"user","timestamp":1790088020,"sessionId":"s","isSidechain":true,"message":{"content":"work"}}"#)
        suite.expect(reader.parse(sidechain, state: &state, now: now).isEmpty,
                     "a Claude subagent prompt never opens a turn")
        let clear = line(#"{"type":"user","timestamp":1790088030,"sessionId":"s2","cwd":"/Users/me/code/app","message":{"content":"<command-name>/clear</command-name>\n    <command-message>clear</command-message>\n    <command-args></command-args>"}}"#)
        suite.expect(reader.parse(clear, state: &state, now: now).isEmpty && !state.turnOpen
                        && state.session == "s2" && state.project == "app",
                     "/clear adopts the session and project without opening a turn")
        for alias in ["reset", "new"] {
            let reset = line(#"{"type":"user","message":{"content":[{"type":"text","text":"<command-message>clear</command-message>\n <command-name>/\#(alias)</command-name>\n <command-args>previous session</command-args>"}]}}"#)
            suite.expect(reader.parse(reset, state: &state, now: now).isEmpty && !state.turnOpen,
                         "the /\(alias) alias also resets the context without work")
        }
        let cleared = line(#"{"type":"system","subtype":"local_command","timestamp":1790088031,"sessionId":"s2","content":"<local-command-stdout></local-command-stdout>"}"#)
        suite.expect(reader.parse(cleared, state: &state, now: now).isEmpty,
                     "a Claude local command's output parses to nothing")
        // Claude Code writes that output on a line whose outer type varies.
        let clearedUser = line(#"{"type":"user","timestamp":1790088032,"sessionId":"s2","message":{"content":"<local-command-stdout></local-command-stdout>"}}"#)
        suite.expect(reader.parse(clearedUser, state: &state, now: now).isEmpty && !state.turnOpen,
                     "a Claude local command's output never opens a turn")
        let clearedReply = line(#"{"type":"assistant","timestamp":1790088033,"sessionId":"s2","message":{"role":"assistant","content":[{"type":"text","text":"<local-command-stdout>Context cleared</local-command-stdout>"}]}}"#)
        suite.expect(reader.parse(clearedReply, state: &state, now: now).isEmpty && !state.turnOpen,
                     "a Claude local command's output written as a reply opens no turn")
        let next = line(#"{"type":"user","timestamp":1790088040,"sessionId":"s2","cwd":"/Users/me/code/app","message":{"content":"<command-name>/clear</command-name>\nExplain this log entry."}}"#)
        suite.expect(reader.parse(next, state: &state, now: now)
                        == [.turnBegan(Date(timeIntervalSince1970: 1_790_088_040))],
                     "a prompt asking about the command still opens its own turn")
        let quoted = line(#"{"type":"assistant","timestamp":1790088041,"message":{"model":"claude-opus-5-5","content":[{"type":"text","text":"<local-command-stderr>example</local-command-stderr>"}],"stop_reason":null}}"#)
        suite.expect(reader.parse(quoted, state: &state, now: now) == [.turnActive(Date(timeIntervalSince1970: 1_790_088_041))],
                     "a model reply quoting local output still reports activity")
        var idle = AgentLogState()
        let question = line(#"{"type":"user","timestamp":1790088040,"message":{"content":"<local-command-stdout>ready</local-command-stdout>\nWhat does this mean?"}}"#)
        suite.expect(reader.parse(question, state: &idle, now: now) == [.turnBegan(Date(timeIntervalSince1970: 1_790_088_040))],
                     "a question quoting local output opens its own turn")
        let childOutput = line(#"{"type":"user","isSidechain":true,"message":{"content":"<local-command-stdout>Set model</local-command-stdout>"}}"#)
        suite.expect(reader.parse(childOutput, state: &state, now: now).isEmpty && state.turnOpen,
                     "a child command cannot end the parent turn")
        let unfinished = line(#"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","id":"interrupted-tool"}],"stop_reason":"tool_use"}}"#)
        _ = reader.parse(unfinished, state: &state, now: now)
        suite.expect(state.runningCommands.contains("interrupted-tool")
                     && reader.parse(clear, state: &state, now: now) == [.turnEnded(nil, completed: false, duration: nil)]
                     && !state.turnOpen && state.runningCommands.isEmpty,
                     "clearing a resumed session drops its unfinished turn and command without a finish notice")
    }

    private static func codexGolden(_ suite: TestSuite) {
        let now = Date(timeIntervalSince1970: 0)
        var state = AgentLogState()
        let reader = AgentProvider.codex.reader
        let meta = line(#"{"type":"session_meta","timestamp":1790088000,"payload":{"id":"s","cwd":"/tmp/example"}}"#)
        suite.expect(reader.parse(meta, state: &state, now: now).isEmpty
                        && state.session == "s" && state.project == "example",
                     "Codex session metadata names the session and project")
        let started = line(#"{"type":"event_msg","timestamp":1790088000,"payload":{"type":"task_started"}}"#)
        suite.expect(reader.parse(started, state: &state, now: now)
                        == [.turnBegan(Date(timeIntervalSince1970: 1_790_088_000))],
                     "a Codex task start opens its turn")
        let bogus = line(#"{"type":"bogus","timestamp":1790088000,"payload":{}}"#)
        suite.expect(reader.parse(bogus, state: &state, now: now).isEmpty,
                     "an unknown Codex line parses to nothing")
    }

    private static func openCodeGolden(_ suite: TestSuite) {
        let now = Date(timeIntervalSince1970: 0)
        var state = AgentLogState()
        let reader = AgentProvider.opencode.reader
        let user = line(#"{"session_id":"s_oc_1","time_created":1790088000,"directory":"/Users/me/code/backend","role":"user","parts":[{"type":"text","text":"go"}]}"#)
        suite.expect(reader.parse(user, state: &state, now: now)
                        == [.turnBegan(Date(timeIntervalSince1970: 1_790_088_000))],
                     "an OpenCode prompt opens its session turn")
        let stop = line(#"{"id":"msg_2","session_id":"s_oc_1","time_created":1790088020,"directory":"/Users/me/code/backend","role":"assistant","model_id":"stealth/ox-alpha","provider_id":"relay","cost":0.0015,"tokens":{"total":500,"input":400,"output":100,"reasoning":0,"cache":{"read":0,"write":0}},"finish":"stop"}"#)
        let stopped = reader.parse(stop, state: &state, now: now)
        suite.expect(stopped.last == .turnEnded(Date(timeIntervalSince1970: 1_790_088_020),
                                                completed: true, duration: 20),
                     "a finished OpenCode reply ends its turn with its duration")
        let reset = line(#"{"type":"reset"}"#)
        suite.expect(reader.parse(reset, state: &state, now: now) == [.reset(now)],
                     "an OpenCode reset restarts every session")
    }

    private static func copilotGolden(_ suite: TestSuite) {
        let now = Date(timeIntervalSince1970: 0)
        var state = AgentLogState()
        let reader = AgentProvider.copilot.reader
        let start = line(#"{"id":"start","timestamp":1790088000,"type":"session.start","data":{"sessionId":"s","selectedModel":"gpt-6-sol","context":{"cwd":"/tmp/example"}}}"#)
        suite.expect(reader.parse(start, state: &state, now: now).isEmpty
                        && state.session == "s" && state.model == "gpt-6-sol" && state.project == "example",
                     "a Copilot session start names the session, model and project")
        let prompt = line(#"{"id":"turn","timestamp":1790088000,"type":"user.message","data":{"turnId":"0","content":"private"}}"#)
        suite.expect(reader.parse(prompt, state: &state, now: now)
                        == [.turnBegan(Date(timeIntervalSince1970: 1_790_088_000)),
                            .turnContext(model: "gpt-6-sol", project: "example")],
                     "a Copilot prompt opens its turn with its context")
        let reply = line(#"{"id":"message","timestamp":1790088000,"type":"assistant.message","data":{"model":"gpt-6-sol","content":"private"}}"#)
        suite.expect(reader.parse(reply, state: &state, now: now).count == 3,
                     "a Copilot reply counts its request and keeps the turn active")
        let end = line(#"{"id":"end","timestamp":1790088020,"type":"assistant.turn_end","data":{"turnId":"0"}}"#)
        suite.expect(reader.parse(end, state: &state, now: now)
                        == [.turnEnded(Date(timeIntervalSince1970: 1_790_088_020),
                                       completed: true, duration: nil)],
                     "a Copilot turn end finishes its turn")
        let checkpoint = line(#"{"id":"c","timestamp":1790088020,"type":"session.usage_checkpoint","data":{}}"#)
        suite.expect(reader.parse(checkpoint, state: &state, now: now).isEmpty,
                     "a Copilot usage checkpoint parses to nothing")
    }

    private static func cursorGolden(_ suite: TestSuite) {
        let now = Date(timeIntervalSince1970: 1_790_088_000)
        var state = AgentLogState()
        CursorReader.adopt(
            path: "/Users/me/.cursor/projects/Users-me-code-app/agent-transcripts/s/s.jsonl",
            into: &state)
        let reader = AgentProvider.cursor.reader
        suite.expect(state.session == "s" && !state.project.isEmpty,
                     "a Cursor transcript path names the session and project")
        let prompt = line(#"{"role":"user","message":{"content":[{"type":"text","text":"<timestamp>Wednesday, Nov 18, 2026, 6:00 PM (UTC+0)</timestamp>\n<user_query>hi</user_query>"}]}}"#)
        let began = reader.parse(prompt, state: &state, now: now)
        suite.expect(began == [.turnBegan(now), .turnContext(model: "", project: state.project)]
                        && state.turnOpen && state.cursorPromptCount == 1,
                     "a Cursor user prompt supplies turn activity without inventing usage")
        let step = line(#"{"role":"assistant","message":{"content":[{"type":"tool_use","name":"Shell","input":{}}]}}"#)
        suite.expect(reader.parse(step, state: &state, now: now).contains {
            if case .turnActive = $0 { return true }; return false
        } && state.turnOpen, "a Cursor tool step keeps the turn active")
        let end = line(#"{"type":"turn_ended","status":"success"}"#)
        suite.expect(reader.parse(end, state: &state, now: now)
                        == [.turnEnded(now, completed: true, duration: nil)] && !state.turnOpen,
                     "a Cursor turn_ended finishes its turn")
    }

    private static func antigravityGolden(_ suite: TestSuite) {
        let now = Date(timeIntervalSince1970: 1_790_088_000)
        var state = AgentLogState()
        let path = "/Users/me/.gemini/antigravity/brain/conv-123/.system_generated/logs/transcript.jsonl"
        AntigravityReader.adopt(path: path, into: &state)
        suite.expect(state.session == "conv-123",
                     "an Antigravity transcript path names the conversation session")

        let ideRoot = AgentLogRoot(provider: .antigravity,
                                   url: URL(fileURLWithPath: "/Users/me/.gemini/antigravity-ide/brain", isDirectory: true))
        suite.expect(ideRoot.accepts("/Users/me/.gemini/antigravity-ide/brain/abc/.system_generated/logs/transcript.jsonl"),
                     "Antigravity IDE transcript path is accepted")
        let cliRoot = AgentLogRoot(provider: .antigravity,
                                   url: URL(fileURLWithPath: "/Users/me/.gemini/antigravity-cli/brain", isDirectory: true))
        suite.expect(cliRoot.accepts("/Users/me/.gemini/antigravity-cli/brain/cli-1/.system_generated/logs/transcript.jsonl"),
                     "Antigravity CLI transcript path is accepted")
        suite.expect(!ideRoot.accepts("/Users/me/.gemini/antigravity-ide/brain/abc/notes.md"),
                     "non-transcript files under Antigravity brain are ignored")
        suite.expect(AgentProvider.antigravity.reportsLimits,
                     "Antigravity reports plan limits via the agy CLI")

        let reader = AgentProvider.antigravity.reader
        let userInput = line(#"{"type":"USER_INPUT","created_at":"2026-12-21T10:08:20Z","status":"DONE","step_index":0,"cwd":"/Users/me/code/my-app","content":"hello"}"#)
        let began = reader.parse(userInput, state: &state, now: now)
        let t0 = Date(timeIntervalSince1970: 1_797_847_700)
        suite.expect(began == [.turnBegan(t0), .turnContext(model: "", project: "my-app")]
                        && state.turnOpen && state.project == "my-app",
                     "an Antigravity USER_INPUT opens a turn and extracts workspace project")

        let toolStep = line(#"{"type":"PLANNER_RESPONSE","created_at":"2026-12-21T10:08:22Z","status":"DONE","step_index":1,"model":"gemini-helium-medium","input_tokens":1200,"cache_write_tokens":50,"cache_read_tokens":4000,"output_tokens":150,"thinking_tokens":40,"tool_calls":[{"name":"run_command"}]}"#)
        let midEntries = reader.parse(toolStep, state: &state, now: now)
        let usage = midEntries.compactMap { entry -> AgentUsageRecord? in
            if case .usage(_, let record, _) = entry { return record }
            return nil
        }.first
        suite.expect(usage?.provider == .antigravity && usage?.model == "gemini-helium-medium"
                        && usage?.tokens.input == 1200 && usage?.tokens.cacheWrite == 50
                        && usage?.tokens.cacheRead == 4000 && usage?.tokens.output == 150
                        && usage?.tokens.reasoning == 40 && usage?.cost != nil && state.turnOpen,
                     "an Antigravity tool step records token usage, API value and keeps the turn open")
        let neonPrice = AgentPricing.price(for: "gemini-4-neon-medium")
        suite.expect(neonPrice?.input == 3.0 && neonPrice?.output == 15.0 && neonPrice?.cacheRead == 0.15,
                     "Gemini 4 Neon uses its published API fallback rate when absent from the price list")

        let checkpoint = line(#"{"type":"CHECKPOINT","created_at":"2026-12-21T10:08:23Z","step_index":2,"model":"gemini-helium-medium","input_tokens":10,"output_tokens":5}"#)
        let checkpointUsage = reader.parse(checkpoint, state: &state, now: now).compactMap { entry -> AgentUsageRecord? in
            if case .usage(_, let record, _) = entry { return record }
            return nil
        }.first
        suite.expect(checkpointUsage?.requests == 0 && checkpointUsage?.tokens.total == 15,
                     "an Antigravity CHECKPOINT records tokens without inflating request count")

        let generic = line(#"{"type":"GENERIC","created_at":"2026-12-21T10:08:24Z","status":"DONE","step_index":3,"content":"ok"}"#)
        suite.expect(reader.parse(generic, state: &state, now: now).contains {
            if case .turnActive = $0 { return true }; return false
        } && state.turnOpen, "an Antigravity tool result keeps the turn active")

        let finalStep = line(#"{"type":"PLANNER_RESPONSE","created_at":"2026-12-21T10:08:26Z","status":"DONE","step_index":4,"model":"gemini-helium-medium","input_tokens":300,"cache_read_tokens":5200,"output_tokens":200,"content":"done"}"#)
        let endEntries = reader.parse(finalStep, state: &state, now: now)
        let t3 = Date(timeIntervalSince1970: 1_797_847_706)
        suite.expect(endEntries.contains {
            if case .turnEnded(let date, let completed, _) = $0 { return date == t3 && completed }
            return false
        } && !state.turnOpen, "a final Antigravity PLANNER_RESPONSE finishes its turn")

        let errorTurn = line(#"{"type":"USER_INPUT","created_at":"2026-12-21T10:09:00Z","step_index":5}"#)
        _ = reader.parse(errorTurn, state: &state, now: now)
        let errMsg = line(#"{"type":"ERROR_MESSAGE","created_at":"2026-12-21T10:09:05Z","step_index":6}"#)
        suite.expect(reader.parse(errMsg, state: &state, now: now).contains {
            if case .turnEnded(_, let completed, _) = $0 { return !completed }
            return false
        } && !state.turnOpen, "an Antigravity ERROR_MESSAGE closes an open turn as unfinished")

        let quotaJSON = line(#"{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-weekly","window":"weekly","remaining_fraction":0.8,"reset_time":"2026-12-26T10:34:34Z"},{"id":"gemini-5h","window":"5h","remaining_fraction":0.82,"reset_time":"2026-12-21T15:08:21Z"}]},{"name":"Claude and GPT models","buckets":[{"id":"3p-5h","window":"5h","remaining_fraction":1.0}]}]}}}"#)
        let quotaNow = Date(timeIntervalSince1970: 1_797_850_000)
        if case .success(let limits) = AgentAntigravityServer.parse(quotaJSON, now: quotaNow) {
            let gemini5h = limits.windows.first { $0.id == "gemini-5h" }
            let thirdParty = limits.windows.first { $0.id == "3p-5h" }
            suite.expect(limits.provider == .antigravity && limits.source == .account
                            && gemini5h?.kind == .session && gemini5h?.minutes == 300
                            && gemini5h?.scope == nil && abs((gemini5h?.remainingFraction ?? 0) - 0.82) < 0.001
                            && thirdParty?.scope == "Claude/GPT",
                         "agy usage JSON parses primary Gemini 5h/weekly and scoped Claude/GPT quota windows")
        } else {
            suite.expect(false, "agy usage JSON should parse cleanly")
        }
    }
}
