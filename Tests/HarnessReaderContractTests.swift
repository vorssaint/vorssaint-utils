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
        kimiUsageIdentity(suite)
        kimiLiveTurns(suite)
        kimiPrivacy(suite)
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
        var state = AgentLogState()
        KimiReader.adopt(
            path: "/Users/me/.kimi-code/sessions/wm_1/session_abc/agents/main/wire.jsonl",
            into: &state)
        let reader = AgentProvider.kimi.reader
        suite.expect(state.session == "session_abc",
                     "a Kimi wire path names the session")
        let snapshot = line(#"{"type":"changeNotifier.snapshot","workspacePrimaryByWorkspace":{"wm_1":"/Users/me/code/app"}}"#)
        suite.expect(reader.parse(snapshot, state: &state, now: now).isEmpty && state.project == "app",
                     "a Kimi workspace snapshot names the project without a turn")
        let prompt = line(#"{"type":"turn.prompt","time":1790088000000,"turnId":"t1","origin":{"kind":"user"},"input":"private"}"#)
        suite.expect(reader.parse(prompt, state: &state, now: now)
                        == [.turnBegan(Date(timeIntervalSince1970: 1_790_088_000)),
                            .turnContext(model: "", project: "app")] && state.turnOpen,
                     "a Kimi user prompt opens its turn under the known project")
        let injected = line(#"{"type":"turn.prompt","time":1790088001000,"turnId":"t2","origin":{"kind":"system"},"input":"private"}"#)
        suite.expect(reader.parse(injected, state: &state, now: now).isEmpty && state.turnOpen,
                     "an injected Kimi prompt never touches the turn")
        let usage = line(#"{"type":"usage.record","time":1790088010000,"model":"kimi-code/k3-256k","usage":{"inputOther":1200,"inputCacheCreation":300,"inputCacheRead":5000,"output":800},"usageScope":"turn"}"#)
        let entries = reader.parse(usage, state: &state, now: now)
        guard case .usage(let key, let record, _)? = entries.first(where: {
            if case .usage = $0 { return true }
            return false
        }) else {
            suite.expect(false, "a Kimi usage record counts its request")
            return
        }
        suite.expect(!key.contains("session_abc") && record.model == "kimi-code/k3-256k"
                        && record.session == "session_abc" && record.project == "app"
                        && state.model == "kimi-code/k3-256k",
                     "a Kimi usage record is keyed apart from its session and names its model, session and project")
        suite.expect(record.tokens == AgentTokens(input: 1200, cacheWrite: 300, cacheRead: 5000, output: 800, reasoning: 0),
                     "fresh, cache write, cache read and output are read from the record")
        let zero = line(#"{"type":"usage.record","time":1790088011000,"model":"kimi-code/k3-256k","usage":{"inputOther":0,"inputCacheCreation":0,"inputCacheRead":0,"output":0}}"#)
        suite.expect(reader.parse(zero, state: &state, now: now).isEmpty,
                     "a zero Kimi usage record never counts")
        let repeated = line(#"{"type":"context.append_loop_event","time":1790088011000,"event":{"type":"step.end","finishReason":"end_turn","usage":{"inputOther":1200,"output":800}}}"#)
        suite.expect(reader.parse(repeated, state: &state, now: now).isEmpty,
                     "usage a step repeats never counts twice")
        let step = line(#"{"type":"context.append_loop_event","time":1790088012000,"event":{"type":"step.end","finishReason":"tool_use"}}"#)
        suite.expect(reader.parse(step, state: &state, now: now)
                        == [.turnActive(Date(timeIntervalSince1970: 1_790_088_012))] && state.turnOpen,
                     "a Kimi step expecting tools keeps the turn active")
        let end = line(#"{"type":"turn.ended","time":1790088020000,"turnId":"t1","reason":"completed","durationMs":20000}"#)
        suite.expect(reader.parse(end, state: &state, now: now)
                        == [.turnEnded(Date(timeIntervalSince1970: 1_790_088_020), completed: true, duration: 20)]
                        && !state.turnOpen,
                     "a Kimi turn ending finishes its turn with its duration")
        let stray = line(#"{"type":"turn.ended","time":1790088021000,"turnId":"t3","reason":"completed"}"#)
        suite.expect(reader.parse(stray, state: &state, now: now).isEmpty,
                     "a Kimi turn ending without an open turn stays quiet")
        let failed = line(#"{"type":"turn.prompt","time":1790088022000,"turnId":"t4","origin":{"kind":"user"},"input":"private"}"#)
        _ = reader.parse(failed, state: &state, now: now)
        let failedEnd = line(#"{"type":"turn.ended","time":1790088025000,"turnId":"t4","reason":"failed","durationMs":3000}"#)
        suite.expect(reader.parse(failedEnd, state: &state, now: now)
                        == [.turnEnded(Date(timeIntervalSince1970: 1_790_088_025), completed: false, duration: 3)],
                     "a failed Kimi turn ends unfinished")
    }

    private static func kimiUsage(_ time: Int, input: Int, model: String = "kimi-code/k3") -> String {
        #"{"type":"usage.record","agentId":"main","time":\#(time),"model":"\#(model)","usage":{"inputOther":\#(input),"inputCacheCreation":0,"inputCacheRead":0,"output":10},"usageScope":"turn"}"#
    }

    private static func kimiUsageIdentity(_ suite: TestSuite) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "vorss-kimi-fork-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date(timeIntervalSince1970: 1_790_089_000)
        func wire(_ session: String, _ lines: [String]) -> String {
            let url = folder.appending(path: "wd_app_1/\(session)/agents/main/wire.jsonl")
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: url)
            } catch { suite.expect(false, "the Kimi fork fixture writes its wire: \(error)") }
            return url.path
        }
        func read(_ cursor: AgentLogCursor, into store: AgentUsageStore) {
            AgentLogReader.readAppended(cursor) { line in
                store.apply(AgentLogParser.parseKimi(line, state: &cursor.state, now: now), file: cursor.path,
                            provider: .kimi, tracksTurns: true, modified: cursor.modified, now: now)
            }
        }
        func inputs(_ store: AgentUsageStore) -> [Int] { store.records.map(\.tokens.input).sorted() }

        let moment = 1_790_088_010_000
        // Two different requests and two identical ones share a millisecond.
        let shared = [kimiUsage(moment, input: 100), kimiUsage(moment, input: 200), kimiUsage(moment, input: 100)]
        let parentLines = shared + [kimiUsage(moment + 5000, input: 400)]
        let parent = wire("session_parent", parentLines)
        let fork = wire("session_fork", shared + [#"{"type":"forked","agentId":"main","time":\#(moment + 1000)}"#,
                                                  kimiUsage(moment + 6000, input: 800)])
        for order in [[parent, fork], [fork, parent]] {
            let store = AgentUsageStore()
            for path in order { read(AgentLogCursor(path: path, provider: .kimi), into: store) }
            suite.expect(inputs(store) == [100, 100, 200, 400, 800]
                            && store.records.compactMap(\.cost).count == 5
                            && abs(store.records.compactMap(\.cost).reduce(0, +) - 0.00555) < 1e-9,
                         "a Kimi parent and its fork count shared history once and their own requests each")
            for path in order { read(AgentLogCursor(path: path, provider: .kimi), into: store) }
            suite.expect(inputs(store) == [100, 100, 200, 400, 800], "reading Kimi wires again counts nothing twice")
            store.forget(files: [parent])
            suite.expect(inputs(store) == [100, 100, 200, 800],
                         "history a Kimi fork still holds outlives its parent's wire")
        }

        // A launch that ends between two records of one millisecond.
        let resumedPath = wire("session_resumed", Array(shared.prefix(2)))
        let first = AgentUsageStore()
        let cursor = AgentLogCursor(path: resumedPath, provider: .kimi)
        read(cursor, into: first)
        let contents = AgentUsageArchive.Contents(providers: [.kimi], store: first.saved, cursors: [cursor.saved])
        let decoded = AgentUsageArchive.decode(AgentUsageArchive.encode(contents, build: "1"), build: "1")
        suite.expect(decoded == contents && !cursor.state.kimiUsageRepeats.isEmpty
                        && decoded?.store.records.allSatisfy { $0.billable.cacheWriteTierUnknown } == true,
                     "saved Kimi progress keeps its identity counters and unknown cache tier")
        guard let decoded, let saved = decoded.cursors.first, let handle = FileHandle(forWritingAtPath: resumedPath) else {
            suite.expect(false, "saved Kimi progress reads back")
            return
        }
        handle.seekToEndOfFile()
        handle.write(Data((shared[2] + "\n").utf8))
        try? handle.close()
        let resumed = AgentUsageStore(saved: decoded.store)
        guard let restored = AgentLogCursor(saved: saved) else {
            suite.expect(false, "a Kimi wire that only grew resumes where it stopped")
            return
        }
        read(restored, into: resumed)
        suite.expect(inputs(resumed) == [100, 100, 200],
                     "an identical Kimi request written after a restart still counts")
        read(AgentLogCursor(path: resumedPath, provider: .kimi), into: resumed)
        suite.expect(inputs(resumed) == [100, 100, 200],
                     "reading a whole Kimi wire again after a restart counts nothing twice")
    }

    private static func kimiLiveTurns(_ suite: TestSuite) {
        let start = 1_790_088_000
        let idle = NotchAgentSupport.idleTurn
        let store = AgentUsageStore()
        var state = AgentLogState()
        func at(_ seconds: Int) -> Date { Date(timeIntervalSince1970: Double(start + seconds)) }
        func feed(_ json: String) {
            store.apply(AgentLogParser.parseKimi(line(json), state: &state, now: at(0)), file: "kimi",
                        provider: .kimi, tracksTurns: true, modified: at(0), now: at(0))
        }
        func event(_ type: String, _ seconds: Int) -> String {
            #"{"type":"context.append_loop_event","time":\#((start + seconds) * 1000),"event":{"type":"\#(type)","part":{"type":"text","text":"private"}}}"#
        }
        feed(#"{"type":"changeNotifier.snapshot","workspacePrimaryByWorkspace":{"wd_app_1":"/Users/me/code/app"}}"#)
        feed(#"{"type":"turn.prompt","time":\#(start * 1000),"origin":{"kind":"user"},"input":"private"}"#)
        suite.expect(store.turns["kimi"]?.project == "app" && store.turns["kimi"]?.tokens.total == 0,
                     "a Kimi card names its project before the first response")
        feed(event("step.begin", 1))
        // Each event comes before the idle limit, the whole response long after it.
        for (type, seconds) in [("content.part", 500), ("tool.call", 1000), ("tool.result", 1500), ("content.part", 2000)] {
            feed(event(type, seconds))
            store.closeIdleTurns(now: at(seconds + 1), after: idle)
            suite.expect(store.turns["kimi"]?.lastActivity == at(seconds) && store.turns["kimi"]?.project == "app",
                         "a Kimi \(type) event keeps a long response live")
        }
        feed(#"{"type":"context.append_loop_event","event":{"type":"content.part"}}"#)
        store.closeIdleTurns(now: at(2000) + idle - 1, after: idle)
        suite.expect(store.turns["kimi"]?.lastActivity == at(2000), "a Kimi event without a time is no activity")
        store.closeIdleTurns(now: at(2000) + idle, after: idle)
        suite.expect(store.turns["kimi"] == nil, "a Kimi session with no more events goes idle")

        feed(#"{"type":"turn.ended","time":\#((start + 3000) * 1000),"reason":"completed"}"#)
        feed(event("tool.result", 3001))
        suite.expect(store.turns["kimi"] == nil && !state.turnOpen, "a late Kimi event never reopens a finished turn")

        var late = AgentLogState()
        _ = AgentLogParser.parseKimi(line(event("step.begin", 0)), state: &late, now: at(0))
        let snapshot = line(#"{"type":"changeNotifier.snapshot","workspacePrimaryByWorkspace":{"wm_1":"/Users/me/code/late"}}"#)
        suite.expect(AgentLogParser.parseKimi(snapshot, state: &late, now: at(0)) == [.turnContext(model: "", project: "late")],
                     "a Kimi snapshot that arrives mid-turn names the card")
    }

    private static func kimiPrivacy(_ suite: TestSuite) {
        let now = Date(timeIntervalSince1970: 0)
        var state = AgentLogState()
        let nested = #"{"type":"changeNotifier.snapshot","workspacePrimaryByWorkspace":{"wm_1":"/private/secret"}}"#
        for outer in [#"{"type":"context.append_message","message":\#(nested)}"#,
                      #"{"message":\#(nested),"type":"context.append_message"}"#] {
            suite.expect(AgentLogParser.parseKimi(line(outer), state: &state, now: now).isEmpty && state == AgentLogState(),
                         "a snapshot nested in a Kimi message is not metadata")
        }
        // "\q" is no JSON escape: decoding the whole line would fail.
        let snapshot = line(#"{"type":"changeNotifier.snapshot","modelPool":{"note":"\q"},"workspacePrimaryByWorkspace":{"wm_1":"/Users/me/code/app"}}"#)
        _ = AgentLogParser.parseKimi(snapshot, state: &state, now: now)
        suite.expect(state.project == "app", "the Kimi workspace map is read without decoding the rest of its line")

        state.turnOpen = true
        let result = line(#"{"type":"context.append_loop_event","time":1790088000000,"event":{"type":"tool.result","output":{"type":"usage.record","note":"\q"}}}"#)
        suite.expect(AgentLogParser.parseKimi(result, state: &state, now: now)
                        == [.turnActive(Date(timeIntervalSince1970: 1_790_088_000))],
                     "a Kimi tool result shows activity whatever its contents, which are never decoded")
    }
}
