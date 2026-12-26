// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Runs small real scripts through the production runner in a folder of the
/// test's own, and checks who may run one and what the runner may delete.
enum SnippetScriptTests {
    static func run(_ suite: TestSuite) {
        storage(suite)
        approval(suite)
        waiting(suite)
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent("VorssaintSnippetScripts-" + UUID().uuidString)
        try? manager.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: root) }
        execution(suite, root: root)
        files(suite, root: root)
        expiry(suite, root: root)
    }

    private static func storage(_ suite: TestSuite) {
        for output in TextSnippet.Script.Output.allCases {
            let snippet = TextSnippet(name: "S", trigger: ";s", replacement: "in",
                                      script: .init(path: "~/bin/s", output: output))
            suite.expect(TextSnippetSupport.decode(TextSnippetSupport.encode([snippet])) == [snippet],
                         "a snippet keeps its \(output.rawValue) script through persistence")
        }
        let old = #"[{"id":"1B6E2F0A-1111-4222-8333-444455556666","name":"Old","trigger":";old","#
            + #""replacement":"x","expansion":"afterDelimiter","enabled":true}]"#
        let decoded = TextSnippetSupport.decode(Data(old.utf8))
        suite.expect(decoded.count == 1 && decoded[0].script == nil && decoded[0].preview == "x",
                     "a snippet saved before scripts existed still only inserts its text")
        let later = #"[{"id":"1B6E2F0A-1111-4222-8333-444455556666","name":"New","trigger":";n","replacement":"x","#
            + #""expansion":"afterDelimiter","enabled":true,"script":{"path":"/x","output":"future"}}]"#
        let unknown = TextSnippetSupport.decode(Data(later.utf8))
        suite.expect(unknown.count == 1 && unknown[0].script?.path == "/x"
                     && SnippetScriptApproval.fingerprint(unknown[0]) == nil,
                     "a kind of script from a later version keeps the list readable and stays a script")
        let bare = TextSnippet(script: .init(path: "/tools/card.sh", output: .file))
        suite.expect(bare.preview == "card.sh", "a script without text is listed by its file name")
    }

    private static func waiting(_ suite: TestSuite) {
        let space = SnippetScriptWait.Key(code: 49, flags: [], text: " ")
        let enter = SnippetScriptWait.Key(code: 36, flags: [], text: "\r")
        let tab = SnippetScriptWait.Key(code: 48, flags: [], text: "\t")
        for key in [space, enter, tab] {
            var wait = SnippetScriptWait()
            var id = wait.begin(holding: key)
            suite.expect(wait.isCurrent(id) && wait.claim(id) && wait.moveOn() == nil,
                         "the answer takes the held \(key.text.debugDescription), and the next key does not repeat it")
            id = wait.begin(holding: key)
            suite.expect(wait.moveOn() == (key == space ? key : nil) && !wait.isCurrent(id) && !wait.claim(id)
                         && wait.giveUp(id) == nil && wait.moveOn() == nil,
                         "typing on only restores a space and shuts out the answer for \(key.text.debugDescription)")
            id = wait.begin(holding: key)
            suite.expect(wait.giveUp(id) == (key == space ? key : nil) && wait.moveOn() == nil,
                         "a script that fails gives back a space, and never sends or leaves the field")
            id = wait.begin(holding: key)
            let next = wait.begin(holding: nil)
            suite.expect(!wait.claim(id) && wait.claim(next), "a new trigger shuts out the answer to the last one")
        }
    }

    private static func approval(_ suite: TestSuite) {
        let name = "vorss.tests.snippet-scripts." + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: name) else { suite.expect(false, "test defaults"); return }
        defer { defaults.removePersistentDomain(forName: name) }
        let plain = TextSnippet(trigger: ";p", replacement: "text")
        let saved = TextSnippet(trigger: ";s", replacement: "in", script: .init(path: "/bin/cat", output: .text))
        suite.expect(SnippetScriptApproval.allows(plain, in: defaults), "a snippet without a script needs no approval")
        suite.expect(!SnippetScriptApproval.allows(saved, in: defaults),
                     "a script that arrived without being saved here does not run")
        SnippetScriptApproval.approve(saved, among: [plain, saved], in: defaults)
        var harmless = saved
        harmless.name = "Renamed"
        harmless.enabled = false
        harmless.folder = "Work"
        suite.expect(SnippetScriptApproval.allows(saved, in: defaults)
                     && SnippetScriptApproval.allows(harmless, in: defaults),
                     "saving in the editor allows the script, and a new name, folder or switch keeps it allowed")
        let changes: [(String, (inout TextSnippet) -> Void)] = [
            ("path", { $0.script?.path = "/bin/sh" }), ("input", { $0.replacement = "rm" }),
            ("trigger", { $0.trigger = "the" }), ("output", { $0.script?.output = .action }),
            ("expansion", { $0.expansion = .immediate }), ("capitalization", { $0.ignoresCase = true }),
            ("identity", { $0.id = UUID() }),
        ]
        for (what, change) in changes {
            var imported = saved
            change(&imported)
            suite.expect(!SnippetScriptApproval.allows(imported, in: defaults),
                         "an import that changes the \(what) needs a new approval")
        }
        SnippetScriptApproval.approve(nil, among: [plain], in: defaults)
        suite.expect(!SnippetScriptApproval.allows(saved, in: defaults),
                     "deleting a snippet revokes its approval before the next save")
        let other = TextSnippet(trigger: ";o", script: .init(path: "/bin/date", output: .text))
        SnippetScriptApproval.approve(other, among: [other], in: defaults)
        suite.expect(!SnippetScriptApproval.allows(saved, in: defaults)
                     && SnippetScriptApproval.allows(other, in: defaults),
                     "the approval of a deleted snippet is forgotten")

        let key = DefaultsKey.textSnippetScriptApprovals
        let restored = SettingsBackupSupport.sanitizedSettings(from: [
            SettingsBackupSupport.formatVersionKey: 1,
            SettingsBackupSupport.settingsKey: [key: ["forged"], DefaultsKey.textSnippetsEnabled: true] as [String: Any],
        ])
        suite.expect(restored?[key] == nil && restored?[DefaultsKey.textSnippetsEnabled] as? Bool == true
                     && !SettingsBackupSupport.exportKeys().contains(key),
                     "neither a backup nor the settings file can carry an approval")
    }

    private static func script(_ body: String, in root: URL) -> String {
        let url = root.appendingPathComponent(UUID().uuidString + ".sh")
        try? Data("#!/bin/sh\n\(body)\n".utf8).write(to: url)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        return url.path
    }

    private static func execution(_ suite: TestSuite, root: URL) {
        let runs = root.appendingPathComponent("runs")
        func text(_ body: String, input: String = "", timeout: TimeInterval = 5) -> String? {
            let result = SnippetScriptRunner.runNow(.init(path: script(body, in: root), output: .text),
                                                    input: input, in: runs, timeout: timeout)
            guard case .text(let text) = result.outcome else { return nil }
            return text
        }
        suite.expect(text("cat", input: "a \"$HOME\" `id`\nü 👋\n\n") == "a \"$HOME\" `id`\nü 👋",
                     "the text arrives on stdin untouched by a shell, and only the final line breaks go")
        suite.expect(text("printf out; printf warning >&2") == "out", "messages on stderr are never inserted")
        suite.expect(text("printf '  x  '") == "  x  ", "spaces a script prints are kept")
        suite.expect(text(":") == "", "a script may answer with nothing")
        suite.expect(text("echo ready", input: String(repeating: "x", count: 1_000_000)) == "ready",
                     "a script that ignores a long input does not block")
        suite.expect(text("echo partial; exit 3") == nil, "a failed script inserts nothing it printed")
        suite.expect(text("/usr/bin/head -c 70000 /dev/zero | /usr/bin/tr '\\0' x") == nil,
                     "an answer over the limit is refused, not cut")
        suite.expect(text("printf '\\377'") == nil, "bytes that are not text are refused")
        suite.expect(text("sleep 5; echo late", timeout: 0.1) == nil, "a script that runs out of time inserts nothing")
        suite.expect(text("echo \"[$VORSSAINT_SNIPPET_DIR]\"") == "[]",
                     "only a script that inserts a file is offered the folder")

        let mark = root.appendingPathComponent("mark")
        let action = SnippetScriptRunner.runNow(.init(path: script("cat > '\(mark.path)'; echo ignored", in: root),
                                                      output: .action), input: "did it", in: runs)
        if case .ran = action.outcome {} else { suite.expect(false, "an action reports no text") }
        suite.expect((try? String(contentsOf: mark, encoding: .utf8)) == "did it", "an action gets the text and runs")
        let late = root.appendingPathComponent("late")
        _ = SnippetScriptRunner.runNow(.init(path: script("(sleep 1; echo x; echo y; echo done > '\(late.path)') &", in: root),
                                             output: .action), input: "", in: runs)
        let deadline = Date().addingTimeInterval(5)
        while !FileManager.default.fileExists(atPath: late.path), Date() < deadline { usleep(50_000) }
        suite.expect(FileManager.default.fileExists(atPath: late.path),
                     "a job an action leaves behind can print and still finish")
        if case .failed = SnippetScriptRunner.runNow(.init(path: "/nonexistent/x", output: .action),
                                                     input: "", in: runs).outcome {} else {
            suite.expect(false, "a missing script is a failure")
        }
        suite.expect((try? FileManager.default.contentsOfDirectory(atPath: runs.path))?.isEmpty == true,
                     "no run without a file leaves a folder behind")
    }

    private static func files(_ suite: TestSuite, root: URL) {
        let manager = FileManager.default
        let runs = root.appendingPathComponent("runs")
        let png = root.appendingPathComponent("own.png")
        let pngBytes = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==")!
        try? pngBytes.write(to: png)
        func run(_ body: String) -> (file: SnippetScriptFile?, folder: URL?) {
            let result = SnippetScriptRunner.runNow(.init(path: script(body, in: root), output: .file),
                                                    input: "", in: runs)
            guard case .file(let file) = result.outcome else { return (nil, result.folder) }
            return (file, result.folder)
        }

        let created = run("cp '\(png.path)' \"$VORSSAINT_SNIPPET_DIR/card.png\"; echo \"$VORSSAINT_SNIPPET_DIR/card.png\"")
        let mode = created.folder.flatMap {
            try? manager.attributesOfItem(atPath: $0.path)[.posixPermissions] as? Int
        }
        suite.expect(created.folder != nil && mode == 0o700 && created.file.map { manager.fileExists(atPath: $0.url.path) } == true,
                     "a file made in the private folder is still there to paste, readable by its owner only")
        suite.expect(created.file?.imageData?.data == pngBytes && created.file?.imageData?.type == "public.png",
                     "a picture also travels as the bytes the script wrote")
        created.folder.map { try? manager.removeItem(at: $0) }

        let foreign = run("echo '\(png.path)'")
        suite.expect(foreign.file?.url.lastPathComponent == "own.png" && foreign.folder == nil,
                     "a file from anywhere else is inserted and never put up for deletion")
        let linked = run("ln -s '\(png.path)' \"$VORSSAINT_SNIPPET_DIR/l.png\"; echo \"$VORSSAINT_SNIPPET_DIR/l.png\"")
        suite.expect(linked.file?.url.lastPathComponent == "own.png" && linked.folder == nil,
                     "a link in the private folder stands for the file it points to")
        _ = run("d=$VORSSAINT_SNIPPET_DIR; rmdir \"$d\"; ln -s '\(root.path)' \"$d\"; exit 1")
        suite.expect((try? Data(contentsOf: png)) == pngBytes,
                     "a folder swapped for a link is removed as a link, with nothing behind it touched")

        try? Data().write(to: root.appendingPathComponent("empty"))
        for body in ["echo card.png", "echo '\(root.path)'", "echo '\(root.path)/missing'", "echo '\(root.path)/empty'",
                     "echo '\(png.path)'; echo '\(png.path)'", ":", "mkfifo '\(root.path)/pipe'; echo '\(root.path)/pipe'"] {
            suite.expect(run(body).file == nil, "only the full path of one file with content is accepted: \(body)")
        }
        suite.expect((try? manager.contentsOfDirectory(atPath: runs.path))?.isEmpty == true,
                     "a run whose folder is not needed removes it at once")
    }

    private static func expiry(_ suite: TestSuite, root: URL) {
        let manager = FileManager.default
        let parent = root.appendingPathComponent("expiry")
        let run = parent.appendingPathComponent(UUID().uuidString), other = parent.appendingPathComponent("keep")
        for folder in [run, other] { try? manager.createDirectory(at: folder, withIntermediateDirectories: true) }
        let foreign = parent.appendingPathComponent(UUID().uuidString)
        try? Data("keep".utf8).write(to: foreign)
        let link = root.appendingPathComponent("linked-cache")
        try? manager.createSymbolicLink(at: link, withDestinationURL: parent)
        let lifetime = SnippetScriptRunner.fileLifetime
        SnippetScriptRunner.removeExpiredFolders(in: link, now: Date().addingTimeInterval(lifetime + 60))
        suite.expect(manager.fileExists(atPath: run.path), "a linked cache cannot redirect cleanup")
        SnippetScriptRunner.removeExpiredFolders(in: parent, now: Date().addingTimeInterval(lifetime - 60))
        suite.expect(manager.fileExists(atPath: run.path), "a pasted file outlives a message that is sent later the same day")
        SnippetScriptRunner.removeExpiredFolders(in: parent, now: Date().addingTimeInterval(lifetime + 60))
        suite.expect(!manager.fileExists(atPath: run.path) && manager.fileExists(atPath: other.path)
                     && manager.fileExists(atPath: foreign.path),
                     "an earlier session's folder goes after a day, and nothing else does")
    }
}
