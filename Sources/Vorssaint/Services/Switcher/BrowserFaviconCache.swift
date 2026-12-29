// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import CryptoKit
import Foundation
import ImageIO
import SQLite3

struct BrowserFaviconTarget: Hashable {
    let pid: pid_t
    let owner: pid_t
    let id: CGWindowID

    init?(_ window: SwitcherItem) {
        guard let id = window.windowID else { return nil }
        self.id = id
        pid = window.pid
        owner = window.windowOwnerPID
    }
}

struct BrowserFaviconResult {
    enum Status {
        case favicon, touchIcon, noPage, missing, unavailable, timeout, unreadable

        func retryDelay(attempt: Int) -> Duration {
            switch self {
            case .favicon, .touchIcon: return .seconds(3)
            case .missing: return .seconds(5)
            case .noPage, .unavailable, .timeout, .unreadable:
                return .milliseconds(500 << min(attempt, 3))
            }
        }
    }
    let status: Status
    let image: CGImage?
    let refreshStatus: Status

    init(_ status: Status, _ image: CGImage? = nil, refreshStatus: Status? = nil) {
        self.status = status
        self.refreshStatus = refreshStatus ?? status
        self.image = image
    }
}

/// Window bindings are hints. Only a confirmed page can share an
/// image across windows or recover it when a tab becomes active again.
final class BrowserFaviconHistory: @unchecked Sendable {
    private final class Binding {
        let page: SHA256.Digest?
        let titleHash: Int
        let status: BrowserFaviconResult.Status

        init(page: SHA256.Digest?, title: String, status: BrowserFaviconResult.Status) {
            self.page = page
            titleHash = title.hashValue
            self.status = status
        }
    }
    private final class Entry {
        let result: BrowserFaviconResult
        let loaded: ContinuousClock.Instant

        init(_ result: BrowserFaviconResult, now: ContinuousClock.Instant) {
            self.result = result
            loaded = now
        }

        func reusable(at now: ContinuousClock.Instant, prefetch: Bool) -> Bool {
            // Inventory polls still check AX for tab changes. Only an open
            // card refreshes a known icon or retries a recent miss promptly.
            let fresh = loaded + .seconds(300) > now
            switch result.refreshStatus {
            case .favicon, .touchIcon: return prefetch || fresh
            case .missing where result.image != nil:
                return prefetch ? fresh : loaded + .seconds(30) > now
            default: return prefetch && fresh
            }
        }
    }
    private let bindings = ThumbnailCache<BrowserFaviconTarget, Binding>(byteBudget: 128, countLimit: 128)
    private let pages = ThumbnailCache<SHA256.Digest, Entry>(byteBudget: 10 * 1024 * 1024, countLimit: 128)
    private let updates = PassthroughSubject<(target: BrowserFaviconTarget, page: SHA256.Digest?), Never>()

    func images(for target: BrowserFaviconTarget, title: String) -> AnyPublisher<BrowserFaviconResult, Never> {
        updates.compactMap { [weak self] update -> BrowserFaviconResult? in
            guard let self, update.target == target ||
                    (update.page != nil && bindings.value(for: target)?.page == update.page) else { return nil }
            return cached(target, title: title)
        }
            .removeDuplicates(by: { $0.image === $1.image && $0.status == $1.status })
            .eraseToAnyPublisher()
    }

    func cached(_ target: BrowserFaviconTarget, title: String) -> BrowserFaviconResult? {
        guard let binding = bindings.value(for: target), binding.titleHash == title.hashValue else { return nil }
        if let page = binding.page, let entry = pages.value(for: page) {
            return binding.status == .noPage ? BrowserFaviconResult(.noPage, entry.result.image) : entry.result
        }
        return binding.status == .favicon || binding.status == .touchIcon ? nil : BrowserFaviconResult(binding.status)
    }

    func update(_ target: BrowserFaviconTarget, title: String, page: String?, prefetch: Bool = false,
                now: ContinuousClock.Instant = .now, load: (String) -> BrowserFaviconResult?) -> BrowserFaviconResult? {
        let result: BrowserFaviconResult
        var refreshed: SHA256.Digest?
        if let page, !page.isEmpty {
            let digest = SHA256.hash(data: Data(page.utf8))
            let previous = pages.value(for: digest)
            if let previous, previous.reusable(at: now, prefetch: prefetch) {
                result = previous.result
            } else {
                // A cancelled load must not change the binding or notify open cards.
                guard let loaded = load(page) else { return nil }
                result = BrowserFaviconResult(loaded.status, loaded.image ?? previous?.result.image,
                                              refreshStatus: loaded.refreshStatus)
                let cost = result.image.map { Downsampler.cost(of: $0) } ?? 1
                pages.insert(Entry(result, now: now), cost: cost, for: digest)
                refreshed = digest
            }
            bindings.insert(Binding(page: digest, title: title, status: result.status), cost: 1, for: target)
        } else {
            result = BrowserFaviconResult(.noPage, cached(target, title: title)?.image)
            let old = bindings.value(for: target)
            let page = old?.titleHash == title.hashValue ? old?.page : nil
            bindings.insert(Binding(page: page, title: title, status: .noPage), cost: 1, for: target)
        }
        updates.send((target, refreshed))
        return result
    }
}

enum FaviconBrowser: String {
    case safari = "com.apple.Safari"
    case firefox = "org.mozilla.firefox"

    func pageURL(document: () -> Any?, webArea: () -> String?) -> String? {
        // Safari can publish the active URL directly even when its web area
        // is not yet available. Other windows may expose only a document name.
        if self == .safari, let value = document(),
           let address = (value as? URL)?.absoluteString ?? (value as? String),
           Self.origin(of: address) != nil {
            return address
        }
        return webArea()
    }

    static func origin(of page: String) -> String? {
        guard var parts = URLComponents(string: page),
              let scheme = parts.scheme, ["http", "https"].contains(scheme),
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil
        else { return nil }
        parts.path = ""
        parts.query = nil
        parts.fragment = nil
        return parts.string
    }
}

/// One short-lived, read-only snapshot per browser, shared across window cards.
final class BrowserFaviconCache {
    private struct Database {
        let handle: OpaquePointer
        let directory: URL
    }

    private static let snapshotRoot = PrivateTemporaryWorkspace.root("Browser Favicons")

    static func sweepSnapshots() {
        guard let paths = LocalPaths.mounted(), let root = try? paths.resolve(snapshotRoot),
              localVolume(root) == true else { return }
        PrivateTemporaryWorkspace.sweep(root: snapshotRoot)
    }

    private static func localVolume(_ file: URL) -> Bool? {
        try? file.resourceValues(forKeys: [.volumeIsLocalKey]).volumeIsLocal
    }

    private let workspace: PrivateTemporaryWorkspace?
    private let browser: FaviconBrowser
    private let databases: [Database]
    private let incomplete: Bool
    var hasDatabases: Bool { !databases.isEmpty }
    private let touchIcons: URL
    private let paths: LocalPaths?
    private let volumeIsLocal: (URL) -> Bool?

    init(_ browser: FaviconBrowser,
         library: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library", isDirectory: true),
         snapshotRoot: URL = BrowserFaviconCache.snapshotRoot,
         snapshotBudget: Int = 64 * 1024 * 1024,
         snapshotDeadline: ContinuousClock.Instant = .now + .milliseconds(250),
         paths: LocalPaths? = LocalPaths.mounted(),
         volumeIsLocal: @escaping (URL) -> Bool? = BrowserFaviconCache.localVolume,
         canRead: () -> Bool = { !Task.isCancelled }) {
        self.browser = browser
        self.paths = paths
        self.volumeIsLocal = volumeIsLocal
        touchIcons = library.appendingPathComponent("Safari/Touch Icons Cache/Images", isDirectory: true)
        guard let paths, canRead() else {
            workspace = nil
            databases = []
            incomplete = true
            return
        }
        if let ancestor = try? paths.resolve(snapshotRoot, existingAncestor: true),
           volumeIsLocal(ancestor) == true, canRead() {
            workspace = try? PrivateTemporaryWorkspace(root: snapshotRoot)
        } else {
            workspace = nil
        }
        var retry = false
        databases = Self.openDatabases(browser, library: library, snapshots: workspace?.folder, retry: &retry,
                                       budget: snapshotBudget, deadline: snapshotDeadline,
                                       paths: paths, volumeIsLocal: volumeIsLocal, canRead: canRead)
        incomplete = retry
    }

    deinit {
        for db in databases { sqlite3_close(db.handle) }
    }

    func lookup(_ page: String, deadline: ContinuousClock.Instant = .now + .milliseconds(250),
                isCurrent: @escaping () -> Bool = { !Task.isCancelled },
                canRead: () -> Bool = { true }) -> BrowserFaviconResult {
        guard let site = FaviconBrowser.origin(of: page) else { return BrowserFaviconResult(.noPage) }
        let active = { ContinuousClock.now < deadline && isCurrent() }
        func permitted() -> Bool { active() && canRead() }
        var searches: [(String, Match)] = [(page, .page)]
        let plain = String(page.prefix { $0 != "#" })
        if plain != page { searches.append((plain, .fallback)) }
        // Only an origin's empty path and "/" are interchangeable.
        if plain == site || plain == site + "/" {
            searches.append((plain == site ? site + "/" : site, plain == page ? .page : .fallback))
        } else {
            if plain.hasSuffix("/") && !plain.contains("?") {
                searches.append((String(plain.dropLast()), .fallback))
            }
            searches += [(site + "/", .fallback), (site, .fallback)]
        }
        if browser == .firefox { searches.append((site + "/favicon.ico", .root)) }
        let pattern = site.replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_") + "/%"
        searches.append((pattern, .site))
        var failure: BrowserFaviconResult.Status = !hasDatabases || incomplete ? .unavailable : .missing
        // Share one budget across all profiles and fallback searches.
        for (value, match) in searches {
            for db in databases {
                guard permitted() else { return BrowserFaviconResult(.timeout) }
                if let image = query(db, value: value, match: match, active: active,
                                     permitted: permitted, failure: &failure) {
                    // An exact match is definitive even if another profile is
                    // unavailable. Site fallbacks keep the page's retry policy.
                    return BrowserFaviconResult(.favicon, image, refreshStatus: match == .page ? .favicon : failure)
                }
            }
        }
        // Touch Icons are keyed by host, not origin. Do not use them for custom ports.
        if browser == .safari, permitted(), let url = URL(string: site), let host = url.host,
           url.port == nil || url.port == (url.scheme == "https" ? 443 : 80) {
            let file = touchIcons.appendingPathComponent(Self.fileName(host.lowercased()) + ".png", isDirectory: false)
            if let image = fileImage(file, permitted: permitted) {
                return BrowserFaviconResult(.touchIcon, image, refreshStatus: failure)
            }
        }
        return BrowserFaviconResult(failure)
    }

    private enum Match { case page, fallback, root, site }

    private func query(_ db: Database, value: String, match: Match, active: @escaping () -> Bool,
                       permitted: () -> Bool, failure: inout BrowserFaviconResult.Status) -> CGImage? {
        let predicate = match == .site ? "LIKE ?1 ESCAPE '\\'" : "= ?1"
        let sql: String
        switch browser {
        case .safari:
            sql = """
                SELECT uuid FROM page_url WHERE url \(predicate) AND length(uuid) BETWEEN 1 AND 1024
                GROUP BY uuid ORDER BY count(*) DESC LIMIT 8
                """
        case .firefox:
            let source = match == .root ? "moz_icons i WHERE i.root = 1 AND i.icon_url = ?1" : """
                moz_pages_w_icons p JOIN moz_icons_to_pages ip ON p.id = ip.page_id
                JOIN moz_icons i ON ip.icon_id = i.id WHERE p.page_url \(predicate)
                """
            sql = """
                SELECT i.data FROM \(source) AND i.width BETWEEN 1 AND 4096
                AND typeof(i.data) = 'blob' AND length(i.data) BETWEEN 1 AND 262144
                GROUP BY i.id ORDER BY count(*) DESC, i.width DESC LIMIT 8
                """
        }
        return withUnsafePointer(to: active) { check in
            sqlite3_progress_handler(db.handle, 1000, { context in
                let active = context!.assumingMemoryBound(to: (() -> Bool).self).pointee
                return active() ? 0 : 1
            }, UnsafeMutableRawPointer(mutating: check))
            defer { sqlite3_progress_handler(db.handle, 0, nil, nil) }
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db.handle, sql, -1, &stmt, nil) == SQLITE_OK else {
                failure = .unavailable
                return nil
            }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_text(stmt, 1, value, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            while active() {
                let code = sqlite3_step(stmt)
                if code == SQLITE_DONE { return nil }
                guard active() else { break }
                guard code == SQLITE_ROW else {
                    failure = code == SQLITE_INTERRUPT ? .timeout : .unavailable
                    return nil
                }
                switch browser {
                case .safari:
                    guard let uuid = sqlite3_column_text(stmt, 0) else { break }
                    let name = Self.fileName(String(cString: uuid))
                    let file = db.directory.appendingPathComponent("favicons/" + name, isDirectory: false)
                    if let image = fileImage(file, permitted: permitted) { return image }
                case .firefox:
                    let count = Int(sqlite3_column_bytes(stmt, 0))
                    guard (1...262144).contains(count), let bytes = sqlite3_column_blob(stmt, 0) else { break }
                    let data = Data(bytes: bytes, count: count)
                    if let image = Self.decode(data) { return image }
                }
                if failure == .missing { failure = .unreadable }
            }
            failure = .timeout
            return nil
        }
    }

    private static func fileName(_ key: String) -> String {
        Insecure.MD5.hash(data: Data(key.utf8)).map { String(format: "%02X", $0) }.joined()
    }

    private func fileImage(_ file: URL, permitted: () -> Bool) -> CGImage? {
        guard permitted(), let resolved = try? paths?.resolve(file),
              volumeIsLocal(resolved) == true, permitted(),
              let (handle, _) = try? Self.openRegularFile(resolved, limit: 262144) else { return nil }
        defer { try? handle.close() }
        guard permitted(), let data = try? handle.read(upToCount: 262145), data.count <= 262144 else { return nil }
        return Self.decode(data)
    }

    private static func decode(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              (1...4096).contains(width), (1...4096).contains(height) else { return nil }
        return Downsampler.thumbnail(source: source, maxPixelSize: 144)?.cgImage
    }

    private static func openDatabases(_ browser: FaviconBrowser, library: URL, snapshots: URL?, retry: inout Bool,
                                      budget: Int, deadline: ContinuousClock.Instant,
                                      paths: LocalPaths, volumeIsLocal: (URL) -> Bool?, canRead: () -> Bool) -> [Database] {
        func canSnapshot() -> Bool { .now < deadline && canRead() }
        guard canSnapshot(), let snapshots, volumeIsLocal(snapshots) == true else { return [] }
        var remaining = budget
        // A profile can be registered before its directory or database exists.
        // Policy exclusions are permanent; an incomplete acquisition is not.
        func acquire<T>(_ operation: () throws -> T) -> T? {
            do {
                return try operation()
            } catch CocoaError.fileReadTooLarge, CocoaError.fileReadNoPermission {
                return nil
            } catch {
                retry = true
                return nil
            }
        }
        func open(_ file: URL) -> Database? {
            guard let source = acquire({ try paths.resolve(file) }),
                  let copy = acquire({
                      try snapshot(source, in: snapshots, remaining: &remaining,
                                   paths: paths, volumeIsLocal: volumeIsLocal, canRead: canSnapshot)
                  }) else { return nil }
            guard canSnapshot() else { retry = true; return nil }
            var handle: OpaquePointer?
            guard sqlite3_open_v2(copy.path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
                  let handle else {
                sqlite3_close(handle)
                retry = true
                return nil
            }
            sqlite3_busy_timeout(handle, 20)
            return Database(handle: handle, directory: source.deletingLastPathComponent())
        }
        if browser == .safari {
            let file = library.appendingPathComponent("Safari/Favicon Cache/favicons.db", isDirectory: false)
            return open(file).map { [$0] } ?? []
        }
        let root = library.appendingPathComponent("Application Support/Firefox", isDirectory: true)
        guard canSnapshot(),
              let registry = try? paths.resolve(root.appendingPathComponent("profiles.ini", isDirectory: false)),
              volumeIsLocal(registry) == true, canSnapshot()
        else { return [] }
        var seen = Set<String>()
        var databases: [Database] = []
        for profile in profiles(in: registry, root: root, canRead: canSnapshot) {
            guard remaining > 0 else { break }
            guard canSnapshot() else { retry = true; break }
            guard let resolved = acquire({ try paths.resolve(profile) }),
                  seen.insert(resolved.path).inserted else { continue }
            guard let local = volumeIsLocal(resolved) else { retry = true; continue }
            guard local,
                  let database = open(resolved.appendingPathComponent("favicons.sqlite", isDirectory: false))
            else { continue }
            databases.append(database)
        }
        return databases
    }

    private static func profiles(in registry: URL, root: URL, canRead: () -> Bool) -> [URL] {
        let limit = 256 * 1024
        guard canRead(), let (handle, size) = try? openRegularFile(registry, limit: limit)
        else { return [] }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: limit + 1), data.count == size,
              canRead(), let ini = String(data: data, encoding: .utf8) else { return [] }
        var profiles: [URL] = []
        var fields: [String: String] = [:]
        var inProfile = false
        var lines = (ini + "\n[end]\n")[...]
        while let end = lines.firstIndex(where: \.isNewline) {
            guard canRead() else { return [] }
            let line = lines[..<end]
            lines = lines[lines.index(after: end)...]
            let text = line.trimmingCharacters(in: .whitespaces)
            if text.hasPrefix("[") {
                if inProfile, let path = fields["Path"], !path.isEmpty {
                    if fields["IsRelative"] == "0", path.hasPrefix("/") {
                        profiles.append(URL(fileURLWithPath: path, isDirectory: true))
                    } else if fields["IsRelative"] == "1", !path.hasPrefix("/"),
                              !path.split(separator: "/").contains("..") {
                        profiles.append(root.appendingPathComponent(path, isDirectory: true))
                    }
                }
                fields.removeAll()
                inProfile = text.hasPrefix("[Profile")
            } else if inProfile, let separator = text.firstIndex(of: "=") {
                fields[text[..<separator].trimmingCharacters(in: .whitespaces)] =
                    text[text.index(after: separator)...].trimmingCharacters(in: .whitespaces)
            }
        }
        return profiles
    }

    // URL resource checks and realpath can themselves contact a network server.
    // Check each component against the cached mount table before following links.
    struct LocalPaths {
        let remoteMounts: Set<String>

        static func mounted() -> LocalPaths? {
            let count = getfsstat(nil, 0, MNT_NOWAIT)
            guard count > 0 else { return nil }
            var mounts = Array<statfs>(repeating: .init(), count: Int(count) + 8)
            let filled = getfsstat(&mounts, Int32(mounts.count * MemoryLayout<statfs>.stride), MNT_NOWAIT)
            guard filled > 0, filled < mounts.count else { return nil }
            var remote = Set<String>()
            for mount in mounts.prefix(Int(filled)) where mount.f_flags & UInt32(MNT_LOCAL) == 0 {
                let path = withUnsafeBytes(of: mount.f_mntonname) {
                    String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
                }
                remote.insert(path.lowercased())
            }
            return LocalPaths(remoteMounts: remote)
        }

        func metadata(_ path: String) throws -> stat? {
            guard !remoteMounts.contains(path.lowercased()) else { throw CocoaError(.fileReadNoPermission) }
            var info = stat()
            if lstat(path, &info) == 0 { return info }
            if errno == ENOENT { return nil }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }

        func resolve(_ url: URL, existingAncestor: Bool = false) throws -> URL {
            var pending = Array(url.path.split(separator: "/").reversed())
            var path = "/"
            var links = 0
            while let part = pending.popLast() {
                if part == "." { continue }
                if part == ".." {
                    path = (path as NSString).deletingLastPathComponent
                    continue
                }
                let next = path == "/" ? "/\(part)" : "\(path)/\(part)"
                guard let info = try metadata(next) else {
                    // A new workspace inherits the volume of its nearest existing parent.
                    if existingAncestor, !pending.contains("..") {
                        return URL(fileURLWithPath: path, isDirectory: true)
                    }
                    throw POSIXError(.ENOENT)
                }
                if info.st_mode & S_IFMT == S_IFLNK {
                    guard links < 32 else { throw POSIXError(.ELOOP) }
                    links += 1
                    let target = try FileManager.default.destinationOfSymbolicLink(atPath: next)
                    if target.hasPrefix("/") { path = "/" }
                    pending.append(contentsOf: target.split(separator: "/").reversed())
                } else {
                    path = next
                }
            }
            return URL(fileURLWithPath: path, isDirectory: url.hasDirectoryPath)
        }
    }

    private static func openRegularFile(_ source: URL, limit: Int) throws -> (FileHandle, Int) {
        let fd = open(source.path, O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let input = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { throw CocoaError(.fileReadUnknown) }
        guard info.st_size <= limit else { throw CocoaError(.fileReadTooLarge) }
        return (input, Int(info.st_size))
    }

    static func copySnapshot(_ source: URL, to destination: URL, remaining: inout Int,
                             canRead: () -> Bool) throws {
        guard canRead() else { throw CancellationError() }
        let (input, size) = try openRegularFile(source, limit: remaining)
        defer { try? input.close() }
        let outputFD = open(destination.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard outputFD >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let output = FileHandle(fileDescriptor: outputFD, closeOnDealloc: true)
        defer { try? output.close() }
        // Never chase a growing WAL. Even a discarded profile consumes its share.
        var outstanding = size
        while outstanding > 0 {
            guard canRead() else { throw CancellationError() }
            guard let chunk = try input.read(upToCount: min(outstanding, 1024 * 1024)), !chunk.isEmpty
            else { throw CocoaError(.fileReadUnknown) }
            remaining -= chunk.count
            outstanding -= chunk.count
            guard canRead() else { throw CancellationError() }
            try output.write(contentsOf: chunk)
        }
        guard try input.seekToEnd() == UInt64(size) else { throw CocoaError(.fileReadUnknown) }
    }

    // SQLite probes sidecars even in read-only mode. Give it only a private
    // database and WAL, and let it rebuild the shared-memory index there.
    private static func snapshot(_ database: URL, in snapshots: URL, remaining: inout Int,
                                 paths: LocalPaths, volumeIsLocal: (URL) -> Bool?, canRead: () -> Bool) throws -> URL {
        let fm = FileManager.default
        let directory = snapshots.appendingPathComponent(UUID().uuidString, isDirectory: true)
        func copy(_ source: URL, info: stat) throws {
            guard canRead() else { throw CancellationError() }
            guard try unchanged(source, since: info) else { throw CocoaError(.fileReadUnknown) }
            guard info.st_mode & S_IFMT == S_IFREG else { throw CocoaError(.fileReadNoPermission) }
            guard let local = volumeIsLocal(source) else { throw CocoaError(.fileReadUnknown) }
            guard local else { throw CocoaError(.fileReadNoPermission) }
            let destination = directory.appendingPathComponent(source.lastPathComponent, isDirectory: false)
            try copySnapshot(source, to: destination, remaining: &remaining, canRead: canRead)
        }
        func unchanged(_ source: URL, since before: stat?) throws -> Bool {
            let after = try paths.metadata(source.path)
            guard let before, let after else { return before == nil && after == nil }
            return before.st_dev == after.st_dev && before.st_ino == after.st_ino
                && before.st_size == after.st_size
                && before.st_mtimespec.tv_sec == after.st_mtimespec.tv_sec
                && before.st_mtimespec.tv_nsec == after.st_mtimespec.tv_nsec
                && before.st_ctimespec.tv_sec == after.st_ctimespec.tv_sec
                && before.st_ctimespec.tv_nsec == after.st_ctimespec.tv_nsec
        }
        let journal = database.path + "-journal"
        let wal = URL(fileURLWithPath: database.path + "-wal", isDirectory: false)
        // Do not read a potentially uncommitted database without its rollback journal.
        guard canRead(), try paths.metadata(journal) == nil else { throw CocoaError(.fileReadUnknown) }
        // A checkpoint can rewrite the database and recycle the WAL without
        // changing their sizes. Check both files across the entire acquisition.
        guard let databaseInfo = try paths.metadata(database.path) else { throw POSIXError(.ENOENT) }
        let walInfo = try paths.metadata(wal.path)
        guard databaseInfo.st_size <= remaining,
              (walInfo?.st_size ?? 0) <= remaining - Int(databaseInfo.st_size)
        else { throw CocoaError(.fileReadTooLarge) }
        try fm.createDirectory(at: directory, withIntermediateDirectories: false,
                               attributes: [.posixPermissions: 0o700])
        do {
            try copy(database, info: databaseInfo)
            if let walInfo { try copy(wal, info: walInfo) }
            guard canRead(), try paths.metadata(journal) == nil,
                  try unchanged(database, since: databaseInfo), try unchanged(wal, since: walInfo)
            else { throw CocoaError(.fileReadUnknown) }
            return directory.appendingPathComponent(database.lastPathComponent, isDirectory: false)
        } catch {
            try? fm.removeItem(at: directory)
            throw error
        }
    }
}
