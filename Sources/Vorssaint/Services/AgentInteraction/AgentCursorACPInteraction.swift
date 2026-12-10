// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Optional Cursor ACP client requests. Normal Cursor hooks have a separate
/// response schema and must never receive these JSON-RPC result objects.
enum AgentCursorACPInteraction {
    static func parse(_ input: [String: Any], origin: AgentPromptOrigin, now: Date) -> AgentInteractionEvent? {
        guard let event = input["hook_event_name"] as? String,
              let session = text(input["conversation_id"], 256), !session.isEmpty,
              let requestID = text(input["request_id"], 256), !requestID.isEmpty else { return nil }
        if event == "acp.resolved" { return .resolved(sessionID: session, requestID: requestID) }
        guard let params = input["params"] as? [String: Any] else { return nil }
        let kind: AgentPrompt.Kind
        let tool: String
        let message: String
        var questions: [AgentPromptQuestion] = []
        var optionsByQuestion: [String: [String: String]] = [:]
        var allow: String?
        var reject: String?
        switch event {
        case "acp.session/request_permission":
            guard let options = params["options"] as? [[String: Any]], options.count <= 32,
                  let call = params["toolCall"] as? [String: Any] else { return nil }
            for option in options {
                guard let id = text(option["optionId"], 256) else { return nil }
                if option["kind"] as? String == "allow_once" { allow = id }
                if option["kind"] as? String == "reject_once" { reject = id }
            }
            // If Cursor advertises only a persistent option, its native
            // terminal chooser presents that distinct decision explicitly.
            guard allow != nil, reject != nil else { return nil }
            tool = text(call["title"], 256) ?? "Cursor"
            guard let data = try? JSONSerialization.data(withJSONObject: call, options: [.prettyPrinted, .sortedKeys]),
                  let detail = String(data: data, encoding: .utf8) else { return nil }
            message = detail
            kind = .permission
        case "acp.cursor/create_plan":
            guard let plan = text(params["plan"], 96 * 1024), !plan.isEmpty else { return nil }
            tool = text(params["name"], 256) ?? "Plan"
            message = [text(params["overview"], 4096) ?? "", plan].filter { !$0.isEmpty }.joined(separator: "\n\n")
            kind = .permission
        case "acp.cursor/ask_question":
            guard let values = params["questions"] as? [[String: Any]], !values.isEmpty, values.count <= 16 else { return nil }
            for value in values {
                guard let id = text(value["id"], 256), !id.isEmpty,
                      let prompt = text(value["prompt"], 4096), !prompt.isEmpty,
                      let options = value["options"] as? [[String: Any]], !options.isEmpty, options.count <= 32 else { return nil }
                var map: [String: String] = [:]
                var choices: [AgentPromptOption] = []
                for option in options {
                    guard let optionID = text(option["id"], 256), !optionID.isEmpty,
                          let label = text(option["label"], 1024), !label.isEmpty, map[label] == nil else { return nil }
                    map[label] = optionID
                    choices.append(AgentPromptOption(label: label, description: ""))
                }
                guard Set(map.values).count == map.count, optionsByQuestion[id] == nil else { return nil }
                optionsByQuestion[id] = map
                questions.append(AgentPromptQuestion(text: prompt, header: "", options: choices,
                    multiSelect: value["allowMultiple"] as? Bool ?? false, questionKey: id, allowsFreeText: false))
            }
            tool = "Question"
            message = text(params["title"], 4096) ?? ""
            kind = .questions
        default: return .ignored
        }
        let cwd = text(input["cwd"], 4096) ?? ""
        var prompt = AgentPrompt(id: UUID(), sessionID: session,
            project: cwd.isEmpty ? "Cursor" : URL(fileURLWithPath: cwd).lastPathComponent,
            toolName: tool, message: message, kind: kind, questions: questions, createdAt: now,
            origin: origin, provider: .cursor, requestID: requestID)
        if event == "acp.cursor/ask_question" { prompt.requestSkip = .skip }
        return .prompt(AgentInteractionRequest(prompt: prompt, toolInput: [:], customResponse: { response in
            var outcome: [String: Any]
            switch response {
            case .desktopAnswer: return nil
            case .skipRequest:
                guard event == "acp.cursor/ask_question" else { return nil }
                outcome = ["outcome": "skipped"]
            case .approve, .deny:
                let approving: Bool
                if case .approve = response { approving = true } else { approving = false }
                if event == "acp.cursor/create_plan" {
                    outcome = ["outcome": approving ? "accepted" : "rejected"]
                } else {
                    guard let optionID = approving ? allow : reject else { return nil }
                    outcome = ["outcome": "selected", "optionId": optionID]
                }
            case .answers(let answers, let customText):
                guard customText.isEmpty else { return nil }
                var selected: [[String: Any]] = []
                for question in questions {
                    guard let values = answers[question.id], let map = optionsByQuestion[question.id] else { return nil }
                    let ids = values.compactMap { map[$0] }
                    guard ids.count == values.count else { return nil }
                    selected.append(["questionId": question.id, "selectedOptionIds": ids])
                }
                outcome = ["outcome": "answered", "answers": selected]
            }
            return try? JSONSerialization.data(withJSONObject: ["outcome": outcome])
        }))
    }

    private static func text(_ value: Any?, _ limit: Int) -> String? {
        guard let value = value as? String, value.utf8.count <= limit, !value.contains("\0") else { return nil }
        return value
    }
}
