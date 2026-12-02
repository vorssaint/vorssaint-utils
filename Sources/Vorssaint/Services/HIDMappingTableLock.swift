// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

/// Serialises every read-modify-write of the keyboard mapping table.
///
/// The Super Key and Keyboard Layers each read the whole `UserKeyMapping`
/// table, change their own entries and write it all back, from their own
/// queues and from their crash guards, which are separate processes. Without
/// one lock the last writer silently restores an entry the other just took
/// out, and a key is left mapped to nothing. `flock` on one file excludes
/// threads in this process (each call opens its own descriptor) and the guard
/// processes alike, and the kernel drops it if a holder dies.
enum HIDMappingTableLock {
    private static let url: URL? = {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        else { return nil }
        let folder = caches.appendingPathComponent(Bundle.main.bundleIdentifier ?? "vorssaint", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("hid-key-mapping.lock")
    }()

    /// Runs `body` holding the lock. If the lock file cannot be opened the body
    /// still runs: refusing would strand a mapping, which is worse than a race.
    static func withLock<T>(_ body: () -> T) -> T {
        guard let path = url?.path else { return body() }
        let descriptor = open(path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { return body() }
        defer { close(descriptor) }
        while flock(descriptor, LOCK_EX) != 0, errno == EINTR {}
        defer { flock(descriptor, LOCK_UN) }
        return body()
    }
}
