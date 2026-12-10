// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreFoundation
import Foundation

/// Codex hooks handle permissions and preview native questions. Answerable
/// requests are delivered by an attached app-server connection.
/// Contracts: https://learn.chatgpt.com/docs/hooks and /docs/app-server.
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

    /// The hook observes a question before the owning client displays it. Its
    /// stdout cannot supply an answer. The native request may upgrade the card.
    static func questionPreview(_ input: [String: Any]) -> String? {
        guard let pages = input["questions"] as? [[String: Any]], (1...16).contains(pages.count) else { return nil }
        var sections: [String] = []
        for page in pages {
            guard let title = AgentInteractionProtocol.string(page["question"] ?? page["title"], limit: 4096),
                  !title.isEmpty else { return nil }
            var lines = [title]
            if let raw = page["options"], !(raw is NSNull) {
                guard let options = raw as? [Any], options.count <= 32 else { return nil }
                for option in options {
                    guard let label = AgentInteractionProtocol.string((option as? [String: Any])?["label"] ?? option, limit: 1024),
                          !label.isEmpty else { return nil }
                    lines.append("• " + label)
                }
            }
            sections.append(lines.joined(separator: "\n"))
        }
        let message = sections.joined(separator: "\n\n")
        return message.utf8.count <= 16_384 ? message : nil
    }
}

enum CodexInteractionProtocol {
    static let emptyOrigin = AgentPromptOrigin(terminal: "", tty: "", terminalSession: "")

    static func desktopURL(threadID: String) -> URL? {
        guard threadID.utf8.count == 36, let uuid = UUID(uuidString: threadID),
              uuid.uuidString.lowercased() == threadID.lowercased() else { return nil }
        return URL(string: "codex://threads/" + uuid.uuidString.lowercased())
    }

    /// An explicit prefix preserves the distinction between numeric and string
    /// JSON-RPC IDs. A notification never doubles as a request.
    static func requestKey(_ value: Any?) -> String? {
        if let value = value as? String, let bounded = string(value, limit: 256), !bounded.isEmpty {
            return "string:" + bounded
        }
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              number.doubleValue.isFinite, number.doubleValue.rounded() == number.doubleValue,
              abs(number.doubleValue) <= 9_007_199_254_740_991 else { return nil }
        return "number:" + number.stringValue
    }

    static func parse(_ packet: [String: Any], project: String = "Codex", sessionID: String? = nil,
                      origin: AgentPromptOrigin = emptyOrigin, now: Date = Date()) -> AgentInteractionEvent? {
        guard let method = packet["method"] as? String, let params = packet["params"] as? [String: Any],
              let thread = string(params["threadId"], limit: 256), !thread.isEmpty else { return nil }
        let session = sessionID ?? thread
        if method == "serverRequest/resolved" {
            guard let key = requestKey(params["requestId"]) else { return nil }
            return .resolved(sessionID: session, requestID: key)
        }
        if method == "item/commandExecution/requestApproval" || method == "item/permissions/requestApproval" {
            return permission(packet, params: params, method: method, session: session,
                              project: project, origin: origin, now: now)
        }
        guard method == "item/tool/requestUserInput", let key = requestKey(packet["id"]),
              let rpcID = packet["id"],
              let values = params["questions"] as? [[String: Any]], !values.isEmpty, values.count <= 16 else { return nil }
        var questions: [AgentPromptQuestion] = []
        for value in values {
            guard let id = string(value["id"], limit: 256), !id.isEmpty,
                  let text = string(value["question"], limit: 4096), !text.isEmpty,
                  let other = boolean(value["isOther"]), let secret = boolean(value["isSecret"]) else { return nil }
            let rawOptions: [[String: Any]]
            if value["options"] == nil || value["options"] is NSNull { rawOptions = [] }
            else if let options = value["options"] as? [[String: Any]], options.count <= 32 { rawOptions = options }
            else { return nil }
            var options: [AgentPromptOption] = []
            for option in rawOptions {
                guard let label = string(option["label"], limit: 1024), !label.isEmpty,
                      let description = string(option["description"], limit: 4096) else { return nil }
                options.append(AgentPromptOption(label: label, description: description))
            }
            guard Set(options.map(\.label)).count == options.count else { return nil }
            questions.append(AgentPromptQuestion(text: text, header: string(value["header"], limit: 256) ?? "",
                options: options, multiSelect: false, questionKey: id,
                allowsFreeText: other || options.isEmpty, isSecret: secret, canSkip: true))
        }
        guard Set(questions.map(\.id)).count == questions.count else { return nil }
        let prompt = AgentPrompt(id: UUID(), sessionID: session, project: project, toolName: "request_user_input",
            message: "", kind: .questions, questions: questions, createdAt: now, origin: origin,
            provider: .codex, requestID: key)
        return .prompt(AgentInteractionRequest(prompt: prompt, toolInput: [:], customResponse: { action in
            guard case .answers(let answers, _) = action else { return nil }
            // Codex's native client includes each skipped question with an empty
            // answers array. Omitting the entire map means a different action
            // (for example automatic resolution). Free text remains the user's
            // exact text; TUI-specific labels such as "user_note:" are optional
            // presentation conventions, not fields in the app-server contract.
            let mapped = answers.mapValues { ["answers": $0] }
            return try? JSONSerialization.data(withJSONObject: ["id": rpcID, "result": ["answers": mapped]])
        }))
    }

    private static func permission(_ packet: [String: Any], params: [String: Any], method: String,
                                   session: String, project: String, origin: AgentPromptOrigin,
                                   now: Date) -> AgentInteractionEvent? {
        guard let rpcID = packet["id"], let key = requestKey(rpcID) else { return nil }
        let approve: [String: Any]
        let deny: [String: Any]
        let tool: String
        var detail: [String: Any] = [:]
        if method == "item/commandExecution/requestApproval" {
            guard params["kind"] == nil || ["command", "writeStdin"].contains(params["kind"] as? String ?? "") else { return nil }
            if let decisions = params["availableDecisions"], !(decisions is NSNull) {
                guard let decisions = decisions as? [Any], decisions.contains(where: { $0 as? String == "accept" }),
                      decisions.contains(where: { $0 as? String == "decline" }) else { return nil }
            }
            // The full command or managed-network destination must be present
            // before an approval button can be offered.
            let network = params["networkApprovalContext"] as? [String: Any]
            let hasDestination = string(network?["host"], limit: 4096)?.isEmpty == false
                && string(network?["protocol"], limit: 64)?.isEmpty == false
            guard string(params["command"], limit: 32_768)?.isEmpty == false || hasDestination else { return nil }
            for field in ["command", "cwd", "reason", "networkApprovalContext", "additionalPermissions"] {
                detail[field] = params[field]
            }
            tool = params["kind"] as? String == "writeStdin" ? "write_stdin" : "command"
            approve = ["decision": "accept"]
            deny = ["decision": "decline"]
        } else {
            guard let permissions = params["permissions"] as? [String: Any],
                  Set(permissions.keys).isSubset(of: ["network", "fileSystem"]) else { return nil }
            var granted: [String: Any] = [:]
            for (name, value) in permissions {
                if value is NSNull { continue }
                guard value is [String: Any] else { return nil }
                granted[name] = value
            }
            guard !granted.isEmpty else { return nil }
            detail = ["permissions": granted, "scope": "turn"]
            detail["cwd"] = params["cwd"]
            detail["reason"] = params["reason"]
            tool = "request_permissions"
            approve = ["permissions": granted, "scope": "turn"]
            deny = ["permissions": [String: Any](), "scope": "turn"]
        }
        guard let encoded = try? JSONSerialization.data(withJSONObject: detail, options: [.prettyPrinted, .sortedKeys]),
              encoded.count <= AgentInteractionProtocol.maximumBytes,
              let message = String(data: encoded, encoding: .utf8) else { return nil }
        let prompt = AgentPrompt(id: UUID(), sessionID: session, project: project, toolName: tool, message: message,
            kind: .permission, questions: [], createdAt: now, origin: origin, provider: .codex, requestID: key)
        return .prompt(AgentInteractionRequest(prompt: prompt, toolInput: [:], customResponse: { action in
            let result: [String: Any]
            switch action { case .approve: result = approve; case .deny: result = deny; default: return nil }
            return try? JSONSerialization.data(withJSONObject: ["id": rpcID, "result": result])
        }))
    }

    private static func boolean(_ value: Any?) -> Bool? {
        if value == nil { return false } // The protocol defaults omitted question flags to false.
        guard let value = value as? NSNumber, CFGetTypeID(value) == CFBooleanGetTypeID() else { return nil }
        return value.boolValue
    }

    private static func string(_ value: Any?, limit: Int) -> String? {
        guard let value = value as? String, value.utf8.count <= limit,
              !value.unicodeScalars.contains(where: { $0.value == 0 }) else { return nil }
        return value
    }
}
