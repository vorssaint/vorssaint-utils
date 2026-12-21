// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// A subagent's or swarm worker's transcript has no model line: the call that
/// started it, which agy keeps in its `messages` folder, says what it runs on.
enum AntigravityLaunchTests {
    static func run(_ suite: TestSuite) {
        swarmModelNames(suite)
        launchMessages(suite)
        modelsOfStartedConversations(suite)
        deterministicLargeFolderAndBudget(suite)
        boundedReadsAndInPlaceCompletion(suite)
    }

    // MARK: Swarm model names

    private static func swarmModelNames(_ suite: TestSuite) {
        let named: [(String, String?)] = [
            ("opus-5.5-max", "claude-opus-5.5"), ("OPUS-5.5-MAX", "claude-opus-5.5"),
            ("fable-5.1-xhigh", "claude-fable-5.1"), ("gpt-5.1-codex-max", "gpt-5.1-codex-max"),
            ("gemini-4-argon-high", "gemini-4-argon"), ("gemini-3.5-flash-lite", "gemini-3.5-flash-lite"),
            ("Claude Opus 5.5 (High)", "Claude Opus 5.5 (High)"), ("auto", nil), ("  ", nil)
        ]
        for (name, model) in named {
            suite.expect(AgentAntigravityLaunch.model(named: name) == model,
                         "swarm model \(name) names \(model ?? "no model")")
        }
        suite.expect(AgentPricing.normalized(AgentAntigravityLaunch.model(named: "opus-5.5-max") ?? "") == "claude-opus-5-5"
                        && AgentPricing.displayName(AgentAntigravityLaunch.model(named: "gemini-4-argon-low") ?? "") == "Gemini 4 Argon",
                     "a swarm model's name is priced and shown as the model picker's name is")
    }

    // MARK: Launch messages

    private static func launchMessages(_ suite: TestSuite) {
        let parent = "11111111-1111-4111-8111-111111111111"
        func launch(_ tool: String, _ arguments: [String: Any], content: String = "work") -> AgentAntigravityLaunch.Launch? {
            AgentAntigravityLaunch.launch(fromMessage: message(from: parent, tool: tool, arguments: arguments,
                                                               content: content, at: "2026-11-11T19:08:54.016811Z"))
        }
        let inherit = launch("invoke_subagent", ["Model": "inherit", "Prompt": "work", "TypeName": "self"])
        suite.expect(inherit?.model == .inherited && inherit?.parent == parent
                        && inherit?.date == AgentTimestamp.parse("2026-11-11T19:08:54.016811Z"),
                     "a subagent started with inherit runs on its parent's model, from the launch's time")
        suite.expect(launch("invoke_subagent", ["Prompt": "work", "TypeName": "self"])?.model == .inherited,
                     "a subagent started without a model inherits its parent's")
        let tier = launch("invoke_subagent", ["Model": "flash", "Prompt": "work"])
        suite.expect(tier != nil && tier?.model == nil, "a tier names no model, so the subagent's stays unknown")
        suite.expect(launch("invoke_subagent", ["Subagents": [["Model": "inherit", "Prompt": "a"], ["Prompt": "b"]]])?.model
                        == .inherited,
                     "subagents started together with the same model all get it")
        let mixed: [[String: Any]] = [["Model": "pro", "Prompt": "a"], ["Model": "inherit", "Prompt": "work"]]
        suite.expect(launch("invoke_subagent", ["Subagents": mixed])?.model == .inherited
                        && launch("invoke_subagent", ["Subagents": mixed], content: "a").map { $0.model == nil } == true
                        && launch("invoke_subagent", ["Subagents": mixed], content: "other").map { $0.model == nil } == true,
                     "subagents started together with different models are told apart by their prompt")
        suite.expect(launch("swarm", ["action": "add", "name": "author", "model": "opus-5.5-max"])?.model
                        == .named("claude-opus-5.5")
                        && launch("swarm", ["action": "add", "name": "author"])?.model == .inherited
                        && launch("swarm", ["action": "add", "model": "auto"]).map { $0.model == nil } == true,
                     "a swarm worker runs on the model it was added with, or on the swarm's own")
        suite.expect(launch("swarm", ["action": "status"]) == nil && launch("send_message", ["Recipient": parent]) == nil
                        && launch("run_command", ["CommandLine": "ls"]) == nil
                        && AgentAntigravityLaunch.launch(fromMessage: Data(#"{"id":"m","content":"hi"}"#.utf8)) == nil
                        && AgentAntigravityLaunch.launch(fromMessage: Data("not json".utf8)) == nil,
                     "only the call that starts a conversation is a launch")
    }

    // MARK: Started conversations

    private static func modelsOfStartedConversations(_ suite: TestSuite) {
        let home = FileManager.default.temporaryDirectory
            .appending(path: "vorssaint-agy-launch-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: home) }
        let brain = home.appending(path: ".gemini/antigravity/brain", directoryHint: .isDirectory)
        let start = Date().addingTimeInterval(-600)
        func stamp(_ seconds: TimeInterval) -> String { ISO8601DateFormatter().string(from: start.addingTimeInterval(seconds)) }
        func transcript(_ id: String) -> String { brain.appending(path: "\(id)/.system_generated/logs/transcript.jsonl").path }
        func write(_ id: String, _ lines: [[String: Any]], launches: [Data] = []) -> Bool {
            let folder = brain.appending(path: "\(id)/.system_generated", directoryHint: .isDirectory)
            do {
                try FileManager.default.createDirectory(at: folder.appending(path: "logs"), withIntermediateDirectories: true)
                try Data(lines.map { String(decoding: line($0), as: UTF8.self) + "\n" }.joined().utf8)
                    .write(to: URL(fileURLWithPath: transcript(id)))
                guard !launches.isEmpty else { return true }
                try FileManager.default.createDirectory(at: folder.appending(path: "messages"), withIntermediateDirectories: true)
                for (index, launch) in launches.enumerated() {
                    try launch.write(to: folder.appending(path: "messages/\(index).json"))
                }
                try Data(#"{"0":true}"#.utf8).write(to: folder.appending(path: "messages/read.json"))
                return true
            } catch {
                suite.expect(false, "Antigravity launch fixture: \(error)")
                return false
            }
        }
        func settings(_ model: String, at seconds: TimeInterval) -> [String: Any] {
            ["source": "USER_EXPLICIT", "type": "USER_INPUT", "status": "DONE", "created_at": stamp(seconds),
             "content": "<USER_REQUEST>\nwork\n</USER_REQUEST>\n<USER_SETTINGS_CHANGE>\nThe user changed setting "
                + "`Model Selection` from None to \(model). No need to comment on this change.\n</USER_SETTINGS_CHANGE>"]
        }
        func reply(at seconds: TimeInterval, step: Int) -> [String: Any] {
            ["step_index": step, "source": "MODEL", "type": "PLANNER_RESPONSE", "status": "DONE",
             "created_at": stamp(seconds), "input_tokens": 1_000, "output_tokens": 200]
        }
        func started(by sender: String, at seconds: TimeInterval, step: Int) -> [String: Any] {
            ["step_index": step, "source": "SYSTEM", "type": "SYSTEM_MESSAGE", "status": "DONE", "created_at": stamp(seconds),
             "content": "<SYSTEM_MESSAGE>\n[Message] timestamp=\(stamp(seconds)) sender=\(sender) priority=HIGH content=work"]
        }
        let notice: [String: Any] = ["step_index": 0, "source": "SYSTEM_SDK", "type": "EPHEMERAL_MESSAGE", "status": "DONE",
                                     "created_at": stamp(60), "content": "A plugin needs to be configured."]
        func launch(_ tool: String, _ arguments: [String: Any], from parent: String, at seconds: TimeInterval) -> Data {
            message(from: parent, tool: tool, arguments: arguments, content: "work", at: stamp(seconds))
        }

        let root = "11111111-1111-4111-8111-111111111111"
        let child = "22222222-2222-4222-8222-222222222222"
        let grandchild = "33333333-3333-4333-8333-333333333333"
        let worker = "44444444-4444-4444-8444-444444444444"
        let tier = "55555555-5555-4555-8555-555555555555"
        let late = "66666666-6666-4666-8666-666666666666"
        // The root changes model after it started its first subagent.
        guard write(root, [settings("Gemini 4 Argon (High)", at: 0), reply(at: 10, step: 1),
                           settings("Claude Opus 5.5 (High)", at: 300), reply(at: 310, step: 3)]),
              write(child, [notice, started(by: root, at: 60, step: 1), reply(at: 70, step: 2), reply(at: 400, step: 3)],
                    launches: [launch("send_message", ["Recipient": child], from: root, at: 20),
                               launch("invoke_subagent", ["Model": "inherit", "Prompt": "work"], from: root, at: 60),
                               launch("send_message", ["Recipient": child], from: root, at: 390)]),
              write(grandchild, [started(by: child, at: 80, step: 0), reply(at: 90, step: 1)],
                    launches: [launch("invoke_subagent", ["Prompt": "work"], from: child, at: 80)]),
              write(worker, [started(by: root, at: 100, step: 0), reply(at: 110, step: 1)],
                    launches: [launch("swarm", ["action": "add", "name": "author", "model": "fable-5.1-max"], from: root, at: 100)]),
              write(tier, [started(by: root, at: 120, step: 0), reply(at: 130, step: 1)],
                    launches: [launch("invoke_subagent", ["Model": "flash", "Prompt": "work"], from: root, at: 120)]),
              write(late, [started(by: root, at: 320, step: 0), reply(at: 330, step: 1)],
                    launches: [launch("swarm", ["action": "add", "name": "reviewer"], from: root, at: 320)]) else { return }

        // The grandchild is read first: its model is two logs away.
        let host = AgentUsageReadTests.Host()
        for id in [grandchild, child, worker, tier, late, root] { host.read(transcript(id), provider: .antigravity) }
        func models(_ id: String) -> [String] { host.store.records.filter { $0.session == id }.map(\.model) }
        suite.expect(models(child) == ["Gemini 4 Argon (High)", "Gemini 4 Argon (High)"],
                     "a subagent keeps the model its parent ran on when it started it, after the parent changes model")
        suite.expect(models(grandchild) == ["Gemini 4 Argon (High)"],
                     "a subagent's subagent inherits through the subagent that started it")
        suite.expect(models(worker) == ["claude-fable-5.1"]
                        && host.store.records.first { $0.session == worker }?.cost != nil,
                     "a swarm worker is priced by the model it was added with")
        suite.expect(models(late) == ["Claude Opus 5.5 (High)"],
                     "a swarm worker added without a model runs on the swarm's own at that time")
        suite.expect(models(tier) == [""], "a subagent started on a tier keeps an unknown model")
        suite.expect(models(root) == ["Gemini 4 Argon (High)", "Claude Opus 5.5 (High)"]
                        && host.store.records.count == 8,
                     "reading a parent for its subagent counts its responses once")
        suite.expect(host.cursors[transcript(child)]?.state.antigravitySubagent == true
                        && host.cursors[transcript(child)]?.parent == transcript(root),
                     "a subagent whose transcript opens with a notice still counts toward its parent")
    }

    // MARK: Large folders, byte bounds and in-place writes

    private static func deterministicLargeFolderAndBudget(_ suite: TestSuite) {
        let home = FileManager.default.temporaryDirectory
            .appending(path: "vorssaint-agy-launch-large-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: home) }
        let session = "77777777-7777-4777-8777-777777777777"
        let parent = "11111111-1111-4111-8111-111111111111"
        let folder = home.appending(path: ".gemini/antigravity/brain/\(session)/.system_generated", directoryHint: .isDirectory)
        let messages = folder.appending(path: "messages", directoryHint: .isDirectory)
        let transcript = folder.appending(path: "logs/transcript.jsonl").path
        do {
            try FileManager.default.createDirectory(at: messages, withIntermediateDirectories: true)
            let noise = message(from: parent, tool: "send_message", arguments: ["Recipient": session],
                                content: "ping", at: "2026-11-11T19:00:00Z")
            let base = Date(timeIntervalSince1970: 1_794_423_600)
            for index in 0..<550 {
                let file = messages.appending(path: String(format: "%04d.json", index))
                try noise.write(to: file)
                try FileManager.default.setAttributes([.modificationDate: base.addingTimeInterval(Double(index))],
                                                      ofItemAtPath: file.path)
            }
            // Place the launch outside the first 500 by both filename and mtime.
            let lateLaunch = messages.appending(path: "zzz-launch.json")
            let payload = message(from: parent, tool: "invoke_subagent",
                                  arguments: ["Model": "inherit", "Prompt": "work"],
                                  content: "work", at: "2026-11-11T18:59:00Z")
            try payload.write(to: lateLaunch)
            try FileManager.default.setAttributes([.modificationDate: base.addingTimeInterval(600)],
                                                  ofItemAtPath: lateLaunch.path)
        } catch {
            suite.expect(false, "Antigravity large messages fixture: \(error)")
            return
        }

        let found = AgentAntigravityLaunch.launch(forTranscript: transcript)
        suite.expect(found?.parent == parent && found?.model == .inherited,
                     "a launch outside the first 500 message files is still found deterministically")

        // A small per-scan byte budget continues across passes rather than caching a miss.
        let budgetedSession = "88888888-8888-4888-8888-888888888888"
        let budgetedFolder = home.appending(path: ".gemini/antigravity/brain/\(budgetedSession)/.system_generated",
                                            directoryHint: .isDirectory)
        let budgetedMessages = budgetedFolder.appending(path: "messages", directoryHint: .isDirectory)
        let budgetedTranscript = budgetedFolder.appending(path: "logs/transcript.jsonl").path
        do {
            try FileManager.default.createDirectory(at: budgetedMessages, withIntermediateDirectories: true)
            let filler = String(repeating: "x", count: 800)
            let noise = message(from: parent, tool: "send_message", arguments: ["Recipient": budgetedSession],
                                content: filler, at: "2026-11-11T19:00:00Z")
            let base = Date(timeIntervalSince1970: 1_794_423_600)
            for index in 0..<5 {
                let file = budgetedMessages.appending(path: String(format: "%02d.json", index))
                try noise.write(to: file)
                try FileManager.default.setAttributes([.modificationDate: base.addingTimeInterval(Double(index))],
                                                      ofItemAtPath: file.path)
            }
            let lateLaunch = budgetedMessages.appending(path: "99-launch.json")
            let payload = message(from: parent, tool: "swarm",
                                  arguments: ["action": "add", "name": "worker", "model": "opus-5.5-max"],
                                  content: "work", at: "2026-11-11T18:59:00Z")
            try payload.write(to: lateLaunch)
            try FileManager.default.setAttributes([.modificationDate: base.addingTimeInterval(20)],
                                                  ofItemAtPath: lateLaunch.path)
        } catch {
            suite.expect(false, "Antigravity budgeted messages fixture: \(error)")
            return
        }
        let firstPass = AgentAntigravityLaunch.launch(forTranscript: budgetedTranscript, maximumScanBytes: 2_500)
        var resolved = firstPass
        for _ in 0..<6 where resolved == nil {
            resolved = AgentAntigravityLaunch.launch(forTranscript: budgetedTranscript, maximumScanBytes: 2_500)
        }
        suite.expect(firstPass == nil && resolved?.model == .named("claude-opus-5.5"),
                     "a scan stopped by its byte budget resumes on later passes without caching a permanent miss")
    }

    private static func boundedReadsAndInPlaceCompletion(_ suite: TestSuite) {
        let home = FileManager.default.temporaryDirectory
            .appending(path: "vorssaint-agy-launch-bounded-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: home) }
        let session = "99999999-9999-4999-8999-999999999999"
        let parent = "11111111-1111-4111-8111-111111111111"
        let folder = home.appending(path: ".gemini/antigravity/brain/\(session)/.system_generated", directoryHint: .isDirectory)
        let messages = folder.appending(path: "messages", directoryHint: .isDirectory)
        let transcript = folder.appending(path: "logs/transcript.jsonl").path
        let inPlace = messages.appending(path: "launch.json")
        let oversized = messages.appending(path: "huge.json")
        do {
            try FileManager.default.createDirectory(at: messages, withIntermediateDirectories: true)
            // Oversized message above the per-file byte limit is skipped without loading it in full.
            let hugeBody = Data("{\"id\":\"big\",\"content\":\"".utf8)
                + Data(repeating: 0x61, count: AgentAntigravityLaunch.maximumMessageBytes + 4096)
                + Data("\"}".utf8)
            try hugeBody.write(to: oversized)
            // Partially written launch message (truncated JSON).
            try Data("{\"id\":\"1\",\"sourceMetadata\":{\"tool\":".utf8).write(to: inPlace)
        } catch {
            suite.expect(false, "Antigravity bounded fixture: \(error)")
            return
        }

        var dirBefore = stat()
        guard stat(messages.path, &dirBefore) == 0 else {
            suite.expect(false, "Antigravity bounded fixture: stat folder")
            return
        }
        suite.expect(AgentAntigravityLaunch.launch(forTranscript: transcript) == nil,
                     "a partially written message yields no launch yet")

        // Complete the file in place without changing the directory's modification time.
        let complete = message(from: parent, tool: "invoke_subagent",
                               arguments: ["Model": "inherit", "Prompt": "work"],
                               content: "work", at: "2026-11-11T19:08:54Z")
        do {
            let handle = try FileHandle(forWritingTo: inPlace)
            try handle.truncate(atOffset: 0)
            try handle.write(contentsOf: complete)
            try handle.close()
        } catch {
            suite.expect(false, "Antigravity bounded fixture in-place write: \(error)")
            return
        }
        let dirTimes = [dirBefore.st_atimespec, dirBefore.st_mtimespec]
        _ = utimensat(AT_FDCWD, messages.path, dirTimes, 0)
        var dirAfter = stat()
        suite.expect(stat(messages.path, &dirAfter) == 0
                        && dirAfter.st_mtimespec.tv_sec == dirBefore.st_mtimespec.tv_sec
                        && dirAfter.st_mtimespec.tv_nsec == dirBefore.st_mtimespec.tv_nsec,
                     "completing a message in place leaves the folder timestamp unchanged")

        let retried = AgentAntigravityLaunch.launch(forTranscript: transcript)
        suite.expect(retried?.parent == parent && retried?.model == .inherited,
                     "an incomplete message completed in place is retried and decoded without a folder mtime change")
    }

    // MARK: Helpers

    private static func message(from parent: String, tool: String, arguments: [String: Any], content: String,
                                at timestamp: String) -> Data {
        let call: [String: Any] = ["id": "call", "name": tool,
                                   "argumentsJson": String(decoding: line(arguments), as: UTF8.self)]
        return line(["id": UUID().uuidString, "sender": parent, "timestamp": timestamp, "content": content,
                     "sourceMetadata": ["tool": ["conversationId": parent, "stepIndex": 1, "toolCall": call]]])
    }

    private static func line(_ object: [String: Any]) -> Data {
        try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }
}
