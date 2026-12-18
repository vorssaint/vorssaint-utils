// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum NotchSessionAttentionTests {
    static func run(_ suite: TestSuite) {
        var monitor = AgentSessionMonitor()
        var attention = NotchSessionAttention()
        let start = Date(timeIntervalSince1970: 500)
        let claude = AgentSessionKey(provider: .claude, sessionID: "first")
        let codex = AgentSessionKey(provider: .codex, sessionID: "second")
        let otherClaude = AgentSessionKey(provider: .claude, sessionID: "third")
        func update(_ key: AgentSessionKey, _ state: AgentSessionActivity, after seconds: TimeInterval) {
            monitor.apply(.init(provider: key.provider, sessionID: key.sessionID, state: state),
                          now: start.addingTimeInterval(seconds))
        }
        update(claude, .working, after: 0)
        update(otherClaude, .working, after: 0)
        suite.expect(attention.update(monitor.sessions).sound == nil && !attention.hasPendingSessions, "working sessions stay quiet")
        update(claude, .completed, after: 1)
        let finished = attention.update(monitor.sessions)
        suite.expect(finished.sound == .completed && finished.completed?.target.key == claude && attention.hasPendingSessions,
                     "a completion sounds and identifies the session to show")
        update(codex, .waiting, after: 2)
        let waiting = attention.update(monitor.sessions)
        suite.expect(waiting.sound == .inputRequired && waiting.completed == nil, "a waiting session sounds its own alert")
        suite.expect(monitor.sessions.filter(\.needsAttention).map(\.key) == [codex, claude],
                     "each pending card stays highlighted independently of its provider's other sessions")
        let unchanged = attention.update(monitor.sessions)
        suite.expect(unchanged.sound == nil && unchanged.completed == nil, "an unchanged snapshot stays quiet")
        monitor.acknowledge(codex)
        suite.expect(attention.update(monitor.sessions).sound == nil && attention.hasPendingSessions
                     && monitor.sessions.filter(\.needsAttention).map(\.key) == [claude],
                     "acknowledging one session clears only its own card and leaves the other quiet")
        monitor.acknowledge(claude)
        suite.expect(attention.update(monitor.sessions).sound == nil && !attention.hasPendingSessions
                     && !monitor.sessions.contains(where: \.needsAttention), "acknowledging the last session clears all cards")
        update(claude, .newCompletedTurn, after: 4)
        update(otherClaude, .completed, after: 5)
        update(codex, .working, after: 5)
        update(codex, .waiting, after: 6)
        let batch = attention.update(monitor.sessions)
        suite.expect(batch.sound == .inputRequired && batch.completed?.target.key == otherClaude,
                     "the newest completion in a batch can be shown even if a newer session needs input")
    }
}
