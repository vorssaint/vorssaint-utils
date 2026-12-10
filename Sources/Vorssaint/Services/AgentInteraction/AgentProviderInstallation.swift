// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

/// Small filesystem primitives shared by the Cursor hook and Copilot extension
/// installers. Only owned regular files and real directories are accepted.
enum AgentProviderInstallation {
    private static func codexHomesFile(in directory: URL) -> URL {
        directory.appendingPathComponent("codex-homes-\(AgentInteractionPaths.variant).json")
    }

    private static func codexHomes(from data: Data?) throws -> [String] {
        guard let data else { return [] }
        let paths = try JSONDecoder().decode([String].self, from: data)
        guard paths.allSatisfy({ $0.hasPrefix("/") }) else { throw AgentInteractionError.invalidConfiguration }
        return paths
    }

    /// The app can be uninstalled from a process with a different CODEX_HOME.
    static func recordCodexHome(_ home: URL, in directory: URL) throws {
        let file = codexHomesFile(in: directory)
        let old = try read(file)
        let paths = try codexHomes(from: old)
        let path = home.standardizedFileURL.path
        guard !paths.contains(path) else { return }
        try write(JSONEncoder().encode(paths + [path]), to: file, expected: old)
    }

    /// Every provider installs the variant helper before writing any registration.
    /// Individual provider removals keep it for running clients. Full removal also
    /// removes the private runtime files after all registrations have been detached.
    static func removeForUninstall(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                                   environment: [String: String] = ProcessInfo.processInfo.environment) throws {
        let directory = AgentInteractionPaths.directory(home: home)
        var info = stat()
        guard lstat(directory.path, &info) == 0 else {
            if errno == ENOENT { return }
            throw AgentInteractionError.unsafePath
        }
        try AgentInteractionPaths.prepareDirectory(directory)
        let variant = AgentInteractionPaths.variant
        let lock = directory.appendingPathComponent("\(variant).lock")
        try checked(lock, directory: false)
        let fd = Darwin.open(lock.path, O_RDWR | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 || errno == ENOENT else { throw AgentInteractionError.unsafePath }
        defer { if fd >= 0 { Darwin.close(fd) } }
        if fd >= 0, flock(fd, LOCK_EX | LOCK_NB) != 0 { throw AgentInteractionError.alreadyRunning }

        let claude = AgentInteractionInstaller(home: home)
        let openCode = AgentOpenCodeInstaller(home: home)
        let homesFile = codexHomesFile(in: directory)
        let files = [claude.installedHelper, openCode.installedModule, homesFile]
        for file in files { try checked(file, directory: false) }
        if files.contains(where: { FileManager.default.fileExists(atPath: $0.path) }) {
            try claude.uninstall()
            var homes = Set(try codexHomes(from: read(homesFile)))
            homes.insert(home.appendingPathComponent(".codex").path)
            if let path = environment["CODEX_HOME"], path.hasPrefix("/") { homes.insert(path) }
            for path in homes {
                try AgentInteractionInstaller(home: home, provider: .codex, configurationDirectory: URL(fileURLWithPath: path)).uninstall()
            }
            try AgentCursorInstaller(home: home).uninstall()
            let copilot = AgentCopilotInstaller(home: home)
            if FileManager.default.fileExists(atPath: copilot.configuration.path) {
                try copilot.uninstall()
            }
            if FileManager.default.fileExists(atPath: openCode.installedModule.path)
                || FileManager.default.fileExists(atPath: openCode.legacyPlugin.path) {
                try openCode.uninstall()
                try openCode.removeCachedModule()
            }
        }
        let socket = AgentInteractionPaths.socket(in: directory)
        if lstat(socket.path, &info) == 0 {
            guard info.st_uid == getuid(), info.st_mode & S_IFMT == S_IFSOCK else { throw AgentInteractionError.unsafePath }
            try FileManager.default.removeItem(at: socket)
        } else if errno != ENOENT { throw AgentInteractionError.unsafePath }
        // unlink never recurses into a directory, even if an entry changed.
        for file in [claude.installedHelper, homesFile, lock] {
            if unlink(file.path) != 0, errno != ENOENT { throw AgentInteractionError.unsafePath }
        }
        if rmdir(directory.path) != 0, errno != ENOTEMPTY && errno != ENOENT { throw AgentInteractionError.unsafePath }
    }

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
