// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

enum AgentInteractionTests {
    static func run(_ suite: TestSuite) {
        protocolDecisions(suite)
        configuration(suite)
        transport(suite)
    }

    private static func packet(_ event: String, input: [String: Any] = [:], tool: String = "Bash",
                               extra: [String: Any] = [:]) -> Data {
        var body: [String: Any] = ["hook_event_name": event, "session_id": "session-1", "cwd": "/projects/demo",
                                   "tool_name": tool, "tool_input": input]
        body.merge(extra) { _, value in value }
        return try! JSONSerialization.data(withJSONObject: ["version": 1, "event": body,
            "origin": ["terminal": "Apple_Terminal", "tty": "/dev/ttys003"]])
    }

    private static func request(_ data: Data) -> AgentInteractionRequest? {
        guard case .prompt(let request) = AgentInteractionProtocol.parse(data) else { return nil }
        return request
    }

    private static func object(_ data: Data?) -> [String: Any] {
        guard let data else { return [:] }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    private static func protocolDecisions(_ suite: TestSuite) {
        let permission = request(packet("PermissionRequest", input: ["command": "printf '%s' 'hello'", "timeout": 9000]))
        suite.expect(permission?.prompt.kind == .permission && permission?.prompt.project == "demo"
            && permission?.prompt.canRespond == true && permission?.prompt.canFocus == true,
                     "permission prompts retain their originating session and exact terminal identity")
        suite.expect(permission?.prompt.message.contains("9000") == true
            && permission?.prompt.message.contains("printf") == true,
                     "the complete tool arguments are visible before approving")
        let approval = object(permission?.response(.approve))["hookSpecificOutput"] as? [String: Any]
        let denial = object(permission?.response(.deny))["hookSpecificOutput"] as? [String: Any]
        suite.expect(approval?["hookEventName"] as? String == "PermissionRequest"
            && (approval?["decision"] as? [String: Any])?["behavior"] as? String == "allow"
            && (denial?["decision"] as? [String: Any])?["behavior"] as? String == "deny",
                     "explicit permission actions use Claude's PermissionRequest response contract")
        suite.expect(permission?.response(.answers(["question": ["yes"]])) == nil,
                     "a question action cannot approve a permission")
        suite.expect(permission?.response(.skipRequest) == nil, "skipping a questionnaire cannot resolve a permission request")

        let questions: [[String: Any]] = [
            ["question": "Which framework?", "header": "Framework", "multiSelect": false,
             "options": [["label": "SwiftUI", "description": "Native UI"], ["label": "AppKit", "description": "Native controls"]]],
            ["question": "Which tests?", "multiSelect": true,
             "options": [["label": "Unit"], ["label": "Integration"]]]
        ]
        let question = request(packet("PreToolUse", input: ["questions": questions], tool: "AskUserQuestion"))
        let answers = ["Which framework?": ["Custom UI 🧩"], "Which tests?": ["Unit", "Integration"]]
        let output = object(question?.response(.answers(answers)))["hookSpecificOutput"] as? [String: Any]
        let updated = output?["updatedInput"] as? [String: Any]
        let cancellation = object(question?.response(.skipRequest))["hookSpecificOutput"] as? [String: Any]
        suite.expect(question?.prompt.requestSkip == .cancel && cancellation?["permissionDecision"] as? String == "deny"
                     && cancellation?["hookEventName"] as? String == "PreToolUse" && cancellation?["updatedInput"] == nil,
                     "cancelling the Claude Code questionnaire declines only this tool request with no invented answer")
        suite.expect(question?.response(.answers(answers, customText: ["unexpected": "text"])) == nil &&
                     question?.response(.answers(answers, customText: ["Which framework?": "different text"])) == nil,
                     "custom-answer provenance must refer to the exact question and submitted value")
        for (skipFirst, expected) in [(false, ["Which framework?": "SwiftUI"]), (true, [:])] {
            let explicit: [String: [String]] = ["Which framework?": skipFirst ? [] : ["SwiftUI"], "Which tests?": []]
            let hook = object(question?.response(.answers(explicit)))["hookSpecificOutput"] as? [String: Any]
            let input = hook?["updatedInput"] as? [String: Any]
            suite.expect(question?.prompt.questions.allSatisfy(\.canSkip) == true && input?["answers"] as? [String: String] == expected
                         && (input?["questions"] as? [[String: Any]])?.count == 2,
                         "skipping Claude Code questions omits only explicitly skipped answers and keeps the original questions")
        }
        suite.expect(output?["hookEventName"] as? String == "PreToolUse" && output?["permissionDecision"] as? String == "allow"
            && (updated?["answers"] as? [String: String])?["Which tests?"] == "Unit, Integration"
            && (updated?["answers"] as? [String: String])?["Which framework?"] == "Custom UI 🧩"
            && (updated?["questions"] as? [[String: Any]])?.count == 2,
                     "question responses preserve questions and encode multiple choices or free text using the official contract")
        suite.expect(question?.response(.approve) == nil
            && question?.response(.answers(["Which framework?": ["SwiftUI"]])) == nil
            && question?.response(.answers(["Which framework?": ["SwiftUI", "AppKit"], "Which tests?": ["Unit"]])) == nil
            && question?.response(.answers(["Which framework?": [" "], "Which tests?": ["Unit"]])) == nil
            && question?.response(.answers(["Which framework?": [String(repeating: "é", count: 2049)], "Which tests?": ["Unit"]])) == nil,
                     "missing, blank, oversized and incompatible answers never resolve a prompt")
        suite.expect(question?.response(.answers(["Which framework?": [String(repeating: "é", count: 2048)], "Which tests?": ["Unit"]])) != nil,
                     "the exact UTF-8 answer limit remains usable")
        let notice = request(packet("Notification", extra: ["notification_type": "permission_prompt", "message": "Needs your attention"]))
        suite.expect(notice?.prompt.kind == .notice && notice?.prompt.canRespond == false && notice?.response(.approve) == nil,
                     "informational notifications cannot fabricate approval controls")
        for name in ["Stop", "SessionEnd", "StopFailure"] {
            if case .cancel(let session) = AgentInteractionProtocol.parse(packet(name)) {
                suite.expect(session == "session-1", "\(name) releases pending prompts for only its session")
            } else { suite.expect(false, "\(name) must cancel pending requests") }
        }
        for name in ["UserPromptSubmit", "PostToolUse", "PostToolUseFailure"] {
            if case .clearNotices(let session) = AgentInteractionProtocol.parse(packet(name)) {
                suite.expect(session == "session-1", "\(name) clears informational reminders without cancelling approvals")
            } else { suite.expect(false, "\(name) must clear obsolete informational prompts") }
        }
        suite.expect(AgentInteractionProtocol.parse(Data("{bad".utf8)) == nil
            && AgentInteractionProtocol.parse(Data(repeating: 32, count: AgentInteractionProtocol.maximumBytes + 1)) == nil
            && AgentInteractionProtocol.parse(packet("PermissionRequest", extra: ["session_id": ""])) == nil,
                     "invalid and oversized events are rejected without a decision")
        suite.expect(request(packet("PreToolUse", input: ["questions": [questions[0], questions[0]]], tool: "AskUserQuestion")) == nil,
                     "duplicate question identifiers cannot send an ambiguous answer")
        suite.expect(!AgentPromptOrigin(terminal: "Apple_Terminal", tty: "/dev/tty", terminalSession: "").canFocus
            && !AgentPromptOrigin(terminal: "vscode", tty: "/dev/ttys003", terminalSession: "").canFocus
            && !AgentPromptOrigin(terminal: "Apple_Terminal", tty: "/dev/ttys003; rm -rf /", terminalSession: "").canFocus
            && AgentPromptOrigin(terminal: "iTerm.app", tty: "", terminalSession: UUID().uuidString).canFocus,
                     "only validated exact Terminal and iTerm session identities offer focus")
    }

    private static func configuration(_ suite: TestSuite) {
        let original: [String: Any] = ["model": "keep-me", "permissions": ["allow": ["Read"]], "hooks": [
            "PermissionRequest": [["matcher": "Bash", "hooks": [["type": "command", "command": "other-hook", "timeout": 4]]]],
            "FutureEvent": [["hooks": [["type": "command", "command": "future-hook"]]]]
        ]]
        do {
            let once = try AgentInteractionInstaller.updating(original, command: "our-hook", installed: true)
            let twice = try AgentInteractionInstaller.updating(once, command: "our-hook", installed: true)
            let removed = try AgentInteractionInstaller.updating(twice, command: "our-hook", installed: false)
            let encoded: ([String: Any]) throws -> Data = { try JSONSerialization.data(withJSONObject: $0, options: .sortedKeys) }
            suite.expect(try encoded(once) == encoded(twice), "installing hooks twice does not duplicate them")
            suite.expect(try encoded(original) == encoded(removed), "removal preserves every unrelated preference, event, matcher and hook")
            do {
                _ = try AgentInteractionInstaller.updating(["hooks": ["PermissionRequest": "invalid"]], command: "our-hook", installed: true)
                suite.expect(false, "malformed settings must not be replaced")
            } catch { suite.expect(true, "malformed settings remain untouched") }

            let home = temporary("install")
            defer { try? FileManager.default.removeItem(at: home) }
            try FileManager.default.createDirectory(at: home, withIntermediateDirectories: false)
            let helper = home.appendingPathComponent("helper")
            try Data("#!/bin/sh\nexit 0\n".utf8).write(to: helper)
            chmod(helper.path, 0o700)
            let installer = AgentInteractionInstaller(home: home, helper: helper)
            try installer.writeSettings(original, expectedData: nil)
            let saved = try Data(contentsOf: installer.settings)
            try installer.install()
            suite.expect(installer.isInstalled, "explicit installation places the helper and all required hooks")
            try installer.uninstall()
            let uninstalled = try Data(contentsOf: installer.settings)
            suite.expect(!installer.isInstalled && object(uninstalled)["model"] as? String == "keep-me",
                         "uninstall removes only our hooks")
            let codex = AgentInteractionInstaller(home: home, helper: helper, provider: .codex)
            try codex.install()
            let codexSettings = object(try Data(contentsOf: codex.settings))
            let codexHooks = codexSettings["hooks"] as? [String: [[String: Any]]] ?? [:]
            func timeout(_ event: String) -> Int? {
                (codexHooks[event]?.first?["hooks"] as? [[String: Any]])?.first?["timeout"] as? Int
            }
            suite.expect(codex.isInstalled && codex.settings.lastPathComponent == "hooks.json"
                         && codex.command.contains("--provider codex") && timeout("PermissionRequest") == 3
                         && timeout("SessionEnd") == 3 && timeout("Interrupt") == 3,
                         "Codex uses independent configuration and bounded lifecycle hooks")
            try codex.uninstall()
            let claudeAfterCodexRemoval = try Data(contentsOf: installer.settings)
            suite.expect(!codex.isInstalled && object(claudeAfterCodexRemoval)["model"] as? String == "keep-me",
                         "removing Codex integration leaves Claude configuration intact")
            try Data("{\"model\":\"changed-elsewhere\"}".utf8).write(to: installer.settings)
            do {
                try installer.writeSettings(original, expectedData: saved)
                suite.expect(false, "a stale settings merge must fail")
            } catch {
                suite.expect(object(try Data(contentsOf: installer.settings))["model"] as? String == "changed-elsewhere",
                             "a concurrent Claude settings edit survives a rejected stale merge")
            }
            try FileManager.default.removeItem(at: installer.settings)
            let target = home.appendingPathComponent("linked-settings")
            try Data("{}".utf8).write(to: target)
            try FileManager.default.createSymbolicLink(at: installer.settings, withDestinationURL: target)
            do { try installer.install(); suite.expect(false, "symlinked settings require manual configuration") }
            catch { suite.expect(try Data(contentsOf: target) == Data("{}".utf8), "installation never replaces a settings symlink or its target") }
        } catch { suite.expect(false, "configuration test: \(error)") }
    }

    private static func temporary(_ suffix: String) -> URL {
        // Keep AF_UNIX paths below its 104-byte limit even when TMPDIR is long.
        URL(fileURLWithPath: "/tmp/vorss-\(suffix)-\(UUID().uuidString.prefix(8))")
    }

    private static func client(_ path: URL) -> Int32 {
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return -1 }
        var timeout = timeval(tv_sec: 3, tv_usec: 0)
        _ = setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: Array(path.path.utf8) + [0]) }
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        if result != 0 { Darwin.close(fd); return -1 }
        return fd
    }

    private static func sendFrame(_ data: Data, fd: Int32) {
        let frame = data + Data([10])
        frame.withUnsafeBytes { bytes in
            var offset = 0
            while offset < bytes.count {
                let count = send(fd, bytes.baseAddress!.advanced(by: offset), min(1024, bytes.count - offset), 0)
                if count <= 0 { break }
                offset += count
            }
        }
    }

    private static func readFrame(_ fd: Int32) -> Data {
        var data = Data()
        var bytes = [UInt8](repeating: 0, count: 4096)
        while data.count < 300_000 {
            let count = recv(fd, &bytes, bytes.count, 0)
            if count <= 0 { return data }
            data.append(contentsOf: bytes.prefix(count))
            if data.last == 10 { return Data(data.dropLast()) }
        }
        return data
    }

    private static func transport(_ suite: TestSuite) {
        let directory = temporary("socket")
        defer { try? FileManager.default.removeItem(at: directory) }
        let server = AgentInteractionSocket(directory: directory)
        defer { server.stop() }
        let lock = NSLock()
        var received: AgentInteractionSocket.Connection?
        let arrived = DispatchSemaphore(value: 0)
        server.receive = { _, connection in lock.withLock { received = connection }; arrived.signal() }
        do {
            try server.start()
            let path = AgentInteractionPaths.socket(in: directory)
            var directoryInfo = stat(), socketInfo = stat()
            lstat(directory.path, &directoryInfo); lstat(path.path, &socketInfo)
            suite.expect(directoryInfo.st_mode & 0o777 == 0o700 && socketInfo.st_mode & 0o777 == 0o600,
                         "the local connection exposes no socket access to other users")
            let second = AgentInteractionSocket(directory: directory)
            do { try second.start(); suite.expect(false, "a second listener must not replace the first") }
            catch { suite.expect(true, "another app instance cannot steal the active socket") }

            let fd = client(path)
            guard fd >= 0 else { suite.expect(false, "same-user client connects"); return }
            defer { Darwin.close(fd) }
            sendFrame(packet("PermissionRequest"), fd: fd)
            suite.expect(arrived.wait(timeout: .now() + 2) == .success, "a local hook frame reaches the listener")
            var descriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            suite.expect(poll(&descriptor, 1, 50) == 0, "a pending permission receives no automatic decision")
            let response = Data("{\"hookSpecificOutput\":{\"hookEventName\":\"PermissionRequest\",\"decision\":{\"behavior\":\"allow\"}}}".utf8)
            lock.withLock { received }?.finish(response)
            lock.withLock { received }?.finish(Data("{\"second\":true}".utf8))
            suite.expect(readFrame(fd) == response, "an explicit response travels unchanged and resolves at most once")
            var byte: UInt8 = 0
            suite.expect(recv(fd, &byte, 1, 0) == 0, "the connection closes after its one response")

            let largeFD = client(path)
            guard largeFD >= 0 else { suite.expect(false, "large response client connects"); return }
            defer { Darwin.close(largeFD) }
            var small: Int32 = 1024
            setsockopt(largeFD, SOL_SOCKET, SO_RCVBUF, &small, socklen_t(MemoryLayout<Int32>.size))
            sendFrame(packet("PermissionRequest"), fd: largeFD)
            _ = arrived.wait(timeout: .now() + 2)
            let large = try JSONSerialization.data(withJSONObject: ["answer": String(repeating: "x", count: 220_000)])
            lock.withLock { received }?.finish(large)
            let largeRead = readFrame(largeFD)
            suite.expect(largeRead == large, "partial socket writes preserve a large question response without truncation (\(largeRead.count)/\(large.count) bytes)")

            let stoppedFD = client(path)
            guard stoppedFD >= 0 else { suite.expect(false, "stop client connects"); return }
            defer { Darwin.close(stoppedFD) }
            sendFrame(packet("PermissionRequest"), fd: stoppedFD)
            _ = arrived.wait(timeout: .now() + 2)
            server.stop()
            suite.expect(readFrame(stoppedFD) == AgentInteractionProtocol.fallback,
                         "stopping releases pending requests to the native terminal without approval")
            suite.expect(!FileManager.default.fileExists(atPath: path.path), "stopping removes the listener socket")
        } catch { suite.expect(false, "socket test: \(error)") }

        let unsafe = temporary("unsafe")
        defer { try? FileManager.default.removeItem(at: unsafe) }
        do {
            try FileManager.default.createDirectory(at: unsafe, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o755])
            try AgentInteractionPaths.prepareDirectory(unsafe)
            suite.expect(false, "a publicly readable integration directory must be rejected")
        } catch { suite.expect(true, "unsafe integration directories are rejected") }
    }
}
