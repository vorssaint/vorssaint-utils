// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

enum AgentOpenCodeInteractionTests {
    static func run(_ suite: TestSuite) {
        let origin = AgentPromptOrigin(terminal: "Apple_Terminal", tty: "/dev/ttys003", terminalSession: "")
        func parse(_ type: String, _ properties: [String: Any], version: Int = 1, updatedBridge: Bool = true) -> AgentInteractionEvent? {
            var input: [String: Any] = ["type": type, "properties": properties, "apiVersion": version,
                                       "cwd": "/projects/demo"]
            if updatedBridge {
                input["supportsQuestionCancellation"] = true
                input["supportsOptionalSingleQuestion"] = true
            }
            return AgentOpenCodeInteraction.parse(input, origin: origin, now: Date())
        }
        func request(_ event: AgentInteractionEvent?) -> AgentInteractionRequest? {
            if case .prompt(let value) = event { return value }; return nil
        }
        func object(_ data: Data?) -> [String: Any] {
            guard let data else { return [:] }
            return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        }
        let permission = request(parse("permission.asked", ["sessionID": "s1", "id": "p1", "permission": "bash",
            "patterns": ["git status"], "metadata": ["command": "git status"]]))
        suite.expect(permission?.prompt.provider == .opencode && permission?.prompt.requestID == "p1"
            && permission?.prompt.canFocus == true && permission?.prompt.message.contains("git status") == true,
            "OpenCode permission retains provider, request, arguments and exact terminal")
        suite.expect(object(permission?.response(.approve))["reply"] as? String == "once"
            && object(permission?.response(.deny))["reply"] as? String == "reject",
            "OpenCode explicit permission actions never create persistent approvals")
        let questions: [[String: Any]] = [
            ["question": "Repeated", "options": [["label": "A"], ["label": "B"]], "custom": false],
            ["question": "Repeated", "options": [["label": "A"], ["label": "B"]], "multiple": true],
            ["question": "Details", "options": []],
        ]
        let question = request(parse("question.asked", ["sessionID": "s1", "id": "q1", "questions": questions]))
        let response = question?.response(.answers(["0": ["A"], "1": ["B", "Autre"], "2": ["Texte 🧩"]]))
        suite.expect(object(response)["answers"] as? [[String]] == [["A"], ["B", "Autre"], ["Texte 🧩"]],
            "OpenCode duplicate question text preserves independent ordered selections and free text")
        suite.expect(question?.response(.answers(["0": ["Autre"], "1": ["B"], "2": ["OK"]])) == nil
            && question?.response(.approve) == nil,
            "OpenCode questions enforce custom=false and cannot be answered by approval")
        suite.expect(question?.prompt.questions.allSatisfy(\.canSkip) == true
            && object(question?.response(.answers(["0": [], "1": ["B"], "2": []])))["answers"] as? [[String]] == [[], ["B"], []]
            && question?.prompt.requestSkip == .cancel && object(question?.response(.skipRequest))["action"] as? String == "cancel",
            "OpenCode V1 distinguishes unanswered individual questions from cancelling the entire request")
        let oldQuestion = request(parse("question.asked", ["sessionID": "s1", "id": "old-q", "questions": questions], updatedBridge: false))
        suite.expect(oldQuestion?.prompt.requestSkip == nil && oldQuestion?.response(.skipRequest) == nil
            && oldQuestion?.prompt.questions[0].canSkip == false && oldQuestion?.prompt.questions[1].canSkip == true
            && oldQuestion?.response(.answers(["0": [], "1": ["B"], "2": ["Note"]])) == nil
            && object(oldQuestion?.response(.answers(["0": ["A"], "1": [], "2": ["Note"]])))["answers"] as? [[String]] == [["A"], [], ["Note"]],
            "loaded older OpenCode V1 bridges retain supported multi-select skip without offering unsupported cancellation or single-answer skip")
        if case .resolved(let session, let id) = parse("question.replied", ["sessionID": "s1", "requestID": "q1"]) {
            suite.expect(session == "s1" && id == "q1", "terminal answer resolves only its matching OpenCode request")
        } else { suite.expect(false, "OpenCode reply lifecycle event was lost") }
        let fields: [[String: Any]] = [
            ["type": "string", "key": "mode", "title": "Mode", "required": true, "options": [["label": "Fast", "value": "fast_id"]]],
            ["type": "multiselect", "key": "tests", "options": [["label": "Unit", "value": "unit_id"]], "custom": true],
            ["type": "string", "key": "note", "title": "Note"],
        ]
        let form = request(parse("form.created", ["sessionID": "s2", "id": "f1", "title": "Setup", "fields": fields], version: 2))
        let formResponse = object(form?.response(.answers(["mode": ["Fast"], "tests": ["Unit", "Custom"], "note": ["Bonjour"]])))
        let answer = formResponse["answer"] as? [String: Any]
        suite.expect(answer?["mode"] as? String == "fast_id" && answer?["tests"] as? [String] == ["unit_id", "Custom"]
            && answer?["note"] as? String == "Bonjour", "OpenCode V2 forms map labels to exact typed field values")
        let partial = object(form?.response(.answers(["mode": ["Fast"], "tests": [], "note": []])))
        suite.expect((partial["answer"] as? [String: String]) == ["mode": "fast_id"]
            && form?.response(.answers(["mode": [], "tests": [], "note": []])) == nil
            && form?.prompt.requestSkip == .cancel && object(form?.response(.skipRequest))["action"] as? String == "cancel",
            "OpenCode V2 skips by omitting optional fields and preserves required fields and whole-form cancellation")
        let oldForm = request(parse("form.created", ["sessionID": "s2", "id": "old-f", "fields": fields], version: 2, updatedBridge: false))
        suite.expect(oldForm?.prompt.requestSkip == nil && oldForm?.response(.skipRequest) == nil
            && (object(oldForm?.response(.answers(["mode": ["Fast"], "tests": [], "note": []])))["answer"] as? [String: String]) == ["mode": "fast_id"],
            "loaded older OpenCode V2 bridges preserve optional-field omission while withholding unsupported cancellation")
        let collision = object(form?.response(.answers(["mode": ["Fast"], "tests": ["Unit"], "note": []],
            customText: ["tests": "Unit"])))
        suite.expect((collision["answer"] as? [String: Any])?["tests"] as? [String] == ["Unit"],
            "OpenCode custom text matching an option label remains literal instead of becoming its stored value")
        let unicode = request(parse("form.created", ["sessionID": "s2", "id": "unicode", "fields": [
            ["type": "string", "key": "text", "maxLength": 1]]], version: 2))
        suite.expect(unicode?.response(.answers(["text": ["😀"]])) == nil,
            "OpenCode length validation matches its native UTF-16 string measurement")
        let unsupported = request(parse("form.created", ["sessionID": "s2", "id": "f2", "fields": [
            ["type": "external", "key": "auth", "url": "https://example.test"]]], version: 2))
        suite.expect(unsupported?.prompt.kind == .notice && unsupported?.response(.approve) == nil,
            "OpenCode external forms remain in terminal without a fabricated approval")
        for constraint in ["pattern": "^[a-z]+$", "format": "email"] {
            let validated = request(parse("form.created", ["sessionID": "s2", "id": "f3", "fields": [
                ["type": "string", "key": "value", constraint.key: constraint.value]]], version: 2))
            suite.expect(validated?.prompt.kind == .notice && validated?.response(.answers(["value": ["unvalidated"]])) == nil,
                "OpenCode forms requiring \(constraint.key) validation stay in the native terminal")
        }
        installation(suite)
    }

    private static func installation(_ suite: TestSuite) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("vorssaint-opencode-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            let helper = root.appendingPathComponent("helper")
            let plugin = root.appendingPathComponent("source.mjs")
            try Data("#!/bin/sh\nexit 0\n".utf8).write(to: helper)
            _ = chmod(helper.path, 0o700)
            try Data("export const fixture = true;\n".utf8).write(to: plugin)
            let installer = AgentOpenCodeInstaller(home: root, helper: helper, plugin: plugin)
            try installer.install()
            suite.expect(installer.isInstalled, "OpenCode plugin installs both V1 and V2 entries without changing settings")
            let neighbor = installer.legacyPlugin.deletingLastPathComponent().appendingPathComponent("existing.js")
            try Data("user plugin".utf8).write(to: neighbor)
            try installer.install()
            try installer.uninstall()
            suite.expect(!installer.isInstalled && (try? String(contentsOf: neighbor)) == "user plugin",
                "OpenCode installation is idempotent and removal preserves unrelated plugins")
            try Data("user collision".utf8).write(to: installer.legacyPlugin)
            do { try installer.install(); suite.expect(false, "OpenCode installer overwrote an unrelated file") }
            catch { suite.expect((try? String(contentsOf: installer.legacyPlugin)) == "user collision", "OpenCode refuses filename collisions") }
            try FileManager.default.removeItem(at: installer.legacyPlugin)
            try FileManager.default.createSymbolicLink(at: installer.legacyPlugin, withDestinationURL: neighbor)
            do { try installer.install(); suite.expect(false, "OpenCode installer followed a symbolic link") }
            catch { suite.expect((try? String(contentsOf: neighbor)) == "user plugin", "OpenCode refuses symlink targets") }
        } catch { suite.expect(false, "OpenCode installer fixture failed: \(error)") }
    }
}
