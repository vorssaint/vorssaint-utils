// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Session metadata travels independently of permission responses. A turn
/// ending is not evidence that its terminal or conversation was closed.
enum AgentSessionEventDecoder {
    static func packet(_ data: Data) -> AgentSessionUpdate? {
        guard data.count <= AgentInteractionProtocol.maximumBytes,
              let packet = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              packet["version"] as? Int == 1, let input = packet["event"] as? [String: Any] else { return nil }
        let provider: AgentProvider
        if let raw = packet["provider"] {
            guard let name = raw as? String, let valid = AgentProvider(rawValue: name) else { return nil }
            provider = valid
        } else { provider = .claude }
        let origin = packet["origin"] as? [String: Any] ?? [:]
        return decode(input, provider: provider, origin: .init(terminal: text(origin["terminal"], 64) ?? "",
            tty: text(origin["tty"], 64) ?? "", terminalSession: text(origin["terminal_session"], 64) ?? ""),
            process: packet["process"] as? [String: Any])
    }

    static func decode(_ input: [String: Any], provider: AgentProvider, origin: AgentPromptOrigin,
                       process: [String: Any]? = nil) -> AgentSessionUpdate? {
        let name = input["hook_event_name"] as? String ?? input["type"] as? String ?? ""
        let generic = name == "SessionMonitor"
        let sourceID = input[provider == .cursor && !generic ? "conversation_id" : "session_id"]
            ?? (input["properties"] as? [String: Any])?["sessionID"]
        let rawID = text(sourceID, 256)
        guard let rawID, !rawID.isEmpty else { return nil }
        let scoped = !generic && (provider == .codex || provider == .claude)
        let agent = scoped ? text(input["agent_id"], 256).flatMap { $0.isEmpty ? nil : $0 } : nil
        let root = provider == .claude ? UUID(uuidString: rawID)?.uuidString.lowercased() ?? rawID : rawID
        let session = agent.map { root + ":agent:" + $0 } ?? root
        let state: AgentSessionActivity
        if generic {
            switch input["status"] as? String {
            case "opened": state = .opened
            case "working": state = .working
            case "waiting": state = .waiting
            case "idle": state = .idle
            case "completed": state = .completed
            case "ended": state = .ended
            default: return nil
            }
        } else {
            switch name {
            case "SessionStart", "sessionStart": state = .opened
            case "PermissionRequest" where provider == .codex: state = .codexApproval(sessionID: rawID)
            case "PermissionRequest", "permission.requested", "user_input.requested", "elicitation.requested",
                 "permission.asked", "question.asked", "form.created", "acp.session/request_permission",
                 "acp.cursor/ask_question", "acp.cursor/create_plan": state = .waiting
            case "Notification":
                switch input["notification_type"] as? String {
                case "permission_prompt": state = .waiting
                // Claude can be idle between background task updates.
                case "idle_prompt" where provider != .claude: state = .idle
                default: return nil
                }
            case "PreToolUse":
                let tool = input["tool_name"] as? String ?? ""
                state = tool == "AskUserQuestion" || AgentCodexHooks.questionTool(tool) != nil ? .waiting : .working
            case "PostToolUse" where provider == .codex && AgentCodexHooks.questionTool(input["tool_name"] as? String ?? "") == "request_user_input_async":
                return nil
            case "UserPromptSubmit", "beforeSubmitPrompt", "preToolUse",
                 "permission.completed", "user_input.completed", "elicitation.completed", "acp.resolved",
                 "permission.replied", "question.replied", "question.rejected", "form.replied", "form.cancelled",
                 "PostToolUse", "PostToolUseFailure", "postToolUse", "postToolUseFailure": state = .working
            case "Stop" where provider == .claude && agent == nil && input["has_pending_work"] as? Bool == true:
                state = .claudeBackgroundWork
            case "StopFailure" where provider == .claude: state = .opened
            case "Stop", "StopFailure", "stop": state = .completed
            case "Interrupt", "abort", "session.cancelled": state = .opened
            case "SubagentStop":
                guard agent != nil else { return nil }
                state = .ended
            case "SessionEnd", "sessionEnd": state = .ended
            default: return nil
            }
        }
        let cwd = text(input["cwd"], 4096) ?? (input["workspace_roots"] as? [String])?.first.flatMap { text($0, 4096) }
        var update = AgentSessionUpdate(provider: provider, sessionID: session, state: state,
            title: text(input["title"], 256), project: cwd.flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0).lastPathComponent },
            detail: generic ? text(input["detail"], 256) : text(input["tool_name"], 256), origin: origin,
            isSubagent: agent != nil || (provider == .opencode && generic && input["is_subagent"] as? Bool == true))
        if state == .waiting {
            switch provider {
            case .claude:
                // A PermissionRequest hook can be answered by another hook. Claude's
                // permission_prompt notification or the CLI registry confirms a real wait.
                update.permissionOnly = name == "PermissionRequest" && input["tool_name"] as? String != "AskUserQuestion"
            case .opencode:
                update.permissionOnly = name == "permission.asked" || (generic && input["permission_only"] as? Bool == true)
            default: break
            }
        }
        update.fromOpenCodeDesktop = provider == .opencode && input["source_app"] as? String == OpenCodeDesktopJump.bundleID
        if let pid = process?["pid"] as? Int, pid > 0, pid <= Int(Int32.max),
           let started = process?["started_at"] as? Double, started.isFinite, started > 0 {
            update.process = AgentSessionProcessIdentity(pid: Int32(pid), startedAt: started)
        }
        return update
    }

    private static func text(_ value: Any?, _ limit: Int) -> String? {
        guard let value = value as? String, value.utf8.count <= limit,
              !value.unicodeScalars.contains(where: { $0.value == 0 }) else { return nil }
        return value
    }
}
