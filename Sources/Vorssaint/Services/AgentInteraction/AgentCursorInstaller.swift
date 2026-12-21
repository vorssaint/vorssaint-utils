// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct AgentCursorInstaller {
    let home: URL
    let helper: URL
    var settings: URL { home.appendingPathComponent(".cursor/hooks.json") }
    var installedHelper: URL {
        AgentInteractionPaths.directory(home: home).appendingPathComponent("vorssaint-agent-hook-\(AgentInteractionPaths.variant)")
    }
    static let events = ["sessionStart", "beforeSubmitPrompt", "preToolUse", "postToolUse", "postToolUseFailure", "stop", "sessionEnd"]

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser,
         helper: URL = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/vorssaint-agent-hook")) {
        self.home = home
        self.helper = helper
    }

    func command(_ event: String) -> String {
        let socket = AgentInteractionPaths.socket(in: AgentInteractionPaths.directory(home: home))
        return AgentProviderInstallation.quote(installedHelper.path) + " --socket " + AgentProviderInstallation.quote(socket.path)
            + " --provider cursor --event " + AgentProviderInstallation.quote(event)
    }

    var isInstalled: Bool {
        guard let configuration = try? read(), let hooks = configuration.value["hooks"] as? [String: [[String: Any]]] else { return false }
        return Self.events.allSatisfy { event in hooks[event]?.contains { $0["command"] as? String == command(event) } == true }
            && FileManager.default.isExecutableFile(atPath: installedHelper.path)
    }

    func install() throws {
        let existing = try read()
        let value = try updating(existing.value, installed: true)
        _ = try AgentProviderInstallation.installHelper(home: home, helper: helper)
        try save(value, expected: existing.data)
    }

    func uninstall() throws {
        let existing = try read()
        guard existing.data != nil else { return }
        guard let hooks = existing.value["hooks"] as? [String: Any], Self.events.contains(where: { event in
            (hooks[event] as? [[String: Any]])?.contains { $0["command"] as? String == command(event) } == true
        }) else { return }
        try save(updating(existing.value, installed: false), expected: existing.data)
    }

    func updating(_ original: [String: Any], installed: Bool) throws -> [String: Any] {
        guard original["version"] == nil || original["version"] as? Int == 1,
              original["hooks"] == nil || original["hooks"] is [String: Any] else { throw AgentInteractionError.invalidConfiguration }
        var result = original
        var hooks = original["hooks"] as? [String: Any] ?? [:]
        for event in Self.events {
            if !installed, (hooks[event] as? [[String: Any]])?.contains(where: { $0["command"] as? String == command(event) }) != true { continue }
            guard hooks[event] == nil || hooks[event] is [[String: Any]] else { throw AgentInteractionError.invalidConfiguration }
            var entries = (hooks[event] as? [[String: Any]] ?? []).filter { $0["command"] as? String != command(event) }
            if installed { entries.append(["command": command(event), "timeout": 3]) }
            if entries.isEmpty { hooks.removeValue(forKey: event) } else { hooks[event] = entries }
        }
        if installed { result["version"] = 1 }
        if hooks.isEmpty { result.removeValue(forKey: "hooks") } else { result["hooks"] = hooks }
        return result
    }

    private func read() throws -> (value: [String: Any], data: Data?) {
        try AgentProviderInstallation.directory(settings.deletingLastPathComponent(), below: home, create: false)
        let data = try AgentProviderInstallation.read(settings)
        return (try AgentProviderInstallation.json(data), data)
    }

    private func save(_ value: [String: Any], expected: Data?) throws {
        try AgentProviderInstallation.directory(settings.deletingLastPathComponent(), below: home, create: true)
        let mode = (try? FileManager.default.attributesOfItem(atPath: settings.path)[.posixPermissions] as? NSNumber)?.uint16Value ?? 0o600
        try AgentProviderInstallation.write(AgentProviderInstallation.data(value), to: settings, expected: expected, permissions: mode)
    }
}
