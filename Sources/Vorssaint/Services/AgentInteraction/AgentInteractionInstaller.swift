// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

protocol AgentInteractionInstalling {
    var isInstalled: Bool { get }
    func install() throws
    func uninstall() throws
}

extension AgentProvider {
    var supportsSessionSetup: Bool { self == .claude || self == .codex || self == .opencode }

    /// Called only when the user enables monitoring or requests setup in Settings.
    /// Desktop monitoring can operate even if the CLI configuration needs repair.
    func configureSessions(using installer: any AgentInteractionInstalling, in defaults: UserDefaults = .standard) throws {
        guard supportsSessionSetup else { return }
        if self == .claude && !defaults.bool(forKey: DefaultsKey.notchAgentsClaudeDesktop) {
            defaults.set(true, forKey: DefaultsKey.notchAgentsClaudeDesktop)
        }
        if !installer.isInstalled { try installer.install() }
    }
}

/// Installation is an explicit settings action. It never replaces somebody
/// else's hooks or writes session content; removal matches our exact command.
struct AgentInteractionInstaller: AgentInteractionInstalling {
    let home: URL
    let helper: URL
    let provider: AgentProvider
    let configurationDirectory: URL?
    let hookEvents: [(String, String?)]
    var directory: URL { AgentInteractionPaths.directory(home: home) }
    var installedHelper: URL { directory.appendingPathComponent("vorssaint-agent-hook-\(AgentInteractionPaths.variant)") }
    var settings: URL {
        let root = configurationDirectory ?? home.appendingPathComponent(provider == .codex ? ".codex" : ".claude")
        return root.appendingPathComponent(provider == .codex ? "hooks.json" : "settings.json")
    }
    var command: String {
        Self.quote(installedHelper.path) + " --socket " + Self.quote(AgentInteractionPaths.socket(in: directory).path)
            + (provider == .claude ? "" : " --provider " + provider.rawValue)
    }

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser,
         helper: URL = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/vorssaint-agent-hook"),
         provider: AgentProvider = .claude, configurationDirectory: URL? = nil,
         hookEvents: [(String, String?)]? = nil) {
        self.home = home
        self.helper = helper
        self.provider = provider
        self.configurationDirectory = configurationDirectory
        self.hookEvents = hookEvents ?? (provider == .codex ? AgentCodexHooks.events : Self.events)
    }

    var isInstalled: Bool {
        guard let value = try? readSettings() else { return false }
        return hookEvents.allSatisfy { event, matcher in
            let groups = (value["hooks"] as? [String: Any])?[event] as? [[String: Any]] ?? []
            return groups.contains { group in
                (group["matcher"] as? String) == matcher
                    && (group["hooks"] as? [[String: Any]] ?? []).contains { $0["command"] as? String == command }
            }
        } && FileManager.default.isExecutableFile(atPath: installedHelper.path)
    }

    func install() throws {
        let existing = try readConfiguration()
        guard FileManager.default.isExecutableFile(atPath: helper.path) else { throw AgentInteractionError.helperMissing }
        try AgentInteractionPaths.prepareDirectory(directory)
        var info = stat()
        if lstat(installedHelper.path, &info) == 0 {
            guard info.st_uid == getuid(), info.st_mode & S_IFMT == S_IFREG else { throw AgentInteractionError.unsafePath }
        } else if errno != ENOENT { throw AgentInteractionError.unsafePath }
        let staged = directory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: staged) }
        try FileManager.default.copyItem(at: helper, to: staged)
        guard chmod(staged.path, 0o700) == 0, rename(staged.path, installedHelper.path) == 0 else {
            throw AgentInteractionError.unsafePath
        }
        if provider == .codex, let configurationDirectory,
           configurationDirectory.standardizedFileURL != home.appendingPathComponent(".codex", isDirectory: true).standardizedFileURL {
            try AgentProviderInstallation.recordCodexHome(configurationDirectory, in: directory)
        }
        try writeSettings(Self.updating(existing.value, command: command, installed: true, events: hookEvents), expectedData: existing.data)
    }

    func uninstall() throws {
        let existing = try readConfiguration()
        guard existing.data != nil else { return }
        let updated = try Self.updating(existing.value, command: command, installed: false, events: hookEvents)
        guard !NSDictionary(dictionary: existing.value).isEqual(to: updated) else { return }
        try writeSettings(updated, expectedData: existing.data)
        // Leave the small helper in place: an already-running Claude process
        // may have cached the hook command. With the service off it returns {}.
    }

    static let events: [(String, String?)] = [
        ("PermissionRequest", nil), ("SessionStart", nil), ("PreToolUse", nil),
        ("Notification", "permission_prompt|idle_prompt"),
        ("UserPromptSubmit", nil), ("PostToolUse", nil), ("PostToolUseFailure", nil),
        ("Stop", nil), ("StopFailure", nil), ("SubagentStop", nil), ("SessionEnd", nil)
    ]

    static func updating(_ original: [String: Any], command: String, installed: Bool,
                         events: [(String, String?)] = Self.events) throws -> [String: Any] {
        var result = original
        guard original["hooks"] == nil || original["hooks"] is [String: Any] else {
            if !installed { return original }
            throw AgentInteractionError.invalidConfiguration
        }
        var hooks = original["hooks"] as? [String: Any] ?? [:]
        var removed = false
        for (event, matcher) in events {
            guard hooks[event] == nil || hooks[event] is [[String: Any]] else {
                if !installed { continue }
                throw AgentInteractionError.invalidConfiguration
            }
            var removedFromEvent = false
            var groups: [[String: Any]] = []
            for var group in hooks[event] as? [[String: Any]] ?? [] {
                guard let entries = group["hooks"] as? [[String: Any]] else {
                    if !installed { groups.append(group); continue }
                    throw AgentInteractionError.invalidConfiguration
                }
                let kept = entries.filter { $0["command"] as? String != command }
                if kept.count != entries.count { removedFromEvent = true }
                if !kept.isEmpty || entries.isEmpty { group["hooks"] = kept; groups.append(group) }
            }
            if installed {
                var group: [String: Any] = ["hooks": [["type": "command", "command": command, "timeout": 3]]]
                if let matcher { group["matcher"] = matcher }
                groups.append(group)
            } else if removedFromEvent {
                removed = true
            } else {
                continue
            }
            if groups.isEmpty { hooks.removeValue(forKey: event) } else { hooks[event] = groups }
        }
        if !installed && !removed { return original }
        if hooks.isEmpty { result.removeValue(forKey: "hooks") } else { result["hooks"] = hooks }
        return result
    }

    private func readSettings() throws -> [String: Any] {
        try readConfiguration().value
    }

    private func readConfiguration() throws -> (value: [String: Any], data: Data?) {
        try checkConfigurationPath()
        var info = stat()
        if lstat(settings.path, &info) != 0 {
            guard errno == ENOENT else { throw AgentInteractionError.invalidConfiguration }
            return ([:], nil)
        }
        guard info.st_size <= 2 * 1024 * 1024,
              let data = try? Data(contentsOf: settings),
              let value = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw AgentInteractionError.invalidConfiguration
        }
        return (value, data)
    }

    private func checkConfigurationPath() throws {
        for (url, directory) in [(settings.deletingLastPathComponent(), true), (settings, false)] {
            var info = stat()
            if lstat(url.path, &info) == 0 {
                guard info.st_uid == getuid(), info.st_mode & S_IFMT == (directory ? S_IFDIR : S_IFREG) else {
                    throw AgentInteractionError.invalidConfiguration
                }
            } else if errno != ENOENT { throw AgentInteractionError.invalidConfiguration }
        }
    }

    func writeSettings(_ value: [String: Any], expectedData: Data?) throws {
        try checkConfigurationPath()
        let folder = settings.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: folder.path) {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                                   attributes: [.posixPermissions: 0o700])
        }
        let data = try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        var info = stat()
        let permissions = lstat(settings.path, &info) == 0 ? info.st_mode & 0o777 : 0o600
        let staged = folder.appendingPathComponent(".vorssaint-hooks-\(UUID().uuidString).tmp")
        defer { try? FileManager.default.removeItem(at: staged) }
        guard FileManager.default.createFile(atPath: staged.path, contents: data, attributes: [.posixPermissions: permissions]) else {
            throw AgentInteractionError.invalidConfiguration
        }
        // Claude and other hook managers can save settings while installation
        // copies the helper. Refuse a stale merge rather than overwrite them.
        try checkConfigurationPath()
        let current = try readConfiguration().data
        guard current == expectedData, rename(staged.path, settings.path) == 0 else {
            throw AgentInteractionError.invalidConfiguration
        }
    }

    private static func quote(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }
}
