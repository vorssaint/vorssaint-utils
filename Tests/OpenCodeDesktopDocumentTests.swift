// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum OpenCodeDesktopDocumentTests {
    static func run(_ suite: TestSuite) {
        let first = "ses_First", second = "ses_Second"
        let route = URL(string: "tauri://localhost/L3Byb2plY3Q/session/" + first)!
        let other = URL(string: "tauri://localhost/L3Byb2plY3Q/session/" + second)!
        let loading = URL(string: "about:blank")!
        suite.expect(OpenCodeDesktopJump.documentRoute(area: [], window: [route]) == route &&
                     OpenCodeDesktopJump.documentRoute(area: [route], window: []) == route &&
                     OpenCodeDesktopJump.documentRoute(area: [loading], window: [route]) == route,
                     "window and WebKit document attributes independently identify an exact native route")
        suite.expect(OpenCodeDesktopJump.documentRoute(area: [route], window: [other]) == nil &&
                     OpenCodeDesktopJump.documentRoute(area: [loading], window: []) == nil,
                     "a native route disagreement or a WebKit placeholder cannot identify the destination")
        let start = Date(timeIntervalSince1970: 1_000)
        var monitor = AgentSessionMonitor()
        func sample(_ turn: String, _ began: TimeInterval, _ end: TimeInterval? = nil,
                    interrupted: Bool = false) -> OpenCodeDesktopSessionMetadata {
            .init(title: "Display title", turn: .init(messageID: turn, started: start.addingTimeInterval(began),
                completed: end.map(start.addingTimeInterval), interrupted: interrupted))
        }
        func poll(_ rows: [String: OpenCodeDesktopSessionMetadata], _ seconds: TimeInterval,
                  complete: Bool = true) {
            monitor.syncOpenCodeDocuments(Set(rows.keys), metadata: rows, complete: complete,
                                          now: start.addingTimeInterval(seconds))
        }
        func row(_ id: String) -> AgentSessionSnapshot? { monitor.session(provider: .opencode, sessionID: id) }
        let history = sample("msg_old", -200, -175)
        let active = sample("msg_now", -1)
        poll([first: history, second: active], 0)
        suite.expect(monitor.sessions.count == 2 && row(first)?.phase == .completed && row(first)?.needsAttention == false &&
                     row(second)?.phase == .working && row(second)?.title == "Display title" && row(second)?.fromOpenCodeDesktop == true,
                     "only open native IDs are enrolled and historical completions establish a silent baseline")
        poll([first: history], 1, complete: false)
        suite.expect(row(second)?.phase == .working, "an unreadable background window cannot revoke a previously observed chat")
        monitor.syncOpenCodeDocuments([first, second], metadata: [:], complete: true, now: start.addingTimeInterval(2))
        suite.expect(row(second)?.phase == .unknown && row(second)?.needsAttention == false,
                     "unavailable storage is uncertainty, never a completion")
        let finished = sample("msg_now", -1, 3)
        poll([first: history, second: finished], 4)
        suite.expect(row(second)?.attentionDate == start.addingTimeInterval(3) && row(first)?.attentionDate == nil,
                     "an observed turn completing in a background window uses its own native completion time")
        monitor.acknowledge(.init(provider: .opencode, sessionID: second))
        poll([first: history, second: finished], 5)
        suite.expect(row(second)?.needsAttention == false, "polling the same turn preserves acknowledgement")
        poll([first: sample("msg_fast", 5.2, 5.7), second: finished], 6)
        suite.expect(row(first)?.attentionDate == start.addingTimeInterval(5.7),
                     "a short new turn between successful observations alerts exactly once")
        poll([first: sample("msg_cancelled", 7, 8, interrupted: true)], 9)
        suite.expect(row(first)?.phase == .idle && row(first)?.needsAttention == false && row(second) == nil,
                     "cancelled turns are silent and closing a document retires its discovery-only row")
        poll([second: finished], 12)
        suite.expect(row(second)?.phase == .completed && row(second)?.needsAttention == false,
                     "reopening the same saved conversation cannot replay its old alert")
        poll([second: sample("msg_next", 13)], 14)
        let completeAgain = sample("msg_next", 13, 16)
        poll([second: completeAgain], 17)
        let lastAlert = row(second)?.attentionDate
        monitor.apply(.init(provider: .opencode, sessionID: second, state: .opened, fromOpenCodeDesktop: true), now: start.addingTimeInterval(18))
        monitor.apply(.init(provider: .opencode, sessionID: second, state: .idle, fromOpenCodeDesktop: true), now: start.addingTimeInterval(19))
        suite.expect(lastAlert != nil && row(second)?.attentionDate == lastAlert,
                     "a plugin attaching to the same completed turn cannot dismiss or duplicate its pending alert")
        monitor.apply(.init(provider: .opencode, sessionID: second, state: .waiting, fromOpenCodeDesktop: true), now: start.addingTimeInterval(20))
        poll([second: completeAgain], 21)
        suite.expect(row(second)?.phase == .waiting && row(second)?.attentionDate == start.addingTimeInterval(20),
                     "DB observations cannot overwrite a native permission request")
        poll([:], 22)
        suite.expect(row(second)?.phase == .waiting && row(second)?.fromOpenCodeDesktop == true,
                     "switching away cannot remove a plugin-owned Desktop session")
        let client = AgentSessionProcessIdentity(pid: 70, startedAt: 900)
        let origin = AgentPromptOrigin(terminal: "Apple_Terminal", tty: "/dev/ttys012", terminalSession: "")
        monitor.apply(.init(provider: .opencode, sessionID: first, state: .working, origin: origin, process: client))
        poll([first: history], 23)
        suite.expect(row(first)?.phase == .working && row(first)?.origin == origin && row(first)?.fromOpenCodeDesktop == true,
                     "an exact desktop document can add a destination while a TUI retains its pane and activity")
        poll([:], 24)
        suite.expect(row(first)?.process == client && row(first)?.fromOpenCodeDesktop == false,
                     "closing the document removes only its derived Desktop destination")
        poll([first: active], 25)
        monitor.apply(.init(provider: .opencode, sessionID: first, state: .ended, origin: origin, process: client))
        poll([first: finished], 26)
        suite.expect(row(first)?.process == nil && row(first)?.phase == .completed && row(first)?.fromOpenCodeDesktop == true,
                     "ending the TUI leaves an independently displayed Desktop session available")
        monitor.remove(provider: .opencode)
        suite.expect(monitor.sessions.isEmpty, "disabling the provider drops its document observations")
    }
}
