// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum AgentCursorACPInteractionTests {
    static func run(_ suite: TestSuite) {
        func request(_ method: String, _ params: [String: Any]) -> AgentInteractionRequest? {
            let event = AgentCursorACPInteraction.parse(["hook_event_name": "acp." + method,
                "conversation_id": "cursor-session", "request_id": "rpc-123", "cwd": "/project/fixture", "params": params],
                origin: AgentPromptOrigin(terminal: "Apple_Terminal", tty: "/dev/ttys004", terminalSession: ""), now: Date())
            guard case .prompt(let value) = event else { return nil }
            return value
        }
        func outcome(_ data: Data?) -> [String: Any] {
            guard let data, let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [:] }
            return object["outcome"] as? [String: Any] ?? [:]
        }
        let permission = request("session/request_permission", ["toolCall": ["title": "Read", "rawInput": ["path": "file"]],
            "options": [["optionId": "arbitrary-allow", "kind": "allow_once"], ["optionId": "arbitrary-reject", "kind": "reject_once"],
                        ["optionId": "permanent", "kind": "allow_always"]]])
        suite.expect(permission?.prompt.provider == .cursor && permission?.prompt.requestID == "rpc-123"
            && permission?.prompt.canFocus == true && permission?.prompt.message.contains("file") == true,
            "Cursor ACP permissions preserve scope, arguments and terminal origin")
        suite.expect(outcome(permission?.response(.approve))["optionId"] as? String == "arbitrary-allow"
            && outcome(permission?.response(.deny))["optionId"] as? String == "arbitrary-reject",
            "Cursor ACP permission replies use supplied once-only option IDs, never guessed identifiers")
        let persistentOnly = request("session/request_permission", ["toolCall": ["title": "Read"],
            "options": [["optionId": "always", "kind": "allow_always"]]])
        suite.expect(persistentOnly == nil, "Cursor ACP persistent-only choices require explicit native terminal selection")
        let questions = request("cursor/ask_question", ["title": "Choose", "questions": [
            ["id": "framework", "prompt": "Which?", "options": [["id": "swift", "label": "SwiftUI"], ["id": "appkit", "label": "AppKit"]]],
            ["id": "checks", "prompt": "Which?", "allowMultiple": true, "options": [["id": "unit-id", "label": "Unit"], ["id": "ui-id", "label": "UI"]]],
        ]])
        let answered = outcome(questions?.response(.answers(["framework": ["SwiftUI"], "checks": ["Unit", "UI"]])))
        let answers = answered["answers"] as? [[String: Any]]
        suite.expect(answered["outcome"] as? String == "answered" && answers?.count == 2
            && answers?[0]["questionId"] as? String == "framework"
            && answers?[0]["selectedOptionIds"] as? [String] == ["swift"]
            && answers?[1]["selectedOptionIds"] as? [String] == ["unit-id", "ui-id"],
            "Cursor ACP QCM preserves each stable question ID and selected option IDs")
        suite.expect(questions?.prompt.questions.allSatisfy { !$0.allowsFreeText } == true
            && questions?.response(.answers(["framework": ["Free text"], "checks": ["Unit"]])) == nil,
            "Cursor ACP does not invent a free-text answer channel")
        suite.expect(questions?.prompt.requestSkip == .skip
            && questions?.prompt.questions.allSatisfy { !$0.canSkip } == true
            && outcome(questions?.response(.skipRequest))["outcome"] as? String == "skipped"
            && questions?.response(.answers(["framework": [], "checks": ["Unit"]])) == nil,
            "Cursor ACP can skip the complete questionnaire but cannot invent per-question omission")
        suite.expect(questions?.response(.answers(["framework": ["SwiftUI"], "checks": ["Unit"]],
            customText: ["framework": "SwiftUI"])) == nil && permission?.response(.skipRequest) == nil,
            "typed choice-label collisions and question skips cannot become Cursor permission or selection replies")
        let plan = request("cursor/create_plan", ["name": "Refactor", "overview": "Summary", "plan": "1. Review\n2. Implement"])
        suite.expect(plan?.prompt.message.contains("1. Review\n2. Implement") == true
            && outcome(plan?.response(.approve))["outcome"] as? String == "accepted"
            && outcome(plan?.response(.deny))["outcome"] as? String == "rejected",
            "Cursor ACP plan decisions show the complete plan and return explicit accepted/rejected outcomes")
    }
}
