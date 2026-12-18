// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

struct FactoryResetFiles {
    let library: URL
    let temporary: URL
    let bundleID: String

    var marker: URL { library.appendingPathComponent(".\(bundleID).factory-reset") }

    private var sessionLock: URL { library.appendingPathComponent(".\(bundleID).session-lock") }

    private var ownedPaths: [URL] {
        let libraryPaths = [
            "Application Support/\(bundleID)", "Caches/\(bundleID)", "Preferences/\(bundleID).plist",
            "Saved Application State/\(bundleID).savedState", "HTTPStorages/\(bundleID)",
            "HTTPStorages/\(bundleID).binarycookies", "WebKit/\(bundleID)"
        ].map { library.appendingPathComponent($0) }
        return libraryPaths + [
            temporary.appendingPathComponent(bundleID),
            temporary.appendingPathComponent("VorssaintShelf").appendingPathComponent(bundleID)
        ]
    }

    func configurationOverlapsReset(at url: URL) throws -> Bool {
        guard try Self.itemType(at: url) != nil else { return false }
        // Check the directory holding a link as well as its target. Either
        // can sit inside the wipe set when XDG_CONFIG_HOME is customized.
        let parent = url.deletingLastPathComponent().resolvingSymlinksInPath()
        let candidates = [parent.appendingPathComponent(url.lastPathComponent), url.resolvingSymlinksInPath()]
        let byHost = library.appendingPathComponent("Preferences/ByHost").resolvingSymlinksInPath()
        if candidates.contains(where: { candidate in
            candidate.deletingLastPathComponent().standardizedFileURL == byHost.standardizedFileURL
                && ownsHostPreference(candidate.lastPathComponent)
        }) { return true }
        return (ownedPaths + [sessionLock, marker]).contains { root in
            let path = root.standardizedFileURL.resolvingSymlinksInPath().path
            return candidates.contains {
                let candidate = $0.standardizedFileURL.path
                return candidate.caseInsensitiveCompare(path) == .orderedSame
                    || candidate.lowercased().hasPrefix(path.lowercased() + "/")
            }
        }
    }

    /// A read lock covers each app's lifetime, starting before it reads its
    /// defaults. A reset upgrades its own lock before showing system prompts.
    /// POSIX record locks keep the original read lock when an upgrade fails.
    func joinSession() throws -> Int32 {
        while true {
            let fd = open(sessionLock.path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
            guard fd >= 0 else { throw Self.fileError(sessionLock) }
            do {
                try setSessionLock(fd, exclusive: false)
                try finishIfPending()
                var info = stat()
                guard fstat(fd, &info) == 0 else { throw Self.fileError(sessionLock) }
                // Cleanup may have unlinked the old session lock while this
                // launch waited. Every live app must use the same inode.
                if info.st_nlink != 0 { return fd }
                close(fd)
            } catch {
                close(fd)
                throw error
            }
        }
    }

    func setSessionLock(_ fd: Int32, exclusive: Bool) throws {
        var record = flock()
        record.l_type = Int16(exclusive ? F_WRLCK : F_RDLCK)
        record.l_whence = Int16(SEEK_SET)
        let operation = exclusive ? F_SETLK : F_SETLKW
        while fcntl(fd, operation, &record) == -1 {
            if errno != EINTR { throw Self.fileError(sessionLock) }
        }
    }

    /// The caller holds this descriptor until process exit. O_EXLOCK acquires
    /// the lock as part of creation, before a concurrent launch can see it.
    func begin() throws -> Int32 {
        let fd = open(marker.path, O_CREAT | O_EXCL | O_EXLOCK | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw Self.fileError(marker) }
        return fd
    }

    /// Called by the detached cleaner and by an ordinary launch before defaults
    /// registration. Whichever wins waits for the exiting app's final writes.
    func finishIfPending() throws {
        let fd = open(marker.path, O_RDONLY | O_EXLOCK | O_CLOEXEC | O_NOFOLLOW)
        guard fd >= 0 else {
            if errno == ENOENT { return }
            throw Self.fileError(marker)
        }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0 else { throw Self.fileError(marker) }
        guard info.st_nlink != 0 else { return } // Another cleaner finished under this lock.

        let fm = FileManager.default
        let byHost = library.appendingPathComponent("Preferences/ByHost")
        var paths = ownedPaths
        if try Self.itemType(at: byHost) != nil {
            for name in try fm.contentsOfDirectory(atPath: byHost.path) where ownsHostPreference(name) {
                paths.append(byHost.appendingPathComponent(name))
            }
        }

        // Tell cfprefsd before unlinking its files, including preferences
        // AppKit may have flushed during applicationWillTerminate.
        let domain = bundleID as CFString
        for host in [kCFPreferencesCurrentHost, kCFPreferencesAnyHost] {
            if let keys = CFPreferencesCopyKeyList(domain, kCFPreferencesCurrentUser, host) {
                CFPreferencesSetMultiple(nil, keys, domain, kCFPreferencesCurrentUser, host)
            }
            guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, host) else {
                throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: library.appendingPathComponent("Preferences").path])
            }
        }
        for path in paths where try Self.itemType(at: path) != nil {
            try fm.removeItem(at: path)
        }
        if try Self.itemType(at: sessionLock) != nil { try fm.removeItem(at: sessionLock) }
        try fm.removeItem(at: marker)
    }

    private func ownsHostPreference(_ name: String) -> Bool {
        let prefix = bundleID + "."
        let suffix = ".plist"
        guard name.hasPrefix(prefix), name.hasSuffix(suffix) else { return false }
        return UUID(uuidString: String(name.dropFirst(prefix.count).dropLast(suffix.count))) != nil
    }

    /// Move the directory entry (including a dotfiles symlink) and never
    /// overwrite an earlier backup. Missing configuration is the usual case.
    static func backUpConfiguration(at url: URL) throws -> URL? {
        guard let type = try itemType(at: url) else { return nil }
        guard type == S_IFREG || type == S_IFLNK else {
            throw CocoaError(.fileReadUnknown, userInfo: [NSFilePathErrorKey: url.path])
        }
        var backup = url.appendingPathExtension("bak")
        if try itemType(at: backup) != nil {
            backup = url.appendingPathExtension("\(UUID().uuidString).bak")
        }
        try FileManager.default.moveItem(at: url, to: backup)
        return backup
    }

    private static func itemType(at url: URL) throws -> mode_t? {
        var info = stat()
        if lstat(url.path, &info) == 0 { return info.st_mode & S_IFMT }
        if errno == ENOENT { return nil }
        throw fileError(url)
    }

    private static func fileError(_ url: URL) -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: url.path])
    }
}
