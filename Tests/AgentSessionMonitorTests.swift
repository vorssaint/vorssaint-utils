// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum AgentSessionMonitorTests {
    private static let start = Date(timeIntervalSince1970: 1_000)
    private static let origin = AgentPromptOrigin(terminal: "Apple_Terminal", tty: "/dev/ttys008", terminalSession: "")
    private static let emptyOrigin = AgentPromptOrigin(terminal: "", tty: "", terminalSession: "")

    private static func prompt(_ provider: AgentProvider, _ session: String, monitorSessionID: String? = nil) -> AgentPrompt {
        AgentPrompt(id: UUID(), sessionID: session, project: "fixture", toolName: "read", message: "",
            kind: .permission, questions: [], createdAt: start, origin: origin,
            provider: provider, monitorSessionID: monitorSessionID)
    }

    static func run(_ suite: TestSuite) {
        lifecycle(suite)
        codexLogTurns(suite)
        claudeRegistration(suite)
        hiddenITermIdentity(suite)
        aliases(suite)
        presence(suite)
        bounds(suite)
    }

    private static func lifecycle(_ suite: TestSuite) {
        var monitor = AgentSessionMonitor()
        monitor.apply(AgentSessionUpdate(provider: .claude, sessionID: "one", state: .opened,
            title: "Fix authentication", project: "backend", origin: origin), now: start)
        monitor.apply(AgentSessionUpdate(provider: .claude, sessionID: "one", state: .working,
            detail: "Editing middleware.swift"), now: start.addingTimeInterval(2))
        monitor.apply(AgentSessionUpdate(provider: .codex, sessionID: "one", state: .opened,
            project: "database"), now: start)
        suite.expect(monitor.sessions.count == 2
            && monitor.session(provider: .claude, sessionID: "one")?.status == .working
            && monitor.session(provider: .codex, sessionID: "one")?.project == "database",
            "native IDs remain independent across providers and repeated events update one row")
        let first = prompt(.claude, "one"), second = prompt(.claude, "one")
        monitor.syncPrompts([first, first, second], now: start.addingTimeInterval(3))
        suite.expect(monitor.sessions.first?.provider == .claude && monitor.sessions.first?.pendingCount == 2
            && monitor.sessions.first?.status == .waiting,
            "pending sessions sort first and repeated delivery cannot duplicate an inbox count")
        monitor.apply(AgentSessionUpdate(provider: .claude, sessionID: "one", state: .completed), now: start.addingTimeInterval(4))
        suite.expect(monitor.session(provider: .claude, sessionID: "one")?.status == .waiting,
            "a pending request remains visible when another event reports turn completion")
        monitor.syncPrompts([], now: start.addingTimeInterval(5))
        let completed = monitor.session(provider: .claude, sessionID: "one")
        suite.expect(completed?.status == .completed && completed?.title == "Fix authentication"
            && completed?.origin == origin && completed?.startedAt == start,
            "finishing a turn keeps its session metadata and return destination after the prompt disappears")
        monitor.apply(AgentSessionUpdate(provider: .claude, sessionID: "one", state: .working), now: start.addingTimeInterval(6))
        suite.expect(monitor.session(provider: .claude, sessionID: "one")?.status == .working
            && monitor.sessions.count == 2,
            "another turn resumes the same session without resetting its opening time")
        monitor.apply(AgentSessionUpdate(provider: .claude, sessionID: "one", state: .ended), now: start.addingTimeInterval(7))
        monitor.syncPrompts([first], now: start.addingTimeInterval(8))
        suite.expect(monitor.session(provider: .claude, sessionID: "one") == nil
            && monitor.session(provider: .codex, sessionID: "one") != nil,
            "a confirmed close removes only its provider and an outstanding inbox event cannot resurrect it")
        monitor.apply(AgentSessionUpdate(provider: .claude, sessionID: "one", state: .opened), now: start.addingTimeInterval(9))
        suite.expect(monitor.session(provider: .claude, sessionID: "one")?.startedAt == start.addingTimeInterval(9),
            "a subsequent explicit opening can create the session again")
        monitor.remove(provider: .claude)
        suite.expect(monitor.sessions.map(\.provider) == [.codex], "disabling one provider retains other sessions")
        monitor.reset()
        suite.expect(monitor.sessions.isEmpty, "stopping the feature discards its memory-only registry")
    }

    private static func hiddenITermIdentity(_ suite: TestSuite) {
        let first = UUID().uuidString, second = UUID().uuidString
        let tty = "/dev/ttys012"
        let byTTY = AgentPromptOrigin(terminal: "iTerm.app", tty: tty, terminalSession: "", verifiedRegistryTTY: true)
        let byID = AgentPromptOrigin(terminal: "iTerm.app", tty: tty, terminalSession: first)
        let lines = "w2t0p3.\(first)\t\(tty)\nw0t0p0.\(second)\t/dev/ttys000\n"
        for origin in [byTTY, byID] {
            let found = ITermHiddenSession.resolve(Data(lines.utf8), origin: origin)
            suite.expect(found?.guid == first && found?.tty == tty
                && found?.revealURL.absoluteString == "iterm2:reveal?sessionid=w2t0p3:\(first)",
                "iTerm's complete native identifier is preserved in the reveal URL")
        }
        let duplicated = lines + "w1t0p0.\(second)\t\(tty)\n"
        let staleHook = AgentPromptOrigin(terminal: "iTerm.app", tty: tty, terminalSession: second)
        let unverified = AgentPromptOrigin(terminal: "iTerm.app", tty: tty, terminalSession: "")
        let malformed = "w2t0p3&command.\(first)\t\(tty)"
        suite.expect(ITermHiddenSession.resolve(Data(duplicated.utf8), origin: byTTY) == nil
            && ITermHiddenSession.resolve(Data(lines.utf8), origin: staleHook) == nil
            && ITermHiddenSession.resolve(Data(lines.utf8), origin: unverified) == nil
            && ITermHiddenSession.resolve(Data(malformed.utf8), origin: byTTY) == nil
            && ITermHiddenSession.resolve(Data(repeating: 65, count: 32 * 1024), origin: byTTY) == nil,
            "ambiguous, stale, unverified, malformed or truncated listings cannot reveal a hidden session")
    }

    private static func claudeRegistration(_ suite: TestSuite) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let id = UUID().uuidString.lowercased()
        let key = AgentSessionKey(provider: .claude, sessionID: id)
        let identity = AgentSessionProcessIdentity(pid: 42, startedAt: 999.4)
        let terminal = AgentPromptOrigin(terminal: "iTerm.app", tty: "/dev/ttys012", terminalSession: "", verifiedRegistryTTY: true)
        let hookOrigin = AgentPromptOrigin(terminal: "iTerm.app", tty: "/dev/ttys012", terminalSession: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        var body: [String: Any] = ["pid": 42, "sessionId": id, "entrypoint": "cli", "kind": "interactive",
            "cwd": "/tmp/repo", "name": "CLI session", "startedAt": 1_000_000, "procStart": "Thu Jan  1 00:16:39 1970",
            "status": "idle", "updatedAt": 1_000_000, "statusUpdatedAt": 1_000_000]
        func write(_ filename: String = "42.json") throws {
            try JSONSerialization.data(withJSONObject: body).write(to: directory.appendingPathComponent(filename))
        }
        func scan(at date: Date) -> [ClaudeCLISession] {
            ClaudeCLISessions.read(directory: directory, now: date) { pid, _ in
                (.init(pid: pid, startedAt: identity.startedAt), terminal)
            }
        }
        var monitor = AgentSessionMonitor()
        func poll(_ status: String, after seconds: Double) throws {
            let time = start.addingTimeInterval(seconds)
            body["status"] = status
            body["updatedAt"] = time.timeIntervalSince1970 * 1000
            body["statusUpdatedAt"] = body["updatedAt"]
            try write()
            monitor.syncClaudeCLI(scan(at: time), now: time)
        }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
            try poll("idle", after: 0)
            suite.expect(monitor.sessions.first?.phase == .idle && monitor.sessions.first?.attentionDate == nil
                && monitor.sessions.first?.title == "CLI session" && monitor.sessions.first?.project == "repo"
                && monitor.sessions.first?.origin.canFocus == true && monitor.sessions.first?.presence == .verified
                && !AgentPromptOrigin(terminal: "iTerm.app", tty: terminal.tty, terminalSession: "").canFocus,
                "discovery silently recovers an idle CLI and only a verified registry tty enables an iTerm fallback")
            try poll("busy", after: 2)
            try poll("idle", after: 4)
            let finished = start.addingTimeInterval(4)
            suite.expect(monitor.sessions.first?.phase == .completed && monitor.sessions.first?.attentionDate == finished,
                         "a fresh native busy-to-idle transition signals the actual completion date")
            monitor.acknowledge(key)
            monitor.syncClaudeCLI(scan(at: finished), now: finished)
            suite.expect(monitor.sessions.first?.attentionDate == nil, "a repeated registration does not replay completion")
            try poll("busy", after: 5)
            try poll("idle", after: 100)
            suite.expect(monitor.sessions.first?.phase == .idle && monitor.sessions.first?.attentionDate == nil,
                         "a registration first seen after a long interruption does not invent a completion")
            try poll("waiting", after: 101)
            suite.expect(monitor.sessions.first?.phase == .waiting && monitor.sessions.first?.needsAttention == true,
                         "a current CLI permission prompt signals attention")
            let hookDate = start.addingTimeInterval(102)
            monitor.apply(.init(provider: .claude, sessionID: id.uppercased(), state: .completed,
                title: "Hook title", project: "Hook project", origin: hookOrigin), now: hookDate)
            monitor.syncClaudeCLI(scan(at: hookDate), now: hookDate)
            suite.expect(monitor.sessions.count == 1 && monitor.sessions.first?.title == "Hook title"
                && monitor.sessions.first?.project == "Hook project" && monitor.sessions.first?.origin == hookOrigin
                && monitor.sessions.first?.updatedAt == hookDate && monitor.sessions.first?.attentionDate == hookDate,
                "registry polling preserves a matching hook's identity, title, UUID destination, state and event date")
            try poll("idle", after: 103)
            suite.expect(monitor.sessions.first?.phase == .completed && monitor.sessions.first?.attentionDate == hookDate
                && monitor.sessions.first?.updatedAt == hookDate,
                         "idle registration after the matching Stop hook preserves its completion and attention date")
            try poll("waiting", after: 104)
            let end = start.addingTimeInterval(105)
            monitor.apply(.init(provider: .claude, sessionID: id, state: .ended), now: end)
            monitor.syncClaudeCLI(scan(at: end), now: end)
            suite.expect(monitor.sessions.isEmpty, "a lingering registration cannot reopen an explicitly closed session")
            monitor.reset()
            monitor.syncClaudeCLI(scan(at: end), now: end)
            suite.expect(monitor.sessions.first?.phase == .waiting && monitor.sessions.first?.needsAttention == true,
                         "an already waiting CLI is actionable after restarting the monitor")
            try FileManager.default.removeItem(at: directory.appendingPathComponent("42.json"))
            monitor.syncClaudeCLI(scan(at: end), now: end)
            suite.expect(monitor.sessions.isEmpty, "removal of a discovery-only registration retires its session")
            body["pid"] = 43
            try write()
            suite.expect(scan(at: end).isEmpty, "metadata cannot identify a different PID than its filename")
            try write("43.json")
            body["pid"] = 42
            try write()
            suite.expect(scan(at: end).isEmpty, "conflicting live registrations for one UUID cannot select either terminal")
            try FileManager.default.removeItem(at: directory.appendingPathComponent("43.json"))
            body["procStart"] = "Thu Jan  1 00:16:38 1970"
            try write()
            suite.expect(scan(at: end).isEmpty, "a recycled PID cannot claim the registered Claude session")
        } catch { suite.expect(false, "Claude CLI registration fixture failed: \(error)") }
    }

    private static func codexLogTurns(_ suite: TestSuite) {
        let uuid = "00000000-0000-7000-8000-000000000042"
        let root = AgentLogRoot(provider: .codex, url: URL(fileURLWithPath: "/fixture/sessions"))
        let cursor = AgentLogCursor(path: "/fixture/sessions/2026/rollout-example.jsonl", provider: .codex)
        let live = AgentLiveSession(id: cursor.path, provider: .codex, started: start, lastActivity: start,
                                    model: "", project: "", tokens: AgentTokens(), cost: 0)
        let reader = CodexReader()
        let header = #"{"type":"session_meta","payload":{"id":"\#(uuid)","source":"vscode","originator":"Codex Desktop","cwd":"/workspace/indigo"}}"#
        _ = reader.parse(Data(header.utf8), state: &cursor.state, now: start)
        let copied = #"{"type":"session_meta","payload":{"id":"12345678-1234-1234-1234-123456789abc"}}"#
        _ = reader.parse(Data(copied.utf8), state: &cursor.state, now: start)
        guard let turn = cursor.codexLogTurn(live, in: root) else {
            suite.expect(false, "Codex Desktop exposes its native root UUID")
            return
        }
        suite.expect(turn.threadID == uuid && turn.project == "indigo", "the first header identifies the chat across copied history")
        let archives = AgentLogRoot(provider: .codex, url: URL(fileURLWithPath: "/fixture/archived_sessions"))
        suite.expect(cursor.codexLogTurn(live, in: archives) == nil, "archive and live log roots stay separate")
        cursor.state.codexSubagent = true
        suite.expect(cursor.codexLogTurn(live, in: root) == nil, "a child never supplies a second row")

        var monitor = AgentSessionMonitor()
        monitor.syncCodexLogTurns([uuid: turn], now: start)
        suite.expect(monitor.sessions.count == 1 && monitor.sessions.first?.status == .working, "an in-progress Desktop turn appears on attach")
        monitor.syncCodexLogTurns([:], now: start.addingTimeInterval(1))
        suite.expect(monitor.sessions.first?.status == .unknown && monitor.sessions.first?.needsAttention == false,
                     "a quiet or missing log cannot imply task completion")
        let end = start.addingTimeInterval(30)
        monitor.applyCodexLogTurn(turn, state: .completed, now: end)
        monitor.acknowledge(.init(provider: .codex, sessionID: uuid))
        monitor.syncCodexLogTurns([uuid: turn], now: end)
        monitor.applyCodexLogTurn(turn, state: .completed, now: end)
        suite.expect(monitor.sessions.first?.status == .completed && monitor.sessions.first?.needsAttention == false,
                     "duplicate activity from a finished turn cannot alert twice")
        let short = CodexLogTurn(threadID: uuid, started: end.addingTimeInterval(1), project: "indigo")
        monitor.applyCodexLogTurn(short, state: .completed, now: end.addingTimeInterval(2))
        suite.expect(monitor.sessions.first?.needsAttention == true, "a short new task finishing between polls still gets its own alert")
        monitor.apply(.init(provider: .codex, sessionID: uuid, state: .waiting, title: "Native title"), now: end.addingTimeInterval(3))
        monitor.syncCodexLogTurns([uuid: short], now: end.addingTimeInterval(4))
        monitor.applyCodexLogTurn(short, state: .completed, now: end.addingTimeInterval(4))
        suite.expect(monitor.sessions.count == 1 && monitor.sessions.first?.status == .waiting && monitor.sessions.first?.title == "Native title",
                     "native sources take ownership without duplicating a row or losing its waiting state")
        monitor.apply(.init(provider: .codex, sessionID: uuid, state: .ended), now: end.addingTimeInterval(5))
        monitor.applyCodexLogTurn(short, state: .completed, now: end.addingTimeInterval(6))
        suite.expect(monitor.sessions.isEmpty, "late log lines do not reopen a thread explicitly closed by its client")
        monitor.reset()
        monitor.applyCodexLogTurn(turn, state: .opened, now: end)
        suite.expect(monitor.sessions.first?.status == .idle && monitor.sessions.first?.needsAttention == false,
                     "an aborted task stays quiet")
    }

    private static func aliases(_ suite: TestSuite) {
        var monitor = AgentSessionMonitor()
        monitor.apply(AgentSessionUpdate(provider: .codex, sessionID: "runtime", state: .working,
            title: "Hook title", project: "repo", origin: origin), now: start)
        let root = prompt(.codex, "runtime")
        monitor.syncPrompts([root], now: start)
        monitor.apply(AgentSessionUpdate(provider: .codex, sessionID: "thread", state: .working,
            aliases: ["runtime"]), now: start.addingTimeInterval(1))
        let mapped = monitor.session(provider: .codex, sessionID: "thread")
        suite.expect(monitor.sessions.count == 1 && mapped?.title == "Hook title"
            && mapped?.pendingCount == 1 && mapped?.origin == origin && mapped?.startedAt == start,
            "an explicit native alias merges existing hook metadata without losing its pending request")
        suite.expect(monitor.resolveKey(provider: .codex, sessionID: "runtime")
            == AgentSessionKey(provider: .codex, sessionID: "thread"),
            "subsequent hook events resolve through the native runtime-to-thread mapping")
        let child = prompt(.codex, "runtime", monitorSessionID: "child")
        monitor.apply(AgentSessionUpdate(provider: .codex, sessionID: "child", state: .working), now: start)
        monitor.syncPrompts([root, child], now: start)
        suite.expect(monitor.session(provider: .codex, sessionID: "thread")?.promptIDs == [root.id]
            && monitor.session(provider: .codex, sessionID: "child")?.promptIDs == [child.id],
            "native request thread IDs separate descendants that share the same runtime session")
        monitor.apply(AgentSessionUpdate(provider: .codex, sessionID: "other", state: .opened,
            aliases: ["runtime"]), now: start)
        suite.expect(monitor.session(provider: .codex, sessionID: "other")?.pendingCount == 0
            && monitor.resolveKey(provider: .codex, sessionID: "runtime").sessionID == "thread",
            "a conflicting alias cannot move another session's approval or terminal identity")
        monitor.apply(AgentSessionUpdate(provider: .codex, sessionID: "runtime", state: .completed), now: start)
        monitor.syncPrompts([child], now: start)
        suite.expect(monitor.session(provider: .codex, sessionID: "thread")?.status == .completed
            && monitor.session(provider: .codex, sessionID: "child")?.status == .waiting,
            "a hook's completed root turn cannot change a child's waiting state")
        monitor.apply(AgentSessionUpdate(provider: .codex, sessionID: "thread", state: .ended), now: start)
        monitor.syncPrompts([root, child], now: start)
        suite.expect(monitor.session(provider: .codex, sessionID: "runtime") == nil
            && monitor.session(provider: .codex, sessionID: "child")?.pendingCount == 1,
            "closing a canonical session closes its aliases without touching a sibling request")
    }

    private static func presence(_ suite: TestSuite) {
        var monitor = AgentSessionMonitor()
        let identity = AgentSessionProcessIdentity(pid: 123, startedAt: 12)
        monitor.apply(AgentSessionUpdate(provider: .opencode, sessionID: "known", state: .opened,
            process: identity), now: start)
        monitor.apply(AgentSessionUpdate(provider: .copilot, sessionID: "observed", state: .completed), now: start)
        monitor.prune(now: start.addingTimeInterval(60)) { $0 == identity ? .running : .unknown }
        suite.expect(monitor.session(provider: .opencode, sessionID: "known")?.presence == .verified
            && monitor.session(provider: .copilot, sessionID: "observed")?.presence == .observed,
            "only an injected process identity check can establish verified presence")
        monitor.prune(now: start.addingTimeInterval(AgentSessionMonitor.staleInterval + 1)) { _ in .unknown }
        suite.expect(monitor.sessions.count == 2 && monitor.sessions.allSatisfy { $0.presence == .stale },
            "prolonged silence marks uncertainty without claiming a session has closed")
        monitor.apply(AgentSessionUpdate(provider: .copilot, sessionID: "observed", state: .working),
            now: start.addingTimeInterval(AgentSessionMonitor.staleInterval + 2))
        suite.expect(monitor.session(provider: .copilot, sessionID: "observed")?.presence == .observed,
            "fresh lifecycle activity clears a stale observation")
        monitor.syncPrompts([prompt(.opencode, "known")], now: start)
        monitor.prune(now: start.addingTimeInterval(AgentSessionMonitor.staleInterval * 2)) { _ in .unknown }
        suite.expect(monitor.session(provider: .opencode, sessionID: "known")?.presence == .observed,
            "an outstanding request prevents an unverified session being labelled stale")
        monitor.prune(now: start) { _ in .ended }
        suite.expect(monitor.session(provider: .opencode, sessionID: "known") == nil
            && monitor.session(provider: .copilot, sessionID: "observed") != nil,
            "a confirmed exited or replaced process closes only the session with that exact identity")
        monitor.apply(AgentSessionUpdate(provider: .claude, sessionID: "invalid-process", state: .opened,
            process: AgentSessionProcessIdentity(pid: -1, startedAt: .nan)), now: start)
        suite.expect(monitor.session(provider: .claude, sessionID: "invalid-process")?.process == nil,
            "invalid process metadata never becomes evidence of liveness")
    }

    private static func bounds(_ suite: TestSuite) {
        var monitor = AgentSessionMonitor()
        suite.expect(!monitor.apply(AgentSessionUpdate(provider: .cursor, sessionID: "", state: .opened), now: start)
            && !monitor.apply(AgentSessionUpdate(provider: .cursor, sessionID: "bad\nID", state: .opened), now: start),
            "invalid identities cannot create ambiguous registry entries")
        monitor.apply(AgentSessionUpdate(provider: .cursor, sessionID: "metadata", state: .opened,
            title: String(repeating: "x", count: 513), project: "valid", detail: "bad\0detail",
            startedAt: start.addingTimeInterval(-30)), now: start)
        let row = monitor.session(provider: .cursor, sessionID: "metadata")
        suite.expect(row?.title == "" && row?.detail == "" && row?.project == "valid"
            && row?.startedAt == start.addingTimeInterval(-30),
            "bounded metadata preserves usable fields and a known earlier opening time")

        monitor.reset()
        let prompts = (0..<AgentSessionMonitor.maximumSessions).map { prompt(.claude, "session-\($0)") }
        for request in prompts {
            monitor.apply(AgentSessionUpdate(provider: .claude, sessionID: request.sessionID, state: .working), now: start)
        }
        monitor.syncPrompts(prompts, now: start)
        suite.expect(!monitor.apply(AgentSessionUpdate(provider: .copilot, sessionID: "overflow", state: .opened), now: start)
            && monitor.sessions.count == AgentSessionMonitor.maximumSessions,
            "capacity never evicts a session containing an unresolved request")
        let newcomer = prompt(.copilot, "newcomer")
        monitor.syncPrompts([newcomer] + prompts, now: start)
        suite.expect(monitor.sessions.count == AgentSessionMonitor.maximumSessions
            && monitor.sessions.allSatisfy { $0.pendingCount == 1 && $0.provider == .claude },
            "reconciliation protects all existing pending rows even when an overflow request arrives first")
        suite.expect(monitor.apply(AgentSessionUpdate(provider: .claude, sessionID: "canonical", state: .working,
            aliases: [prompts[0].sessionID]), now: start)
            && monitor.sessions.count == AgentSessionMonitor.maximumSessions
            && monitor.session(provider: .claude, sessionID: "canonical")?.promptIDs == [prompts[0].id],
            "a proven alias can rename a full registry's pending row without requiring another slot")
        monitor.syncPrompts(Array(prompts.dropFirst()), now: start)
        monitor.apply(AgentSessionUpdate(provider: .copilot, sessionID: "admitted", state: .opened), now: start)
        suite.expect(monitor.sessions.count == AgentSessionMonitor.maximumSessions
            && monitor.session(provider: .copilot, sessionID: "admitted") != nil
            && monitor.sessions.filter { $0.pendingCount == 1 }.count == AgentSessionMonitor.maximumSessions - 1,
            "new sessions evict only a row whose inbox has become empty")
    }
}
