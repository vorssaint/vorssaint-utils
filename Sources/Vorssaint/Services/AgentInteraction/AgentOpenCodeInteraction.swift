// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// OpenCode's plugin forwards pending requests from its existing session. Its
/// request ID, rather than the displayed question text, addresses each reply.
enum AgentOpenCodeInteraction {
    static func parse(_ input: [String: Any], origin: AgentPromptOrigin, now: Date) -> AgentInteractionEvent? {
        guard let type = input["type"] as? String,
              let properties = input["properties"] as? [String: Any],
              let session = string(properties["sessionID"], limit: 256), !session.isEmpty else { return nil }
        if type == "session.deleted" || type == "session.cancelled" { return .cancel(session) }
        if ["permission.replied", "question.replied", "question.rejected", "form.replied", "form.cancelled"].contains(type) {
            guard let id = string(properties["requestID"] ?? properties["id"], limit: 256), !id.isEmpty else { return nil }
            return .resolved(sessionID: session, requestID: id)
        }
        guard let id = string(properties["id"], limit: 256), !id.isEmpty else { return nil }
        let version = input["apiVersion"] as? Int ?? 1
        guard version == 1 || version == 2 else { return nil }
        let canCancel = input["supportsQuestionCancellation"] as? Bool == true
        let optionalSingleQuestion = input["supportsOptionalSingleQuestion"] as? Bool == true
        let kind: AgentPrompt.Kind
        var questions: [AgentPromptQuestion] = []
        var formFields: [[String: Any]] = []
        let message: String
        let tool: String
        switch type {
        case "permission.asked":
            guard let action = string(properties[version == 1 ? "permission" : "action"], limit: 256), !action.isEmpty else { return nil }
            tool = action
            kind = .permission
            var detail: [String: Any] = [:]
            let resources = version == 1 ? "patterns" : "resources"
            if let value = properties[resources] { detail[resources] = value }
            if let value = properties["metadata"] { detail["metadata"] = value }
            if let value = properties["message"] { detail["message"] = value }
            guard let data = try? JSONSerialization.data(withJSONObject: detail, options: [.prettyPrinted, .sortedKeys]),
                  let text = String(data: data, encoding: .utf8) else { return nil }
            message = text
        case "question.asked" where version == 1:
            guard let values = properties["questions"] as? [[String: Any]], !values.isEmpty, values.count <= 16 else { return nil }
            for (index, value) in values.enumerated() {
                guard let text = string(value["question"], limit: 4096), !text.isEmpty,
                      let options = value["options"] as? [[String: Any]], options.count <= 32 else { return nil }
                var choices: [AgentPromptOption] = []
                for option in options {
                    guard let label = string(option["label"], limit: 1024), !label.isEmpty else { return nil }
                    choices.append(AgentPromptOption(label: label, description: string(option["description"], limit: 4096) ?? ""))
                }
                guard Set(choices.map(\.label)).count == choices.count else { return nil }
                let custom = value["custom"] as? Bool ?? true
                guard custom || !choices.isEmpty else { return nil }
                questions.append(AgentPromptQuestion(text: text, header: string(value["header"], limit: 256) ?? "",
                    options: choices, multiSelect: value["multiple"] as? Bool ?? false,
                    questionKey: String(index), allowsFreeText: custom,
                    canSkip: optionalSingleQuestion || value["multiple"] as? Bool == true))
            }
            kind = .questions
            tool = "question"
            message = ""
        case "form.created" where version == 2:
            if let fields = properties["fields"] as? [[String: Any]],
               let parsed = formQuestions(fields) {
                questions = parsed
                formFields = fields
                kind = .questions
            } else {
                // Conditional/external or otherwise unsupported form controls
                // stay in OpenCode's TUI, which owns their full semantics.
                kind = .notice
            }
            tool = "form"
            message = string(properties["title"], limit: 4096) ?? ""
        default: return .ignored
        }
        let cwd = string(input["cwd"], limit: 4096) ?? ""
        var prompt = AgentPrompt(id: UUID(), sessionID: session,
            project: cwd.isEmpty ? "OpenCode" : URL(fileURLWithPath: cwd).lastPathComponent,
            toolName: tool, message: message, kind: kind, questions: questions, createdAt: now,
            origin: origin, provider: .opencode, requestID: id)
        if kind == .questions && canCancel { prompt.requestSkip = .cancel }
        return .prompt(AgentInteractionRequest(prompt: prompt, toolInput: [:], customResponse: { response in
            let body: [String: Any]
            switch response {
            case .desktopAnswer: return nil
            case .skipRequest:
                guard kind == .questions && canCancel else { return nil }
                body = ["action": "cancel"]
            case .approve: body = ["reply": "once"]
            case .deny: body = ["reply": "reject"]
            case .answers(let answers, let customText):
                if formFields.isEmpty {
                    body = ["answers": questions.map { answers[$0.id] ?? [] }]
                } else {
                    var values: [String: Any] = [:]
                    for field in formFields {
                        guard let key = field["key"] as? String, let submitted = answers[key] else { return nil }
                        if submitted.isEmpty {
                            guard field["required"] as? Bool != true else { return nil }
                            continue // Optional V2 form fields are omitted from the native answer.
                        }
                        let options = field["options"] as? [[String: Any]] ?? []
                        let mapped = submitted.enumerated().map { index, label in
                            // A typed answer may equal an option's label while
                            // still being a literal custom value, not that option ID.
                            if customText[key] != nil, index == submitted.count - 1 { return label }
                            return options.first { $0["label"] as? String == label }?["value"] as? String ?? label
                        }
                        if field["type"] as? String == "multiselect" {
                            if let minimum = field["minItems"] as? Int, mapped.count < minimum { return nil }
                            if let maximum = field["maxItems"] as? Int, mapped.count > maximum { return nil }
                            values[key] = mapped
                        } else {
                            guard let text = mapped.first else { return nil }
                            // OpenCode's native validator measures JS string length (UTF-16).
                            if let minimum = field["minLength"] as? Int, text.utf16.count < minimum { return nil }
                            if let maximum = field["maxLength"] as? Int, text.utf16.count > maximum { return nil }
                            values[key] = text
                        }
                    }
                    body = ["answer": values]
                }
            }
            return try? JSONSerialization.data(withJSONObject: body)
        }))
    }

    private static func formQuestions(_ fields: [[String: Any]]) -> [AgentPromptQuestion]? {
        guard !fields.isEmpty, fields.count <= 16 else { return nil }
        var result: [AgentPromptQuestion] = []
        for field in fields {
            guard let key = string(field["key"], limit: 256), !key.isEmpty,
                  let type = field["type"] as? String, ["string", "multiselect"].contains(type),
                  field["hidden"] as? Bool != true,
                  field["pattern"] == nil, field["format"] == nil,
                  field["when"] == nil || (field["when"] as? [Any])?.isEmpty == true else { return nil }
            let options: [[String: Any]]
            if let value = field["options"] {
                guard let values = value as? [[String: Any]] else { return nil }
                options = values
            } else {
                guard type == "string" else { return nil }
                options = []
            }
            guard options.count <= 32 else { return nil }
            var choices: [AgentPromptOption] = []
            var values: [String] = []
            for option in options {
                guard let label = string(option["label"], limit: 1024), !label.isEmpty,
                      let value = string(option["value"], limit: 4096) else { return nil }
                choices.append(AgentPromptOption(label: label, description: string(option["description"], limit: 4096) ?? ""))
                values.append(value)
            }
            guard Set(choices.map(\.label)).count == choices.count, Set(values).count == values.count else { return nil }
            let custom = field["options"] == nil || field["custom"] as? Bool == true
            guard custom || !choices.isEmpty || field["required"] as? Bool != true else { return nil }
            result.append(AgentPromptQuestion(text: string(field["title"], limit: 4096) ?? key,
                header: string(field["description"], limit: 4096) ?? "", options: choices,
                multiSelect: type == "multiselect", questionKey: key, allowsFreeText: custom,
                canSkip: field["required"] as? Bool != true))
        }
        guard Set(result.map(\.id)).count == result.count else { return nil }
        return result
    }

    private static func string(_ value: Any?, limit: Int) -> String? {
        guard let value = value as? String, value.utf8.count <= limit,
              !value.unicodeScalars.contains(where: { $0.value == 0 }) else { return nil }
        return value
    }
}
