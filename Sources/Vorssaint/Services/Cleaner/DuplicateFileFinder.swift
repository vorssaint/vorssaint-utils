// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CryptoKit
import Foundation

/// Finds identical files in the home folder and moves extra copies to the
/// Trash. One copy of each file always stays: the finder refuses to tick the
/// last copy, and checks again at removal time.
final class DuplicateFileFinder: ObservableObject {
    static let shared = DuplicateFileFinder()

    enum Phase: Equatable {
        case idle
        case scanning
        case results
        case removing
        /// `skipped` holds every ticked copy that was left in place, with the
        /// reason, so the person can see exactly what was not removed.
        case done(freed: Int64, skipped: [Skipped])
    }

    struct Item: Identifiable, Equatable {
        let id = UUID()
        let url: URL
        let modified: Date?
        var include = false

        var name: String { url.lastPathComponent }

        static func == (lhs: Item, rhs: Item) -> Bool {
            lhs.id == rhs.id && lhs.include == rhs.include
        }
    }

    /// A ticked copy the removal left where it was, and why.
    struct Skipped: Identifiable, Equatable {
        var id: UUID { item.id }
        let item: Item
        let reason: DuplicateFileSupport.SkipReason
    }

    struct Group: Identifiable, Equatable {
        let id = UUID()
        let size: Int64
        /// SHA-256 of the whole content, so the copy that stays can be proven
        /// to still hold that content right before the others are removed.
        let digest: String
        var items: [Item]
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var groups: [Group] = []
    private var cancellation: CleanerSupport.ScanCancellation?

    private init() {}

    var selectedCount: Int { groups.reduce(0) { $0 + $1.items.filter(\.include).count } }
    var selectedSize: Int64 {
        groups.reduce(0) { $0 + Int64($1.items.filter(\.include).count) * $1.size }
    }

    /// Ticks or clears one copy. Ticking is refused when it would leave the
    /// group with nothing unticked.
    func setInclude(_ include: Bool, for id: UUID) {
        guard phase == .results else { return }
        for g in groups.indices {
            guard let i = groups[g].items.firstIndex(where: { $0.id == id }) else { continue }
            if include {
                let ticked = groups[g].items.filter(\.include).count
                guard !groups[g].items[i].include,
                      DuplicateFileSupport.mayTick(tickedCount: ticked, groupCount: groups[g].items.count)
                else { return }
            }
            groups[g].items[i].include = include
            return
        }
    }

    private static var home: URL { URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true) }

    /// Applies a smart selection to one set, or to every set. Copies in cloud
    /// folders, code projects or virtual machines are never ticked this way.
    func smartSelect(_ mode: DuplicateFileSupport.SelectMode, in groupID: UUID? = nil) {
        guard phase == .results else { return }
        for g in groups.indices where groupID == nil || groups[g].id == groupID {
            let copies = groups[g].items.map { DuplicateFileSupport.Copy(url: $0.url, modified: $0.modified) }
            let ticked = DuplicateFileSupport.indicesToTick(mode, copies: copies, home: Self.home)
            for i in groups[g].items.indices { groups[g].items[i].include = ticked.contains(i) }
        }
    }

    /// Keeps the chosen copy and ticks the other safe ones in its set.
    func keepOnly(_ id: UUID) {
        guard phase == .results,
              let g = groups.firstIndex(where: { $0.items.contains { $0.id == id } }),
              let i = groups[g].items.firstIndex(where: { $0.id == id }) else { return }
        smartSelect(.keep(i), in: groups[g].id)
    }

    func clearSelection() {
        guard phase == .results else { return }
        for g in groups.indices {
            for i in groups[g].items.indices { groups[g].items[i].include = false }
        }
    }

    func reset() {
        guard phase != .removing else { return }
        cancellation?.cancel()
        cancellation = nil
        groups = []
        phase = .idle
    }

    func scan(minimumSize: Int64) {
        guard phase != .scanning, phase != .removing else { return }
        let cancel = CleanerSupport.ScanCancellation()
        cancellation = cancel
        groups = []
        phase = .scanning
        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        DispatchQueue.global(qos: .userInitiated).async {
            let found = Self.findGroups(home: home, minimumSize: minimumSize, cancel: cancel)
            DispatchQueue.main.async {
                guard self.cancellation === cancel, !cancel.isCancelled else { return }
                self.groups = found
                self.cancellation = nil
                self.phase = .results
            }
        }
    }

    func trashSelected() {
        guard phase == .results, selectedCount > 0 else { return }
        let snapshot = groups
        phase = .removing
        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        DispatchQueue.global(qos: .userInitiated).async {
            var freed: Int64 = 0
            var skipped: [Skipped] = []
            for group in snapshot {
                let chosen = group.items.filter(\.include)
                guard !chosen.isEmpty else { continue }
                // Each copy is proven identical before it goes, and an
                // unticked copy is proven again right before every removal,
                // content included: hashing a big copy takes long enough for
                // the kept one to be moved or replaced in the meantime.
                let outcomes = DuplicateFileSupport.removeTicked(
                    chosen, keeping: group.items.filter { !$0.include },
                    mayRemove: { LargeFileSupport.mayRemoveResolved($0.url, home: home) },
                    verify: { Self.verifiedFile($0, in: group) },
                    trash: { try FileManager.default.trashItem(at: $0.url, resultingItemURL: nil) })
                for (item, outcome) in zip(chosen, outcomes) {
                    switch outcome {
                    case .trashed: freed += group.size
                    case let .skipped(reason): skipped.append(Skipped(item: item, reason: reason))
                    }
                }
            }
            DispatchQueue.main.async {
                self.groups = []
                self.phase = .done(freed: freed, skipped: skipped)
            }
        }
    }

    // MARK: - Scan

    /// Which file on which disk a path names right now, read with lstat so
    /// a link is never followed and nothing cached can answer.
    private struct FileNumber: Equatable {
        let device: dev_t
        let inode: ino_t
    }

    /// The file a copy names, if it is still on this Mac, unchanged since the
    /// scan, and still holds the group's content. Cloud placeholders are
    /// refused so the check never triggers a download, and the same file must
    /// still sit at the path once the read is done, so a copy swapped while
    /// it was being read is never taken for the one that was read.
    private static func verifiedFile(_ item: Item, in group: Group) -> FileNumber? {
        guard !isDataless(item.url), let before = currentFile(item, size: group.size),
              digest(of: item.url, limit: nil, expectedSize: group.size,
                     cancel: CleanerSupport.ScanCancellation()) == group.digest,
              currentFile(item, size: group.size) == before else { return nil }
        return before
    }

    /// The file at a copy's path when it is still a plain file with the size
    /// and date the scan saw. URLs from the scan keep the values they were
    /// listed with, so the details are read through a fresh URL.
    private static func currentFile(_ item: Item, size: Int64) -> FileNumber? {
        var info = stat()
        guard lstat(item.url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey,
                                         .contentModificationDateKey]
        guard let values = LargeFileSupport.currentValues(of: item.url, forKeys: keys),
              values.isRegularFile == true, values.isSymbolicLink != true,
              DuplicateFileSupport.unchanged(
                  scannedSize: size, scannedModified: item.modified,
                  currentSize: values.fileSize.map(Int64.init), currentModified: values.contentModificationDate)
        else { return nil }
        return FileNumber(device: info.st_dev, inode: info.st_ino)
    }

    private struct Candidate {
        let url: URL
        let size: Int64
        let modified: Date?
    }

    private static func findGroups(home: URL, minimumSize: Int64,
                                   cancel: CleanerSupport.ScanCancellation) -> [Group] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey,
                                      .fileSizeKey, .contentModificationDateKey, .fileResourceIdentifierKey,
                                      .volumeIdentifierKey]
        guard let walker = FileManager.default.enumerator(
            at: home, includingPropertiesForKeys: keys,
            options: [.skipsPackageDescendants, .skipsHiddenFiles], errorHandler: { _, _ in true }) else { return [] }

        // Step 1: bucket by exact size. Hard links to the same data are one
        // file, not a duplicate, so each file identity is counted once.
        var bySize: [Int64: [Candidate]] = [:]
        var seen = Set<DuplicateFileSupport.FileIdentity>()
        for case let url as URL in walker {
            if cancel.isCancelled { return [] }
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            if values.isSymbolicLink == true { walker.skipDescendants(); continue }
            if values.isDirectory == true {
                if LargeFileSupport.shouldSkipDirectory(url, home: home) { walker.skipDescendants() }
                continue
            }
            guard values.isRegularFile == true, let size = values.fileSize.map(Int64.init),
                  size >= minimumSize else { continue }
            // A cloud placeholder reports its full size but holds no data here;
            // reading it would download it, so it is never hashed.
            if isDataless(url) { continue }
            if let identity = DuplicateFileSupport.identity(of: values), !seen.insert(identity).inserted {
                continue
            }
            bySize[size, default: []].append(Candidate(url: url, size: size, modified: values.contentModificationDate))
        }

        // Step 2: within a size bucket, compare the first 64 KB, then the
        // whole file only for copies that still match.
        var groups: [Group] = []
        for (size, bucket) in bySize where bucket.count > 1 {
            var byPartial: [String: [Candidate]] = [:]
            for candidate in bucket {
                if cancel.isCancelled { return [] }
                guard let digest = digest(of: candidate.url, limit: DuplicateFileSupport.partialReadBytes,
                                          expectedSize: size, cancel: cancel) else { continue }
                byPartial[digest, default: []].append(candidate)
            }
            for (_, partialMatches) in byPartial where partialMatches.count > 1 {
                var byFull: [String: [Candidate]] = [:]
                for candidate in partialMatches {
                    if cancel.isCancelled { return [] }
                    guard let digest = digest(of: candidate.url, limit: nil, expectedSize: size,
                                              cancel: cancel) else { continue }
                    byFull[digest, default: []].append(candidate)
                }
                for (fullDigest, same) in byFull where same.count > 1 {
                    let ordered = same.sorted { ($0.modified ?? .distantFuture) < ($1.modified ?? .distantFuture) }
                    groups.append(Group(size: size, digest: fullDigest,
                                        items: ordered.map { Item(url: $0.url, modified: $0.modified) }))
                }
            }
        }
        return DuplicateFileSupport.ranked(groups, size: { $0.size }, copies: { $0.items.count })
    }

    /// Whether a file's data is not stored on this Mac (an iCloud or other
    /// cloud placeholder). Reading such a file would download it.
    private static func isDataless(_ url: URL) -> Bool {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return true }
        // SF_DATALESS from <sys/stat.h>.
        return info.st_flags & 0x4000_0000 != 0
    }

    /// SHA-256 of the first `limit` bytes, or of the whole file when `limit`
    /// is nil. Returns nil if the file cannot be read to the end of what was
    /// asked: a read error, or a file shorter than `expectedSize`, is never
    /// treated as a smaller file that happens to match.
    private static func digest(of url: URL, limit: Int?, expectedSize: Int64,
                               cancel: CleanerSupport.ScanCancellation) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        let wanted = Int(min(Int64(limit ?? Int.max), expectedSize))
        var remaining = wanted
        do {
            while remaining > 0 {
                if cancel.isCancelled { return nil }
                guard let chunk = try handle.read(upToCount: min(1 << 20, remaining)),
                      !chunk.isEmpty else { return nil }
                hasher.update(data: chunk)
                remaining -= chunk.count
            }
        } catch {
            return nil
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
