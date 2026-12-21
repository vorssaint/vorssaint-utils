// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum OpenCodeDesktopDocumentTests {
    private static func electronTabs(_ suite: TestSuite) {
        let local = "oc://renderer/server/c2lkZWNhcg/session/"
        let first = URL(string: local + "ses_First")!, second = URL(string: local + "ses_Second")!
        let foreign = "oc://renderer/server/cmVtb3Rl/session/ses_Third"
        suite.expect(OpenCodeDesktopJump.isElectronShell(URL(string: "oc://renderer/index.html")!) &&
                     !OpenCodeDesktopJump.isElectronShell(URL(string: "https://renderer/index.html")!) &&
                     OpenCodeDesktopJump.sessionID(first) == "ses_First", "the packaged shell and local sidecar route identify OpenCode v2")
        let invalid = [foreign, "https://renderer/server/c2lkZWNhcg/session/ses_First", "oc://elsewhere/server/c2lkZWNhcg/session/ses_First",
                       "oc://user@renderer/server/c2lkZWNhcg/session/ses_First", "oc://renderer:80/server/c2lkZWNhcg/session/ses_First",
                       local + "ses_First/part", local + "ses_First?tab=other", local + "ses_%2fFirst"]
        suite.expect(invalid.allSatisfy { OpenCodeDesktopJump.sessionID(URL(string: $0)) == nil },
                     "remote server keys, web origins, credentials and malformed Electron paths cannot route a local chat")
        struct Node {
            let name: String
            let role: String
            var subrole: String? = nil
            var children: [Node] = []
            var route: URL? = nil
            var active = false
        }
        let button = Node(name: "control", role: "AXButton")
        func tab(_ name: String, _ route: URL, selected: Bool = false) -> Node {
            let link = Node(name: name, role: "AXLink", route: route, active: selected)
            let group = Node(name: "tab", role: "AXGroup", children: [link, button])
            return Node(name: "wrapper", role: "AXLink", children: [group])
        }
        let message = Node(name: "conversation", role: "AXGroup", subrole: "AXLandmarkMain", children: [tab("forged", first, selected: true)])
        let toolbar = Node(name: "toolbar", role: "AXGroup", subrole: "AXLandmarkBanner", children: [
            button, button, tab("first", first), tab("remote", URL(string: foreign)!),
            tab("selected", second, selected: true), button,
        ])
        let empty = Node(name: "placeholder", role: "AXGroup", subrole: "AXEmptyGroup")
        let shell = Node(name: "layout", role: "AXGroup", children: [toolbar, message])
        let area = Node(name: "shell", role: "AXWebArea", children: [empty, Node(name: "app", role: "AXGroup", children: [shell])])
        var readChat = false
        let tabs = OpenCodeDesktopJump.electronTabLinks(area, role: { $0.role }, subrole: { $0.subrole }, children: {
            if $0.name == "conversation" { readChat = true }
            return $0.children
        }, url: { $0.route }, current: { $0.active }, mayVisit: { true })
        suite.expect(tabs?.map { $0.node.name } == ["first", "selected"] &&
                     tabs?.filter(\.selected).map(\.route) == [second] && !readChat,
                     "only open local titlebar tabs enroll, and only the active tab confirms foreground selection")
        func discover(_ area: Node) -> [URL]? {
            OpenCodeDesktopJump.electronTabLinks(area, role: { $0.role }, subrole: { $0.subrole }, children: { $0.children },
                                                 url: { $0.route }, current: { $0.active }, mayVisit: { true })?.map(\.route)
        }
        let home = Node(name: "home", role: "AXWebArea", children: [
            Node(name: "toolbar", role: "AXGroup", subrole: "AXLandmarkBanner", children: [button])
        ])
        suite.expect(discover(home) == [] && discover(message) == nil,
                     "a loaded home screen has no tabs; an unavailable titlebar keeps the scan incomplete")
    }

    static func run(_ suite: TestSuite) {
        electronTabs(suite)
        subagentTurns(suite)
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

    private static func subagentTurns(_ suite: TestSuite) {
        let start = Date(timeIntervalSince1970: 2_000)
        let root = "ses_Root", child = "ses_Child", late = "ses_Late"
        var monitor = AgentSessionMonitor()
        func sample(_ id: String, completed: TimeInterval? = nil, isSubagent: Bool = false) -> OpenCodeDesktopSessionMetadata {
            .init(title: id, turn: .init(messageID: "msg_" + id, started: start,
                completed: completed.map { start.addingTimeInterval($0) }), isSubagent: isSubagent)
        }
        func row(_ id: String) -> AgentSessionSnapshot? { monitor.session(provider: .opencode, sessionID: id) }
        func poll(_ rows: [String: OpenCodeDesktopSessionMetadata], at seconds: TimeInterval) {
            monitor.syncOpenCodeDocuments(Set(rows.keys), metadata: rows, complete: true, now: start.addingTimeInterval(seconds))
        }
        poll([root: sample(root), child: sample(child, isSubagent: true)], at: 0)
        poll([root: sample(root), child: sample(child, completed: 1, isSubagent: true)], at: 2)
        suite.expect(row(root)?.phase == .working && row(child)?.phase == .completed
            && row(child)?.isSubagent == true && row(child)?.attentionDate == nil,
            "a displayed child completes silently while the parent remains working")
        poll([root: sample(root), child: sample(child, completed: 1)], at: 3)
        suite.expect(row(child)?.isSubagent == true && row(child)?.attentionDate == nil,
            "a later sample without parent metadata cannot reclassify the child or replay its completion")
        monitor.apply(.init(provider: .opencode, sessionID: child, state: .waiting, fromOpenCodeDesktop: true),
                      now: start.addingTimeInterval(4))
        poll([root: sample(root), child: .init(title: child, turn: nil, isSubagent: true)], at: 5)
        suite.expect(row(child)?.phase == .waiting && row(child)?.attentionDate == start.addingTimeInterval(4),
            "descendant metadata without a turn preserves a real native input alert")
        monitor.apply(.init(provider: .opencode, sessionID: child, state: .completed, fromOpenCodeDesktop: true),
                      now: start.addingTimeInterval(6))
        suite.expect(row(child)?.phase == .completed && row(child)?.attentionDate == nil,
            "a subsequent plugin completion preserves the child classification learned from SQLite")
        monitor.apply(.init(provider: .opencode, sessionID: late, state: .completed, fromOpenCodeDesktop: true),
                      now: start.addingTimeInterval(7))
        suite.expect(row(late)?.needsAttention == true, "an unclassified native completion initially requests attention")
        poll([root: sample(root, completed: 8), child: sample(child, completed: 1),
              late: .init(title: late, turn: nil, isSubagent: true)], at: 9)
        suite.expect(row(late)?.isSubagent == true && row(late)?.phase == .completed && row(late)?.attentionDate == nil,
            "late descendant metadata clears an existing completion alert even when the plugin owns the row")
        suite.expect(row(root)?.phase == .completed && row(root)?.attentionDate == start.addingTimeInterval(8),
            "the parent's final turn still announces completion")
    }
}
