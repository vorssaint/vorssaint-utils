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
        suite.expect(attention.update(monitor.sessions) == nil && !attention.hasPendingSessions, "working sessions stay quiet")
        update(claude, .completed, after: 1)
        suite.expect(attention.update(monitor.sessions) == .completed && attention.hasPendingSessions, "a completion sounds once")
        update(codex, .waiting, after: 2)
        suite.expect(attention.update(monitor.sessions) == .inputRequired, "a different session can sound its own alert")
        suite.expect(monitor.sessions.filter(\.needsAttention).map(\.key) == [codex, claude],
                     "each pending card stays highlighted independently of its provider's other sessions")
        suite.expect(attention.update(monitor.sessions) == nil, "an unchanged snapshot stays quiet")
        monitor.acknowledge(codex)
        suite.expect(attention.update(monitor.sessions) == nil && attention.hasPendingSessions
                     && monitor.sessions.filter(\.needsAttention).map(\.key) == [claude],
                     "acknowledging one session clears only its own card and leaves the other quiet")
        monitor.acknowledge(claude)
        suite.expect(attention.update(monitor.sessions) == nil && !attention.hasPendingSessions
                     && !monitor.sessions.contains(where: \.needsAttention), "acknowledging the last session clears all cards")
    }
}
