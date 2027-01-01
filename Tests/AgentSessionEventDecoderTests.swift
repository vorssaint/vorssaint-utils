// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

enum AgentSessionEventDecoderTests {
    static func run(_ suite: TestSuite) {
        codexTerminalListener(suite)
        let origin = AgentPromptOrigin(terminal: "Apple_Terminal", tty: "/dev/ttys001", terminalSession: "")
        func decode(_ provider: AgentProvider, _ event: String, _ extra: [String: Any] = [:]) -> AgentSessionUpdate? {
            let base: [String: Any] = ["hook_event_name": event, "session_id": "session", "conversation_id": "session", "cwd": "/tmp/project"]
            let input = base.merging(extra) { _, rhs in rhs }
            return AgentSessionEventDecoder.decode(input, provider: provider, origin: origin)
        }
        suite.expect(decode(.claude, "SessionStart")?.state == .opened
                     && decode(.claude, "Stop")?.state == .completed
                     && decode(.claude, "SessionEnd")?.state == .ended,
                     "Claude idle sessions survive turn completion until their session ends")
        suite.expect(decode(.cursor, "sessionStart")?.project == "project"
                     && decode(.cursor, "beforeSubmitPrompt")?.state == .working
                     && decode(.cursor, "stop")?.state == .completed
                     && decode(.cursor, "sessionEnd")?.state == .ended,
                     "Cursor lifecycle follows session and turn boundaries independently")
        suite.expect(decode(.claude, "PreToolUse", ["tool_name": "Read"])?.detail == "Read"
                     && decode(.codex, "Stop", ["agent_id": "child"])?.sessionID == "session:agent:child"
                     && decode(.codex, "SubagentStop", ["agent_id": "child"])?.state == .ended,
                     "activity stays scoped to its agent and Codex descendant")
        for provider in [AgentProvider.codex, .claude] {
            suite.expect(decode(provider, "SubagentStop") == nil
                         && decode(provider, "SubagentStop", ["agent_id": ""]) == nil,
                         "a child exit with no identity cannot remove the parent conversation")
        }
        suite.expect(decode(.claude, "Stop", ["agent_type": "developer"])?.isSubagent == false
                     && decode(.claude, "Stop", ["agent_id": "helper"])?.isSubagent == true,
                     "a named primary Claude agent is independent of a descendant's identity")
        suite.expect(decode(.opencode, "permission.asked")?.permissionOnly == true
                     && decode(.opencode, "question.asked")?.permissionOnly == false
                     && decode(.claude, "PermissionRequest", ["tool_name": "AskUserQuestion"])?.permissionOnly == false,
                     "standalone requests distinguish a preliminary permission check from human input")
        suite.expect(decode(.claude, "PreToolUse", ["tool_name": "AskUserQuestion"])?.state == .waiting
                     && decode(.codex, "PreToolUse", ["tool_name": "functions.request_user_input_async"])?.state == .waiting
                     && decode(.codex, "PostToolUse", ["tool_name": "request_user_input_async"]) == nil
                     && decode(.claude, "Notification", ["notification_type": "idle_prompt"]) == nil,
                     "waiting is derived from the native event without reading questions or re-alerting after Stop")
        suite.expect(decode(.claude, "Stop", ["has_pending_work": true])?.state == .claudeBackgroundWork
                     && decode(.claude, "Stop", ["has_pending_work": false])?.state == .completed
                     && decode(.claude, "StopFailure")?.state == .opened
                     && decode(.codex, "Stop", ["has_pending_work": true])?.state == .completed,
                     "only a successful parent Claude Stop with no pending work signals completion")
        for provider in AgentProvider.allCases {
            let value = decode(provider, "SessionMonitor", ["status": "idle", "title": "A session"])
            suite.expect(value?.title == "A session" && value?.state == .idle && value?.origin == origin,
                         "\(provider.rawValue) accepts only explicit neutral session metadata")
        }
        suite.expect(decode(.copilot, "SessionMonitor", ["status": "unknown"]) == nil
                     && decode(.claude, "Unrecognized") == nil,
                     "unsupported events cannot manufacture a session status")
        let data = try! JSONSerialization.data(withJSONObject: ["version": 1, "provider": "cursor",
            "event": ["hook_event_name": "SessionMonitor", "session_id": "acp-session", "status": "working"]])
        if let update = AgentSessionEventDecoder.packet(data) {
            suite.expect(update.sessionID == "acp-session" && update.provider == .cursor,
                         "neutral monitor events preserve provider and session identity")
        } else { suite.expect(false, "monitor event must reach the shared session reducer") }

        var info = proc_bsdinfo()
        let count = proc_pidinfo(getpid(), PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size))
        if count == MemoryLayout<proc_bsdinfo>.size {
            let birth = Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1_000_000
            if case .running = AgentSessionProcess.status(.init(pid: getpid(), startedAt: birth)) {
                suite.expect(true, "the current fixture process is verified with its creation time")
            } else { suite.expect(false, "fixture process should be running") }
            if case .ended = AgentSessionProcess.status(.init(pid: getpid(), startedAt: birth - 100)) {
                suite.expect(true, "PID reuse cannot keep a closed session alive")
            } else { suite.expect(false, "mismatched creation time should invalidate a process") }
        } else { suite.expect(false, "fixture process metadata must be readable") }
    }

    private static func codexTerminalListener(_ suite: TestSuite) {
        let owner = AgentSessionProcess.listenerOwner(Data("p123\nf9\nf14\n".utf8))
        suite.expect(owner?.pid == 123 && owner?.descriptors == [9, 14],
                     "duplicate descriptors can identify the same listener owner")
        for invalid in ["", "p123\n", "p123\nf9\np456\nf10\n", "p123\nf9\ndiagnostic\n"] {
            suite.expect(AgentSessionProcess.listenerOwner(Data(invalid.utf8)) == nil,
                         "missing, ambiguous or incomplete listener ownership cannot select a terminal")
        }
        let port: UInt16 = 58788
        var socket = socket_info()
        socket.soi_family = AF_INET
        socket.soi_protocol = IPPROTO_TCP
        socket.soi_type = SOCK_STREAM
        socket.soi_kind = Int32(SOCKINFO_TCP)
        socket.soi_proto.pri_tcp.tcpsi_state = TSI_S_LISTEN
        socket.soi_proto.pri_tcp.tcpsi_ini.insi_lport = Int32(port.bigEndian)
        socket.soi_proto.pri_tcp.tcpsi_ini.insi_laddr.ina_46.i46a_addr4.s_addr = UInt32(INADDR_LOOPBACK).bigEndian
        suite.expect(AgentSessionProcess.isLoopbackListener(socket, port: port) &&
                     !AgentSessionProcess.isLoopbackListener(socket, port: port - 1),
                     "only the exact advertised port matches the IPv4 loopback listener")
        socket.soi_proto.pri_tcp.tcpsi_ini.insi_laddr.ina_46.i46a_addr4.s_addr = 0
        suite.expect(!AgentSessionProcess.isLoopbackListener(socket, port: port), "a wildcard listener cannot identify a Codex tab")
        socket.soi_proto.pri_tcp.tcpsi_ini.insi_laddr.ina_46.i46a_addr4.s_addr = UInt32(INADDR_LOOPBACK).bigEndian
        socket.soi_proto.pri_tcp.tcpsi_state = TSI_S_ESTABLISHED
        suite.expect(!AgentSessionProcess.isLoopbackListener(socket, port: port), "an established connection cannot identify the listener")
        socket.soi_proto.pri_tcp.tcpsi_state = TSI_S_LISTEN
        socket.soi_family = AF_INET6
        suite.expect(!AgentSessionProcess.isLoopbackListener(socket, port: port), "an IPv6 descriptor cannot match an IPv4 advertisement")
    }
}
