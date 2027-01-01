// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum GrokAgentTests {
    static func run(_ suite: TestSuite) {
        let now = AgentTimestamp.parse("2026-12-24T01:30:00.000Z") ?? .distantPast
        func line(_ second: Int, _ session: String, _ message: String, _ context: String = "{}") -> Data {
            Data(#"{"ts":"2026-12-24T01:20:\#(String(format: "%02d", second)).000Z","src":"shell","sid":"\#(session)","msg":"\#(message)","ctx":\#(context)}"#.utf8)
        }
        let usage = #"{"prompt_tokens":1000,"cached_prompt_tokens":900,"completion_tokens":50,"reasoning_tokens":20}"#
        // Two sessions write to the same log at once.
        let lines = [
            line(1, "a", "session created", #"{"cwd":"/Users/me/alpha"}"#),
            line(2, "b", "session created", #"{"cwd":"/Users/me/beta"}"#),
            line(3, "a", "model changed", #"{"model":"grok-4.7"}"#),
            line(4, "a", "shell.handle_prompt.start"),
            line(5, "b", "shell.handle_prompt.start"),
            line(6, "a", "shell.turn.inference_done", usage),
            line(7, "a", "shell.handle_prompt.done", #"{"ok":true,"total_elapsed_ms":3000}"#),
            line(8, "a", "prompt received"),
        ]
        let store = AgentUsageStore()
        store.reportsTransitions = true
        var state = AgentLogState()
        var events: [AgentUsageEvent] = []
        func read() {
            for line in lines {
                let entries = GrokReader().parse(line, state: &state, now: now)
                guard !entries.isEmpty else { continue }
                events += store.apply(entries, file: "/log#\(state.session)", provider: .grok, tracksTurns: true,
                                      modified: now, now: now)
            }
        }
        read()
        let record = store.records.first
        suite.expect(store.records.count == 1 && record?.project == "alpha" && record?.model == "grok-4.7"
                        && record?.tokens == AgentTokens(input: 100, cacheRead: 900, output: 50, reasoning: 20),
                     "a Grok response keeps its session's folder and model, with cached input counted once")
        suite.expect(store.live.count == 1 && store.live.first?.project == "beta"
                        && store.live.first?.model == "grok",
                     "one Grok session ending leaves another in the same log working")
        suite.expect(store.saved.records.isEmpty && store.saved.turns.isEmpty, "nothing from Grok's shared log is archived")
        read()
        suite.expect(store.records.count == 1, "reading a rewritten Grok log again counts nothing twice")

        let root = AgentLogRoot(provider: .grok, url: URL(fileURLWithPath: "/Users/me/.grok/logs", isDirectory: true))
        suite.expect(root.accepts("/Users/me/.grok/logs/unified.jsonl") && !root.accepts("/Users/me/.grok/logs/mcp/server.jsonl")
                        && !root.accepts("/Users/me/.grok/auth.json"),
                     "only Grok's activity log is read")

        func billing(_ config: String) -> AgentGrokServer.Summary? {
            AgentLogParser.object(Data(#"{"config":\#(config),"subscription_tier":"SuperGrok"}"#.utf8))
                .flatMap { AgentGrokServer.summary($0, observed: now) }
        }
        let week = #""currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","start":"2026-12-22T21:22:55.401537+00:00","end":"2026-12-29T21:22:55.401537+00:00"}"#
        let reading = billing(#"{"creditUsagePercent":41.0,\#(week)}"#)
        suite.expect(reading?.plan == "SuperGrok" && reading?.limits.windows.count == 1
                        && reading?.limits.windows[0].kind == .weekly && reading?.limits.windows[0].usedPercent == 41
                        && reading?.limits.windows[0].resetsAt == AgentTimestamp.parse("2026-12-29T21:22:55.401537+00:00"),
                     "Grok's weekly allowance keeps its share, renewal and plan")
        suite.expect(billing("{\(week)}")?.limits.windows[0].usedPercent == 0, "a week with no share reported is unused")
        suite.expect(billing(#"{"creditUsagePercent":41.0}"#) == nil, "a share without its period is no allowance")
    }
}
