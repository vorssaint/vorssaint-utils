// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

/// Small filesystem primitives shared by the Cursor hook and Copilot extension
/// installers. Only owned regular files and real directories are accepted.
enum AgentProviderInstallation {
    static func checked(_ url: URL, directory: Bool) throws {
        var info = stat()
        if lstat(url.path, &info) == 0 {
            guard info.st_uid == getuid(), info.st_mode & S_IFMT == (directory ? S_IFDIR : S_IFREG) else {
                throw AgentInteractionError.unsafePath
            }
        } else if errno != ENOENT { throw AgentInteractionError.unsafePath }
    }

    static func directory(_ url: URL, below home: URL, create: Bool) throws {
        guard url.standardizedFileURL.path.hasPrefix(home.standardizedFileURL.path + "/") else {
            throw AgentInteractionError.unsafePath
        }
        if url.deletingLastPathComponent().standardizedFileURL.path != home.standardizedFileURL.path {
            try directory(url.deletingLastPathComponent(), below: home, create: create)
        }
        try checked(url, directory: true)
        if create && !FileManager.default.fileExists(atPath: url.path) {
            guard mkdir(url.path, 0o700) == 0 else { throw AgentInteractionError.unsafePath }
        }
    }

    static func read(_ url: URL) throws -> Data? {
        try checked(url, directory: false)
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return nil }
        guard info.st_size <= 2 * 1024 * 1024 else { throw AgentInteractionError.invalidConfiguration }
        return try Data(contentsOf: url)
    }

    static func write(_ data: Data, to url: URL, expected: Data?, permissions: mode_t = 0o600) throws {
        try checked(url.deletingLastPathComponent(), directory: true)
        try checked(url, directory: false)
        let staged = url.deletingLastPathComponent().appendingPathComponent(".vorssaint-\(UUID().uuidString).tmp")
        defer { try? FileManager.default.removeItem(at: staged) }
        guard FileManager.default.createFile(atPath: staged.path, contents: data, attributes: [.posixPermissions: Int(permissions)]) else {
            throw AgentInteractionError.unsafePath
        }
        guard try read(url) == expected, rename(staged.path, url.path) == 0 else {
            throw AgentInteractionError.invalidConfiguration
        }
    }

    static func installHelper(home: URL, helper: URL) throws -> URL {
        guard FileManager.default.isExecutableFile(atPath: helper.path) else { throw AgentInteractionError.helperMissing }
        let folder = AgentInteractionPaths.directory(home: home)
        try AgentInteractionPaths.prepareDirectory(folder)
        let target = folder.appendingPathComponent("vorssaint-agent-hook-\(AgentInteractionPaths.variant)")
        let previous = try read(target)
        try write(Data(contentsOf: helper), to: target, expected: previous, permissions: 0o700)
        return target
    }

    static func json(_ data: Data?) throws -> [String: Any] {
        guard let data else { return [:] }
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw AgentInteractionError.invalidConfiguration
        }
        return object
    }

    static func data(_ value: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    static func quote(_ value: String) -> String { "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'" }
}
