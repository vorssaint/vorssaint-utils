// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Copilot discovers personal extensions itself; no shared CLI settings are replaced.
struct AgentCopilotInstaller {
    let home: URL
    let helper: URL
    let extensionSource: URL
    var directory: URL { home.appendingPathComponent(".copilot/extensions/vorssaint-\(AgentInteractionPaths.variant)") }
    var entry: URL { directory.appendingPathComponent("extension.mjs") }
    var configuration: URL { directory.appendingPathComponent("configuration.json") }
    var installedHelper: URL {
        AgentInteractionPaths.directory(home: home).appendingPathComponent("vorssaint-agent-hook-\(AgentInteractionPaths.variant)")
    }

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser,
         helper: URL = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/vorssaint-agent-hook"),
         extensionSource: URL = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/vorssaint-copilot-extension.mjs")) {
        self.home = home
        self.helper = helper
        self.extensionSource = extensionSource
    }

    private var expectedConfiguration: [String: Any] {
        ["owner": "vorssaint", "version": 1, "helper": installedHelper.path,
         "socket": AgentInteractionPaths.socket(in: AgentInteractionPaths.directory(home: home)).path]
    }

    var isInstalled: Bool {
        guard (try? validate()) != nil,
              let config = try? AgentProviderInstallation.json(AgentProviderInstallation.read(configuration)),
              NSDictionary(dictionary: config).isEqual(to: expectedConfiguration),
              (try? AgentProviderInstallation.read(entry)) != nil else { return false }
        return FileManager.default.isExecutableFile(atPath: installedHelper.path)
    }

    func install() throws {
        try validate()
        let originalConfig = try AgentProviderInstallation.read(configuration)
        let originalEntry = try AgentProviderInstallation.read(entry)
        if originalConfig != nil || originalEntry != nil {
            guard let config = try? AgentProviderInstallation.json(originalConfig), config["owner"] as? String == "vorssaint",
                  config["version"] as? Int == 1 else { throw AgentInteractionError.invalidConfiguration }
        }
        guard let source = try? Data(contentsOf: extensionSource) else { throw AgentInteractionError.helperMissing }
        _ = try AgentProviderInstallation.installHelper(home: home, helper: helper)
        try AgentProviderInstallation.directory(directory, below: home, create: true)
        try AgentProviderInstallation.write(AgentProviderInstallation.data(expectedConfiguration), to: configuration, expected: originalConfig)
        try AgentProviderInstallation.write(source, to: entry, expected: originalEntry)
    }

    func uninstall() throws {
        try validate()
        guard let data = try AgentProviderInstallation.read(configuration) else { return }
        let config = try AgentProviderInstallation.json(data)
        guard config["owner"] as? String == "vorssaint", config["version"] as? Int == 1 else {
            throw AgentInteractionError.invalidConfiguration
        }
        // Only our two files are removed. A user's additional files are preserved.
        if try AgentProviderInstallation.read(entry) != nil { try FileManager.default.removeItem(at: entry) }
        try FileManager.default.removeItem(at: configuration)
        if (try? FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty) == true {
            try FileManager.default.removeItem(at: directory)
        }
    }

    private func validate() throws {
        try AgentProviderInstallation.directory(directory, below: home, create: false)
        try AgentProviderInstallation.checked(entry, directory: false)
        try AgentProviderInstallation.checked(configuration, directory: false)
    }
}
