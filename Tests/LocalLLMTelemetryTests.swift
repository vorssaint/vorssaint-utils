// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum LocalLLMTelemetryTests {
    static func run(_ suite: TestSuite) {
        parallelLMStudioRequests(suite)
        orphanPromptSlotPruning(suite)
        lmStudioReaderTokensPerSecond(suite)
        ollamaReaderTokensPerSecond(suite)
        loopbackURLAcceptsAndRejects(suite)
        parseLMStudioModelsFiltersAndParses(suite)
        parseOllamaParsesFields(suite)
        localUsageScalesChartsByTokens(suite)
    }

    // MARK: - 1. Parallel LM Studio requests

    private static func parallelLMStudioRequests(_ suite: TestSuite) {
        let t0 = AgentTimestamp.parse("2026-12-01T10:00:00Z")!
        var state = AgentLogState()
        let store = AgentUsageStore()
        store.reportsTransitions = true

        let file = "parallel-test.log"

        // Two "Running chat completion" lines open two prompt slots.
        let open1 = AgentLogParser.parseLMStudio(
            Data("[2026-12-01 10:00:01][INFO][qwen/qwen4-35b-a3b] Running chat completion on conversation with 3 messages.".utf8),
            state: &state, now: t0)
        store.apply(open1, file: file, provider: .lmstudio, tracksTurns: true, modified: t0, now: t0)

        let open2 = AgentLogParser.parseLMStudio(
            Data("[2026-12-01 10:00:02][INFO][qwen/qwen4-35b-a3b] Running chat completion on conversation with 4 messages.".utf8),
            state: &state, now: t0)
        store.apply(open2, file: file, provider: .lmstudio, tracksTurns: true, modified: t0, now: t0)

        suite.expect(store.turns[file]?.activeRequests == 2,
                      "Two Running chat completion lines open two prompt slots")

        // Progress event sets promptProgress and phase.
        let progress = AgentLogParser.parseLMStudio(
            Data("[2026-12-01 10:00:03][INFO] Prompt processing progress: 43.8%".utf8),
            state: &state, now: t0)
        store.apply(progress, file: file, provider: .lmstudio, tracksTurns: true, modified: t0, now: t0)

        let turn = store.turns[file]
        suite.expect(turn != nil, "Turn exists after progress event")
        if let turn = turn {
            suite.expect(abs((turn.promptProgress ?? 0) - 0.438) < 0.001,
                          "promptProgress is approximately 0.438")
            suite.expect(turn.phase == .promptProcessing,
                          "phase is .promptProcessing after progress event")
        }

        func feedPrediction(timestamp: String, id: String, input: Int, output: Int, at date: Date) {
            let lines = [
                "[\(timestamp)][INFO][qwen/qwen4-35b-a3b] Generated prediction: {",
                "  \"id\": \"\(id)\",",
                "  \"model\": \"qwen/qwen4-35b-a3b\",",
                "  \"usage\": {",
                "    \"input_tokens\": \(input),",
                "    \"output_tokens\": \(output)",
                "  }",
                "}",
            ]
            for line in lines {
                let entries = AgentLogParser.parseLMStudio(Data(line.utf8), state: &state, now: date)
                store.apply(entries, file: file, provider: .lmstudio, tracksTurns: true, modified: date, now: date)
            }
        }

        // First "Generated prediction" pops one slot, leaving one open.
        let t1 = t0.addingTimeInterval(3)
        feedPrediction(timestamp: "2026-12-01 10:00:04", id: "p-1", input: 100, output: 50, at: t1)

        suite.expect(store.turns[file]?.activeRequests == 1,
                      "First Generated prediction pops 1 slot, leaving 1 active")

        let tps1 = store.lastTokensPerSecond[.lmstudio]
        suite.expect(tps1 != nil && (tps1 ?? 0) > 0, "tok/s emitted when dt >= 2s after first prediction")

        // Second "Generated prediction" closes the turn.
        let t2 = t0.addingTimeInterval(5)
        feedPrediction(timestamp: "2026-12-01 10:00:06", id: "p-2", input: 200, output: 80, at: t2)

        suite.expect(store.turns[file] == nil,
                      "Second Generated prediction closes the turn")

        // When dt < 2s, no new tok/s is emitted (quantization guard).
        let tpsBeforeShort = store.lastTokensPerSecond[.lmstudio]
        let t3 = t2.addingTimeInterval(1)
        let beginShort = AgentLogParser.parseLMStudio(
            Data("[2026-12-01 10:00:07][INFO][qwen/qwen4-35b-a3b] Running chat completion on conversation with 1 messages.".utf8),
            state: &state, now: t3)
        store.apply(beginShort, file: file, provider: .lmstudio, tracksTurns: true, modified: t3, now: t3)
        feedPrediction(timestamp: "2026-12-01 10:00:08", id: "p-3", input: 50, output: 20, at: t3.addingTimeInterval(1))
        suite.expect(store.lastTokensPerSecond[.lmstudio] == tpsBeforeShort,
                      "tok/s guard: previous value retained when dt < 2s between predictions")
    }

    // MARK: - 2. Orphan prompt-slot pruning

    private static func orphanPromptSlotPruning(_ suite: TestSuite) {
        let t0 = AgentTimestamp.parse("2026-12-01T10:00:00Z")!
        var state = AgentLogState()
        let store = AgentUsageStore()
        store.reportsTransitions = true

        let file = "orphan-test.log"

        // Open a turn with a prompt-processing phase.
        let open = AgentLogParser.parseLMStudio(
            Data("[2026-12-01 10:00:01][INFO][qwen/qwen4-35b-a3b] Running chat completion on conversation with 2 messages.".utf8),
            state: &state, now: t0)
        store.apply(open, file: file, provider: .lmstudio, tracksTurns: true, modified: t0, now: t0)

        suite.expect(store.turns[file]?.activeRequests == 1,
                      "Orphan test: one active request after opening")

        // Advance time by 91 seconds (beyond the 90s pruning threshold).
        let t91 = t0.addingTimeInterval(91)

        // A new event at t91 triggers pruning of the orphan slot.
        let later = AgentLogParser.parseLMStudio(
            Data("[2026-12-01 10:01:32][INFO][qwen/qwen4-35b-a3b] Running chat completion on conversation with 2 messages.".utf8),
            state: &state, now: t91)
        store.apply(later, file: file, provider: .lmstudio, tracksTurns: true, modified: t91, now: t91)

        // After pruning the orphan slot, the new event opens 1 slot.
        suite.expect(store.turns[file]?.activeRequests == 1,
                      "Orphan prompt-slot pruning: stuck slot pruned on next event, activeRequests does not leak")

        // Verify no record was created for the orphan (it was never closed with a prediction).
        let hasOrphanRecord = store.records.contains { $0.session.isEmpty && $0.model == "qwen/qwen4-35b-a3b" && $0.tokens.output == 0 }
        suite.expect(!hasOrphanRecord,
                      "Orphan prompt-slot pruning: no usage record emitted for the pruned slot")
    }

    // MARK: - 3. LMStudioReader.readConversation extracts tokensPerSecond

    private static func lmStudioReaderTokensPerSecond(_ suite: TestSuite) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("vorssaint-lms-tps-test-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let file = dir.appendingPathComponent("tps.conversation.json")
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
                        "stepIdentifier": "step-tps",
                        "genInfo": [
                            "indexedModelIdentifier": "lmstudio-community/Qwen3.8-27B-MLX-6bit",
                            "stats": [
                                "promptTokensCount": 84,
                                "predictedTokensCount": 531,
                                "totalTokensCount": 615,
                                "tokensPerSecond": 42.5,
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

        LMStudioReader.readConversation(cursor, since: now.addingTimeInterval(-3600)) { line in
            let entries = AgentLogParser.parseLMStudio(line, state: &cursor.state, now: now)
            store.apply(entries, file: file.path, provider: .lmstudio, tracksTurns: false, modified: now, now: now)
        }

        suite.expect(store.lastTokensPerSecond[.lmstudio] != nil,
                      "LMStudioReader.readConversation populates lastTokensPerSecond[.lmstudio]")

        if let tps = store.lastTokensPerSecond[.lmstudio] {
            suite.expect(abs(tps - 42.5) < 0.01,
                          "LMStudioReader.readConversation extracts exact stats.tokensPerSecond value")
        }
    }

    // MARK: - 4. OllamaReader parses eval_count + eval_duration into tokensPerSecond

    private static func ollamaReaderTokensPerSecond(_ suite: TestSuite) {
        let now = AgentTimestamp.parse("2026-12-01T12:00:00Z")!
        var state = AgentLogState()
        let store = AgentUsageStore()

        // eval_count=250, eval_duration=5_000_000_000 ns → 250 / 5.0 = 50.0 tok/s
        let line = #"{"id":"ol-tps","model":"qwen2.5-coder:14b","created_at":"2026-12-01T12:00:00Z","prompt_eval_count":500,"prompt_eval_cached_count":100,"eval_count":250,"eval_duration":5000000000}"#
        let entries = AgentLogParser.parseOllama(Data(line.utf8), state: &state, now: now)
        store.apply(entries, file: "usage.jsonl", provider: .ollama, tracksTurns: false, modified: now, now: now)

        suite.expect(store.records.count == 1,
                      "OllamaReader: one usage record emitted")

        if let rec = store.records.first {
            suite.expect(rec.tokens.output == 250,
                          "OllamaReader: eval_count maps to output tokens")
        }

        suite.expect(store.lastTokensPerSecond[.ollama] != nil,
                      "OllamaReader: eval_count + eval_duration populates lastTokensPerSecond[.ollama]")

        if let tps = store.lastTokensPerSecond[.ollama] {
            suite.expect(abs(tps - 50.0) < 0.01,
                          "OllamaReader: 250 tokens / 5s = 50.0 tok/s")
        }
    }

    // MARK: - 5. loopbackURL accepts and rejects

    private static func loopbackURLAcceptsAndRejects(_ suite: TestSuite) {
        // Accepted forms.
        let accepted: [(String, Int)] = [
            ("127.0.0.1", 1234),
            ("localhost", 11434),
            ("0.0.0.0", 11434),
            ("::1", 1234),
        ]
        for (host, port) in accepted {
            let url = LocalLLMRuntimeMonitor.loopbackURL(host: host, defaultPort: port, path: "/api/test")
            suite.expect(url != nil, "loopbackURL accepts \(host):\(port)")
            if let url = url {
                let expected = "http://127.0.0.1:\(port)/api/test"
                suite.expect(url.absoluteString == expected,
                              "loopbackURL(\(host):\(port)) normalizes to \(expected)")
            }
        }

        // Accepts with explicit scheme prefix.
        let withScheme = LocalLLMRuntimeMonitor.loopbackURL(host: "http://0.0.0.0:11434", defaultPort: 1, path: "/v1/models")
        suite.expect(withScheme != nil, "loopbackURL accepts http://0.0.0.0:11434")
        if let url = withScheme {
            suite.expect(url.absoluteString == "http://127.0.0.1:11434/v1/models",
                          "loopbackURL strips scheme and normalizes host:port to 127.0.0.1")
        }

        // Accepts bracketed IPv6.
        let bracketed = LocalLLMRuntimeMonitor.loopbackURL(host: "[::1]:1234", defaultPort: 1, path: "/ps")
        suite.expect(bracketed != nil, "loopbackURL accepts [::1]:1234")

        // Rejected forms.
        let rejected = [
            ("192.168.1.10", 1234),
            ("10.0.0.5", 11434),
        ]
        for (host, port) in rejected {
            let url = LocalLLMRuntimeMonitor.loopbackURL(host: host, defaultPort: port, path: "/")
            suite.expect(url == nil, "loopbackURL rejects \(host):\(port)")
        }

        // Rejects non-loopback hostname.
        let external = LocalLLMRuntimeMonitor.loopbackURL(host: "example.com", defaultPort: 443, path: "/")
        suite.expect(external == nil, "loopbackURL rejects example.com")

        // Rejects https scheme (not http).
        let httpsURL = LocalLLMRuntimeMonitor.loopbackURL(host: "https://example.com", defaultPort: 443, path: "/")
        suite.expect(httpsURL == nil, "loopbackURL rejects https://example.com")
    }

    // MARK: - 6a. parseLMStudioModels filters non-empty loaded_instances

    private static func parseLMStudioModelsFiltersAndParses(_ suite: TestSuite) {
        let json: [String: Any] = [
            "models": [
                [
                    "key": "loaded-model",
                    "display_name": "Loaded Model",
                    "size_bytes": 4_000_000_000,
                    "loaded_instances": [["id": "instance-0"]],
                ],
                [
                    "key": "unloaded-model",
                    "display_name": "Unloaded Model",
                    "size_bytes": 3_000_000_000,
                    "loaded_instances": [],
                ],
                [
                    "key": "no-instances-key",
                    "display_name": "Missing Instances",
                    "size_bytes": 2_000_000_000,
                ],
                [
                    "key": "empty-instances",
                    "display_name": "Empty Instances",
                    "size_bytes": 1_000_000_000,
                    "loaded_instances": [],
                ],
            ],
        ]

        let data = try! JSONSerialization.data(withJSONObject: json)
        let models = LocalLLMRuntimeMonitor.parseLMStudioModels(data)

        suite.expect(models.count == 1,
                      "parseLMStudioModels filters to only models with non-empty loaded_instances")

        if let first = models.first {
            suite.expect(first.id == "loaded-model",
                          "parseLMStudioModels returns correct id for loaded model")
            suite.expect(first.name == "Loaded Model",
                          "parseLMStudioModels returns display_name as name")
            suite.expect(first.sizeBytes == 4_000_000_000,
                          "parseLMStudioModels parses size_bytes as Int64")
            suite.expect(first.vramBytes == nil,
                          "parseLMStudioModels sets vramBytes to nil")
        }
    }

    // MARK: - 6b. parseOllamaPS parses name, size, size_vram

    private static func parseOllamaParsesFields(_ suite: TestSuite) {
        let json: [String: Any] = [
            "models": [
                [
                    "name": "qwen2.5-coder:14b",
                    "size": 9_000_000_000,
                    "size_vram": 5_000_000_000,
                ],
                [
                    "model": "llama3.3:70b",
                    "size": 70_000_000_000,
                ],
                [
                    "name": "",
                    "size": 1_000_000_000,
                ],
            ],
        ]

        let data = try! JSONSerialization.data(withJSONObject: json)
        let models = LocalLLMRuntimeMonitor.parseOllamaPS(data)

        // The third entry has an empty name and should be excluded.
        suite.expect(models.count == 2,
                      "parseOllamaPS excludes entries with empty name")

        if models.count >= 1 {
            let first = models[0]
            suite.expect(first.id == "qwen2.5-coder:14b",
                          "parseOllamaPS uses name as id")
            suite.expect(first.name == "qwen2.5-coder:14b",
                          "parseOllamaPS uses name field for display name")
            suite.expect(first.sizeBytes == 9_000_000_000,
                          "parseOllamaPS parses size as Int64")
            suite.expect(first.vramBytes == 5_000_000_000,
                          "parseOllamaPS parses size_vram as Int64")
        }

        if models.count >= 2 {
            let second = models[1]
            suite.expect(second.id == "llama3.3:70b",
                          "parseOllamaPS falls back to model field for id")
            suite.expect(second.name == "llama3.3:70b",
                          "parseOllamaPS falls back to model field for display name")
            suite.expect(second.sizeBytes == 70_000_000_000,
                          "parseOllamaPS parses size for model-fallback entry")
            suite.expect(second.vramBytes == nil,
                          "parseOllamaPS sets vramBytes to nil when size_vram is absent")
        }
    }

    private static func localUsageScalesChartsByTokens(_ suite: TestSuite) {
        let now = AgentTimestamp.parse("2026-12-20T12:00:00Z")!
        let store = AgentUsageStore()
        let tokens = AgentTokens(input: 4000, output: 1000)
        let rec = AgentUsageRecord(provider: .lmstudio, date: now, model: "qwen/qwen4-35b-a3b", project: "LM Studio",
                                   session: "", requests: 1, tokens: tokens, cost: 0.0, savings: 0.0, reportedCost: true)
        store.apply([.usage(key: "lmstudio:trend-1", record: rec, billable: AgentBillable(tokens: tokens))],
                    file: "2026-12-20.1.log", provider: .lmstudio, tracksTurns: false, modified: now, now: now)
        let snap = store.snapshot(plans: [:], providers: [.lmstudio], now: now)
        let today = snap.usage(.today)
        suite.expect(today.fullyPriced, "local $0.00 usage keeps fullyPriced true for API spend headline")
        suite.expect(!today.scalesByCost, "local usage switches Trend, Models and Split bars to token weighting")
        suite.expect(!snap.activityScalesByCost, "local usage switches Activity heatmap to token weighting")
        suite.expect(today.total.weight(byCost: today.scalesByCost) == 5000, "Trend bar weight reflects local tokens instead of $0.00")
    }
}
