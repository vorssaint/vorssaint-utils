// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum AgentProviderInteractionTests {
    static func run(_ suite: TestSuite) {
        cursor(suite)
        copilot(suite)
        installers(suite)
    }

    private static let origin = AgentPromptOrigin(terminal: "Apple_Terminal", tty: "/dev/ttys003", terminalSession: "")
    private static func object(_ data: Data?) -> [String: Any] {
        guard let data else { return [:] }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }
    private static func request(_ event: AgentInteractionEvent?) -> AgentInteractionRequest? {
        guard case .prompt(let value) = event else { return nil }
        return value
    }

    private static func cursor(_ suite: TestSuite) {
        let input: [String: Any] = ["hook_event_name": "preToolUse", "conversation_id": "cursor-session",
            "tool_use_id": "cursor-tool", "cwd": "/projects/demo", "tool_name": "Shell", "tool_input": ["command": "pwd"]]
        let value = request(AgentCursorInteraction.parse(input, origin: origin, now: Date()))
        suite.expect(value?.prompt.provider == .cursor && value?.prompt.requestID == "cursor-tool"
            && value?.prompt.canFocus == true && value?.prompt.message.contains("pwd") == true,
                     "Cursor permissions retain exact arguments and terminal context")
        suite.expect(object(value?.response(.approve))["permission"] as? String == "allow"
            && object(value?.response(.deny))["permission"] as? String == "deny"
            && value?.response(.answers(["question": ["yes"]])) == nil,
                     "Cursor emits its own native permission contract only for explicit permission actions")
        let resolved = AgentCursorInteraction.parse(["hook_event_name": "postToolUse", "conversation_id": "cursor-session",
            "tool_use_id": "cursor-tool"], origin: origin, now: Date())
        if case .resolved(let session, let id) = resolved {
            suite.expect(session == "cursor-session" && id == "cursor-tool", "Cursor completion resolves only its exact tool request")
        } else { suite.expect(false, "Cursor completion resolves only its exact tool request") }
    }

    private static func copilot(_ suite: TestSuite) {
        func parse(_ event: String, _ data: [String: Any]) -> AgentInteractionRequest? {
            var input = data
            input["session_id"] = "copilot-session"
            input["requestId"] = "request-1"
            input["hook_event_name"] = event
            input["cwd"] = "/projects/demo"
            return request(AgentCopilotInteraction.parse(input, origin: origin, now: Date()))
        }
        let permission = parse("permission.requested", ["permissionRequest": ["kind": "shell", "fullCommandText": "npm test"]])
        suite.expect(permission?.prompt.provider == .copilot && permission?.prompt.message.contains("npm test") == true
            && object(permission?.response(.approve))["kind"] as? String == "approve-once"
            && object(permission?.response(.deny))["kind"] as? String == "reject",
                     "Copilot uses one-request SDK approvals and explicit rejections")
        let question = parse("user_input.requested", ["question": "Pick a language", "choices": ["Swift", "Rust"], "allowFreeform": false])
        suite.expect(question?.prompt.questions.first?.allowsFreeText == false
            && object(question?.response(.answers(["Pick a language": ["Swift"]])))["wasFreeform"] as? Bool == false
            && question?.response(.answers(["Pick a language": ["Python"]])) == nil,
                     "Copilot choice-only requests cannot receive an invented free-text answer")
        suite.expect(question?.prompt.requestSkip == nil && question?.prompt.questions.first?.canSkip == false
            && question?.response(.skipRequest) == nil && question?.response(.answers(["Pick a language": []])) == nil,
                     "Copilot user_input has no fabricated skip or blank-answer contract")
        let customChoice = parse("user_input.requested", ["question": "Pick", "choices": ["Swift"], "allowFreeform": true])
        suite.expect(object(customChoice?.response(.answers(["Pick": ["Swift"]], customText: ["Pick": "Swift"])))["wasFreeform"] as? Bool == true
            && object(customChoice?.response(.answers(["Pick": ["Swift"]])))["wasFreeform"] as? Bool == false,
                     "Copilot preserves typed-answer provenance even when its text equals an option")
        let free = parse("user_input.requested", ["question": "Describe it"])
        suite.expect(object(free?.response(.answers(["Describe it": ["Custom answer"]])))["answer"] as? String == "Custom answer"
            && object(free?.response(.answers(["Describe it": ["Custom answer"]])))["wasFreeform"] as? Bool == true,
                     "Copilot free-text questions preserve the user's answer")
        suite.expect(parse("user_input.requested", ["question": "Pick", "choices": ["Duplicate", "Duplicate"]]) == nil,
                     "ambiguous duplicate Copilot options are not displayed")
        let form = parse("elicitation.requested", ["supportsQuestionCancellation": true, "message": "Settings", "requestedSchema": ["type": "object", "required": ["language"], "properties": [
            "language": ["type": "string", "enum": ["Swift", "Rust"]],
            "tests": ["type": "array", "items": ["type": "string", "enum": ["Unit", "UI"]]],
            "notes": ["type": "string", "minLength": 2]
        ]] as [String: Any]])
        let response = object(form?.response(.answers(["language": ["Swift"], "tests": ["Unit", "UI"], "notes": ["Details"]])))
        suite.expect(response["action"] as? String == "accept"
            && (response["content"] as? [String: Any])?["tests"] as? [String] == ["Unit", "UI"],
                     "Copilot elicitation preserves independent field keys and multiple selections")
        suite.expect(form?.response(.answers(["language": ["Swift"], "tests": ["Unit"], "notes": ["x"]])) == nil,
                     "elicitation text constraints remain enforced before sending")
        let omitted = object(form?.response(.answers(["language": ["Swift"], "tests": [], "notes": []])))
        suite.expect(form?.prompt.requestSkip == .cancel
            && form?.prompt.questions.first(where: { $0.id == "language" })?.canSkip == false
            && form?.prompt.questions.first(where: { $0.id == "notes" })?.canSkip == true
            && (omitted["content"] as? [String: String]) == ["language": "Swift"]
            && form?.response(.answers(["language": [], "tests": [], "notes": []])) == nil
            && object(form?.response(.skipRequest))["action"] as? String == "cancel",
                     "Copilot elicitations omit only optional fields and cancel the whole native request explicitly")
        let oldForm = parse("elicitation.requested", ["requestedSchema": ["type": "object", "properties": ["note": ["type": "string"]]]])
        suite.expect(oldForm?.prompt.requestSkip == nil && oldForm?.response(.skipRequest) == nil
            && (object(oldForm?.response(.answers(["note": []])))["content"] as? [String: String]) == [:],
                     "loaded older Copilot extensions retain optional-field omission without offering unsupported cancellation")
        let unsupported = parse("elicitation.requested", ["message": "Open authentication", "mode": "url", "url": "https://example.com"])
        suite.expect(unsupported?.prompt.kind == .notice && unsupported?.prompt.canFocus == true && unsupported?.response(.approve) == nil,
                     "unsupported Copilot dialogs offer terminal focus without fabricated answer controls")
        let restricted = parse("elicitation.requested", ["requestedSchema": ["type": "object", "properties": [
            "email": ["type": "string", "format": "email"]]]])
        suite.expect(restricted?.prompt.kind == .notice,
                     "unsupported schema validation is left to Copilot's native prompt")
    }

    private static func installers(_ suite: TestSuite) {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("vorssaint-provider-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            defer { try? FileManager.default.removeItem(at: home) }
            let helper = home.appendingPathComponent("fixture-helper")
            try Data("#!/bin/sh\nexit 0\n".utf8).write(to: helper)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: helper.path)
            let cursor = AgentCursorInstaller(home: home, helper: helper)
            try FileManager.default.createDirectory(at: cursor.settings.deletingLastPathComponent(), withIntermediateDirectories: true)
            let original: [String: Any] = ["version": 1, "other": true, "hooks": ["preToolUse": [["command": "someone-else"]]]]
            try JSONSerialization.data(withJSONObject: original).write(to: cursor.settings)
            try cursor.install()
            try cursor.install()
            let installed = object(try Data(contentsOf: cursor.settings))
            let entries = (installed["hooks"] as? [String: Any])?["preToolUse"] as? [[String: Any]]
            suite.expect(cursor.isInstalled && entries?.count == 2 && installed["other"] as? Bool == true,
                         "Cursor installation is idempotent and preserves existing hooks and settings")
            try cursor.uninstall()
            let removed = object(try Data(contentsOf: cursor.settings))
            suite.expect(!cursor.isInstalled && NSDictionary(dictionary: removed).isEqual(to: original),
                         "Cursor uninstall removes only the current Vorssaint variant")
            let source = home.appendingPathComponent("fixture-extension.mjs")
            try Data("// Extension fixture\n".utf8).write(to: source)
            let copilot = AgentCopilotInstaller(home: home, helper: helper, extensionSource: source)
            try copilot.install()
            try copilot.install()
            let other = copilot.directory.appendingPathComponent("user-note.txt")
            try Data("keep me".utf8).write(to: other)
            suite.expect(copilot.isInstalled, "Copilot's personal extension is installed independently of shared settings")
            try copilot.uninstall()
            suite.expect(!copilot.isInstalled && FileManager.default.fileExists(atPath: other.path),
                         "Copilot uninstall preserves unrelated files")
            try FileManager.default.removeItem(at: cursor.settings)
            try FileManager.default.createSymbolicLink(at: cursor.settings, withDestinationURL: other)
            var rejected = false
            do { try cursor.install() } catch { rejected = true }
            suite.expect(rejected && (try? String(contentsOf: other, encoding: .utf8)) == "keep me",
                         "Cursor installation refuses symbolic-link redirection without modifying the target")
        } catch { suite.expect(false, "provider installer fixtures: \(error.localizedDescription)") }
    }
}
