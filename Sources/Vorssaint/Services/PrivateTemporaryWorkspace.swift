// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

/// A crash releases the folder lock, so launch and the next use can sweep
/// abandoned files without disturbing live work in another process.
final class PrivateTemporaryWorkspace {
    /// A process without a bundle, such as the test binary, keeps its scratch
    /// under its own name instead of in the app's folder.
    static func root(_ name: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName,
                                    isDirectory: true)
            .appendingPathComponent(name, isDirectory: true)
    }

    let folder: URL
    private var lease: Int32

    init(root: URL) throws {
        let rootLease = try Self.lockRoot(root)
        defer { Darwin.close(rootLease) }
        Self.sweepUnlocked(root: root)
        folder = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        lease = Self.openLease(in: folder, create: true)
        guard lease >= 0, flock(lease, LOCK_EX | LOCK_NB) == 0 else {
            if lease >= 0 { Darwin.close(lease) }
            lease = -1
            try? FileManager.default.removeItem(at: folder)
            throw CocoaError(.fileWriteUnknown)
        }
    }

    deinit { discard() }

    func discard() {
        guard lease >= 0 else { return }
        try? Self.removeContents(in: folder, lease: lease)
        Darwin.close(lease)
        lease = -1
    }

    private static func removeContents(in folder: URL, lease: Int32) throws {
        let marker = folder.appendingPathComponent(".lease")
        var locked = stat(), current = stat()
        guard fstat(lease, &locked) == 0, lstat(marker.path, &current) == 0,
              locked.st_dev == current.st_dev, locked.st_ino == current.st_ino else { return }
        // Keep the lease discoverable until every payload is gone. A later
        // sweep can then retry an interrupted or failed removal.
        let manager = FileManager.default
        for item in try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            where item.lastPathComponent != ".lease" {
            try manager.removeItem(at: item)
        }
        try manager.removeItem(at: marker)
        _ = rmdir(folder.path)
    }

    static func sweep(root: URL) {
        guard let rootLease = try? lockRoot(root, create: false) else { return }
        defer { Darwin.close(rootLease) }
        sweepUnlocked(root: root)
    }

    private static func lockRoot(_ root: URL, create: Bool = true) throws -> Int32 {
        // The system temporary directory can have aliases, but neither of
        // the two application-owned components may redirect cleanup.
        for directory in [root.deletingLastPathComponent(), root] {
            if create, mkdir(directory.path, 0o700) != 0, errno != EEXIST {
                throw CocoaError(.fileWriteUnknown)
            }
            var info = stat()
            guard lstat(directory.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
                  info.st_uid == geteuid() else { throw CocoaError(.fileWriteNoPermission) }
        }
        if create, fchmodat(AT_FDCWD, root.path, 0o700, AT_SYMLINK_NOFOLLOW) != 0 {
            throw CocoaError(.fileWriteNoPermission)
        }
        let lease = openLease(in: root, create: create)
        // Serialize folder creation with sweeping so a new, as-yet-unlocked
        // directory can never be mistaken for an abandoned workspace.
        guard lease >= 0, flock(lease, LOCK_EX) == 0 else {
            if lease >= 0 { Darwin.close(lease) }
            throw CocoaError(.fileWriteUnknown)
        }
        return lease
    }

    private static func openLease(in folder: URL, create: Bool) -> Int32 {
        let flags = O_RDWR | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK
        let fd = Darwin.open(folder.appendingPathComponent(".lease").path,
                             create ? flags | O_CREAT : flags, 0o600)
        guard fd >= 0 else { return -1 }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == geteuid() else {
            Darwin.close(fd)
            return -1
        }
        return fd
    }

    private static func sweepUnlocked(root: URL) {
        let manager = FileManager.default
        guard let folders = try? manager.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey]) else { return }
        for folder in folders {
            guard UUID(uuidString: folder.lastPathComponent) != nil,
                  let values = try? folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                  values.isDirectory == true, values.isSymbolicLink != true else { continue }
            let lease = openLease(in: folder, create: false)
            guard lease >= 0 else {
                // A crash before lease creation can only leave an empty directory.
                _ = rmdir(folder.path)
                continue
            }
            if flock(lease, LOCK_EX | LOCK_NB) == 0 {
                try? removeContents(in: folder, lease: lease)
            }
            Darwin.close(lease)
        }
    }
}
