// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

enum CodexInteractionTests {
    static func run(_ suite: TestSuite) {
        let thread = "0192AABB-CCDD-7EFA-9B23-4CAF56259172"
        suite.expect(CodexInteractionProtocol.desktopURL(threadID: thread)?.absoluteString == "codex://threads/" + thread.lowercased(),
            "a local Codex thread opens the canonical conversation URL")
        suite.expect([thread + ":agent:" + thread, thread + "?view=review", thread + "/wake", "new", " " + thread]
            .allSatisfy { CodexInteractionProtocol.desktopURL(threadID: $0) == nil },
            "an alias, query, path or arbitrary route cannot become a Codex conversation jump")
        protocolMessages(suite)
        skippedAndCustomAnswers(suite)
        existingDaemonTransport(suite)
    }

    private static func question(id: String = "framework", other: Bool = true, secret: Bool = false) -> [String: Any] {
        ["id": id, "header": "Choice", "question": "Which framework?", "isOther": other, "isSecret": secret,
         "options": [["label": "SwiftUI", "description": "Native interface"], ["label": "AppKit", "description": "Controls"]]]
    }

    private static func packet(id: Any = 42, questions: [[String: Any]]? = nil) -> [String: Any] {
        ["id": id, "method": "item/tool/requestUserInput", "params": ["threadId": "thread-1", "turnId": "turn-1",
         "itemId": "item-1", "questions": questions ?? [question()], "isBlocking": true, "autoResolutionMs": NSNull()]]
    }

    private static func request(_ value: [String: Any]) -> AgentInteractionRequest? {
        guard case .prompt(let request) = CodexInteractionProtocol.parse(value) else { return nil }
        return request
    }

    private static func object(_ data: Data?) -> [String: Any] {
        guard let data else { return [:] }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    private static func protocolMessages(_ suite: TestSuite) {
        let choice = request(packet())
        let reply = object(choice?.response(.answers(["framework": ["A custom interface"]])))
        let result = reply["result"] as? [String: Any]
        let answers = result?["answers"] as? [String: [String: [String]]]
        suite.expect(choice?.prompt.provider == .codex && choice?.prompt.questions.first?.id == "framework"
            && choice?.prompt.requestID == "number:42" && choice?.prompt.canFocus == false,
            "Codex prompts retain server question and RPC identities without inventing terminal metadata")
        suite.expect(reply["id"] as? Int == 42 && answers?["framework"]?["answers"] == ["A custom interface"],
            "Codex free text replies use the native answers map and unchanged JSON-RPC ID")
        suite.expect(choice?.response(.approve) == nil && choice?.response(.answers(["Which framework?": ["SwiftUI"]])) == nil
            && choice?.response(.answers(["framework": ["SwiftUI", "AppKit"]])) == nil,
            "wrong action, display text instead of question ID, and unsupported multiple selections are rejected")
        let restricted = request(packet(questions: [question(other: false)]))
        suite.expect(restricted?.response(.answers(["framework": ["Other"]])) == nil
            && restricted?.response(.answers(["framework": ["SwiftUI"]])) != nil,
            "closed Codex choices accept only server-provided labels")
        var freeText = question(secret: true)
        freeText["options"] = NSNull()
        let secret = request(packet(id: "42", questions: [freeText]))
        suite.expect(secret?.prompt.requestID == "string:42" && secret?.prompt.questions.first?.isSecret == true
            && secret?.response(.answers(["framework": ["Private answer"]])) != nil,
            "secret free-text questions retain protected presentation and string RPC identity")
        suite.expect(request(packet(questions: [question(), question()])) == nil
            && request(packet(id: true)) == nil && request(packet(id: 1.5)) == nil
            && request(packet(questions: [])) == nil,
            "duplicate question IDs, malformed RPC IDs and empty question sets fail closed")
        var duplicateChoices = question()
        duplicateChoices["options"] = [["label": "Same", "description": ""], ["label": "Same", "description": ""]]
        suite.expect(request(packet(questions: [duplicateChoices])) == nil,
            "duplicate labels cannot produce an ambiguous answer")
        let resolved: [String: Any] = ["method": "serverRequest/resolved", "params": ["threadId": "thread-1", "requestId": 42]]
        if case .resolved(let session, let id) = CodexInteractionProtocol.parse(resolved, sessionID: "runtime-session") {
            suite.expect(session == "runtime-session" && id == "number:42", "resolution uses the runtime session mapping and exact request ID")
        } else { suite.expect(false, "Codex resolved notification must remove the matching prompt") }
        var unknown = packet()
        unknown["method"] = "item/permissions/requestApproval"
        suite.expect(CodexInteractionProtocol.parse(unknown) == nil,
            "unsupported server requests never receive a fabricated answer")
        let command: [String: Any] = ["id": "command-1", "method": "item/commandExecution/requestApproval",
            "params": ["threadId": "thread-1", "command": "git status", "cwd": "/projects/demo",
                       "availableDecisions": ["accept", "decline", "acceptForSession"]]]
        let execution = request(command)
        suite.expect(execution?.prompt.message.contains("git status") == true
            && (object(execution?.response(.approve))["result"] as? [String: String])?["decision"] == "accept"
            && (object(execution?.response(.deny))["result"] as? [String: String])?["decision"] == "decline",
            "native command approvals display the command and accept or decline only that request")
        var restrictedCommand = command
        restrictedCommand["params"] = ["threadId": "thread-1", "command": "git status", "availableDecisions": ["acceptForSession", "cancel"]]
        suite.expect(request(restrictedCommand) == nil,
            "unsupported approval choices never become a broader session grant")
        var networkCommand = command
        networkCommand["params"] = ["threadId": "thread-1", "networkApprovalContext": ["host": "example.test", "protocol": "https"]]
        suite.expect(request(networkCommand)?.prompt.message.contains("example.test") == true,
            "managed network approvals display the actual destination even without a command")
        networkCommand["params"] = ["threadId": "thread-1", "networkApprovalContext": [String: Any]()]
        suite.expect(request(networkCommand) == nil, "a commandless approval without a destination cannot be approved blindly")
        let permissions: [String: Any] = ["id": 55, "method": "item/permissions/requestApproval",
            "params": ["threadId": "thread-1", "cwd": "/projects/demo",
                       "permissions": ["network": ["enabled": true], "fileSystem": NSNull()]]]
        let access = request(permissions)
        let granted = object(access?.response(.approve))["result"] as? [String: Any]
        let denied = object(access?.response(.deny))["result"] as? [String: Any]
        suite.expect(granted?["scope"] as? String == "turn"
            && (granted?["permissions"] as? [String: Any])?.count == 1
            && ((granted?["permissions"] as? [String: Any])?["network"] as? [String: Bool])?["enabled"] == true
            && (denied?["permissions"] as? [String: Any])?.isEmpty == true,
            "native permission approval grants only the requested access for this turn; denial grants nothing")
    }

    private static func skippedAndCustomAnswers(_ suite: TestSuite) {
        let questions = [question(id: "selected", other: false), question(id: "skipped", other: false),
                         question(id: "custom", other: true)]
        let mixed = request(packet(id: "mixed-42", questions: questions))
        suite.expect(mixed?.prompt.questions.allSatisfy(\.canSkip) == true,
            "Codex supports an explicit skipped question even when its available choices are closed")
        let values = ["selected": ["AppKit"], "skipped": [], "custom": ["SwiftUI"]]
        let wire = object(mixed?.response(.answers(values, customText: ["custom": "SwiftUI"])))
        let expected: [String: Any] = ["id": "mixed-42", "result": ["answers": [
            "selected": ["answers": ["AppKit"]], "skipped": ["answers": [String]()],
            "custom": ["answers": ["SwiftUI"]]
        ]]]
        suite.expect(NSDictionary(dictionary: wire).isEqual(to: expected),
            "mixed Codex pages preserve native IDs, represent skip with an empty array, and send Other text unchanged even when equal to a label")
        let skipped = object(mixed?.response(.answers(["selected": [], "skipped": [], "custom": []])))
        let skippedMap = (skipped["result"] as? [String: Any])?["answers"] as? [String: [String: [String]]]
        suite.expect(skippedMap?.count == 3 && skippedMap?.values.allSatisfy { $0["answers"] == [] } == true,
            "skipping every Codex page still includes every question ID instead of fabricating text or sending an automatic empty-map resolution")
        suite.expect(mixed?.response(.answers(["selected": ["AppKit"], "custom": ["SwiftUI"]])) == nil
            && mixed?.response(.skipRequest) == nil,
            "missing pages remain incomplete and whole-request rejection is not confused with per-question Codex skip")
        let closed = request(packet(questions: [question(other: false)]))
        suite.expect(closed?.response(.answers(["framework": ["SwiftUI"]], customText: ["framework": "SwiftUI"])) == nil,
            "explicit Other provenance cannot bypass a Codex question that does not allow custom answers")
        suite.expect(mixed?.response(.answers(values, customText: ["unknown": "SwiftUI"])) == nil,
            "custom-answer provenance must address a real Codex question")
        var freeform = question(id: "secret", other: false, secret: true)
        freeform["options"] = NSNull()
        let secret = request(packet(questions: [freeform]))
        let raw = "  user_note: keep my spaces 🧩  "
        let secretWire = object(secret?.response(.answers(["secret": [raw]], customText: ["secret": raw])))
        let secretAnswers = (secretWire["result"] as? [String: Any])?["answers"] as? [String: [String: [String]]]
        suite.expect(secret?.prompt.questions.first?.allowsFreeText == true && secretAnswers?["secret"]?["answers"] == [raw],
            "freeform-only Codex questions retain exact secret text without adding native-TUI presentation markers")
        suite.expect(secret?.response(.answers(["secret": [" "]], customText: ["secret": " "])) == nil,
            "blank custom text is not silently converted into an explicit skipped Codex question")
    }

    private static func existingDaemonTransport(_ suite: TestSuite) {
        // Darwin's sockaddr_un path is short; the per-user temporary directory
        // plus a UUID can exceed it before a filename is appended.
        let directory = URL(fileURLWithPath: "/tmp").appendingPathComponent("vorssaint-codex-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        let socketURL = directory.appendingPathComponent("app-server-control.sock")
        let log = directory.appendingPathComponent("requests")
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/CodexInteractionWebSocket.py")
        let server = Process()
        server.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        server.arguments = [fixture.path, directory.path]
        var updates: [AgentSessionUpdate] = []
        let client = CodexInteractionClient(socketURL: socketURL) { updates.append($0) }
        client.start()
        spin(until: { !updates.isEmpty }, timeout: 0.15)
        suite.expect(updates.isEmpty && !FileManager.default.fileExists(atPath: socketURL.path),
            "an absent daemon is never started by the monitor")
        client.stop()
        spin(until: { false }, timeout: 0.03)
        do {
            try FileManager.default.createSymbolicLink(atPath: socketURL.path, withDestinationPath: "daemon.sock")
            try server.run()
        } catch {
            suite.expect(false, "local WebSocket fixture could not start: \(error)")
            return
        }
        defer { if server.isRunning { server.terminate(); server.waitUntilExit() } }
        spin(until: { FileManager.default.fileExists(atPath: directory.appendingPathComponent("listening").path) || !server.isRunning }, timeout: 3)
        suite.expect(CodexInteractionClient.isOwnedSocket(socketURL), "the local control symlink resolves to the owned Unix socket")
        suite.expect(!CodexInteractionClient.isOwnedSocket(directory.appendingPathComponent("listening")),
            "an owned regular file cannot stand in for a local control socket")
        client.start()
        spin(until: { updates.contains { $0.sessionID == "thread-2" } }, timeout: 4)
        suite.expect(updates.contains { $0.sessionID == "thread-1" && $0.state == .idle && $0.aliases == ["runtime-session"] }
                     && updates.contains { $0.sessionID == "thread-2" && $0.state == .waiting },
                     "metadata reads distinguish an idle chat and a child waiting for native input")
        suite.expect(Set(updates.map(\.sessionID)) == ["thread-1", "thread-2"],
                     "Guardian reviews produce no card or alert from either native source marker")
        let messages = ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n").compactMap {
            (try? JSONSerialization.jsonObject(with: Data($0.utf8))) as? [String: Any]
        }
        suite.expect(messages.compactMap { $0["method"] as? String } ==
            ["initialize", "initialized", "thread/loaded/list"] + Array(repeating: "thread/read", count: 4),
            "the monitor only reads loaded thread metadata without subscribing or claiming requests")
        func check(_ thread: String, _ expected: CodexTerminalEndpoint) {
            var replies: [CodexTerminalEndpoint] = []
            client.terminalEndpoint(for: thread) { result in
                suite.expect(Thread.isMainThread, "terminal lookup completes on the main queue")
                replies.append(result)
            }
            spin(until: { !replies.isEmpty }, timeout: 3)
            suite.expect(replies == [expected], "terminal lookup for \(thread) completes with \(expected)")
        }
        check("thread-1", .port(54444)) // Same tab as its child agents.
        check("thread-1", .port(54444)) // Another TUI on another port.
        check("thread-1", .unavailable) // Two user chats still registered with the same TUI.
        check("thread-1", .unavailable) // Malformed HTTP origin.
        check("thread-1", .unavailable) // An IPv6 listener can share the IPv4 port number.
        check("another-chat", .absent)
        check("gone", .absent)
        check("slow", .unavailable)
        var disconnected: [CodexTerminalEndpoint] = []
        client.terminalEndpoint(for: "disconnect") { disconnected.append($0) }
        spin(until: { FileManager.default.fileExists(atPath: directory.appendingPathComponent("disconnect-pending").path) },
             timeout: 1)
        client.stop()
        spin(until: { !disconnected.isEmpty && updates.contains { $0.state == .unverified } }, timeout: 2)
        suite.expect(disconnected == [.unavailable], "an in-flight lookup completes on disconnect")
        check("thread-1", .absent)
    }

    private static func spin(until condition: () -> Bool, timeout: TimeInterval) {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.005)) }
    }

}
