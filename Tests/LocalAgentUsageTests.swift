// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum LocalAgentUsageTests {
    static func run(_ suite: TestSuite) {
        lmStudioServerLog(suite)
        lmStudioInfoTurnsAndToolCalls(suite)
        lmStudioConversation(suite)
        ollamaUsageJSONL(suite)
        localMergePreservesZeroCost(suite)
        archiveRoundTrip(suite)
    }

    private static func lmStudioServerLog(_ suite: TestSuite) {
        let now = AgentTimestamp.parse("2026-11-29T12:00:00Z")!
        var state = AgentLogState()
        let store = AgentUsageStore()
        store.reportsTransitions = true

        let logLines = [
            "[2026-11-29 06:21:44][DEBUG] Received request: POST to /v1/chat/completions with body {",
            "  \"model\": \"qwen3.8-27b-mlx\"",
            "}",
            "[2026-11-29 06:22:00][DEBUG][coordinator][INFO]: Prompt cache restore: cached_tokens=200 uncached_tokens=454 lifetime_efficiency=30.58%",
            "[2026-11-29 06:23:13][INFO][qwen3.8-27b-mlx] Generated prediction: {",
            "  \"id\": \"chatcmpl-test-123\",",
            "  \"object\": \"chat.completion\",",
            "  \"created\": 1795944104,",
            "  \"model\": \"qwen3.8-27b-mlx\",",
            "  \"choices\": [",
            "    {",
            "      \"message\": {",
            "        \"role\": \"assistant\",",
            "        \"content\": \"secret reply that must never be stored\"",
            "      }",
            "    }",
            "  ],",
            "  \"usage\": {",
            "    \"prompt_tokens\": 654,",
            "    \"completion_tokens\": 936,",
            "    \"total_tokens\": 1590,",
            "    \"completion_tokens_details\": {",
            "      \"reasoning_tokens\": 935",
            "    }",
            "  },",
            "  \"stats\": {}",
            "}",
        ]

        var sawTurnOpen = false
        for line in logLines {
            let entries = AgentLogParser.parseLMStudio(Data(line.utf8), state: &state, now: now)
            store.apply(entries, file: "2026-11-29.1.log", provider: .lmstudio, tracksTurns: true, modified: now, now: now)
            if !store.turns.isEmpty { sawTurnOpen = true }
        }

        suite.expect(sawTurnOpen, "LM Studio POST request opens a live turn")
        suite.expect(store.turns.isEmpty, "LM Studio prediction usage closes the live turn")
        suite.expect(store.records.count == 1, "LM Studio server log emits one usage record")
        if let rec = store.records.first {
            suite.expect(rec.provider == .lmstudio, "LM Studio record has .lmstudio provider")
            suite.expect(rec.model == "qwen3.8-27b-mlx", "LM Studio record keeps model name")
            suite.expect(rec.tokens.input == 454, "LM Studio input excludes cached tokens")
            suite.expect(rec.tokens.cacheRead == 200, "LM Studio cacheRead captures prompt cache restore")
            suite.expect(rec.tokens.output == 936, "LM Studio output captures completion_tokens")
            suite.expect(rec.tokens.reasoning == 935, "LM Studio reasoning captures reasoning_tokens")
            suite.expect(rec.cost == 0.0 && rec.reportedCost, "LM Studio cost is reported $0.00")
        }

        // Feeding the same prediction ID again deduplicates instead of double-counting.
        for line in logLines {
            let entries = AgentLogParser.parseLMStudio(Data(line.utf8), state: &state, now: now)
            store.apply(entries, file: "2026-11-29.1.log", provider: .lmstudio, tracksTurns: true, modified: now, now: now)
        }
        suite.expect(store.records.count == 1, "LM Studio duplicate prediction id is deduplicated")
    }

    private static func lmStudioInfoTurnsAndToolCalls(_ suite: TestSuite) {
        let now = AgentTimestamp.parse("2026-12-20T12:00:00Z")!
        var state = AgentLogState()
        let store = AgentUsageStore()
        store.reportsTransitions = true

        // INFO-level log (no DEBUG POST line), nested tool_calls[].id, and Responses API usage shape.
        let lines = [
            "[2026-12-20 08:40:02][INFO][qwen/qwen4-35b-a3b] Running chat completion on conversation with 2 messages.",
            "[2026-12-20 08:40:16][INFO][qwen/qwen4-35b-a3b] Prompt processing progress: 50.0%",
            "[2026-12-20 08:41:26][INFO][qwen/qwen4-35b-a3b] Done reasoning. Reasoned for 12.0 seconds.",
            "[2026-12-20 08:41:31][INFO][qwen/qwen4-35b-a3b] Generated prediction: {",
            "  \"id\": \"resp-top-level-1\",",
            "  \"model\": \"qwen/qwen4-35b-a3b\",",
            "  \"choices\": [",
            "    { \"message\": { \"tool_calls\": [ { \"id\": \"call_nested_must_not_overwrite\" } ] } }",
            "  ],",
            "  \"usage\": {",
            "    \"input_tokens\": 800,",
            "    \"output_tokens\": 300,",
            "    \"input_tokens_details\": { \"cached_tokens\": 150 },",
            "    \"output_tokens_details\": { \"reasoning_tokens\": 100 }",
            "  }",
            "}",
        ]
        var openedModel = ""
        for line in lines {
            let entries = AgentLogParser.parseLMStudio(Data(line.utf8), state: &state, now: now)
            store.apply(entries, file: "2026-12-20.1.log", provider: .lmstudio, tracksTurns: true, modified: now, now: now)
            if let turn = store.turns["2026-12-20.1.log"], !turn.model.isEmpty { openedModel = turn.model }
        }
        suite.expect(openedModel == "qwen/qwen4-35b-a3b", "INFO-level Running chat completion opens live turn with model")
        suite.expect(store.turns.isEmpty, "prediction usage closes INFO-level live turn")
        suite.expect(state.lmStudioPredictionID == "resp-top-level-1", "nested tool_calls id does not clobber prediction id")
        if let rec = store.records.first {
            suite.expect(rec.tokens.input == 650 && rec.tokens.cacheRead == 150 && rec.tokens.output == 300 && rec.tokens.reasoning == 100,
                         "LM Studio Responses API input_tokens/output_tokens/details parse accurately")
        }

        // Server stopped closes an open turn cleanly.
        let begin = AgentLogParser.parseLMStudio(Data("[2026-12-20 08:50:00][INFO][qwen/qwen4-35b-a3b] Running chat completion on conversation with 1 messages.".utf8), state: &state, now: now)
        store.apply(begin, file: "2026-12-20.1.log", provider: .lmstudio, tracksTurns: true, modified: now, now: now)
        let stop = AgentLogParser.parseLMStudio(Data("[2026-12-20 08:50:10][INFO] Server stopped.".utf8), state: &state, now: now)
        store.apply(stop, file: "2026-12-20.1.log", provider: .lmstudio, tracksTurns: true, modified: now, now: now)
        suite.expect(store.turns.isEmpty, "LM Studio Server stopped closes open turn")
    }

    private static func lmStudioConversation(_ suite: TestSuite) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("vorssaint-lms-test-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let file = dir.appendingPathComponent("1795996931120.conversation.json")
        let now = Date()
        let ms = Int(now.timeIntervalSince1970 * 1000)
        let payload: [String: Any] = [
            "createdAt": ms,
            "assistantLastMessagedAt": ms,
            "lastUsedModel": ["indexedModelIdentifier": "lmstudio-community/Qwen3.8-27B-MLX-6bit"],
            "messages": [
                ["versions": [["role": "user", "content": []]]],
                ["versions": [[
                    "role": "assistant",
                    "steps": [[
                        "stepIdentifier": "step-1",
                        "genInfo": [
                            "indexedModelIdentifier": "lmstudio-community/Qwen3.8-27B-MLX-6bit",
                            "stats": [
                                "promptTokensCount": 84,
                                "predictedTokensCount": 531,
                                "totalTokensCount": 615,
                            ],
                        ],
                    ]],
                ]]],
            ],
        ]
        let data = try! JSONSerialization.data(withJSONObject: payload)
        try! data.write(to: file)

        let cursor = AgentLogCursor(path: file.path, provider: .lmstudio)
        let store = AgentUsageStore()
        var emitted = 0
        LMStudioReader.readConversation(cursor, since: now.addingTimeInterval(-3600)) { line in
            emitted += 1
            let entries = AgentLogParser.parseLMStudio(line, state: &cursor.state, now: now)
            store.apply(entries, file: file.path, provider: .lmstudio, tracksTurns: false, modified: now, now: now)
        }
        suite.expect(emitted == 1 && store.records.count == 1, "LM Studio conversation emits one usage record")
        if let rec = store.records.first {
            suite.expect(rec.tokens.input == 84 && rec.tokens.output == 531, "LM Studio conversation preserves prompt and predicted tokens")
            suite.expect(rec.model == "lmstudio-community/Qwen3.8-27B-MLX-6bit", "LM Studio conversation preserves model identifier")
        }

        // Re-reading an unchanged conversation file emits nothing.
        var secondRead = 0
        LMStudioReader.readConversation(cursor, since: now.addingTimeInterval(-3600)) { _ in secondRead += 1 }
        suite.expect(secondRead == 0, "LM Studio unchanged conversation file is skipped")
    }

    private static func ollamaUsageJSONL(_ suite: TestSuite) {
        let now = AgentTimestamp.parse("2026-11-29T12:00:00Z")!
        var state = AgentLogState()
        let store = AgentUsageStore()

        let nativeLine = #"{"id":"ol-1","model":"qwen2.5-coder:14b","created_at":"2026-11-29T11:55:00Z","prompt_eval_count":500,"prompt_eval_cached_count":100,"eval_count":250}"#
        let openAILine = #"{"id":"ol-2","model":"llama3.3:70b","timestamp":"2026-11-29T11:56:00Z","usage":{"prompt_tokens":300,"completion_tokens":120,"completion_tokens_details":{"reasoning_tokens":40}}}"#
        let streamingChunk = #"{"id":"ol-partial","model":"llama3.3:70b","done":false,"eval_count":10}"#
        let flatLine = #"{"id":"ol-3","model":"gemma3:27b","timestamp":"2026-11-29T11:57:00Z","input_tokens":200,"cached_tokens":50,"output_tokens":80}"#

        for line in [nativeLine, openAILine, streamingChunk, flatLine] {
            let entries = AgentLogParser.parseOllama(Data(line.utf8), state: &state, now: now)
            store.apply(entries, file: "usage.jsonl", provider: .ollama, tracksTurns: false, modified: now, now: now)
        }

        suite.expect(store.records.count == 3, "Ollama usage.jsonl parses native, OpenAI, and flat shapes while skipping done:false")
        if store.records.count == 3 {
            let first = store.records[0]
            suite.expect(first.provider == .ollama && first.model == "qwen2.5-coder:14b", "Ollama native record model and provider match")
            suite.expect(first.tokens.input == 400 && first.tokens.cacheRead == 100 && first.tokens.output == 250, "Ollama native tokens match")
            suite.expect(first.cost == 0.0 && first.reportedCost, "Ollama native cost is reported $0.00")

            let second = store.records[1]
            suite.expect(second.model == "llama3.3:70b" && second.tokens.input == 300 && second.tokens.output == 120 && second.tokens.reasoning == 40, "Ollama OpenAI-shape tokens match")

            let third = store.records[2]
            suite.expect(third.model == "gemma3:27b" && third.tokens.input == 150 && third.tokens.cacheRead == 50 && third.tokens.output == 80, "Ollama flat input_tokens/cached_tokens/output_tokens match")
        }
    }

    private static func localMergePreservesZeroCost(_ suite: TestSuite) {
        let now = AgentTimestamp.parse("2026-11-29T12:00:00Z")!
        for provider in [AgentProvider.lmstudio, .ollama] {
            let store = AgentUsageStore()
            let file = "\(provider.rawValue).log"
            let key = "\(provider.rawValue):merge-priced-model"
            // Open a live turn so we also verify turn.cost stays $0.00 across merges.
            store.apply([.turnBegan(now)], file: file, provider: provider, tracksTurns: true, modified: now, now: now)

            let firstTokens = AgentTokens(input: 500, cacheRead: 100, output: 100)
            let first = AgentLogEntry.usage(
                key: key,
                record: AgentUsageRecord(provider: provider, date: now, model: "claude-sonnet-4-5",
                                         project: provider.displayName, session: "",
                                         tokens: firstTokens, cost: 0.0, savings: 0.0, reportedCost: true),
                billable: AgentBillable(tokens: firstTokens)
            )
            store.apply([first], file: file, provider: provider, tracksTurns: true, modified: now, now: now)

            let updatedTokens = AgentTokens(input: 1000, cacheRead: 200, output: 250)
            let updated = AgentLogEntry.usage(
                key: key,
                record: AgentUsageRecord(provider: provider, date: now, model: "claude-sonnet-4-5",
                                         project: provider.displayName, session: "",
                                         tokens: updatedTokens, cost: 0.0, savings: 0.0, reportedCost: true),
                billable: AgentBillable(tokens: updatedTokens)
            )
            store.apply([updated], file: file, provider: provider, tracksTurns: true, modified: now, now: now)
            store.reprice()

            suite.expect(store.records.count == 1, "\(provider.displayName) merge keeps a single record")
            if let rec = store.records.first {
                suite.expect(rec.tokens == updatedTokens, "\(provider.displayName) merge updates token counts")
                suite.expect(rec.cost == 0.0, "\(provider.displayName) merge is not repriced against the API table")
                suite.expect(rec.savings == 0.0, "\(provider.displayName) merge keeps zero savings")
                suite.expect(rec.reportedCost, "\(provider.displayName) merge preserves reportedCost")
            }
            suite.expect(store.turns[file]?.cost == 0.0, "\(provider.displayName) live turn cost stays $0.00 after merge")
        }
    }

    private static func archiveRoundTrip(_ suite: TestSuite) {
        let now = AgentTimestamp.parse("2026-11-29T12:00:00Z")!
        let store = AgentUsageStore()
        var state = AgentLogState()
        state.lmStudioInPrediction = true
        state.lmStudioPredictionModel = "qwen3.8-27b-mlx"
        state.lmStudioCachedTokens = 42
        let tokens = AgentTokens(input: 100, output: 50)
        let rec = AgentUsageRecord(provider: .lmstudio, date: now, model: "qwen3.8-27b-mlx", project: "LM Studio",
                                   session: "", requests: 1, tokens: tokens, cost: 0.0, savings: 0.0, reportedCost: true)
        store.apply([.usage(key: "lmstudio:archive-1", record: rec, billable: AgentBillable(tokens: tokens))],
                    file: "/tmp/2026-11-29.1.log", provider: .lmstudio, tracksTurns: true, modified: now, now: now)

        let cursor = AgentLogCursor.Saved(path: "/tmp/2026-11-29.1.log", provider: .lmstudio, offset: 128, identity: 99,
                                          discarding: false, modified: now, state: state, fingerprint: 12345, cursorSample: nil)
        let contents = AgentUsageArchive.Contents(providers: [.lmstudio, .ollama], store: store.saved, cursors: [cursor])
        let encoded = AgentUsageArchive.encode(contents, build: "test-build")
        let decoded = AgentUsageArchive.decode(encoded, build: "test-build")
        suite.expect(decoded == contents, "AgentUsageArchive v5 round-trips LM Studio and Ollama providers and state")
    }
}
