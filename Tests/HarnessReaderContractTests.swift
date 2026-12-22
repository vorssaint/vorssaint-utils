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
        kimiGolden(suite)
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

    private static func kimiGolden(_ suite: TestSuite) {
        let now = Date(timeIntervalSince1970: 0)
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "kimi-golden-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let session = folder.appending(path: "sessions/wd_app_0123456789ab/conv-1", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: session.appending(path: "agents/main"), withIntermediateDirectories: true)
        try? Data(#"{"id":"conv-1","cwd":"/Users/me/code/app","lastPrompt":"secret"}"#.utf8)
            .write(to: session.appending(path: "state.json"))
        var state = AgentLogState()
        KimiReader.adopt(path: session.appending(path: "agents/main/wire.jsonl").path, into: &state)
        suite.expect(state.session == "conv-1" && state.project == "app",
                     "a Kimi wire log takes its session from the path and its folder from state.json")
        var fallback = AgentLogState()
        KimiReader.adopt(path: "/nowhere/sessions/wd_site_0123456789ab/conv-2/agents/main/wire.jsonl", into: &fallback)
        suite.expect(fallback.session == "conv-2" && fallback.project == "site",
                     "without metadata a Kimi session is named after its workspace")

        let reader = AgentProvider.kimi.reader
        let began = Date(timeIntervalSince1970: 1_793_388_944.155)
        let start = line(#"{"turnId":0,"queueItemId":"q","type":"agent.turn.started","time":1793388944155,"kind":"event"}"#)
        suite.expect(reader.parse(start, state: &state, now: now) == [.turnBegan(began), .turnContext(model: "", project: "app")]
                        && state.turnOpen, "a Kimi turn start opens the turn")
        let prompt = line(#"{"type":"turn.prompt","agentId":"main","input":[{"type":"text","text":"hi"}],"turnId":0,"time":1793388944156}"#)
        suite.expect(reader.parse(prompt, state: &state, now: now).isEmpty, "a Kimi prompt is never decoded")
        let request = line(#"{"type":"llm.request","agentId":"main","kind":"loop","model":"k3d1-agent","time":1793388944159}"#)
        let requested = Date(timeIntervalSince1970: 1_793_388_944.159)
        suite.expect(reader.parse(request, state: &state, now: now)
                        == [.turnContext(model: "k3d1-agent", project: "app"), .turnActive(requested)],
                     "a Kimi request names the model in use")
        let usage = line(#"{"type":"usage.record","agentId":"main","model":"k3d1-agent","usage":{"inputOther":1010,"output":184,"inputCacheRead":20480,"inputCacheCreation":0},"usageScope":"turn","time":1793388951697}"#)
        let entries = reader.parse(usage, state: &state, now: now)
        if case .usage(let key, let record, _)? = entries.first {
            suite.expect(key == "kimi:conv-1:main:turn:1793388951697" && record.provider == .kimi
                            && record.model == "k3d1-agent" && record.project == "app" && record.session == "conv-1"
                            && record.tokens == AgentTokens(input: 1010, cacheRead: 20480, output: 184)
                            && record.date == Date(timeIntervalSince1970: 1_793_388_951.697),
                         "a Kimi usage record becomes one response")
        } else {
            suite.expect(false, "a Kimi usage record becomes one response")
        }
        suite.expect(entries.count == 2, "a Kimi response keeps its turn active")
        let child = line(#"{"type":"usage.record","agentId":"explorer","model":"k3-agent","usage":{"inputOther":5,"output":5,"inputCacheCreation":0},"usageScope":"turn","time":1793388952000}"#)
        let childEntries = reader.parse(child, state: &state, now: now)
        if case .usage(let key, let record, _)? = childEntries.first {
            suite.expect(key.hasPrefix("kimi:conv-1:explorer:") && record.model == "k3-agent" && state.model == "k3d1-agent",
                         "a Kimi subagent response counts without changing the main model")
        } else {
            suite.expect(false, "a Kimi subagent response counts without changing the main model")
        }
        let childEnd = line(#"{"type":"turn.ended","agentId":"explorer","turnId":0,"reason":"completed","durationMs":10,"time":1793388952100}"#)
        suite.expect(reader.parse(childEnd, state: &state, now: now).isEmpty && state.turnOpen,
                     "a Kimi subagent cannot end the person's turn")
        let ended = line(#"{"type":"turn.ended","agentId":"main","turnId":0,"reason":"completed","durationMs":1127805,"time":1793390071961}"#)
        suite.expect(reader.parse(ended, state: &state, now: now)
                        == [.turnEnded(Date(timeIntervalSince1970: 1_793_390_071.961), completed: true, duration: 1127.805)]
                        && !state.turnOpen, "a Kimi turn end finishes the turn")
        let again = line(#"{"turnId":0,"outcome":"done","type":"agent.turn.ended","time":1793390071957,"kind":"event"}"#)
        suite.expect(reader.parse(again, state: &state, now: now).isEmpty, "the second Kimi turn end is ignored")

        let root = AgentLogRoot(provider: .kimi, url: folder.appending(path: "sessions"))
        let base = root.url.path
        suite.expect(root.accepts(base + "/wd_a_1/conv-1/agents/main/wire.jsonl")
                        && !root.accepts(base + "/wd_a_1/conv-1/agents/main/other.jsonl")
                        && !root.accepts(base + "/wd_a_1/conv-1/logs/wire.jsonl")
                        && !root.accepts(base + "/wd_a_1/conv-1/agents/.tmp/wire.jsonl"),
                     "the Kimi root admits only agent wire logs")
        let found = AgentLogReader.discover([AgentLogRoot(provider: .kimi, url: folder.appending(path: "sessions"))],
                                            since: .distantPast)
        suite.expect(found.isEmpty, "a session without a wire log yields nothing")
        try? Data().write(to: session.appending(path: "agents/main/wire.jsonl"))
        let listed = AgentLogReader.discover([AgentLogRoot(provider: .kimi, url: AgentLogRoot.canonical(folder.appending(path: "sessions")))],
                                             since: .distantPast)
        suite.expect(listed.count == 1 && listed.first?.provider == .kimi && listed.first?.path.hasSuffix("/agents/main/wire.jsonl") == true,
                     "Kimi discovery finds each agent's wire log")
    }
}
