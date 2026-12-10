// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

/// Adds only variant-owned plugin files. Existing OpenCode configuration,
/// plugins, authentication and sessions are neither rewritten nor imported.
struct AgentOpenCodeInstaller: AgentInteractionInstalling {
    let home: URL
    let helper: URL
    let plugin: URL
    let configurationDirectory: URL
    private var variant: String { AgentInteractionPaths.variant }
    private var directory: URL { AgentInteractionPaths.directory(home: home) }
    private var plugins: URL { configurationDirectory.appendingPathComponent("plugins") }
    private var package: URL { plugins.appendingPathComponent("vorssaint-\(variant)") }
    var installedHelper: URL { directory.appendingPathComponent("vorssaint-agent-hook-\(variant)") }
    var installedModule: URL { directory.appendingPathComponent("opencode-vorssaint-\(variant).mjs") }
    var legacyPlugin: URL { plugins.appendingPathComponent("vorssaint-\(variant).js") }
    private var marker: String { "// Vorssaint managed OpenCode integration: \(variant)\n" }

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser,
         helper: URL = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/vorssaint-agent-hook"),
         plugin: URL = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/opencode-vorssaint.mjs"),
         configurationDirectory: URL? = nil) {
        self.home = home
        self.helper = helper
        self.plugin = plugin
        self.configurationDirectory = configurationDirectory ?? home.appendingPathComponent(".config/opencode")
    }

    var isInstalled: Bool {
        guard (try? checkFolders(create: false)) != nil,
              FileManager.default.isExecutableFile(atPath: installedHelper.path),
              (try? Data(contentsOf: installedModule)) != nil,
              let files = try? entrypoints() else { return false }
        return files.allSatisfy { url, data in (try? Data(contentsOf: url)) == data }
    }

    func install() throws {
        guard FileManager.default.isExecutableFile(atPath: helper.path),
              let module = try? Data(contentsOf: plugin) else { throw AgentInteractionError.helperMissing }
        try AgentInteractionPaths.prepareDirectory(directory)
        try checkFolders(create: true)
        let files = try entrypoints()
        // Check every destination before copying any file. Never overwrite an
        // unrecognized plugin with a colliding name, including symbolic links.
        for (url, _) in files { try checkOwnedFile(url) }
        try checkRegularFile(installedHelper)
        try checkOwnedFile(installedModule)
        try write(try Data(contentsOf: helper), to: installedHelper, mode: 0o700)
        try write(Data(marker.utf8) + module, to: installedModule)
        for (url, data) in files { try write(data, to: url) }
    }

    func uninstall() throws {
        try checkFolders(create: false)
        let files = try entrypoints()
        for (url, _) in files { try checkOwnedFile(url) }
        for (url, _) in files.reversed() where FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        if (try? FileManager.default.contentsOfDirectory(atPath: package.path))?.isEmpty == true {
            try FileManager.default.removeItem(at: package)
        }
        // Keep the module/helper for sessions which cached their plugin import.
    }

    func removeCachedModule() throws {
        try checkOwnedFile(installedModule)
        if unlink(installedModule.path) != 0, errno != ENOENT { throw AgentInteractionError.unsafePath }
    }

    private func entrypoints() throws -> [(URL, Data)] {
        let encoded = try JSONSerialization.data(withJSONObject: [
            "helper": installedHelper.path, "socket": AgentInteractionPaths.socket(in: directory).path,
        ], options: [.sortedKeys, .withoutEscapingSlashes])
        let configuration = String(decoding: encoded, as: UTF8.self)
        let importPath = try JSONSerialization.data(withJSONObject: [installedModule.absoluteString], options: [.withoutEscapingSlashes])
        let literal = String(decoding: importPath, as: UTF8.self).dropFirst().dropLast()
        let prefix = marker + "// SPDX-License-Identifier: GPL-3.0-or-later\n"
        let tui = prefix + "import { setupV2 } from \(literal);\nexport default { id: 'vorssaint-\(variant)', setup(context) { return setupV2(context, \(configuration)); } };\n"
        let server = prefix + "export default { id: 'vorssaint-\(variant)', setup() {} };\n"
        let legacy = prefix + "import { setupV1 } from \(literal);\nexport default { id: 'vorssaint-legacy-\(variant)', setup() {}, server(context) { return setupV1(context, \(configuration)); } };\n"
        // V1 discovers *.js; V2 discovers directories and loads their server
        // and TUI parts. The legacy V2 setup is deliberately inert.
        return [(package.appendingPathComponent("tui.js"), Data(tui.utf8)),
                (package.appendingPathComponent("index.js"), Data(server.utf8)),
                (legacyPlugin, Data(legacy.utf8))]
    }

    private func checkFolders(create: Bool) throws {
        try prepareFolder(package, create: create)
    }

    private func prepareFolder(_ url: URL, create: Bool) throws {
        guard url.path == home.path || url.path.hasPrefix(home.path + "/") else { throw AgentInteractionError.unsafePath }
        if url.path != home.path { try prepareFolder(url.deletingLastPathComponent(), create: create) }
        var info = stat()
        if lstat(url.path, &info) != 0 {
            guard errno == ENOENT else { throw AgentInteractionError.unsafePath }
            guard create else { return }
            guard mkdir(url.path, 0o700) == 0, lstat(url.path, &info) == 0 else { throw AgentInteractionError.unsafePath }
        }
        guard info.st_uid == getuid(), info.st_mode & S_IFMT == S_IFDIR,
              info.st_mode & 0o022 == 0 else { throw AgentInteractionError.unsafePath }
    }

    private func checkRegularFile(_ url: URL) throws {
        var info = stat()
        if lstat(url.path, &info) == 0 {
            guard info.st_uid == getuid(), info.st_mode & S_IFMT == S_IFREG else { throw AgentInteractionError.unsafePath }
        } else if errno != ENOENT { throw AgentInteractionError.unsafePath }
    }

    private func checkOwnedFile(_ url: URL) throws {
        try checkRegularFile(url)
        if FileManager.default.fileExists(atPath: url.path) {
            guard let data = try? Data(contentsOf: url), data.starts(with: Data(marker.utf8)) else {
                throw AgentInteractionError.unsafePath
            }
        }
    }

    private func write(_ data: Data, to url: URL, mode: mode_t = 0o600) throws {
        let staged = url.deletingLastPathComponent().appendingPathComponent(".vorssaint-\(UUID().uuidString).tmp")
        defer { try? FileManager.default.removeItem(at: staged) }
        guard FileManager.default.createFile(atPath: staged.path, contents: data, attributes: [.posixPermissions: mode]),
              rename(staged.path, url.path) == 0 else { throw AgentInteractionError.unsafePath }
    }
}
