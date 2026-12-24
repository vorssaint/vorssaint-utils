// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum AntigravityAgentTests {
    static func run(_ suite: TestSuite) {
        parsingAndTurns(suite)
        contextWindow(suite)
        streamedPlannerUsage(suite)
        discoveryAndSymlinks(suite)
        tokenlessAndRepricing(suite)
        quotaParsingAndBounds(suite)
        quotaArchivePrivacy(suite)
        quotaExecutableFallback(suite)
        modelDisplayNames(suite)
    }

    private static func line(_ json: String) -> Data { Data(json.utf8) }

    private static func parsingAndTurns(_ suite: TestSuite) {
        let now = Date(timeIntervalSince1970: 1_790_035_200)
        var state = AgentLogState()
        AntigravityReader.adopt(
            path: "/tmp/agent-data/conv-alpha/.system_generated/logs/transcript.jsonl",
            into: &state)
        suite.expect(state.session == "conv-alpha",
                     "Antigravity recovers conversation id from a validated transcript path even when symlinked")

        let reader = AntigravityReader()
        let store = AgentUsageStore()
        store.reportsTransitions = true
        let file = "/tmp/agent-data/conv-alpha/.system_generated/logs/transcript.jsonl"

        // User prompt with Active Workspaces header opens a turn and sets the project.
        let prompt1 = line(#"{"step_index":0,"type":"USER_INPUT","status":"DONE","created_at":"2026-09-21T23:40:00Z","content":"Active Workspaces:\n- /Users/me/code/vorssaint-utils\nPrompt text"}"#)
        let e1 = reader.parse(prompt1, state: &state, now: now)
        _ = store.apply(e1, file: file, provider: .antigravity, tracksTurns: true, modified: now, now: now)
        suite.expect(state.turnOpen && state.project == "vorssaint-utils" && store.live.count == 1,
                     "Antigravity USER_INPUT opens a turn and keeps the workspace name")

        // Planner response with tool call on a nested file keeps workspace and keeps turn open.
        let step1 = line(#"{"step_index":1,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-09-21T23:40:10Z","model":"gemini-4-neon-high","input_tokens":1000,"cache_read_tokens":2000,"output_tokens":300,"tool_calls":[{"name":"read_file","args":{"Path":"/Users/me/code/vorssaint-utils/Sources/Views/Main.swift"}}]}"#)
        let e2 = reader.parse(step1, state: &state, now: now)
        let ev2 = store.apply(e2, file: file, provider: .antigravity, tracksTurns: true, modified: now, now: now)
        suite.expect(state.turnOpen && ev2.isEmpty && state.project == "vorssaint-utils"
                        && store.live.first?.tokens.input == 1000
                        && store.live.first?.tokens.cacheRead == 2000
                        && store.live.first?.tokens.output == 300
                        && store.live.first?.hasUnpricedUsage == true,
                     "planner response with tool calls keeps turn open, records separate cache tokens and tracks unpriced live usage")

        // Strip cost readout marks unpriced Antigravity live turn as unknown alone and partial beside a priced turn.
        let singleSnapshot = AgentUsageSnapshot(live: store.live)
        suite.expect(NotchAgentSupport.stripReading(singleSnapshot, readout: .cost, display: .remaining, now: now) == "—",
                     "an unpriced live Antigravity turn shows unknown cost rather than $0.00")
        let pricedTurn = AgentLiveSession(id: "claude-live", provider: .claude, started: now.addingTimeInterval(-30),
                                          lastActivity: now, model: "claude-opus-5-5", project: "app",
                                          tokens: AgentTokens(input: 100, output: 50), cost: 1.25)
        let mixedSnapshot = AgentUsageSnapshot(live: [pricedTurn] + store.live)
        suite.expect(NotchAgentSupport.stripReading(mixedSnapshot, readout: .cost, display: .remaining, now: now) == "≥ " + AgentFormat.cost(1.25),
                     "an unpriced Antigravity turn marks a combined live cost readout as partial")

        // GENERIC step containing a fake model string must NOT change state.model.
        let generic = line(#"{"step_index":2,"type":"GENERIC","status":"DONE","created_at":"2026-09-21T23:40:15Z","content":"modelName: evil-fake-model Model Selection: Fake"}"#)
        let e3 = reader.parse(generic, state: &state, now: now)
        suite.expect(e3 == [.turnActive(nil)] && state.model == "gemini-4-neon-high",
                     "GENERIC tool output keeps an open turn active without decoding content or hijacking model")

        // Checkpoint adds tokens without inflating response count.
        let checkpoint = line(#"{"step_index":3,"type":"CHECKPOINT","status":"DONE","created_at":"2026-09-21T23:40:20Z","model":"gemini-4-neon-high","input_tokens":500,"output_tokens":100}"#)
        let e4 = reader.parse(checkpoint, state: &state, now: now)
        _ = store.apply(e4, file: file, provider: .antigravity, tracksTurns: true, modified: now, now: now)
        suite.expect(store.live.first?.contextTokens == 3300, "checkpoint totals do not replace the latest planner context")
        let checkpointRecord = store.records.last
        suite.expect(checkpointRecord?.requests == 0 && checkpointRecord?.tokens.total == 600,
                     "Antigravity CHECKPOINT preserves token counters without counting as a planner reply")

        // Final planner response completes the turn and emits a finished event.
        let stepFinal = line(#"{"step_index":4,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-09-21T23:40:30Z","model":"gemini-4-neon-high","input_tokens":400,"cache_read_tokens":3000,"output_tokens":200}"#)
        let e5 = reader.parse(stepFinal, state: &state, now: now)
        let finishNow = Date(timeIntervalSince1970: 1_790_034_040)
        let ev5 = store.apply(e5, file: file, provider: .antigravity, tracksTurns: true, modified: finishNow, now: finishNow)
        suite.expect(!state.turnOpen && store.live.isEmpty && ev5.count == 1,
                     "final Antigravity planner response completes the turn")
        if case .finished(let provider, let duration, _, let tokens, let project)? = ev5.first {
            suite.expect(provider == .antigravity && abs(duration - 30) < 0.01 && tokens == 7500 && project == "vorssaint-utils",
                         "Antigravity finished event carries provider, duration, measured tokens and workspace")
        } else {
            suite.expect(false, "expected finished event for Antigravity turn")
        }

        // A new USER_INPUT while a turn is open closes the old turn without completion notice.
        let prompt2 = line(#"{"step_index":5,"type":"USER_INPUT","status":"DONE","created_at":"2026-09-21T23:41:00Z"}"#)
        _ = store.apply(reader.parse(prompt2, state: &state, now: now),
                        file: file, provider: .antigravity, tracksTurns: true, modified: now, now: now)
        let prompt3 = line(#"{"step_index":6,"type":"USER_INPUT","status":"DONE","created_at":"2026-09-21T23:45:00Z"}"#)
        let evOverlap = store.apply(reader.parse(prompt3, state: &state, now: now),
                                    file: file, provider: .antigravity, tracksTurns: true, modified: now, now: now)
        suite.expect(evOverlap.isEmpty && state.turnOpen && store.live.count == 1,
                     "a new user prompt closes an unanswered previous turn without a completion notice")

        // CANCELED planner response closes turn without completion notice.
        let canceled = line(#"{"step_index":7,"type":"PLANNER_RESPONSE","status":"CANCELED","created_at":"2026-09-21T23:45:10Z","model":"gemini-4-neon-high"}"#)
        let evCancel = store.apply(reader.parse(canceled, state: &state, now: now),
                                   file: file, provider: .antigravity, tracksTurns: true, modified: now, now: now)
        suite.expect(evCancel.isEmpty && !state.turnOpen && store.live.isEmpty,
                     "a CANCELED planner response closes the turn without announcing completion")

        // Command cwd fallback works when no workspace is set, while file path args never set project.
        var noWorkspace = AgentLogState()
        let fileCallOnly = line(#"{"step_index":1,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-09-21T23:46:00Z","tool_calls":[{"name":"read_file","args":{"Path":"/Users/me/repo/src/views/main.swift"}}]}"#)
        _ = reader.parse(fileCallOnly, state: &noWorkspace, now: now)
        suite.expect(noWorkspace.project.isEmpty,
                     "file-path tool arguments never become the Antigravity project name")
        let cmdCall = line(#"{"step_index":2,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-09-21T23:46:05Z","tool_calls":[{"name":"run_command","args":{"Cwd":"/Users/me/repo"}}]}"#)
        _ = reader.parse(cmdCall, state: &noWorkspace, now: now)
        suite.expect(noWorkspace.project == "repo",
                     "a command working directory names the project when no workspace header appeared")

        // Large tool-call payloads are scanned in place without decoding file contents or mistaking quoted text for Cwd.
        var largeToolState = AgentLogState()
        let filler = String(repeating: "x", count: 256_000)
        let largeCall = line(#"{"step_index":1,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-09-21T23:46:10Z","tool_calls":[{"name":"write_file","args":{"Path":"/Users/me/other/file.txt","Content":"{\"Cwd\":\"/Users/me/fake\"} \#(filler)"}},{"name":"run_command","args":{"Cwd":"/Users/me/real-repo"}}]}"#)
        let largeEntries = reader.parse(largeCall, state: &largeToolState, now: now)
        suite.expect(largeToolState.turnOpen && largeToolState.project == "real-repo" && !largeEntries.isEmpty,
                     "large tool_calls payloads skip file arguments in place and extract only explicit command Cwd fields")
    }

    private static func streamedPlannerUsage(_ suite: TestSuite) {
        let now = Date()
        let reader = AntigravityReader()
        var state = AgentLogState(session: "streamed")
        var store = AgentUsageStore()
        func read(_ json: String) {
            store.apply(reader.parse(line(json), state: &state, now: now), file: "streamed",
                        provider: .antigravity, tracksTurns: true, modified: now, now: now)
        }
        func snapshot() -> AgentUsageSnapshot {
            store.snapshot(plans: [:], providers: [.antigravity], now: now)
        }
        func height(_ snapshot: AgentUsageSnapshot) -> CGFloat {
            let tiles = NotchAgentSupport.tiles(cards: [.limits, .context, .spend],
                                                providers: [.antigravity], snapshot: snapshot)
            return NotchAgentSupport.contentHeight(NotchAgentSupport.rows(tiles, width: 424))
        }
        read(#"{"type":"PLANNER_RESPONSE","status":"RUNNING","step_index":1}"#)
        let pending = snapshot()
        suite.expect(pending.live.first?.hasUnpricedUsage == true && pending.live.first?.contextTokens == nil,
                     "a model-less running step starts without a context reading or price")
        read(#"{"type":"PLANNER_RESPONSE","status":"DONE","step_index":1,"model":"claude-opus-5-5","input_tokens":1000,"output_tokens":50,"tool_calls":[{"name":"test"}]}"#)
        let measured = snapshot()
        let price = store.records.first?.cost
        suite.expect(store.records.count == 1 && store.records.first?.model == "claude-opus-5-5"
                     && (price ?? 0) > 0 && measured.live.first?.cost == price
                     && measured.live.first?.hasUnpricedUsage == false && measured.live.first?.contextTokens == 1050
                     && measured.usage(.today).models.first?.name == AgentPricing.displayName("claude-opus-5-5"),
                     "late model and counters update the same record, summary, context and live price")
        store.reprice()
        suite.expect(store.records.first?.cost == price, "late model attribution survives repricing")
        typealias Layout = NotchAgentSupport.LayoutKey
        suite.expect(Layout(pending) != Layout(measured) && height(measured) > height(pending),
                     "a first context reading grows the island without a new live provider")
        read(#"{"type":"PLANNER_RESPONSE","status":"RUNNING","step_index":1,"output_tokens":80}"#)
        suite.expect(Layout(snapshot()) == Layout(measured) && store.live.first?.contextTokens == 1080,
                     "streaming more tokens does not resize an existing context card")
        read(#"{"type":"PLANNER_RESPONSE","status":"RUNNING","step_index":2}"#)
        read(#"{"type":"PLANNER_RESPONSE","status":"RUNNING","step_index":3}"#)
        suite.expect(Layout(snapshot()) == Layout(pending), "losing the context reading restores the original layout")
        let saved = AgentUsageArchive.Contents(providers: [.antigravity], store: store.saved, cursors: [])
        let data = AgentUsageArchive.encode(saved, build: "stream")
        guard let decoded = AgentUsageArchive.decode(data, build: "stream") else {
            suite.expect(false, "the archive restores a turn with multiple outstanding prices")
            return
        }
        store = AgentUsageStore(saved: decoded.store)
        suite.expect(snapshot().usage(.today).total.unmeteredResponses == 2,
                     "the summary counts pending steps separately from unknown prices")
        read(#"{"type":"PLANNER_RESPONSE","status":"RUNNING","step_index":2,"input_tokens":30}"#)
        read(#"{"type":"PLANNER_RESPONSE","status":"RUNNING","step_index":2,"input_tokens":30}"#)
        let partial = snapshot()
        suite.expect(partial.usage(.today).total.unmeteredResponses == 1 && partial.usage(.today).total.unpriced == 0
                     && partial.hasPartialCost(.today), "resolving one step preserves the other unmetered reading")
        suite.expect(store.live.first?.unpricedResponses == 1, "replayed counters leave another unresolved step partial")
        read(#"{"type":"PLANNER_RESPONSE","status":"RUNNING","step_index":3,"input_tokens":40}"#)
        suite.expect(store.live.first?.hasUnpricedUsage == false, "only the last resolved step clears partial pricing")
        let complete = snapshot()
        suite.expect(AgentPeriod.allCases.allSatisfy { !complete.hasPartialCost($0) && complete.usage($0).total.unpriced == 0 }
                     && !complete.historyTotal.hasPartialCost && complete.historyTotal.unpriced == 0
                     && complete.hours.allSatisfy { !$0.total.hasPartialCost && $0.total.unpriced == 0 }
                     && complete.usage(.today).models.allSatisfy { !$0.totals.hasPartialCost && $0.totals.unpriced == 0 },
                     "incremental counters clear partial pricing in periods, history, hours and model shares")

        store = AgentUsageStore()
        state = AgentLogState(session: "streamed")
        read(#"{"type":"PLANNER_RESPONSE","status":"RUNNING","step_index":1,"input_tokens":500}"#)
        read(#"{"type":"PLANNER_RESPONSE","status":"RUNNING","step_index":1,"model":"claude-opus-5-5"}"#)
        suite.expect(store.live.first?.hasUnpricedUsage == false && (store.records.first?.cost ?? 0) > 0
                     && store.live.first?.contextTokens == 500, "model-only updates price already measured tokens")

        // The next step inherits Opus until its own model arrives, even across a restart.
        read(#"{"type":"PLANNER_RESPONSE","status":"RUNNING","step_index":2}"#)
        let inherited = snapshot()
        suite.expect(inherited.hasPartialCost(.today) && store.records.last?.model == "claude-opus-5-5",
                     "a pending step provisionally uses the preceding response's model")
        let archive = AgentUsageArchive.Contents(providers: [.antigravity], store: store.saved, cursors: [])
        guard let restored = AgentUsageArchive.decode(AgentUsageArchive.encode(archive, build: "switch"), build: "switch") else {
            suite.expect(false, "inherited model metadata survives an archive round trip")
            return
        }
        store = AgentUsageStore(saved: restored.store)
        _ = snapshot()
        read(#"{"type":"PLANNER_RESPONSE","status":"RUNNING","step_index":2,"model":"claude-sonnet-4-6","input_tokens":1000}"#)
        let switched = snapshot()
        let sonnet = AgentPricing.cost(AgentBillable(tokens: AgentTokens(input: 1000)), model: "claude-sonnet-4-6")
        suite.expect(store.records.last?.model == "claude-sonnet-4-6" && store.records.last?.cost == sonnet.cost
                     && switched.live.first?.model == "claude-sonnet-4-6" && switched.live.first?.contextTokens == 1000
                     && switched.usage(.today).models.count == 2 && !switched.hasPartialCost(.today),
                     "an explicit Sonnet update replaces inherited Opus pricing, model share and context")
        state.model = "claude-opus-5-5"
        read(#"{"type":"PLANNER_RESPONSE","status":"RUNNING","step_index":2,"output_tokens":50}"#)
        suite.expect(store.records.last?.model == "claude-sonnet-4-6" && store.live.first?.contextTokens == 1050,
                     "a later update without a model keeps the step's explicit attribution")
    }

    private static func contextWindow(_ suite: TestSuite) {
        for (model, limit) in [
            ("gemini-4-neon-high", 1_000_000), ("Claude Haiku 5.5", 1_000_000),
            ("anthropic/claude-sonnet-4-6", 1_000_000), ("claude-opus-4-8", 1_000_000),
            ("claude-sonnet-4-5", 200_000), ("claude-3-5-sonnet", 200_000),
            ("openai/gpt-6-astra", 1_050_000), ("gpt-5.5", 1_050_000),
            ("gpt-5.6-luna", 1_050_000), ("gpt-5", 400_000), ("o3-mini", 200_000)
        ] {
            suite.expect(AgentContextWindow.estimate(for: model) == limit, "context estimate for \(model)")
        }
        suite.expect(AgentContextWindow.estimate(for: "unknown") == nil
                     && AgentFormat.contextLimit(1_050_000, locale: Locale(identifier: "en_US")) == "1.05M",
                     "unknown models have no guessed percentage and 1.05M retains both decimals")
        let store = AgentUsageStore()
        let now = Date()
        let file = "conversation"
        func apply(_ entries: [AgentLogEntry], to source: String = "conversation", parent: String? = nil) {
            store.apply(entries, file: source, provider: .antigravity, tracksTurns: parent == nil,
                        parent: parent, modified: now, now: now)
        }
        func reply(_ key: String, _ time: Double, _ input: Int, model: String = "gemini-4-neon-high") -> AgentLogEntry {
            let tokens = AgentTokens(input: input, cacheWrite: 50, cacheRead: 150, output: 100, reasoning: 10)
            let record = AgentUsageRecord(provider: .antigravity, date: now.addingTimeInterval(time),
                                          model: model, project: "", session: file, tokens: tokens, cost: nil, savings: 0)
            return .usage(key: key, record: record, billable: AgentBillable(tokens: tokens))
        }
        apply([.turnBegan(now), reply("one", 1, 97_700), reply("two", 3, 700),
               reply("late", 2, 10_000)])
        apply([reply("child", 4, 30_000)], to: "child", parent: file)
        let snapshot = AgentUsageSnapshot(live: store.live)
        let context = NotchAgentSupport.context(snapshot, providers: [.antigravity])
        suite.expect(context?.used == 1000 && context?.fraction == 0.001 && store.live.first?.tokens.total == 139_600,
                     "context shrinks after compaction and ignores older replies and subagent usage while totals keep both")
        suite.expect(AgentUsageStore(saved: store.saved).live.first?.contextTokens == 1000,
                     "restoring an open turn derives context from saved requests")
        suite.expect(NotchAgentSupport.tiles(cards: [.limits, .context], providers: [.antigravity], snapshot: snapshot)
                        .map(\.card) == [.limits, .context]
                     && NotchAgentSupport.tiles(cards: [.context], providers: [.codex], snapshot: snapshot).isEmpty,
                     "the context card follows visible providers")
        apply([.turnBegan(now), reply("second", 5, 250_000, model: "o3")], to: "second")
        let latest = NotchAgentSupport.context(AgentUsageSnapshot(live: store.live), providers: [.antigravity])
        suite.expect(latest?.session.id == "second" && latest?.limit == 400_000,
                     "the most recent visible session wins and an exceeded estimate moves to a larger tier")
        apply([reply("oversize", 6, 1_100_000, model: "o3")], to: "second")
        suite.expect(store.live.first(where: { $0.id == "second" }).flatMap(AgentContextWindow.init) == nil,
                     "requests beyond all known tiers do not produce a false full ring")
        _ = store.forget(files: ["second"])
        suite.expect(store.live.first?.contextTokens == 1000, "removing another session preserves the request index")
        apply([.turnEnded(now, completed: true, duration: nil)])
        suite.expect(NotchAgentSupport.tiles(cards: [.context], providers: [.antigravity],
                                             snapshot: AgentUsageSnapshot(live: store.live)).isEmpty,
                     "a completed turn leaves no stale live context card")
    }

    private static func discoveryAndSymlinks(_ suite: TestSuite) {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appending(path: "antigravity-discovery-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? fm.removeItem(at: temp) }
        do {
            for variant in ["antigravity", "antigravity-ide", "antigravity-cli"] {
                let logs = temp.appending(path: ".gemini/\(variant)/brain/conv-\(variant)/.system_generated/logs", directoryHint: .isDirectory)
                try fm.createDirectory(at: logs, withIntermediateDirectories: true)
                try Data("{}".utf8).write(to: logs.appending(path: "transcript.jsonl"))
                // Unrelated files under the same conversation must be ignored.
                try Data("{}".utf8).write(to: logs.appending(path: "transcript_full.jsonl"))
                try Data("{}".utf8).write(to: logs.appending(path: "chunk-0.jsonl"))
                let scratch = temp.appending(path: ".gemini/\(variant)/brain/conv-\(variant)/scratch", directoryHint: .isDirectory)
                try fm.createDirectory(at: scratch, withIntermediateDirectories: true)
                try Data("{}".utf8).write(to: scratch.appending(path: "notes.jsonl"))
            }
            let roots = AgentLogRoot.all(home: temp, providers: [.antigravity])
            let found = AgentLogReader.discover(roots, since: .distantPast)
            suite.expect(found.count == 3 && found.allSatisfy { $0.provider == .antigravity && $0.path.hasSuffix("/.system_generated/logs/transcript.jsonl") },
                         "shallow discovery finds transcript.jsonl across desktop, IDE and CLI brain roots and ignores unrelated JSONL files")

            // A Claude root under a path containing `/brain/` still accepts its own logs.
            let claudeRoot = AgentLogRoot(provider: .claude, url: temp.appending(path: "brain/claude-projects", directoryHint: .isDirectory))
            suite.expect(claudeRoot.accepts(claudeRoot.url.appending(path: "session-1.jsonl").path),
                         "Antigravity path filtering never rejects Claude logs under a /brain/ folder")
        } catch {
            suite.expect(false, "discovery fixture failed: \(error)")
        }
    }

    private static func tokenlessAndRepricing(_ suite: TestSuite) {
        let now = Date(timeIntervalSince1970: 1_790_035_200)
        var state = AgentLogState()
        state.session = "legacy-conv"
        let reader = AntigravityReader()
        let store = AgentUsageStore()
        // Legacy planner response with a known priced model but NO measured token counters.
        let legacy = line(#"{"step_index":1,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-09-21T23:40:00Z","model":"claude-opus-5-5"}"#)
        _ = store.apply(reader.parse(legacy, state: &state, now: now),
                        file: "/tmp/legacy.jsonl", provider: .antigravity, tracksTurns: true, modified: now, now: now)
        suite.expect(store.records.count == 1 && store.records[0].cost == nil && store.records[0].savings == 0,
                     "legacy tokenless Antigravity reply keeps cost unavailable")
        store.reprice()
        suite.expect(store.records[0].cost == nil && store.records[0].savings == 0,
                     "repricing preserves unavailable cost for legacy tokenless Antigravity replies")

        // Alongside a priced Claude reply, charts stay in dollars (fullyPriced) while cost is marked partial.
        let claudeBillable = AgentBillable(tokens: AgentTokens(input: 1000, output: 500))
        let claudeCost = AgentPricing.cost(claudeBillable, model: "claude-opus-5-5")
        let claudeRecord = AgentUsageRecord(provider: .claude, date: now, model: "claude-opus-5-5",
                                            project: "app", session: "c1", tokens: claudeBillable.tokens,
                                            cost: claudeCost.cost, savings: claudeCost.savings)
        _ = store.apply([.usage(key: "claude:1", record: claudeRecord, billable: claudeBillable)],
                        file: "/tmp/claude.jsonl", provider: .claude, tracksTurns: true, modified: now, now: now)
        let snap = store.snapshot(plans: [:], providers: [.claude, .antigravity], now: now)
        let today = snap.usage(.today)
        suite.expect(today.fullyPriced && snap.hasPartialCost(.today),
                     "tokenless Antigravity replies keep dollar views for Claude/Codex while marking total cost partial")
    }

    private static func quotaParsingAndBounds(_ suite: TestSuite) {
        let observed = Date(timeIntervalSince1970: 1_790_000_000)
        let json = """
        {
          "conversation_id": "",
          "status": "SUCCESS",
          "command": {
            "name": "usage",
            "data": {
              "groups": [
                {
                  "name": "Gemini Models",
                  "buckets": [
                    {
                      "id": "gemini-weekly",
                      "name": "Weekly Limit Remaining",
                      "window": "weekly",
                      "remaining_fraction": 0.65,
                      "reset_time": "2026-12-20T04:06:23Z"
                    },
                    {
                      "id": "gemini-5h",
                      "name": "Five Hour Limit Remaining",
                      "window": "5h",
                      "remaining_fraction": 0.87,
                      "reset_time": "2026-12-15T07:54:18Z"
                    },
                    {
                      "id": "gemini-overflow",
                      "name": "Overflow Duration",
                      "window": "99999999999999999h",
                      "remaining_fraction": 0.5
                    },
                    {
                      "id": "gemini-expired",
                      "name": "Expired Window",
                      "window": "5h",
                      "remaining_fraction": 0.2,
                      "reset_time": "2020-01-01T00:00:00Z"
                    }
                  ]
                },
                {
                  "name": "Claude and GPT models",
                  "buckets": [
                    {
                      "id": "3p-weekly",
                      "name": "Weekly Limit Remaining",
                      "window": "weekly",
                      "remaining_fraction": 1
                    },
                    {
                      "id": "3p-5h",
                      "name": "Five Hour Limit Remaining",
                      "window": "5h",
                      "remaining_fraction": 0.4,
                      "reset_time": "2026-12-15T08:00:00Z"
                    }
                  ]
                }
              ]
            }
          }
        }
        """
        let limits = AgentAntigravityServer.limits(Data(json.utf8), observed: observed)
        suite.expect(limits != nil && limits?.provider == .antigravity && limits?.source == .account,
                     "parses Antigravity CLI usage JSON into account limits")
        let windows = limits?.windows ?? []
        suite.expect(windows.count == 5,
                     "keeps valid windows including idle pools without reset_time and drops expired buckets")
        let geminiWeekly = windows.first { $0.id == "antigravity.gemini-weekly" }
        let gemini5h = windows.first { $0.id == "antigravity.gemini-5h" }
        let overflow = windows.first { $0.id == "antigravity.gemini-overflow" }
        let thirdParty5h = windows.first { $0.id == "antigravity.3p-5h" }
        suite.expect(geminiWeekly?.kind == .weekly && geminiWeekly?.minutes == 10_080 && geminiWeekly?.scope == nil
                        && abs((geminiWeekly?.usedPercent ?? 0) - 35) < 0.01,
                     "primary Gemini weekly bucket maps to scope-free weekly window with accurate used percent")
        suite.expect(gemini5h?.kind == .session && gemini5h?.minutes == 300 && gemini5h?.scope == nil
                        && abs((gemini5h?.usedPercent ?? 0) - 13) < 0.01,
                     "primary Gemini 5h bucket maps to scope-free session window")
        suite.expect(overflow?.kind == .other && overflow?.minutes == nil,
                     "huge duration strings are bounded without overflowing or dropping sibling buckets")
        suite.expect(thirdParty5h?.kind == .session && thirdParty5h?.scope == "Claude/GPT"
                        && abs((thirdParty5h?.usedPercent ?? 0) - 60) < 0.01,
                     "third-party model pool carries its scope label")

        // Backoff and failure classification.
        suite.expect(AgentAntigravityServer.interval(after: nil, pageVisible: true) == 60
                        && AgentAntigravityServer.interval(after: nil, pageVisible: false) == 300
                        && AgentAntigravityServer.interval(after: .missing, pageVisible: true) == 1800
                        && AgentAntigravityServer.interval(after: .unreachable, repeated: 2, pageVisible: true) == 600,
                     "Antigravity quota polling matches freshness and backoff rules")
        suite.expect(AgentAntigravityServer.classifyFailure(output: Data("Please run agy login to sign in".utf8), status: 1) == .needsSignIn
                        && AgentAntigravityServer.classifyFailure(output: Data("Error: unknown command \"usage\"".utf8), status: 1) == .outdated
                        && AgentAntigravityServer.classifyFailure(output: Data("connection refused".utf8), status: 1) == .unreachable,
                     "Antigravity failure classification distinguishes signed-out, outdated and unreachable")
    }

    private static func quotaArchivePrivacy(_ suite: TestSuite) {
        let now = Date(timeIntervalSince1970: 1_790_035_200)
        let store = AgentUsageStore()
        let reading = AgentLimits(provider: .antigravity, windows: [
            AgentLimitWindow(id: "antigravity.gemini-5h", kind: .session, minutes: 300, scope: nil,
                             usedPercent: 42, resetsAt: now.addingTimeInterval(3600))
        ], observedAt: now, source: .account)
        store.setLimits(reading)
        let codexReading = AgentLimits(provider: .codex, windows: [
            AgentLimitWindow(id: "codex.300", kind: .session, minutes: 300, scope: nil,
                             usedPercent: 10, resetsAt: now.addingTimeInterval(3600))
        ], observedAt: now, source: .sessionLog)
        store.setLimits(codexReading)

        let saved = AgentUsageArchive.Contents(providers: [.antigravity, .codex], store: store.saved, cursors: [])
        let encoded = AgentUsageArchive.encode(saved, build: "test-build")
        let decoded = AgentUsageArchive.decode(encoded, build: "test-build")
        suite.expect(decoded != nil, "archive round-trips with Antigravity provider enabled")
        let resumed = decoded.map { AgentUsageArchive.resume($0, logs: [], since: now.addingTimeInterval(-3600)) }
        suite.expect(resumed?.store.limits[.antigravity] == nil && resumed?.store.limits[.codex] != nil,
                     "saving and restoring after an Antigravity quota check keeps Antigravity limits out of the archive")
    }

    private static func quotaExecutableFallback(_ suite: TestSuite) {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appending(path: "antigravity-cli-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? fm.removeItem(at: temp) }
        do {
            try fm.createDirectory(at: temp, withIntermediateDirectories: true)
            let script = temp.appending(path: "agy")
            let body = """
            #!/bin/sh
            if [ "$1" = "usage" ]; then
              echo 'Error: unknown command "usage"' >&2
              exit 1
            fi
            if [ "$1" = "-p" ] && [ "$2" = "/usage" ]; then
              printf '{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-5h","window":"5h","remaining_fraction":0.75}]}]}}}\\n'
              exit 0
            fi
            exit 1
            """
            try Data(body.utf8).write(to: script)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
            let request = AgentAntigravityServer.Request()
            let result = request.run(script, environment: ProcessInfo.processInfo.environment, timeout: 10)
            if case .success(let limits) = result {
                suite.expect(limits.provider == .antigravity && limits.windows.count == 1
                                && abs(limits.windows[0].usedPercent - 25) < 0.01,
                             "Request falls back from `agy usage --json` to `agy -p /usage --output-format json` on older CLI")
            } else {
                suite.expect(false, "expected fallback to succeed, got \(result)")
            }
        } catch {
            suite.expect(false, "mock agy script failed: \(error)")
        }
    }

    private static func modelDisplayNames(_ suite: TestSuite) {
        suite.expect(AgentPricing.displayName("gemini-4-neon-high") == "Gemini 4 Neon High"
                        && AgentPricing.displayName("gemini-2-5-pro") == "Gemini 2.5 Pro"
                        && AgentPricing.displayName("gemini-pro-orchestrator-neon") == "Gemini Pro Orchestrator Neon",
                     "Gemini model names format cleanly for the island cards")
    }
}
