// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Native Codex hook events that update the session card.
enum AgentCodexHooks {
    static let events: [(String, String?)] = [
        ("PermissionRequest", nil), ("PreToolUse", #"^(functions\.)?request_user_input(_async)?$"#),
        ("SessionStart", nil), ("Stop", nil),
        ("SessionEnd", nil), ("SubagentStop", nil), ("Interrupt", nil), ("UserPromptSubmit", nil), ("PostToolUse", nil)
    ]
    static func questionTool(_ raw: String) -> String? {
        let name = raw.hasPrefix("functions.") ? String(raw.dropFirst("functions.".count)) : raw
        return ["request_user_input", "request_user_input_async"].contains(name) ? name : nil
    }
}

enum CodexInteractionProtocol {
    static func desktopURL(threadID: String) -> URL? {
        guard threadID.utf8.count == 36, let uuid = UUID(uuidString: threadID),
              uuid.uuidString.lowercased() == threadID.lowercased() else { return nil }
        return URL(string: "codex://threads/" + uuid.uuidString.lowercased())
    }
}
