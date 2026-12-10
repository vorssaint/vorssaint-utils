// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

enum AgentOpenCodeInteractionTests {
    static func run(_ suite: TestSuite) {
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
