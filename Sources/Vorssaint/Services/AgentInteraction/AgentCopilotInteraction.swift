// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Events from the official Copilot extension SDK, correlated by runtime request ID.
/// Empty replies leave the CLI's existing prompt pending; they never grant permission.
enum AgentCopilotInteraction {
    static func parse(_ input: [String: Any], origin: AgentPromptOrigin, now: Date) -> AgentInteractionEvent? {
        guard let event = AgentInteractionProtocol.string(input["hook_event_name"], limit: 128),
              let session = AgentInteractionProtocol.string(input["session_id"], limit: 256), !session.isEmpty else { return nil }
        if ["session.shutdown", "session.idle", "abort"].contains(event) { return .cancel(session) }
        let supported = ["permission.requested", "user_input.requested", "elicitation.requested"]
        let completed = ["permission.completed", "user_input.completed", "elicitation.completed"]
        guard supported.contains(event) || completed.contains(event),
              let requestID = AgentInteractionProtocol.string(input["requestId"], limit: 256), !requestID.isEmpty else { return .ignored }
        if completed.contains(event) { return .resolved(sessionID: session, requestID: requestID) }
        let cwd = AgentInteractionProtocol.string(input["cwd"], limit: 4096) ?? ""
        let project = cwd.isEmpty ? AgentProvider.copilot.displayName : URL(fileURLWithPath: cwd).lastPathComponent
        var prompt = AgentPrompt(id: UUID(), sessionID: session, project: project,
                                 toolName: "", message: "", kind: .notice, questions: [], createdAt: now,
                                 origin: origin, provider: .copilot, requestID: requestID)
        if event == "permission.requested" {
            guard let request = input["permissionRequest"] as? [String: Any],
                  let kind = AgentInteractionProtocol.string(request["kind"], limit: 128), !kind.isEmpty,
                  let data = try? JSONSerialization.data(withJSONObject: request, options: [.prettyPrinted, .sortedKeys]),
                  let message = String(data: data, encoding: .utf8) else { return nil }
            prompt = replacing(prompt, tool: kind, message: message, kind: .permission)
            return .prompt(AgentInteractionRequest(prompt: prompt, toolInput: [:], customResponse: { action in
                switch action {
                case .approve: return encode(["kind": "approve-once"])
                case .deny: return encode(["kind": "reject"])
                default: return nil
                }
            }))
        }
        if event == "user_input.requested" {
            guard let text = AgentInteractionProtocol.string(input["question"], limit: 16 * 1024), !text.isEmpty,
                  let options = choices(input["choices"]) else { return nil }
            let free = input["allowFreeform"] as? Bool ?? true
            guard free || !options.isEmpty else { return nil }
            let question = AgentPromptQuestion(text: text, header: "", options: options, multiSelect: false,
                                              allowsFreeText: free)
            prompt = replacing(prompt, tool: "ask_user", message: "", kind: .questions, questions: [question])
            return .prompt(AgentInteractionRequest(prompt: prompt, toolInput: [:], customResponse: { action in
                guard case .answers(let values, let customText) = action, let answer = values[question.id]?.first else { return nil }
                return encode(["answer": answer,
                               "wasFreeform": customText[question.id] != nil || !options.contains { $0.label == answer }])
            }))
        }
        let message = AgentInteractionProtocol.string(input["message"], limit: 16 * 1024) ?? ""
        guard input["mode"] as? String != "url", let schema = input["requestedSchema"] as? [String: Any],
              let fields = formFields(schema) else {
            return .prompt(AgentInteractionRequest(prompt: replacing(prompt, tool: "elicitation", message: message,
                                                                     kind: .notice), toolInput: [:]))
        }
        prompt = replacing(prompt, tool: "elicitation", message: message, kind: .questions, questions: fields.map(\.question))
        let canCancel = input["supportsQuestionCancellation"] as? Bool == true
        if canCancel { prompt.requestSkip = .cancel }
        return .prompt(AgentInteractionRequest(prompt: prompt, toolInput: [:], customResponse: { action in
            if case .skipRequest = action { return canCancel ? encode(["action": "cancel"]) : nil }
            guard case .answers(let answers, _) = action else { return nil }
            var content: [String: Any] = [:]
            for field in fields {
                guard let values = answers[field.question.id] else { return nil }
                if values.isEmpty {
                    guard field.question.canSkip else { return nil }
                    continue // Optional JSON Schema fields are absent, not empty strings.
                }
                guard let answer = values.first else { return nil }
                switch field.type {
                case "boolean": content[field.key] = answer == "true"
                case "array":
                    guard values.count >= field.minimum, values.count <= field.maximum,
                          Set(values).count == values.count else { return nil }
                    content[field.key] = values
                default:
                    guard answer.unicodeScalars.count >= field.minimum, answer.unicodeScalars.count <= field.maximum else { return nil }
                    content[field.key] = answer
                }
            }
            return encode(["action": "accept", "content": content])
        }))
    }

    private struct Field {
        let key: String
        let type: String
        let question: AgentPromptQuestion
        let minimum: Int
        let maximum: Int
    }

    private static func formFields(_ schema: [String: Any]) -> [Field]? {
        guard schema["type"] as? String == "object", let properties = schema["properties"] as? [String: [String: Any]],
              !properties.isEmpty, properties.count <= 8,
              Set(schema.keys).isSubset(of: ["type", "properties", "required", "additionalProperties", "title", "description", "$schema"]) else { return nil }
        let required: [String]
        if let value = schema["required"] {
            guard let keys = value as? [String], Set(keys).count == keys.count,
                  Set(keys).isSubset(of: Set(properties.keys)) else { return nil }
            required = keys
        } else { required = [] }
        var fields: [Field] = []
        for key in properties.keys.sorted() {
            guard key.utf8.count <= 256, let field = properties[key], let type = field["type"] as? String,
                  ["string", "array", "boolean"].contains(type),
                  Set(field.keys).isSubset(of: ["type", "title", "description", "enum", "items", "minItems", "maxItems", "uniqueItems", "minLength", "maxLength", "default"]) else { return nil }
            let values: [AgentPromptOption]
            if type == "boolean" {
                guard field["enum"] == nil else { return nil }
                values = ["true", "false"].map { AgentPromptOption(label: $0, description: "") }
            } else if type == "array" {
                guard let items = field["items"] as? [String: Any], items["type"] as? String == "string",
                      Set(items.keys).isSubset(of: ["type", "enum"]), let options = choices(items["enum"]), !options.isEmpty else { return nil }
                values = options
            } else {
                guard let options = choices(field["enum"]) else { return nil }
                guard field["enum"] == nil || !options.isEmpty else { return nil }
                values = options
            }
            let title = AgentInteractionProtocol.string(field["title"], limit: 4096) ?? key
            let description = AgentInteractionProtocol.string(field["description"], limit: 4096) ?? ""
            let question = AgentPromptQuestion(text: description.isEmpty ? title : title + "\n" + description,
                header: "", options: values, multiSelect: type == "array", questionKey: key,
                allowsFreeText: type == "string" && field["enum"] == nil, canSkip: !required.contains(key))
            let minimum = field[type == "array" ? "minItems" : "minLength"] as? Int ?? 0
            let maximum = field[type == "array" ? "maxItems" : "maxLength"] as? Int ?? (type == "array" ? 32 : 4096)
            guard minimum >= 0, maximum >= minimum else { return nil }
            fields.append(Field(key: key, type: type, question: question, minimum: minimum, maximum: maximum))
        }
        return fields
    }

    private static func choices(_ value: Any?) -> [AgentPromptOption]? {
        guard let value else { return [] }
        guard let values = value as? [String], values.count <= 32, Set(values).count == values.count,
              values.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 4096 && !$0.contains("\0") }) else { return nil }
        return values.map { AgentPromptOption(label: $0, description: "") }
    }

    private static func replacing(_ prompt: AgentPrompt, tool: String, message: String, kind: AgentPrompt.Kind,
                                  questions: [AgentPromptQuestion] = []) -> AgentPrompt {
        AgentPrompt(id: prompt.id, sessionID: prompt.sessionID, project: prompt.project, toolName: tool,
                    message: message, kind: kind, questions: questions, createdAt: prompt.createdAt,
                    origin: prompt.origin, provider: .copilot, requestID: prompt.requestID)
    }

    private static func encode(_ object: [String: Any]) -> Data? { try? JSONSerialization.data(withJSONObject: object) }
}
