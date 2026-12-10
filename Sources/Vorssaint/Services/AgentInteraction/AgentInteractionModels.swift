// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct AgentPromptOption: Identifiable, Equatable {
    let label: String
    let description: String
    var id: String { label }
}

struct AgentPromptQuestion: Identifiable, Equatable {
    let text: String
    let header: String
    let options: [AgentPromptOption]
    let multiSelect: Bool
    var questionKey: String? = nil
    var allowsFreeText = true
    var isSecret = false
    var selectedOptions: [String] = []
    var hasNextPage = false
    var canSkip = false
    var customText = ""
    var id: String { questionKey ?? text }
}

struct AgentPrompt: Identifiable, Equatable {
    enum Kind: Equatable { case permission, questions, notice }
    let id: UUID
    let sessionID: String
    let project: String
    let toolName: String
    let message: String
    let kind: Kind
    var questions: [AgentPromptQuestion]
    let createdAt: Date
    var origin: AgentPromptOrigin
    var provider: AgentProvider = .claude
    var requestID: String? = nil
    /// A native thread may share a hook runtime ID with its descendants.
    var monitorSessionID: String? = nil
    var codexToolCallID: String? = nil
    var isCodexQuestionNotice: Bool { provider == .codex && kind == .notice && codexToolCallID != nil }
    var desktopSession = false
    var desktopQuestionPage: ClaudeDesktopQuestionPage?
    var requestSkip: AgentRequestSkip? = nil
    var canRespond: Bool { kind != .notice }
    var canFocus: Bool { origin.canFocus }
}

enum AgentRequestSkip { case skip, cancel }

struct AgentPromptOrigin: Equatable {
    let terminal: String
    let tty: String
    let terminalSession: String
    var verifiedRegistryTTY = false

    var canFocus: Bool {
        (terminal == "Apple_Terminal" && Self.validTTY(tty))
            || (terminal == "iTerm.app" && (UUID(uuidString: terminalSession) != nil || (verifiedRegistryTTY && Self.validTTY(tty))))
    }

    static func validTTY(_ tty: String) -> Bool {
        let suffix = tty.dropFirst("/dev/ttys".count)
        return tty.hasPrefix("/dev/ttys") && !suffix.isEmpty && suffix.count < 10
            && suffix.allSatisfy { $0.isASCII && $0.isNumber }
    }
}

enum AgentPromptResponse {
    case approve, deny
    /// Keys are native question identifiers. An empty array explicitly skips
    /// one supported question. Free text is the last value for its question.
    case answers([String: [String]], customText: [String: String] = [:])
    case skipRequest
    case desktopAnswer(questionID: String, response: ClaudeDesktopFormResponse)
}

enum AgentDesktopSubmissionState { case sending, awaitingNextPage, retryable, failed, unconfirmed }

struct AgentInteractionRequest {
    var prompt: AgentPrompt
    let toolInput: [String: Any]
    /// Provider adapters encode only a validated explicit action, never an
    /// arbitrary UI payload or a generic approval on a fallback path.
    var customResponse: ((AgentPromptResponse) -> Data?)? = nil

    /// No output is an approval unless a matching, explicit UI action supplies
    /// one. Invalid and incomplete answers leave the request pending.
    func response(_ action: AgentPromptResponse) -> Data? {
        guard accepts(action) else { return nil }
        if let customResponse {
            guard let data = customResponse(action), data.count <= AgentInteractionProtocol.maximumResponseBytes else { return nil }
            return data
        }
        var output: [String: Any]
        switch (prompt.kind, action) {
        case (.permission, .approve):
            output = ["hookEventName": "PermissionRequest", "decision": ["behavior": "allow"]]
        case (.permission, .deny):
            output = ["hookEventName": "PermissionRequest", "decision": ["behavior": "deny",
                "message": "The user denied this request in Vorssaint."]]
        case (.questions, .skipRequest) where prompt.provider == .claude && prompt.toolName == "AskUserQuestion":
            output = ["hookEventName": "PreToolUse", "permissionDecision": "deny",
                      "permissionDecisionReason": "The user cancelled this questionnaire."]
        case (.questions, .answers(let answers, _)):
            var mapped: [String: String] = [:]
            for question in prompt.questions {
                // Claude Code represents a skipped question by its absence
                // from answers, while still receiving every original question.
                if let values = answers[question.id], !values.isEmpty {
                    mapped[question.text] = values.joined(separator: ", ")
                }
            }
            var updated = toolInput
            updated.removeValue(forKey: "response")
            updated["answers"] = mapped
            output = ["hookEventName": "PreToolUse", "permissionDecision": "allow", "updatedInput": updated]
        default: return nil
        }
        guard let data = try? JSONSerialization.data(withJSONObject: ["hookSpecificOutput": output]),
              data.count <= AgentInteractionProtocol.maximumResponseBytes else { return nil }
        return data
    }

    func accepts(_ action: AgentPromptResponse) -> Bool {
        switch (prompt.kind, action) {
        case (.permission, .approve), (.permission, .deny): return true
        case (.questions, .skipRequest): return prompt.requestSkip != nil && !prompt.desktopSession
        case (.questions, .answers(let answers, let customText)):
            guard !prompt.questions.isEmpty, Set(answers.keys) == Set(prompt.questions.map(\.id)),
                  Set(customText.keys).isSubset(of: answers.keys) else { return false }
            return prompt.questions.allSatisfy { question in
                guard let values = answers[question.id], values.count <= 33,
                      question.multiSelect || values.count <= 1 else { return false }
                if let text = customText[question.id] {
                    guard question.allowsFreeText, values.last == text,
                          values.dropLast().allSatisfy({ value in question.options.contains { $0.label == value } })
                    else { return false }
                }
                if values.isEmpty { return question.canSkip && customText[question.id] == nil }
                return values.allSatisfy { value in
                    !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        && value.utf8.count <= AgentInteractionProtocol.maximumAnswerBytes
                        && !value.unicodeScalars.contains(where: { $0.value == 0 })
                        && (question.allowsFreeText || question.options.contains(where: { $0.label == value }))
                }
            }
        default: return false
        }
    }
}

enum AgentInteractionEvent {
    case session(AgentSessionUpdate)
    case prompt(AgentInteractionRequest)
    case cancel(String)
    case clearNotices(String)
    case resolved(sessionID: String, requestID: String)
    case context(sessionID: String, origin: AgentPromptOrigin)
    case ignored
}

enum AgentInteractionProtocol {
    static let maximumBytes = 128 * 1024
    static let maximumResponseBytes = 256 * 1024
    static let maximumPending = 32
    static let maximumAnswerBytes = 4096
    static let responseTimeout: TimeInterval = 300
    static let fallback = Data("{}".utf8)

    static func parse(_ data: Data, now: Date = Date()) -> AgentInteractionEvent? {
        decode(data, now: now)?.event
    }

    static func decode(_ data: Data, now: Date = Date()) -> (provider: AgentProvider, event: AgentInteractionEvent, session: AgentSessionUpdate?)? {
        guard data.count <= maximumBytes,
              let packet = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              packet["version"] as? Int == 1,
              let input = packet["event"] as? [String: Any] else { return nil }
        let provider: AgentProvider
        if let name = packet["provider"] {
            guard let name = name as? String, let known = AgentProvider(rawValue: name) else { return nil }
            provider = known
        } else { provider = .claude } // Compatibility with installed Claude v1 hooks.
        let origin = packet["origin"] as? [String: Any] ?? [:]
        let terminal = AgentPromptOrigin(terminal: string(origin["terminal"], limit: 64) ?? "",
                                        tty: string(origin["tty"], limit: 64) ?? "",
                                        terminalSession: string(origin["terminal_session"], limit: 64) ?? "")
        let session = AgentSessionEventDecoder.decode(input, provider: provider, origin: terminal,
                                                       process: packet["process"] as? [String: Any])
        if input["hook_event_name"] as? String == "SessionMonitor" {
            return session.map { (provider, .session($0), nil) }
        }
        let event: AgentInteractionEvent?
        switch provider {
        case .claude, .codex: event = parseClaude(input, origin: terminal, now: now, provider: provider)
        case .opencode: event = AgentOpenCodeInteraction.parse(input, origin: terminal, now: now)
        case .copilot: event = AgentCopilotInteraction.parse(input, origin: terminal, now: now)
        case .cursor:
            if (input["hook_event_name"] as? String)?.hasPrefix("acp.") == true {
                event = AgentCursorACPInteraction.parse(input, origin: terminal, now: now)
            } else { event = AgentCursorInteraction.parse(input, origin: terminal, now: now) }
        }
        return event.map { (provider, $0, session) }
    }

    private static func parseClaude(_ input: [String: Any], origin terminal: AgentPromptOrigin,
                                    now: Date, provider: AgentProvider) -> AgentInteractionEvent? {
        guard
              let event = input["hook_event_name"] as? String,
              let runtimeSession = string(input["session_id"], limit: 256), !runtimeSession.isEmpty else { return nil }
        let agent = provider == .codex ? string(input["agent_id"], limit: 256) : nil
        let session = agent.map { runtimeSession + ":agent:" + $0 } ?? runtimeSession
        if ["Stop", "SubagentStop", "SessionEnd", "StopFailure", "Interrupt"].contains(event) { return .cancel(session) }
        if event == "SessionStart" { return .context(sessionID: session, origin: terminal) }
        let tool = string(input["tool_name"], limit: 256) ?? ""
        if provider == .codex, event == "PostToolUse" || event == "PostToolUseFailure" {
            if AgentCodexHooks.questionTool(tool) == "request_user_input",
               let call = string(input["tool_use_id"], limit: 256), !call.isEmpty {
                return .resolved(sessionID: session, requestID: "hook-question:" + call)
            }
            // Async questions remain visible after their tool has returned.
            return .ignored
        }
        if ["UserPromptSubmit", "PostToolUse", "PostToolUseFailure"].contains(event) { return .clearNotices(session) }
        let toolInput = input["tool_input"] as? [String: Any] ?? [:]
        let kind: AgentPrompt.Kind
        let message: String
        var questions: [AgentPromptQuestion] = []
        switch event {
        case "PermissionRequest":
            guard !tool.isEmpty else { return nil }
            kind = .permission
            // Render data as text only. Never execute or interpret the supplied
            // command, path, markup, or URL when presenting a permission.
            guard let encoded = try? JSONSerialization.data(withJSONObject: toolInput, options: [.sortedKeys, .prettyPrinted]),
                  let detail = String(data: encoded, encoding: .utf8) else { return nil }
            message = detail
        case "PreToolUse" where provider == .codex && AgentCodexHooks.questionTool(tool) != nil:
            guard let preview = AgentCodexHooks.questionPreview(toolInput),
                  let call = string(input["tool_use_id"], limit: 256), !call.isEmpty else { return .ignored }
            let cwd = string(input["cwd"], limit: 4096) ?? ""
            let prompt = AgentPrompt(id: UUID(), sessionID: session,
                project: cwd.isEmpty ? provider.displayName : URL(fileURLWithPath: cwd).lastPathComponent,
                toolName: tool, message: preview, kind: .notice, questions: [], createdAt: now, origin: terminal,
                provider: .codex, requestID: "hook-question:" + call, codexToolCallID: call)
            return .prompt(.init(prompt: prompt, toolInput: [:]))
        case "PreToolUse" where tool == "AskUserQuestion":
            guard provider == .claude else { return .ignored }
            guard let values = toolInput["questions"] as? [[String: Any]], !values.isEmpty, values.count <= 16 else { return nil }
            for value in values {
                guard let text = string(value["question"], limit: 4096), !text.isEmpty,
                      let options = value["options"] as? [[String: Any]], options.count <= 32 else { return nil }
                var choices: [AgentPromptOption] = []
                for option in options {
                    guard let label = string(option["label"], limit: 1024), !label.isEmpty else { return nil }
                    choices.append(AgentPromptOption(label: label, description: string(option["description"], limit: 4096) ?? ""))
                }
                guard Set(choices.map(\.label)).count == choices.count else { return nil }
                questions.append(AgentPromptQuestion(text: text, header: string(value["header"], limit: 256) ?? "",
                    options: choices, multiSelect: value["multiSelect"] as? Bool ?? false, canSkip: true))
            }
            guard Set(questions.map(\.id)).count == questions.count else { return nil }
            kind = .questions
            message = ""
        case "Notification":
            guard ["permission_prompt", "idle_prompt"].contains(input["notification_type"] as? String ?? "") else { return .ignored }
            kind = .notice
            message = string(input["message"], limit: 16_384) ?? ""
        default: return .ignored
        }
        let cwd = string(input["cwd"], limit: 4096) ?? ""
        let project = cwd.isEmpty ? provider.displayName : URL(fileURLWithPath: cwd).lastPathComponent
        var prompt = AgentPrompt(id: UUID(), sessionID: session, project: project, toolName: tool, message: message,
                                 kind: kind, questions: questions, createdAt: now, origin: terminal,
                                 provider: provider, requestID: input["tool_use_id"] as? String)
        if kind == .questions { prompt.requestSkip = .cancel }
        return .prompt(AgentInteractionRequest(prompt: prompt, toolInput: toolInput))
    }

    static func string(_ value: Any?, limit: Int) -> String? {
        guard let value = value as? String, value.utf8.count <= limit,
              !value.unicodeScalars.contains(where: { $0.value == 0 }) else { return nil }
        return value
    }
}
