// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

enum AgentProviderInteractionTests {
    private static func object(_ data: Data?) -> [String: Any] {
        guard let data else { return [:] }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }
    static func run(_ suite: TestSuite) {
        completeRemoval(suite)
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

    private static func completeRemoval(_ suite: TestSuite) {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent("vorssaint-full-removal-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: home) }
        do {
            try fm.createDirectory(at: home, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            let helper = home.appendingPathComponent("helper")
            try Data("#!/bin/sh\n".utf8).write(to: helper)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: helper.path)
            let custom = home.appendingPathComponent("custom-codex")
            let codex = AgentInteractionInstaller(home: home, helper: helper, provider: .codex, configurationDirectory: custom)
            let claude = AgentInteractionInstaller(home: home, helper: helper)
            let cursor = AgentCursorInstaller(home: home, helper: helper)
            let copilot = AgentCopilotInstaller(home: home, helper: helper, extensionSource: helper)
            let openCode = AgentOpenCodeInstaller(home: home, helper: helper, plugin: helper)
            try codex.install()
            try claude.install()
            try cursor.install()
            try copilot.install()
            try openCode.install()
            let otherVariant = AgentInteractionPaths.variant == "release" ? "developer" : "release"
            let otherHelper = claude.directory.appendingPathComponent("vorssaint-agent-hook-" + otherVariant)
            try Data("keep".utf8).write(to: otherHelper)
            let otherCommand = claude.command.replacingOccurrences(of: AgentInteractionPaths.variant, with: otherVariant)
            let data = try Data(contentsOf: claude.settings)
            let withOther = try AgentInteractionInstaller.updating(object(data), command: otherCommand, installed: true)
            try claude.writeSettings(withOther, expectedData: data)
            let defaultCodex = AgentInteractionInstaller(home: home, provider: .codex)
            try fm.createDirectory(at: defaultCodex.settings.deletingLastPathComponent(), withIntermediateDirectories: false)
            let untouched = Data("{ \"hooks\": {}, \"custom\": true }\n".utf8)
            try untouched.write(to: defaultCodex.settings)
            let lock = claude.directory.appendingPathComponent("\(AgentInteractionPaths.variant).lock")
            let fd = Darwin.open(lock.path, O_CREAT | O_RDWR, 0o600)
            guard fd >= 0 else { throw AgentInteractionError.unsafePath }
            defer { Darwin.close(fd) }
            guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw AgentInteractionError.unsafePath }
            do {
                try AgentProviderInstallation.removeForUninstall(home: home, environment: [:])
                suite.expect(false, "cleanup detached another running copy")
            } catch AgentInteractionError.alreadyRunning {
                suite.expect(claude.isInstalled, "a running instance keeps its registrations and runtime files")
            }
            flock(fd, LOCK_UN)
            try AgentProviderInstallation.removeForUninstall(home: home, environment: [:])
            let remaining = try Data(contentsOf: claude.settings)
            suite.expect(String(decoding: remaining, as: UTF8.self).contains(otherCommand)
                         && !String(decoding: remaining, as: UTF8.self).contains(claude.command)
                         && (try? String(contentsOf: otherHelper, encoding: .utf8)) == "keep",
                         "full removal keeps the other variant's hook and helper")
            let codexData = try Data(contentsOf: codex.settings)
            suite.expect((try? Data(contentsOf: defaultCodex.settings)) == untouched && !fm.fileExists(atPath: lock.path),
                         "cleanup preserves unrelated hook files byte for byte and removes the released lock")
            suite.expect(object(codexData)["hooks"] == nil && !fm.fileExists(atPath: claude.installedHelper.path)
                         && !fm.fileExists(atPath: openCode.installedModule.path)
                         && !fm.fileExists(atPath: openCode.legacyPlugin.path)
                         && !fm.fileExists(atPath: copilot.entry.path) && !cursor.isInstalled,
                         "full removal detaches all providers including the previously installed custom Codex home")
            try AgentProviderInstallation.removeForUninstall(home: home, environment: [:])
            suite.expect((try? Data(contentsOf: claude.settings)) == remaining, "repeated cleanup preserves unrelated configuration bytes")
        } catch { suite.expect(false, "full agent removal fixture: \(error)") }
    }
}
