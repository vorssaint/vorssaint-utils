// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Exercises the production monitor routing without touching a live session.
enum AgentInteractionRoutingTests {
    final class AgentUsageService {
        static let shared = AgentUsageService()
        var pending: [(thread: String, reply: (Bool) -> Void)] = []
        func checkCodexAutoReview(threadID: String, completion: @escaping (Bool) -> Void) {
            pending.append((threadID, completion))
        }
    }

    class Fixture {
        var sharedCodexThreads = Set<String>()
        var desktopSessions: [String: ClaudeDesktopSession] = [:]
        var desktopCodeWindows = ClaudeDesktopCodeWindows()
        var desktopMessageCursors: [String: ClaudeDesktopMessage.Cursor] = [:]
        var sessions: [AgentSessionSnapshot] = []
        var monitor = AgentSessionMonitor()
    }

    static func run(_ suite: TestSuite) {
        finishedSessionVisibility(suite)
        changeSessionHideDelay(suite)
        openCodeHistoryVisibility(suite)
        fastDesktopTurns(suite)
        desktopCode(suite)
        codeMetadata(suite)
        sharedCodexSession(suite)
        openCodePermissionDelivery(suite)
        openCodeDesktop(suite)
        openCodeSourceOrdering(suite)
        OpenCodeDesktopDocumentTests.run(suite)
        let service = Service()
        var chat = ClaudeDesktopSession(url: URL(string: "https://claude.ai/chat/ffffffff-1111-2222-3333-123456789abc")!, title: "Example")!
        let key = AgentSessionKey(provider: .claude, sessionID: chat.id)
        service.receiveDesktop([chat], complete: true)
        suite.expect(service.sessions.first?.needsAttention == false, "discovering an idle conversation is silent")
        chat.working = true
        service.receiveDesktop([chat], complete: true)
        chat.controlsRead = false
        chat.statusUnverified = true
        chat.working = false
        service.receiveDesktop([chat], complete: false)
        suite.expect(service.sessions.first?.needsAttention == false, "losing the background controls is not completion")
        chat.controlsRead = true
        chat.statusUnverified = false
        service.receiveDesktop([chat], complete: true)
        suite.expect(service.sessions.first?.phase == .completed && service.sessions.first?.needsAttention == true,
                     "verified completion after a temporarily inaccessible window signals attention")
        service.acknowledgeSession(key)
        chat.title = "Renamed"
        service.receiveDesktop([chat], complete: true)
        suite.expect(service.sessions.first?.needsAttention == false, "renames and duplicate idle snapshots do not re-alert")
        chat.waitingForInput = true
        service.receiveDesktop([chat], complete: true)
        suite.expect(service.sessions.first?.phase == .waiting && service.sessions.first?.needsAttention == true,
                     "a native question remains in its client and marks its session as waiting")
        chat.working = true
        chat.waitingForInput = false
        service.receiveDesktop([chat], complete: true)
        suite.expect(service.sessions.first?.phase == .working && service.sessions.first?.needsAttention == false,
                     "activity in the client clears its old waiting signal")
        service.receiveDesktop([], complete: true)
        suite.expect(service.sessions.isEmpty, "closing Claude clears its remaining sessions")
    }

    private static func finishedSessionVisibility(_ suite: TestSuite) {
        let service = Service()
        let end = Date(timeIntervalSince1970: 200_000)
        let cutoff = end.addingTimeInterval(86_400)
        let client = AgentSessionProcessIdentity(pid: 70, startedAt: 900)
        let finished = AgentSessionUpdate(provider: .opencode, sessionID: "ses_Completed", state: .completed,
                                          process: client, startedAt: end.addingTimeInterval(-100_000))
        var attention = NotchSessionAttention()
        service.monitor.apply(finished, now: end)
        service.syncSessions(now: cutoff.addingTimeInterval(-1), hideAfter: .oneDay)
        suite.expect(service.sessions.count == 1 && attention.update(service.sessions).sound == .completed,
                     "a long-running task remains visible until 24 hours after completion")
        service.monitor.prune(now: cutoff) { _ in .running }
        service.syncSessions(now: cutoff, hideAfter: .oneDay)
        suite.expect(service.sessions.isEmpty && attention.update(service.sessions).sound == nil && !attention.hasPendingSessions,
                     "at 24 hours even a verified client loses its finished card and pending banner silently")
        service.monitor.apply(finished, now: cutoff.addingTimeInterval(15))
        service.syncSessions(now: cutoff.addingTimeInterval(15), hideAfter: .oneDay)
        suite.expect(service.sessions.isEmpty && service.monitor.sessions.first?.finishedAt == end,
                     "a plugin heartbeat cannot revive an expired completion")
        service.monitor.acknowledge(finished.key)
        service.monitor.apply(.init(provider: .opencode, sessionID: finished.sessionID, state: .unverified, process: client),
                              now: cutoff.addingTimeInterval(16))
        service.syncSessions(now: cutoff.addingTimeInterval(16), hideAfter: .oneDay)
        suite.expect(service.sessions.isEmpty, "acknowledgement and an uncertain read preserve the completion date")
        service.monitor.apply(.init(provider: .opencode, sessionID: finished.sessionID, state: .working, process: client),
                              now: cutoff.addingTimeInterval(17))
        service.syncSessions(now: cutoff.addingTimeInterval(17), hideAfter: .oneDay)
        suite.expect(service.sessions.first?.phase == .working && attention.update(service.sessions).sound == nil,
                     "resumption restores the same session without repeating its old sound")
        service.monitor.apply(finished, now: cutoff.addingTimeInterval(18))
        service.syncSessions(now: cutoff.addingTimeInterval(18), hideAfter: .oneDay)
        suite.expect(attention.update(service.sessions).sound == .completed, "a new finish has its own sound and 24-hour window")

        for provider in AgentProvider.allCases {
            let other = Service()
            other.monitor.apply(.init(provider: provider, sessionID: "done", state: .completed), now: end)
            other.monitor.acknowledge(.init(provider: provider, sessionID: "done"))
            other.monitor.apply(.init(provider: provider, sessionID: "busy", state: .working), now: end)
            other.monitor.apply(.init(provider: provider, sessionID: "input", state: .waiting), now: end)
            other.monitor.apply(.init(provider: provider, sessionID: "child", state: .completed, isSubagent: true), now: end)
            other.syncSessions(now: cutoff, hideAfter: .oneDay)
            suite.expect(Set(other.sessions.map(\.sessionID)) == ["busy", "input"],
                         "\(provider) retains work and questions while expiring acknowledged and silent completions")
            other.monitor.apply(.init(provider: provider, sessionID: "done", state: .waiting), now: cutoff)
            other.syncSessions(now: cutoff, hideAfter: .oneDay)
            suite.expect(other.sessions.first?.sessionID == "done" && other.sessions.first?.needsAttention == true,
                         "\(provider) immediately restores an expired session asking a new question")
        }
    }

    private static func changeSessionHideDelay(_ suite: TestSuite) {
        let end = Date(timeIntervalSince1970: 100_000)
        let service = Service()
        var attention = NotchSessionAttention()
        let finished = AgentSessionUpdate(provider: .opencode, sessionID: "ses_Test", state: .completed)
        service.monitor.apply(finished, now: end)
        func display(_ delay: AgentSessionHideDelay, hours: Int) -> NotchSessionAttention.Changes {
            service.syncSessions(now: end.addingTimeInterval(TimeInterval(hours * 3600)), hideAfter: delay)
            return attention.update(service.sessions)
        }
        suite.expect(display(.oneDay, hours: 0).sound == .completed, "a fresh finish still rings")
        suite.expect(display(.sixHours, hours: 6).sound == nil && service.sessions.isEmpty,
                     "shortening the setting hides an existing card at the selected boundary")
        let restored = display(.twelveHours, hours: 6)
        suite.expect(service.sessions.first?.key == finished.key && restored.sound == nil && restored.completed == nil,
                     "lengthening the setting restores the card without replaying its banner or sound")
        _ = display(.oneWeek, hours: 168)
        suite.expect(service.sessions.isEmpty, "a week is seven full days")
        service.monitor.apply(.init(provider: .claude, sessionID: "question", state: .waiting),
                              now: end.addingTimeInterval(720 * 3600))
        let extended = display(.never, hours: 720)
        suite.expect(service.sessions.count == 2 && extended.sound == .inputRequired && extended.completed == nil,
                     "Never restores old cards and still announces a simultaneous new question")
        service.monitor.apply(.init(provider: .opencode, sessionID: finished.sessionID, state: .working),
                              now: end.addingTimeInterval(720 * 3600))
        service.monitor.apply(finished, now: end.addingTimeInterval(721 * 3600))
        suite.expect(display(.oneHour, hours: 721).sound == .completed, "a new finish in the restored session rings normally")
    }

    private static func openCodeHistoryVisibility(_ suite: TestSuite) {
        let service = Service()
        let id = "ses_History"
        let end = Date(timeIntervalSince1970: 100_000)
        let now = end.addingTimeInterval(90_000)
        func poll(_ message: String, start: Date, end: Date?, at date: Date) {
            let turn = OpenCodeDesktopTurn(messageID: message, started: start, completed: end)
            service.monitor.syncOpenCodeDocuments([id], metadata: [id: .init(title: "Open tab", turn: turn)],
                                                  complete: true, now: date)
            service.syncSessions(now: date, hideAfter: .oneDay)
        }
        let start = end.addingTimeInterval(-10)
        poll("old", start: start, end: end, at: now)
        suite.expect(service.sessions.isEmpty && service.monitor.sessions.first?.finishedAt == end,
                     "an already open Desktop tab uses the stored end date at launch")
        service.monitor.syncOpenCodeDocuments([id], metadata: [:], complete: false, now: now)
        service.syncSessions(now: now, hideAfter: .oneDay)
        suite.expect(service.sessions.isEmpty, "a temporary storage failure cannot bring back an expired tab")
        poll("old", start: start, end: end, at: now)
        suite.expect(service.sessions.isEmpty, "repeated discovery cannot recreate a hidden card")
        poll("new", start: now, end: nil, at: now)
        suite.expect(service.sessions.first?.phase == .working, "an open tab returns when a new execution starts")
        poll("new", start: now, end: now.addingTimeInterval(1), at: now.addingTimeInterval(90_000))
        var attention = NotchSessionAttention()
        suite.expect(service.sessions.isEmpty && attention.update(service.sessions).sound == nil,
                     "a completion discovered after a long sleep produces neither a stale card nor a sound")

        service.monitor.reset()
        service.monitor.apply(.init(provider: .opencode, sessionID: id, state: .opened, fromOpenCodeDesktop: true), now: now)
        poll("old", start: start, end: end, at: now)
        suite.expect(service.sessions.isEmpty, "an idle plugin attaching first still respects a saved completion")
        service.monitor.apply(.init(provider: .opencode, sessionID: id, state: .waiting, fromOpenCodeDesktop: true), now: now)
        poll("old", start: start, end: end, at: now)
        suite.expect(service.sessions.first?.phase == .waiting, "old storage cannot hide a live plugin question")
    }

    private static func openCodePermissionDelivery(_ suite: TestSuite) {
        let service = Service()
        for id in ["ses_Replied", "ses_Pending"] {
            service.updateSession(.init(provider: .opencode, sessionID: id, state: .waiting, permissionOnly: true))
        }
        service.updateSession(.init(provider: .opencode, sessionID: "ses_Replied", state: .working))
        service.syncSessions()
        suite.expect(!service.sessions.contains(where: \.needsAttention), "a permission check alone does not ring")
        let deadline = Date().addingTimeInterval(4)
        while !service.sessions.contains(where: \.needsAttention), Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        suite.expect(service.sessions.filter(\.needsAttention).map(\.sessionID) == ["ses_Pending"],
                     "the delayed input alert reaches only the OpenCode session still waiting")
    }

    private static func sharedCodexSession(_ suite: TestSuite) {
        let service = Service()
        let id = UUID().uuidString.lowercased()
        service.updateSession(.init(provider: .codex, sessionID: id, state: .completed))
        guard let session = service.monitor.session(provider: .codex, sessionID: id) else {
            suite.expect(false, "Codex test session was created")
            return
        }
        suite.expect(!service.canFocusSession(session, codexInstalled: false), "a log by itself has no terminal destination")
        service.sharedCodexThreads.insert(id)
        suite.expect(service.canFocusSession(session, codexInstalled: false),
                     "a loaded shared thread can resolve its connected terminal without the desktop app installed")
        service.sharedCodexThreads.remove(id)
        suite.expect(service.canFocusSession(session, codexInstalled: true),
                     "a desktop conversation remains openable without a shared server")
    }

    private static func openCodeDesktop(_ suite: TestSuite) {
        let service = Service()
        let id = "ses_123ABCdef"
        let empty = AgentPromptOrigin(terminal: "", tty: "", terminalSession: "")
        let origin = AgentPromptOrigin(terminal: "Apple_Terminal", tty: "/dev/ttys012", terminalSession: "")
        let client = AgentSessionProcessIdentity(pid: 70, startedAt: 900)
        let native: [String: Any] = ["hook_event_name": "SessionMonitor", "session_id": id, "status": "completed",
                                     "source_app": "ai.opencode.desktop"]
        guard let desktop = AgentSessionEventDecoder.decode(native, provider: .opencode, origin: empty) else {
            suite.expect(false, "Desktop event must decode"); return
        }
        func row() -> AgentSessionSnapshot { service.monitor.session(provider: .opencode, sessionID: id)! }
        service.updateSession(.init(provider: .opencode, sessionID: id, state: .completed))
        suite.expect(!service.canFocusSession(row(), codexInstalled: true), "a headless OpenCode server cannot select a desktop app")
        service.updateSession(desktop)
        suite.expect(row().sourceLabel == "OpenCode Desktop" && row().fromOpenCodeDesktop && service.canFocusSession(row(), codexInstalled: false),
                     "the Desktop sidecar supplies its own focus destination")
        service.updateSession(.init(provider: .opencode, sessionID: id, state: .working, origin: origin, process: client))
        service.updateSession(desktop)
        suite.expect(row().sourceLabel == "OpenCode · Terminal" && row().fromOpenCodeDesktop && row().origin == origin && row().process == client,
                     "a Desktop event does not replace an attached TUI pane")
        service.updateSession(.init(provider: .opencode, sessionID: id, state: .ended, origin: origin,
                                    process: .init(pid: 70, startedAt: 600)))
        suite.expect(row().process == client, "a late end from another process cannot detach the current TUI")
        service.updateSession(.init(provider: .opencode, sessionID: id, state: .ended, origin: origin, process: client))
        suite.expect(row().process == nil && !row().canFocus && service.canFocusSession(row(), codexInstalled: false),
                     "leaving the attached TUI preserves the Desktop chat")
        service.updateSession(.init(provider: .opencode, sessionID: id, state: .working, origin: origin, process: client))
        // The two clients can disconnect in either order.
        service.updateSession(.init(provider: .opencode, sessionID: id, state: .ended, fromOpenCodeDesktop: true))
        suite.expect(!row().fromOpenCodeDesktop && row().origin == origin && row().process == client,
                     "Desktop disposal preserves the attached TUI")
        service.updateSession(desktop)
        service.monitor.prune { _ in .ended }
        suite.expect(row().process == nil && row().fromOpenCodeDesktop,
                     "an exited terminal cannot remove a chat also observed on Desktop")
        suite.expect(AgentSessionEventDecoder.decode(native, provider: .claude, origin: empty)?.fromOpenCodeDesktop == false,
                     "a Desktop marker cannot route a different provider")
        let path = "/L3Byb2plY3Q/session/" + id
        suite.expect(OpenCodeDesktopJump.sessionID(URL(string: "tauri://localhost" + path)) == id,
                     "Desktop uses the native ID from its own session route")
        let bad = ["https://example.test" + path, "tauri://other" + path, "tauri://user@localhost" + path,
                   "tauri://localhost" + path + "/child", "opencode://open-project?directory=" + path,
                   "tauri://localhost" + path.replacingOccurrences(of: "ses_", with: "msg_"),
                   "tauri://localhost" + path.replacingOccurrences(of: "ses_", with: "ses_%2f")]
        suite.expect(bad.allSatisfy { OpenCodeDesktopJump.sessionID(URL(string: $0)) == nil },
                     "external origins, different page types, and ambiguous or escaped paths cannot select a chat")
        suite.expect(OpenCodeDesktopJump.uniqueTarget(documents: ["open"], links: ["listed"]) == "open" &&
                     OpenCodeDesktopJump.uniqueTarget(documents: [], links: ["listed"]) == "listed" &&
                     OpenCodeDesktopJump.uniqueTarget(documents: ["one", "two"], links: ["listed"]) == nil &&
                     OpenCodeDesktopJump.uniqueTarget(documents: [], links: ["one", "two"]) == nil,
                     "a displayed chat has priority and ambiguous windows or navigation links are never chosen")
    }

    private static func openCodeSourceOrdering(_ suite: TestSuite) {
        var monitor = AgentSessionMonitor()
        let id = "ses_123ABCdef"
        let key = AgentSessionKey(provider: .opencode, sessionID: id)
        let client = AgentSessionProcessIdentity(pid: 70, startedAt: 900)
        let start = Date(timeIntervalSince1970: 1_000)
        func send(_ state: AgentSessionActivity, at seconds: TimeInterval, tui: Bool = false,
                  desktop: Bool = false, title: String? = nil) {
            monitor.apply(.init(provider: .opencode, sessionID: id, state: state, title: title,
                                process: tui ? client : nil, fromOpenCodeDesktop: desktop), now: start.addingTimeInterval(seconds))
        }
        func row() -> AgentSessionSnapshot? { monitor.session(provider: .opencode, sessionID: id) }
        send(.working, at: 0, tui: true)
        send(.idle, at: 1, tui: true)
        let completed = row()
        monitor.acknowledge(key)
        send(.working, at: 2, desktop: true, title: "Native title")
        send(.working, at: 3)
        send(.waiting, at: 4)
        send(.idle, at: 5)
        suite.expect(completed?.attentionDate == start.addingTimeInterval(1) &&
                     row()?.phase == .completed && row()?.attentionDate == nil && row()?.updatedAt == completed?.updatedAt &&
                     row()?.title == "Native title" && row()?.fromOpenCodeDesktop == true,
                     "late Desktop and server phases cannot replay an acknowledged TUI completion or reorder its row")
        send(.ended, at: 6, tui: true)
        send(.waiting, at: 7, desktop: true)
        send(.idle, at: 8)
        suite.expect(row()?.phase == .waiting && row()?.attentionDate == start.addingTimeInterval(7),
                     "Desktop takes over after the TUI leaves and a bare server cannot clear its question")
        send(.ended, at: 9, desktop: true)
        send(.ended, at: 10, desktop: true)
        send(.opened, at: 11)
        send(.waiting, at: 12)
        suite.expect(row() == nil, "in-flight anonymous events cannot resurrect a just-closed Desktop session")
        send(.working, at: 13, tui: true)
        suite.expect(row()?.phase == .working, "an identified client can reopen immediately")
        send(.ended, at: 14, tui: true)
        send(.ended, at: 15)
        send(.idle, at: 16)
        suite.expect(row() == nil, "TUI detachment also suppresses a late anonymous idle or disposal")
        send(.working, at: 15 + AgentSessionMonitor.openCodeServerGrace)
        send(.idle, at: 16 + AgentSessionMonitor.openCodeServerGrace)
        suite.expect(row()?.phase == .completed && row()?.needsAttention == true,
                     "standalone servers retain lifecycle monitoring after the bounded close interval")
    }

    private static func desktopCode(_ suite: TestSuite) {
        let service = Service()
        let local = "ffffffff-1111-2222-3333-123456789abc"
        let cli = "aaaaaaaa-1111-2222-3333-123456789abc"
        let codeURL = URL(string: "https://claude.ai/epitaxy/local_" + local)!
        var code = ClaudeDesktopSession(url: codeURL, title: "Conversation - Claude Code")!
        suite.expect(code.codeLocalID == UUID(uuidString: local) && code.chatLink == nil &&
                     ClaudeDesktopSession(url: URL(string: "https://claude.ai/epitaxy/" + local)!, title: "") == nil,
                     "only a local Code document UUID is eligible for native focus")
        service.receiveDesktop([code], complete: true)
        suite.expect(service.sessions.isEmpty, "Code discovery requires explicit metadata linking the document to a CLI session")
        code.codeSessionID = UUID(uuidString: cli)
        service.receiveDesktop([code], complete: true)
        let key = AgentSessionKey(provider: .claude, sessionID: cli)
        let opened = service.sessions.first
        suite.expect(service.sessions.count == 1 && opened?.key == key && opened?.phase == .unknown &&
                     opened?.needsAttention == false && opened?.title == "Conversation" &&
                     opened.map { service.canFocusSession($0, codexInstalled: false) } == true && service.monitor.sessions.isEmpty,
                     "a displayed Code document supplies a silent, focusable cold-start row under its hook UUID")
        service.updateSession(.init(provider: .claude, sessionID: cli, state: .waiting, project: "Project"))
        service.updateSession(.init(provider: .claude, sessionID: local, state: .working, title: "Conversation", project: "Project"))
        service.syncSessions()
        code.working = true
        code.latestMessage = .init(ordinal: 3, kind: .finishedReply)
        service.receiveDesktop([code], complete: true)
        let waiting = service.sessions.first { $0.key == key }
        let other = service.sessions.first { $0.sessionID == local }
        suite.expect(service.sessions.count == 2 && waiting?.phase == .waiting && waiting?.needsAttention == true &&
                     waiting?.claudeCodeWindowID == code.id && other?.claudeCodeWindowID == nil &&
                     other.map { service.canFocusSession($0, codexInstalled: false) } == false,
                     "the matching hook takes over status, and a shared title, project, or local UUID cannot bind another hook")
        var attention = NotchSessionAttention()
        suite.expect(attention.update(service.sessions).sound == nil && attention.hasPendingSessions,
                     "a Claude Desktop Code question stays visible without an intermediate sound")
        service.receiveDesktop([], complete: false)
        suite.expect(service.sessions.first { $0.key == key } == waiting, "partial window enumeration retains the last Code binding")
        var otherWindow = ClaudeDesktopSession(url: URL(string: "https://claude.ai/epitaxy/local_" + cli)!, title: "Second")!
        otherWindow.codeSessionID = code.codeSessionID
        service.receiveDesktop([code, otherWindow], complete: true)
        suite.expect(service.sessions.allSatisfy { $0.claudeCodeWindowID == nil }, "conflicting visible local IDs cannot choose a window")
        service.receiveDesktop([], complete: true)
        let closed = service.sessions.first { $0.key == key }
        suite.expect(closed?.phase == .waiting && closed?.attentionDate == waiting?.attentionDate &&
                     closed?.claudeCodeWindowID == nil && closed?.displayTitle == "Project",
                     "closing Code removes its native destination and title, leaving hook lifecycle and attention intact")
    }

    private static func codeMetadata(_ suite: TestSuite) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let local = UUID()
        let cli = UUID()
        let name = "local_" + local.uuidString.lowercased()
        var metadata = ClaudeDesktopCodeMetadata(root: root)
        func write(_ workspace: String, localID: String, cliID: UUID) throws {
            let folder = root.appendingPathComponent("account/" + workspace)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let data = try JSONSerialization.data(withJSONObject: ["sessionId": localID, "cliSessionId": cliID.uuidString])
            try data.write(to: folder.appendingPathComponent(name + ".json"))
        }
        do {
            try write("one", localID: name, cliID: cli)
            suite.expect(metadata.session(for: local) == cli && metadata.session(for: UUID()) == nil,
                         "metadata lookup opens the exact displayed local UUID under account and workspace")
            try write("one", localID: "local_" + UUID().uuidString.lowercased(), cliID: cli)
            suite.expect(metadata.session(for: local, refresh: true) == nil,
                         "focus rechecks the ID inside the metadata even when the filename still matches")
            try write("one", localID: name, cliID: cli)
            try write("two", localID: name, cliID: UUID())
            suite.expect(metadata.session(for: local, refresh: true) == nil, "inconsistent per-workspace native IDs cannot route a hook")
        } catch { suite.expect(false, "desktop Code metadata fixture could not be created") }
    }

    private static func fastDesktopTurns(_ suite: TestSuite) {
        suite.expect(ClaudeDesktopMessage.position("Message 4 sur 4")?.ordinal == 4
                     && ClaudeDesktopMessage.position("Message 2 of 4")?.total == 4
                     && ClaudeDesktopMessage.position("Message 5 of 4") == nil,
                     "numbered French and English transcript groups identify their place in the conversation")
        suite.expect(ClaudeDesktopMessage.author("Claude a répondu : example") == .assistant
                     && ClaudeDesktopMessage.author("Vous avez dit : example") == .user
                     && ClaudeDesktopMessage.author("You said: Claude said: example") == .user
                     && ClaudeDesktopMessage.author("An ordinary heading") == nil,
                     "only a speaker heading identifies the latest message author")
        suite.expect(ClaudeDesktopMessage.isReplyAction("Bonne réponse") && !ClaudeDesktopMessage.isReplyAction("Copier")
                     && ClaudeDesktopMessage.finishedAnnouncement("Claude a terminé sa réponse.")
                     && !ClaudeDesktopMessage.finishedAnnouncement("Claude a terminé sa réponse. More text"),
                     "completion requires a reply action or the exact accessibility announcement")
        let service = Service()
        var chat = ClaudeDesktopSession(url: URL(string: "https://claude.ai/chat/ffffffff-1111-2222-3333-123456789abc")!, title: "Example")!
        let key = AgentSessionKey(provider: .claude, sessionID: chat.id)
        func read(_ ordinal: Int, _ kind: ClaudeDesktopMessage.Kind) {
            chat.latestMessage = .init(ordinal: ordinal, kind: kind)
            service.receiveDesktop([chat], complete: true)
        }
        read(2, .finishedReply)
        suite.expect(service.sessions.first?.needsAttention == false, "opening an existing response establishes a silent baseline")
        chat.controlsRead = false
        read(4, .finishedReply)
        suite.expect(service.sessions.first?.needsAttention == false, "an incomplete cached read cannot announce a completed reply")
        chat.controlsRead = true
        read(4, .finishedReply)
        suite.expect(service.sessions.first?.phase == .completed && service.sessions.first?.needsAttention == true,
                     "a complete turn between polls alerts when the current document becomes accessible again")
        service.acknowledgeSession(key)
        read(2, .finishedReply)
        read(4, .finishedReply)
        suite.expect(service.sessions.first?.needsAttention == false, "older cached views and re-rendered actions do not re-arm the same response")
        read(6, .finishedReply)
        suite.expect(service.sessions.first?.needsAttention == true, "a second missed turn re-arms an acknowledged completion")
        service.acknowledgeSession(key)
        read(7, .user)
        read(8, .assistant)
        suite.expect(service.sessions.first?.needsAttention == false, "a user message or unfinished assistant heading cannot signal completion")
        chat.waitingForInput = true
        read(8, .finishedReply)
        suite.expect(service.sessions.first?.phase == .waiting, "an unanswered native question takes precedence over reply actions")
        chat.waitingForInput = false
        chat.working = true
        read(8, .assistant)
        chat.working = false
        read(8, .assistant)
        suite.expect(service.sessions.first?.needsAttention == false, "temporarily missing a stop button cannot complete an unfinished reply")
        read(8, .finishedReply)
        service.acknowledgeSession(key)
        chat.title = "Other title"
        read(8, .finishedReply)
        suite.expect(service.sessions.first?.phase == .completed && service.sessions.first?.needsAttention == false,
                     "the final actions after observed work alert only once")
        var generating = ClaudeDesktopMessage.GeneratingReply()
        _ = generating.observe("Message en cours de génération")
        _ = generating.observe("Message 3 sur 8")
        suite.expect(generating.message == nil, "a streaming placeholder without its preceding numbered message stays unverified")
        _ = generating.observe("Message 7 sur 8")
        chat.working = true
        chat.latestMessage = generating.message
        service.receiveDesktop([chat], complete: true)
        chat.working = false
        read(8, .finishedReply)
        suite.expect(service.sessions.first?.needsAttention == true, "regenerating a reply observed streaming can complete at the same ordinal")
        service.acknowledgeSession(key)
        read(8, .assistant)
        read(8, .finishedReply)
        suite.expect(service.sessions.first?.needsAttention == false, "revealing the existing reply actions without observed work is silent")
        service.receiveDesktop([], complete: true)
        read(10, .finishedReply)
        suite.expect(service.sessions.first?.needsAttention == false, "reopening a closed chat starts a fresh history baseline")
    }
}
