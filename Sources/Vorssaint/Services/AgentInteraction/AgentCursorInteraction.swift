// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Cursor's permission hooks return a top-level decision, unlike Claude hooks.
/// Questions have no documented hook response channel and stay in Cursor.
enum AgentCursorInteraction {
    static func parse(_ input: [String: Any], origin: AgentPromptOrigin, now: Date) -> AgentInteractionEvent? {
        guard let event = AgentInteractionProtocol.string(input["hook_event_name"], limit: 128),
              let session = AgentInteractionProtocol.string(input["conversation_id"], limit: 256), !session.isEmpty else { return nil }
        if ["stop", "sessionEnd"].contains(event) { return .cancel(session) }
        if ["postToolUse", "postToolUseFailure"].contains(event) {
            if let request = AgentInteractionProtocol.string(input["tool_use_id"], limit: 256) {
                return .resolved(sessionID: session, requestID: request)
            }
            return .clearNotices(session)
        }
        let tool: String
        let details: Any
        switch event {
        case "beforeShellExecution":
            guard let command = AgentInteractionProtocol.string(input["command"], limit: 96 * 1024), !command.isEmpty else { return nil }
            tool = "Shell"
            details = ["command": command, "cwd": input["cwd"] as? String ?? ""]
        case "beforeMCPExecution":
            guard let name = AgentInteractionProtocol.string(input["tool_name"], limit: 256), !name.isEmpty else { return nil }
            tool = name
            details = ["server": input["mcp_server_name"] as? String ?? "", "tool_input": input["tool_input"] ?? [:]]
        case "preToolUse":
            guard let name = AgentInteractionProtocol.string(input["tool_name"], limit: 256), !name.isEmpty else { return nil }
            tool = name
            details = input["tool_input"] ?? [:]
        case "beforeReadFile":
            guard let path = AgentInteractionProtocol.string(input["file_path"], limit: 4096), !path.isEmpty else { return nil }
            tool = "Read"
            // File contents are irrelevant to approving a read and can be private.
            details = ["file_path": path]
        default: return .ignored
        }
        guard let data = try? JSONSerialization.data(withJSONObject: details, options: [.fragmentsAllowed, .prettyPrinted, .sortedKeys]),
              let message = String(data: data, encoding: .utf8) else { return nil }
        let cwd = AgentInteractionProtocol.string(input["cwd"], limit: 4096)
            ?? (input["workspace_roots"] as? [String])?.first ?? ""
        let project = cwd.isEmpty ? AgentProvider.cursor.displayName : URL(fileURLWithPath: cwd).lastPathComponent
        let prompt = AgentPrompt(id: UUID(), sessionID: session, project: project,
                                 toolName: tool, message: message, kind: .permission, questions: [], createdAt: now,
                                 origin: origin, provider: .cursor,
                                 requestID: AgentInteractionProtocol.string(input["tool_use_id"], limit: 256))
        return .prompt(AgentInteractionRequest(prompt: prompt, toolInput: [:], customResponse: { action in
            switch action {
            case .approve: return try? JSONSerialization.data(withJSONObject: ["permission": "allow"])
            case .deny: return try? JSONSerialization.data(withJSONObject: ["permission": "deny",
                "user_message": "The user denied this request in Vorssaint.",
                "agent_message": "The user denied this request in Vorssaint."])
            default: return nil
            }
        }))
    }
}
