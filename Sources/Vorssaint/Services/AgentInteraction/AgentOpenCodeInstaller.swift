// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

/// Registers the v1 TUI plugin alongside any existing entries. Server and v2
/// TUI plugins are discovered automatically from variant-owned files.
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
    private var tuiSettings: URL { configurationDirectory.appendingPathComponent("tui.jsonc") }
    private var tuiEntry: String { "./plugins/vorssaint-\(variant)/tui-v1.js" }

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
              let shipped = try? Data(contentsOf: plugin),
              (try? Data(contentsOf: installedModule)) == Data(marker.utf8) + shipped,
              let settings = try? AgentProviderInstallation.read(tuiSettings),
              (try? OpenCodeTUISettings(settings).contains(tuiEntry)) == true,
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
        let previous = try AgentProviderInstallation.read(tuiSettings)
        let registration = try OpenCodeTUISettings(previous).changing(tuiEntry, install: true)
        try write(try Data(contentsOf: helper), to: installedHelper, mode: 0o700)
        try write(Data(marker.utf8) + module, to: installedModule)
        for (url, data) in files { try write(data, to: url) }
        if registration != previous, let registration {
            try AgentProviderInstallation.write(registration, to: tuiSettings, expected: previous)
        }
    }

    func uninstall() throws {
        try checkFolders(create: false)
        let files = try entrypoints()
        for (url, _) in files { try checkOwnedFile(url) }
        if let previous = try AgentProviderInstallation.read(tuiSettings) {
            let updated = try OpenCodeTUISettings(previous).changing(tuiEntry, install: false)
            if updated != previous {
                if let updated { try AgentProviderInstallation.write(updated, to: tuiSettings, expected: previous) }
                else {
                    guard try AgentProviderInstallation.read(tuiSettings) == previous else { throw AgentInteractionError.invalidConfiguration }
                    try FileManager.default.removeItem(at: tuiSettings)
                }
            }
        }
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
        let v1TUI = prefix + "import { setupV1TUI } from \(literal);\nexport default { id: 'vorssaint-tui-\(variant)', tui(api) { return setupV1TUI(api, \(configuration)); } };\n"
        let server = prefix + "export default { id: 'vorssaint-\(variant)', setup() {} };\n"
        let legacy = prefix + "import { setupV1 } from \(literal);\nexport default { id: 'vorssaint-legacy-\(variant)', setup() {}, server(context) { return setupV1(context, \(configuration)); } };\n"
        // V1 discovers *.js; V2 discovers directories and loads their server
        // and TUI parts. The legacy V2 setup is deliberately inert.
        return [(package.appendingPathComponent("tui.js"), Data(tui.utf8)),
                (package.appendingPathComponent("tui-v1.js"), Data(v1TUI.utf8)),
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

// OpenCode v1 merges tui.jsonc and tui.json. Change only the plugin reference
// within tui.jsonc so comments, formatting, other settings and tui.json survive.
private struct OpenCodeTUISettings {
    private static let empty = Data("// Created by Vorssaint for OpenCode TUI plugins.\n{\"plugin\":[]}\n".utf8)
    private static let insertedProperty = "/* Vorssaint OpenCode TUI */\"plugin\":["
    private let data: Data
    private let object: [String: Any]
    private let entries: [Any]

    init(_ data: Data?) throws {
        self.data = data ?? Self.empty
        guard let config = (try? JSONSerialization.jsonObject(with: self.data, options: .json5Allowed)) as? [String: Any],
              config["plugin"] == nil || config["plugin"] is [Any] else { throw AgentInteractionError.invalidConfiguration }
        object = config
        entries = config["plugin"] as? [Any] ?? []
    }

    func contains(_ entry: String) -> Bool { entries.contains { ($0 as? String) == entry } }

    func changing(_ entry: String, install: Bool) throws -> Data? {
        guard contains(entry) != install else { return data }
        guard let source = String(data: data, encoding: .utf8) else { throw AgentInteractionError.invalidConfiguration }
        // Skip whitespace/comments, and keep quoted strings (including escapes)
        // as single tokens. All offsets are UTF-16 offsets into the original.
        let tokenPattern = #""(?:\\.|[^"\\])*"|//[^\r\n]*|/\*[\s\S]*?\*/|[^\s]"#
        let text = source as NSString
        let regex = try NSRegularExpression(pattern: tokenPattern)
        let tokens = regex.matches(in: source, range: NSRange(location: 0, length: text.length)).map(\.range)
            .filter { !text.substring(with: $0).hasPrefix("/") }
        func token(_ index: Int) -> String { text.substring(with: tokens[index]) }
        func string(_ index: Int) -> String? {
            guard token(index).hasPrefix("\"") else { return nil }
            return try? JSONDecoder().decode(String.self, from: Data(token(index).utf8))
        }
        let literal = String(decoding: try JSONSerialization.data(withJSONObject: entry, options: [.fragmentsAllowed, .withoutEscapingSlashes]), as: UTF8.self)
        guard tokens.count >= 2, token(0) == "{" else { throw AgentInteractionError.invalidConfiguration }
        var depth = 0, array: Int?, arrayEnded = false, matches: [Int] = []
        for i in tokens.indices {
            let item = token(i)
            if depth == 1, i + 2 < tokens.count, item.hasPrefix("\""), token(i + 1) == ":", token(i + 2) == "[",
               string(i) == "plugin" {
                guard array == nil else { throw AgentInteractionError.invalidConfiguration }
                array = i + 2
            }
            if let array, !arrayEnded, i > array, depth == 2 {
                if item == "]" { arrayEnded = true }
                else if string(i) == entry { matches.append(i) }
            }
            if item == "[" || item == "{" { depth += 1 }
            if item == "]" || item == "}" { depth -= 1 }
        }
        let edited = NSMutableString(string: source)
        if install, let array {
            let separator = token(array + 1) == "]" ? "" : ","
            edited.insert(literal + separator, at: NSMaxRange(tokens[array]))
        } else if install {
            let separator = token(1) == "}" ? "" : ","
            edited.insert(Self.insertedProperty + literal + "]" + separator, at: NSMaxRange(tokens[0]))
        } else {
            // Remove punctuation separately to preserve intervening comments.
            var remove = Set<Int>()
            for i in matches {
                remove.insert(i)
                if token(i + 1) == "," { remove.insert(i + 1) }
                else if token(i - 1) == "," { remove.insert(i - 1) }
            }
            for i in remove.sorted(by: >) { edited.deleteCharacters(in: tokens[i]) }
        }
        // If we introduced the entire property, restore the original settings
        // after removing the last variant. Keep any user changes to the property.
        var removedProperty = false
        if !install {
            let start = NSMaxRange(tokens[0])
            let suffix = edited.substring(from: start)
            let emptyProperty = Self.insertedProperty + "]"
            if suffix.hasPrefix(emptyProperty) {
                let count = (emptyProperty as NSString).length + (suffix.hasPrefix(emptyProperty + ",") ? 1 : 0)
                edited.deleteCharacters(in: NSRange(location: start, length: count))
                removedProperty = true
            }
        }
        let result = Data((edited as String).utf8)
        var expected = object
        expected["plugin"] = install ? [entry] + entries : entries.filter { ($0 as? String) != entry }
        if removedProperty { expected.removeValue(forKey: "plugin") }
        guard let actual = (try? JSONSerialization.jsonObject(with: result, options: .json5Allowed)) as? NSDictionary,
              actual.isEqual(to: expected) else { throw AgentInteractionError.invalidConfiguration }
        return !install && result == Self.empty ? nil : result
    }
}
