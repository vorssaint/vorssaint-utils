// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

/// A Claude Code configuration directory, already set up by its owner.
/// An empty path keeps Claude's usual login: explicitly setting its default
/// directory would select a different Keychain entry and .claude.json file.
struct ClaudeAccountProfile: Equatable, Identifiable {
    var directory = ""
    var id: String { directory }
    var isDefault: Bool { directory.isEmpty }

    struct Identity: Equatable {
        let account: String?
        let email: String?
        let organization: String?
    }

    struct Reading: Equatable {
        var identity: Identity?
        var plan: AgentPlan?
        var usageFetched: Date?
        var rejected = false
        fileprivate var version: FileVersion?
    }

    /// Compare the actual file descriptor, including replacements and
    /// permission changes that preserve the content modification date.
    struct FileVersion: Equatable {
        private let device: dev_t
        private let inode: ino_t
        private let modifiedSeconds, modifiedNanoseconds: Int
        private let changedSeconds, changedNanoseconds: Int

        init(_ info: stat) {
            device = info.st_dev
            inode = info.st_ino
            modifiedSeconds = info.st_mtimespec.tv_sec
            modifiedNanoseconds = info.st_mtimespec.tv_nsec
            changedSeconds = info.st_ctimespec.tv_sec
            changedNanoseconds = info.st_ctimespec.tv_nsec
        }
    }

    static func selected(in defaults: UserDefaults = .standard) -> Self {
        Self(directory: defaults.string(forKey: DefaultsKey.notchAgentsClaudeProfile) ?? "")
    }

    func configurationURL(home: URL) -> URL {
        isDefault ? home.appending(path: ".claude", directoryHint: .isDirectory)
            : URL(fileURLWithPath: directory, isDirectory: true)
    }

    func profileURL(home: URL) -> URL {
        (isDefault ? home : configurationURL(home: home)).appending(path: ".claude.json")
    }

    /// Hold the verified directory open so a rename cannot redirect a lookup
    /// or an enumeration through a replacement link.
    private static func openDirectory(_ path: String, in parent: Int32 = AT_FDCWD, listing: Bool = false) -> Int32? {
        let mode = listing ? O_RDONLY : O_EVTONLY
        let fd = openat(parent, path, mode | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == getuid(), info.st_mode & 0o022 == 0 else {
            close(fd)
            return nil
        }
        return fd
    }

    /// The home itself may have a symlink in its path. Only resolve that
    /// trusted prefix and keep the original spelling for CLAUDE_CONFIG_DIR.
    private static func openGroup(_ name: String, home: URL, listing: Bool) -> Int32? {
        guard let root = openDirectory(home.resolvingSymlinksInPath().path) else { return nil }
        defer { close(root) }
        return openDirectory(name, in: root, listing: listing)
    }

    private func openMetadataDirectory(home: URL) -> Int32? {
        if isDefault { return Self.openDirectory(home.resolvingSymlinksInPath().path) }
        guard directory.hasPrefix("/"), directory.utf8.count <= 4_096, !directory.utf8.contains(0) else { return nil }
        guard !directory.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }) else { return nil }
        let folder = configurationURL(home: home)
        let parent = folder.deletingLastPathComponent()
        // A saved selection can outlive its group. Recheck the parent on
        // every use, including when the picker hasn't run since launch.
        if parent.lastPathComponent.hasPrefix(".claude-"), parent.deletingLastPathComponent().path == home.path {
            guard let group = Self.openGroup(parent.lastPathComponent, home: home, listing: false) else { return nil }
            defer { close(group) }
            return Self.openDirectory(folder.lastPathComponent, in: group)
        }
        guard folder.path != "/", let fd = Self.openDirectory(folder.path) else { return nil }
        guard folder.resolvingSymlinksInPath() != home.resolvingSymlinksInPath() else { close(fd); return nil }
        return fd
    }

    private static func isProfile(_ info: stat) -> Bool {
        info.st_mode & S_IFMT == S_IFREG && info.st_uid == getuid()
            && info.st_mode & 0o022 == 0 && info.st_nlink == 1
    }

    private static func hasProfile(in folder: Int32) -> Bool {
        var info = stat()
        return fstatat(folder, ".claude.json", &info, AT_SYMLINK_NOFOLLOW) == 0 && isProfile(info)
    }

    /// Never silently fall back to the default account if a chosen folder
    /// disappears. Only metadata is inspected; credentials belong to Claude.
    func isAvailable(home: URL) -> Bool {
        guard !isDefault else { return true }
        guard let folder = openMetadataDirectory(home: home) else { return false }
        defer { close(folder) }
        return Self.hasProfile(in: folder)
    }

    /// Reuse even a failed parse while the same file remains unchanged.
    /// Only the counters go into the UI snapshot.
    struct StatsReading {
        let version: FileVersion
        let usage: ClaudeAllTimeUsage?
    }

    /// The default cache lives in ~/.claude even though the login metadata
    /// lives directly in the home directory. Neither logs nor a login are
    /// required there. Explicit selections still need their profile marker.
    func readStatsCache(home: URL, reusing cached: StatsReading? = nil) -> StatsReading? {
        let folder = isDefault ? Self.openGroup(".claude", home: home, listing: false) : openMetadataDirectory(home: home)
        guard let folder else { return nil }
        defer { close(folder) }
        guard isDefault || Self.hasProfile(in: folder) else { return nil }
        let limit = 4 << 20
        var info = stat()
        guard fstatat(folder, "stats-cache.json", &info, AT_SYMLINK_NOFOLLOW) == 0, Self.isProfile(info) else { return nil }
        let fd = openat(folder, "stats-cache.json", O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        guard fstat(fd, &info) == 0, Self.isProfile(info), info.st_size > 0, info.st_size <= limit else { return nil }
        let version = FileVersion(info)
        if let cached, cached.version == version { return cached }
        guard let data = try? FileHandle(fileDescriptor: fd, closeOnDealloc: false).read(upToCount: limit + 1),
              data.count == info.st_size, data.count <= limit,
              fstat(fd, &info) == 0, FileVersion(info) == version else { return nil }
        return StatsReading(version: version, usage: ClaudeAllTimeUsage.decode(data))
    }

    func logURLs(home: URL) -> [URL] {
        guard isAvailable(home: home) else { return [] }
        let folders = isDefault ? [home.appending(path: ".claude"), home.appending(path: ".config/claude")]
            : [configurationURL(home: home)]
        return folders.map { $0.appending(path: "projects", directoryHint: .isDirectory) }
    }

    /// Only account metadata and the usage timestamp survive decoding, in
    /// memory. No email, account identifier or token enters the usage archive.
    func read(home: URL, reusing cached: Reading? = nil) -> Reading {
        let limit = 4 << 20
        let rejected = Reading(rejected: true)
        guard let folder = openMetadataDirectory(home: home) else { return rejected }
        defer { close(folder) }
        var info = stat()
        guard fstatat(folder, ".claude.json", &info, AT_SYMLINK_NOFOLLOW) == 0 else {
            // Desktop can be the only source when the default login is absent.
            return errno == ENOENT && isDefault ? Reading() : rejected
        }
        // People who keep their dotfiles in one place link the default login's
        // file there, and Claude follows the link. It sits in a home only its
        // owner can change, and the file it leads to is checked once open. A
        // chosen folder never follows one, or it could pass for the default.
        let isLinked = isDefault && info.st_mode & S_IFMT == S_IFLNK
        guard isLinked || Self.isProfile(info) else { return rejected }
        // The picker reads metadata after discovery. Revalidate the file
        // actually opened instead of following a path that could have changed.
        let fd = openat(folder, ".claude.json", O_RDONLY | O_NONBLOCK | O_CLOEXEC | (isLinked ? 0 : O_NOFOLLOW))
        guard fd >= 0 else { return rejected }
        defer { close(fd) }
        guard fstat(fd, &info) == 0, Self.isProfile(info), info.st_size <= limit else { return rejected }
        let version = FileVersion(info)
        if let cached, cached.version == version { return cached }
        guard let data = try? FileHandle(fileDescriptor: fd, closeOnDealloc: false).read(upToCount: limit + 1),
              data.count == info.st_size, data.count <= limit else { return rejected }
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return Reading(rejected: true, version: version)
        }
        let account = json["oauthAccount"] as? [String: Any]
        // Only an absent or null account means signed out. An unknown
        // account format cannot authorize another organization's history.
        if let value = json["oauthAccount"], !(value is NSNull), account == nil {
            return Reading(rejected: true, version: version)
        }
        let identity = account.map {
            Identity(account: Self.text($0["accountUuid"]), email: Self.text($0["emailAddress"]),
                     organization: Self.text($0["organizationUuid"]))
        }
        let plan = account.flatMap {
            AgentPlans.claude(organizationType: $0["organizationType"] as? String,
                             rateLimitTier: $0["organizationRateLimitTier"] as? String ?? $0["userRateLimitTier"] as? String)
        }
        let fetched = (json["cachedUsageUtilization"] as? [String: Any])?["fetchedAtMs"] as? NSNumber
        let date = fetched.flatMap { value -> Date? in
            guard CFGetTypeID(value) != CFBooleanGetTypeID(), value.doubleValue.isFinite, value.doubleValue > 0 else { return nil }
            return Date(timeIntervalSince1970: value.doubleValue / 1_000)
        }
        return Reading(identity: identity, plan: plan, usageFetched: date, version: version)
    }

    func name(defaultName: String) -> String {
        guard !isDefault else { return defaultName }
        let name = URL(fileURLWithPath: directory).lastPathComponent
        return String((name.hasPrefix(".claude-") ? String(name.dropFirst(8)) : name).prefix(80))
    }

    /// Common profile locations only; arbitrary folders are chosen explicitly.
    static func discover(home: URL) -> [Self] {
        let limit = 32
        let names = (try? FileManager.default.contentsOfDirectory(atPath: home.path)) ?? []
        let direct = (names.filter { $0 == ".claude" || $0.hasPrefix(".claude-") } + [".config/claude"])
            .sorted().prefix(limit).map { home.appending(path: $0, directoryHint: .isDirectory) }
        // Reserve the existing choices before filling spare slots with logins
        // from one level below a group. Only available accounts count.
        var found = direct.map { Self(directory: $0.path) }.filter { $0.isAvailable(home: home) }
        for group in direct where group.lastPathComponent.hasPrefix(".claude-") {
            guard found.count < limit else { break }
            found += grouped(in: group, home: home, limit: limit - found.count)
        }
        return found.sorted { $0.directory < $1.directory }
    }

    private static func grouped(in folder: URL, home: URL, limit: Int) -> [Self] {
        guard let fd = openGroup(folder.lastPathComponent, home: home, listing: true) else { return [] }
        // Only an absent marker permits a search. A link, invalid profile
        // or lookup error must never turn an account into a group.
        var info = stat()
        guard fstatat(fd, ".claude.json", &info, AT_SYMLINK_NOFOLLOW) != 0, errno == ENOENT,
              let stream = fdopendir(fd) else { close(fd); return [] }
        defer { closedir(stream) }
        // Bound enumeration and child lookups. A partial listing would make
        // the set of accounts depend on filesystem order, so skip that group.
        var remainingEntries = 128
        var names: [String] = []
        while true {
            errno = 0
            guard let entry = readdir(stream) else {
                guard errno == 0 else { return [] }
                break
            }
            let length = Int(entry.pointee.d_namlen)
            let name = withUnsafeBytes(of: &entry.pointee.d_name) { String(bytes: $0.prefix(length), encoding: .utf8) }
            if name == "." || name == ".." { continue }
            guard remainingEntries > 0 else { return [] }
            remainingEntries -= 1
            let type = Int32(entry.pointee.d_type)
            guard type == DT_DIR || type == DT_UNKNOWN else { continue }
            if let name, !name.hasPrefix(".") { names.append(name) }
        }
        var found: [Self] = []
        for name in names.sorted() {
            guard let child = openDirectory(name, in: dirfd(stream)) else { continue }
            defer { close(child) }
            guard hasProfile(in: child) else { continue }
            found.append(Self(directory: folder.appending(path: name, directoryHint: .isDirectory).path))
            if found.count == limit { break }
        }
        return found
    }

    private static func text(_ value: Any?) -> String? {
        guard let value = value as? String else { return nil }
        let clean = value.components(separatedBy: .controlCharacters).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? nil : String(clean.prefix(254))
    }
}
