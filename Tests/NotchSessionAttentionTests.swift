// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum NotchSessionAttentionTests {
    static func run(_ suite: TestSuite) {
        codexSubagentCompletion(suite)
        codexApprovalSounds(suite)
        claudeAlerts(suite)
        claudeBackgroundUpdates(suite)
        openCodeAlerts(suite)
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

    private static func claudeAlerts(_ suite: TestSuite) {
        var monitor = AgentSessionMonitor()
        var attention = NotchSessionAttention()
        let origin = AgentPromptOrigin(terminal: "", tty: "", terminalSession: "")
        let id = UUID().uuidString
        func hook(_ name: String, child: Bool = false, tool: String = "Bash", notification: String = "") -> AgentAlertEvent? {
            var input = ["hook_event_name": name, "session_id": name == "SubagentStop" ? id.lowercased() : id,
                         "tool_name": tool, "notification_type": notification]
            if child { input["agent_id"] = "helper" }
            guard let update = AgentSessionEventDecoder.decode(input, provider: .claude, origin: origin) else {
                suite.expect(false, "expected Claude hook \(name)"); return nil
            }
            monitor.apply(update)
            return attention.update(monitor.sessions).sound
        }
        _ = hook("UserPromptSubmit")
        suite.expect(hook("PermissionRequest") == nil && hook("PostToolUse") == nil,
                     "Claude permissions handled by another hook stay quiet")
        suite.expect(hook("PermissionRequest", child: true) == nil
                     && hook("Notification", child: true, notification: "permission_prompt") == .inputRequired
                     && hook("Notification", child: true, notification: "permission_prompt") == nil,
                     "a confirmed Claude child permission prompt rings once")
        suite.expect(hook("Stop", child: true) == nil && !attention.hasPendingSessions
                     && monitor.session(provider: .claude, sessionID: id)?.status == .working,
                     "Claude child completion never announces the parent")
        suite.expect(hook("PreToolUse", child: true, tool: "AskUserQuestion") == .inputRequired
                     && hook("SubagentStop", child: true) == nil && monitor.sessions.count == 1
                     && !attention.hasPendingSessions, "a child question rings immediately and its exit clears its own row")
        suite.expect(hook("PermissionRequest") == nil && hook("Notification", notification: "permission_prompt") == .inputRequired
                     && hook("Stop") == .completed && hook("Stop") == nil,
                     "the parent still announces a confirmed permission and one completion")
    }

    private static func claudeBackgroundUpdates(_ suite: TestSuite) {
        var monitor = AgentSessionMonitor()
        var attention = NotchSessionAttention()
        let id = UUID().uuidString
        var time = Date(timeIntervalSince1970: 100)
        @discardableResult
        func send(_ event: String, _ extra: [String: Any] = [:]) -> NotchSessionAttention.Changes {
            time.addTimeInterval(event == "SessionEnd" ? 0.01 : 60)
            let body = extra.merging(["hook_event_name": event, "session_id": id]) { _, rhs in rhs }
            let packet = try! JSONSerialization.data(withJSONObject: ["version": 1, "event": body])
            if let update = AgentSessionEventDecoder.packet(packet) { monitor.apply(update, now: time) }
            return attention.update(monitor.sessions)
        }
        // A monitor produces automatic UserPromptSubmit / Stop pairs, even minutes apart.
        for _ in 0..<21 {
            send("UserPromptSubmit")
            let interim = send("Stop", ["has_pending_work": true])
            let idle = send("Notification", ["notification_type": "idle_prompt"])
            suite.expect(interim.sound == nil && interim.completed == nil && idle.sound == nil
                         && monitor.sessions.first?.status == .working && monitor.sessions.first?.finishedAt == nil
                         && !attention.hasPendingSessions, "background updates and idle reminders stay silent and unfinished")
        }
        send("UserPromptSubmit")
        let final = send("Stop")
        suite.expect(final.sound == .completed && final.completed?.target.date == time
                     && monitor.sessions.first?.finishedAt == time && send("Stop").sound == nil,
                     "only the final Stop rings and starts the hide delay")
        send("UserPromptSubmit")
        suite.expect(send("StopFailure").sound == nil && !attention.hasPendingSessions,
                     "an API error cannot sound like a successful completion")
        send("UserPromptSubmit")
        suite.expect(send("Stop").sound == .completed && send("SessionEnd").sound == nil && monitor.sessions.isEmpty,
                     "a new request rings once even immediately before SessionEnd")
    }

    private static func openCodeAlerts(_ suite: TestSuite) {
        var monitor = AgentSessionMonitor()
        var attention = NotchSessionAttention()
        let origin = AgentPromptOrigin(terminal: "", tty: "", terminalSession: "")
        let start = Date(timeIntervalSince1970: 100)
        let child = AgentSessionKey(provider: .opencode, sessionID: "ses_child")
        func send(_ status: String, at seconds: TimeInterval, marked: Bool = false,
                  permission: Bool = false, id: String = "ses_child") -> AgentAlertEvent? {
            let input: [String: Any] = ["hook_event_name": "SessionMonitor", "session_id": id,
                "status": status, "is_subagent": marked, "permission_only": permission]
            guard let update = AgentSessionEventDecoder.decode(input, provider: .opencode, origin: origin) else {
                suite.expect(false, "expected an OpenCode update"); return nil
            }
            monitor.apply(update, now: start.addingTimeInterval(seconds))
            return attention.update(monitor.sessions).sound
        }
        _ = send("working", at: 0, id: "ses_parent")
        _ = send("working", at: 1, marked: true)
        suite.expect(send("idle", at: 2) == nil && send("completed", at: 3) == nil && !attention.hasPendingSessions,
                     "both v1 idle and v2 success are quiet after OpenCode identifies a child")
        _ = send("waiting", at: 4, permission: true)
        _ = send("working", at: 5)
        monitor.confirmOpenCodePermission(child, requested: start.addingTimeInterval(4), now: start.addingTimeInterval(6))
        suite.expect(attention.update(monitor.sessions).sound == nil && !attention.hasPendingSessions,
                     "a permission already resolved by OpenCode never rings")
        suite.expect(send("waiting", at: 7, permission: true) == nil && send("waiting", at: 8, permission: true) == nil,
                     "repeated permission snapshots stay quiet during the grace period")
        monitor.confirmOpenCodePermission(child, requested: start.addingTimeInterval(7), now: start.addingTimeInterval(9))
        suite.expect(attention.update(monitor.sessions).sound == .inputRequired
                     && send("waiting", at: 10, permission: true) == nil && send("completed", at: 11) == nil,
                     "an unresolved child permission rings once and its completion stays quiet")
        suite.expect(send("waiting", at: 12, permission: true) == nil && send("waiting", at: 13) == .inputRequired,
                     "a form or question takes priority over an unresolved permission")
        monitor.confirmOpenCodePermission(child, requested: start.addingTimeInterval(12), now: start.addingTimeInterval(14))
        suite.expect(attention.update(monitor.sessions).sound == nil && send("ended", at: 15) == nil
                     && send("completed", at: 16, id: "ses_parent") == .completed,
                     "a late permission timer cannot duplicate a question or silence the parent")
    }

    private static func codexApprovalSounds(_ suite: TestSuite) {
        let service = AgentInteractionRoutingTests.Service()
        let usage = AgentInteractionRoutingTests.AgentUsageService.shared
        defer { usage.pending.removeAll() }
        var attention = NotchSessionAttention()
        func sound() -> AgentAlertEvent? { attention.update(service.monitor.sessions).sound }
        let origin = AgentPromptOrigin(terminal: "", tty: "", terminalSession: "")
        func permission(_ id: String, agent: String? = nil) -> AgentSessionUpdate? {
            var input = ["hook_event_name": "PermissionRequest", "session_id": id]
            input["agent_id"] = agent
            return AgentSessionEventDecoder.decode(input, provider: .codex, origin: origin)
        }
        guard let root = permission("root"), let child = permission("root", agent: "child"),
              let other = permission("other") else {
            suite.expect(false, "Codex permission hooks decode"); return
        }
        service.updateSession(.init(provider: .codex, sessionID: "native", state: .working, aliases: ["root"]))
        service.updateSession(root)
        service.updateSession(child)
        suite.expect(usage.pending.map(\.thread) == ["native", "native"] && sound() == nil,
                     "the root and its child wait for the same native thread's reviewer")
        for check in usage.pending { check.reply(true) }
        usage.pending.removeAll()
        let approval: [String: Any] = ["type": "active", "activeFlags": ["waitingOnApproval"]]
        suite.expect(CodexInteractionClient.activity(approval, sessionID: "root") == root.state
                     && service.monitor.sessions.allSatisfy { $0.status == .working }
                     && sound() == nil && !attention.hasPendingSessions,
                     "automatic approval checks stay quiet for either source and for descendants")
        let question: [String: Any] = ["type": "active", "activeFlags": ["waitingOnUserInput", "waitingOnApproval"]]
        guard let state = CodexInteractionClient.activity(question, sessionID: "root") else {
            suite.expect(false, "Codex user input has a state"); return
        }
        service.updateSession(.init(provider: .codex, sessionID: "root", state: state))
        suite.expect(sound() == .inputRequired, "an actual question still rings during automatic review")
        service.updateSession(other)
        usage.pending.last?.reply(false)
        suite.expect(sound() == .inputRequired, "an outstanding manual approval still sounds")
        service.updateSession(child)
        service.updateSession(.init(provider: .codex, sessionID: child.sessionID, state: .working))
        usage.pending.last?.reply(false)
        suite.expect(sound() == nil && service.monitor.session(provider: .codex, sessionID: child.sessionID)?.status == .working,
                     "a late reviewer lookup cannot revive a permission request after work resumes")
    }

    private static func codexSubagentCompletion(_ suite: TestSuite) {
        var monitor = AgentSessionMonitor()
        var attention = NotchSessionAttention()
        let origin = AgentPromptOrigin(terminal: "", tty: "", terminalSession: "")
        func hook(_ name: String, agent: String? = nil) -> NotchSessionAttention.Changes {
            var input = ["hook_event_name": name, "session_id": "root"]
            input["agent_id"] = agent
            if let update = AgentSessionEventDecoder.decode(input, provider: .codex, origin: origin) {
                monitor.apply(update)
            } else { suite.expect(false, "expected a Codex \(name) update") }
            return attention.update(monitor.sessions)
        }

        _ = hook("UserPromptSubmit")
        let stopped = hook("Stop", agent: "child")
        suite.expect(stopped.sound == nil && stopped.completed == nil && !attention.hasPendingSessions
                     && monitor.session(provider: .codex, sessionID: "root:agent:child")?.status == .completed
                     && monitor.session(provider: .codex, sessionID: "root")?.status == .working,
                     "a child Stop updates its card without announcing completion while the parent works")
        _ = hook("SubagentStop", agent: "child")
        _ = hook("PostToolUse", agent: "worker")
        monitor.apply(.init(provider: .codex, sessionID: "worker", state: .idle, aliases: ["root:agent:worker"]))
        let merged = attention.update(monitor.sessions)
        suite.expect(merged.sound == nil && merged.completed == nil
                     && monitor.session(provider: .codex, sessionID: "worker")?.status == .completed,
                     "merging the hook row into its native thread preserves the child's scope")
        let finished = hook("Stop")
        let duplicate = hook("Stop")
        suite.expect(finished.sound == .completed && finished.completed?.target.key.sessionID == "root"
                     && duplicate.sound == nil, "only the parent announces completion, once")
    }
}
