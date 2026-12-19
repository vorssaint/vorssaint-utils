// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import Darwin
import Foundation

/// Private working media. A live recording or editor owns a directory
/// lease. A crash releases the lease but leaves its recovery marker behind.
final class RecorderTakeStore: @unchecked Sendable {
    static let shared = RecorderTakeStore()

    enum AudioContainer: String, Sendable {
        case m4a, mov

        init(systemAudio: Bool, microphone: Bool) {
            self = systemAudio && microphone ? .mov : .m4a
        }
    }

    struct Take: Hashable, Sendable {
        let id: UUID
        let folder: URL
        let audioContainer: AudioContainer?

        init(id: UUID, folder: URL, audioContainer: AudioContainer? = nil) {
            self.id = id
            self.folder = folder
            self.audioContainer = audioContainer
        }

        var videoURL: URL {
            folder.appendingPathComponent(audioContainer.map { "audio." + $0.rawValue }
                ?? RecorderSupport.takeVideoName)
        }
        var pointerURL: URL { folder.appendingPathComponent(RecorderSupport.takePointerName) }
        var typingURL: URL { folder.appendingPathComponent(RecorderSupport.takeTypingName) }
        var editURL: URL { folder.appendingPathComponent(RecorderSupport.takeEditName) }
        private var recoveryURL: URL { folder.appendingPathComponent("recover-video") }

        var needsRecovery: Bool {
            let values = try? recoveryURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            return values?.isRegularFile == true && values?.isSymbolicLink == false
        }

        func markForRecovery() throws {
            if !needsRecovery { try Data([1]).write(to: recoveryURL, options: .atomic) }
        }

        func markSaved() {
            try? FileManager.default.removeItem(at: recoveryURL)
        }
    }

    private let manager = FileManager.default
    private let root: URL?
    private let lock = NSLock()
    private var leases: [UUID: Int32] = [:]

    init(root: URL? = PrivateFileStore.containerURL?
        .appendingPathComponent("Recordings", isDirectory: true)) {
        self.root = root
    }

    deinit {
        for descriptor in leases.values { close(descriptor) }
    }

    // MARK: - Location

    /// Space left where recordings are written, the way the system reports it
    /// for something the person actually wants to keep.
    func freeBytes() -> Int64 {
        guard let root else { return 0 }
        let probe = manager.fileExists(atPath: root.path)
            ? root
            : manager.homeDirectoryForCurrentUser
        let values = try? probe.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage ?? 0
    }

    // MARK: - Lifecycle

    func makeTake(audioContainer: AudioContainer? = nil) -> Take? {
        lock.withLock {
            guard let root, !isSymbolicLink(root), !isSymbolicLink(root.deletingLastPathComponent())
            else { return nil }
            let id = UUID()
            let folder = root.appendingPathComponent(RecorderSupport.takeFolderName(id: id),
                                                     isDirectory: true)
            guard PrivateFileStore.createDirectory(at: folder, container: root.deletingLastPathComponent())
            else { return nil }
            let take = Take(id: id, folder: folder, audioContainer: audioContainer)
            if audioContainer != nil {
                guard let descriptor = try? lease(take) else {
                    try? manager.removeItem(at: folder)
                    return nil
                }
                leases[id] = descriptor
            }
            return take
        }
    }

    func makeVideoTake(recoverable: Bool = true) -> Take? {
        guard let take = makeTake() else { return nil }
        do {
            let descriptor = try lease(take)
            lock.withLock { leases[take.id] = descriptor }
            if recoverable { try take.markForRecovery() }
            return take
        } catch {
            delete(take)
            return nil
        }
    }

    func release(_ take: Take) {
        lock.withLock {
            if let descriptor = leases.removeValue(forKey: take.id) { close(descriptor) }
        }
    }

    func finishAudioCapture(_ take: Take, written: Bool) {
        lock.withLock {
            guard let descriptor = leases.removeValue(forKey: take.id) else { return }
            defer { close(descriptor) }
            if written, owns(take) {
                // Discovery can still recover a readable master if the app
                // stops before this marker is written or storage is full.
                PrivateFileStore.write(Data([1]), to: take.folder.appendingPathComponent("audio-ready"))
            }
        }
    }

    /// A directory lease needs no mutable lockfile and dies with the process.
    /// A second app instance cannot sweep or discard a live take.
    private func lease(_ take: Take) throws -> Int32 {
        guard ownsFolder(take) else { throw CocoaError(.fileNoSuchFile) }
        return try RecorderDirectoryLease.acquire(take.folder)
    }

    private func isSymbolicLink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
    }

    /// Gives an ordinary movie the same private, disposable master a screen
    /// recording gets. The copy is intentionally independent: edits or
    /// external changes to either file can never affect the other one.
    func importVideo(at sourceURL: URL) -> Take? {
        guard let take = makeVideoTake() else { return nil }
        guard importVideo(at: sourceURL, into: take) else {
            delete(take)
            return nil
        }
        return take
    }

    /// The file operation is separate from choosing the private folder so the
    /// transactional contract can be exercised without touching app storage.
    func importVideo(at sourceURL: URL, into take: Take) -> Bool {
        guard let values = try? sourceURL.resourceValues(
            forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              values.isRegularFile == true,
              values.isSymbolicLink != true,
              let fileSize = values.fileSize,
              fileSize > 0,
              Self.canImport(fileSize: Int64(fileSize), availableBytes: freeBytes(at: take.folder))
        else { return false }

        do {
            try manager.copyItem(at: sourceURL, to: take.videoURL)
            return true
        } catch {
            try? manager.removeItem(at: take.videoURL)
            return false
        }
    }

    static func canImport(fileSize: Int64, availableBytes: Int64) -> Bool {
        guard fileSize > 0, availableBytes >= fileSize else { return false }
        return availableBytes - fileSize >= RecorderSupport.minimumFreeBytesToContinue
    }

    /// Keep one independent file for both preview and export. Its folder lives
    /// until the take closes, including while undo can still restore the image.
    func importImage(at sourceURL: URL, into take: Take) -> URL? {
        copyImage(at: sourceURL, into: take.folder)
    }

    /// The same private image copy is used by recordings and saved presets.
    /// The destination must already exist, so a closed recording stays closed.
    func copyImage(at sourceURL: URL, into directory: URL) -> URL? {
        guard let values = try? sourceURL.resourceValues(
            forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              values.isRegularFile == true, values.isSymbolicLink != true,
              let fileSize = values.fileSize,
              Self.canImport(fileSize: Int64(fileSize), availableBytes: freeBytes(at: directory))
        else { return nil }

        let folder = directory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let destination = folder.appendingPathComponent(sourceURL.lastPathComponent)
        do {
            // Never recreate a take that closed while this import was queued.
            try manager.createDirectory(at: folder, withIntermediateDirectories: false,
                                        attributes: [.posixPermissions: 0o700])
            try manager.copyItem(at: sourceURL, to: destination)
            try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
            guard MediaSupport.imageThumbnail(at: destination, maxPixel: 1) != nil else {
                try? manager.removeItem(at: folder)
                return nil
            }
            return destination
        } catch {
            try? manager.removeItem(at: folder)
            return nil
        }
    }

    private func freeBytes(at url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage ?? 0
    }

    /// Sharing never accepts a raw caller-supplied URL. The staged master must
    /// still be the regular file inside the exact private recording folder
    /// this store assigned to its id, with no symbolic-link escape.
    func owns(_ take: Take) -> Bool {
        guard ownsFolder(take), let videoValues = try? take.videoURL.resourceValues(
                forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              videoValues.isRegularFile == true,
              videoValues.isSymbolicLink != true,
              (videoValues.fileSize ?? 0) > 0
        else { return false }
        return true
    }

    private func ownsFolder(_ take: Take) -> Bool {
        guard let root, !isSymbolicLink(root), !isSymbolicLink(root.deletingLastPathComponent())
        else { return false }
        let expected = root.appendingPathComponent(RecorderSupport.takeFolderName(id: take.id),
                                                    isDirectory: true)
        guard take.folder.standardizedFileURL == expected.standardizedFileURL,
              let values = try? expected.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        else { return false }
        return values.isDirectory == true && values.isSymbolicLink != true
    }

    func delete(_ take: Take) {
        lock.withLock {
            try? manager.removeItem(at: take.folder)
            if let descriptor = leases.removeValue(forKey: take.id) { close(descriptor) }
        }
    }

    /// Turns a finished take into the file the person keeps. The take stays
    /// intact if either step fails, so the editor can still recover it.
    func saveDirectly(_ take: Take, to destination: URL) throws {
        try manager.copyItem(at: take.videoURL, to: destination)
        do {
            try manager.removeItem(at: take.folder)
            release(take)
        } catch {
            try? manager.removeItem(at: destination)
            throw error
        }
    }

    /// Discover only unlocked video drafts. Never preview another instance's
    /// live capture or duplicate a project whose last edit reached disk.
    func videoDrafts() -> [Take] {
        takes().filter { take in
            guard take.audioContainer == nil, take.needsRecovery, owns(take),
                  let descriptor = try? lease(take) else { return false }
            close(descriptor)
            return true
        }
    }

    func claimDraft(_ take: Take) throws {
        let descriptor = try lease(take)
        guard take.audioContainer == nil, take.needsRecovery, owns(take) else {
            close(descriptor)
            throw CocoaError(.fileNoSuchFile)
        }
        lock.withLock { leases[take.id] = descriptor }
    }

    /// A completed audio file is its own recovery record. This also finds
    /// legacy audio-only takes named take.mov and fragments readable after
    /// interruption, with no registration gap after AVAssetWriter finishes.
    func recoverableAudioTakes() async -> [Take] {
        var result: [Take] = []
        for take in takes() {
            guard await audioStatus(take) == .audio,
                  let descriptor = try? lease(take) else { continue }
            if owns(take) { result.append(take) }
            close(descriptor)
        }
        return result.sorted { (finishedAt($0) ?? .distantPast) > (finishedAt($1) ?? .distantPast) }
    }

    func saveAudio(_ take: Take, to destination: URL) async throws {
        let descriptor = try lease(take)
        defer { close(descriptor) }
        guard await audioStatus(take) == .audio else { throw CocoaError(.fileReadCorruptFile) }
        let parent = destination.deletingLastPathComponent().resolvingSymlinksInPath().path
        guard let recordings = root?.resolvingSymlinksInPath().path,
              owns(take), destination.isFileURL,
              destination.pathExtension.lowercased() == take.videoURL.pathExtension,
              parent.caseInsensitiveCompare(recordings) != .orderedSame,
              !parent.lowercased().hasPrefix(recordings.lowercased() + "/")
        else { throw CocoaError(.fileWriteInvalidFileName) }

        let stagingFolder = RecorderSupport.stagingURL(for: destination)
        try manager.createDirectory(at: stagingFolder, withIntermediateDirectories: false,
                                    attributes: [.posixPermissions: 0o700])
        defer { try? manager.removeItem(at: stagingFolder) }
        let staged = stagingFolder.appendingPathComponent(destination.lastPathComponent)
        try manager.copyItem(at: take.videoURL, to: staged)
        // Same-volume publication never clobbers an item that appeared after
        // the caller picked its destination.
        guard renamex_np(staged.path, destination.path, UInt32(RENAME_EXCL)) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        // The published copy belongs to the user. If the original could not
        // be removed, report failure and retain both copies.
        try manager.removeItem(at: take.videoURL)
        try? manager.removeItem(at: take.folder)
    }

    func discardAudio(_ take: Take) async throws {
        let descriptor = try lease(take)
        defer { close(descriptor) }
        guard await audioStatus(take) == .audio, owns(take) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        try manager.removeItem(at: take.videoURL)
        try? manager.removeItem(at: take.folder)
    }

    func takes() -> [Take] {
        guard let root, !isSymbolicLink(root), !isSymbolicLink(root.deletingLastPathComponent()),
              let names = try? manager.contentsOfDirectory(atPath: root.path)
        else { return [] }
        return names.compactMap { name in
            guard let id = RecorderSupport.takeID(fromFolderName: name) else { return nil }
            let folder = root.appendingPathComponent(name, isDirectory: true)
            let ordinary = Take(id: id, folder: folder)
            guard ownsFolder(ordinary) else { return nil }
            for container in [AudioContainer.m4a, .mov] {
                let audio = Take(id: id, folder: folder, audioContainer: container)
                if manager.fileExists(atPath: audio.videoURL.path) || isSymbolicLink(audio.videoURL) {
                    return audio
                }
            }
            return ordinary
        }
    }

    /// When a take stopped being written, read from the master itself so no
    /// extra bookkeeping file has to stay in sync with reality.
    func finishedAt(_ take: Take) -> Date? {
        let values = try? take.videoURL.resourceValues(forKeys: [.contentModificationDateKey])
        return values?.contentModificationDate
    }

    private enum AudioStatus {
        case audio, other, uncertain
    }

    private func audioStatus(_ take: Take) async -> AudioStatus {
        guard ownsFolder(take) else { return .uncertain }
        do {
            let values = try take.videoURL.resourceValues(
                forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true else { return .other }
            guard let size = values.fileSize else { return .uncertain }
            guard size > 0 else { return .other }
        } catch {
            let error = error as NSError
            if error.domain == NSCocoaErrorDomain,
               [CocoaError.fileNoSuchFile.rawValue, CocoaError.fileReadNoSuchFile.rawValue].contains(error.code) {
                return .other
            }
            if error.domain == NSPOSIXErrorDomain, error.code == Int(ENOENT) { return .other }
            return .uncertain
        }
        let marker = take.folder.appendingPathComponent("audio-ready")
        if take.audioContainer != nil,
           let values = try? marker.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
           values.isRegularFile == true, values.isSymbolicLink != true, values.fileSize == 1,
           (try? Data(contentsOf: marker)) == Data([1]) {
            return .audio
        }
        guard manager.isReadableFile(atPath: take.videoURL.path) else { return .uncertain }
        let asset = AVURLAsset(url: take.videoURL)
        do {
            let tracks = try await asset.load(.tracks)
            guard tracks.contains(where: { $0.mediaType == .audio }),
                  !tracks.contains(where: { $0.mediaType == .video }),
                  try await asset.load(.isPlayable),
                  try await asset.load(.duration).seconds > 0 else { return .other }
            return .audio
        } catch {
            let error = error as NSError
            if error.domain == AVFoundationErrorDomain,
               [AVError.fileFormatNotRecognized.rawValue, AVError.fileFailedToParse.rawValue,
                AVError.invalidSourceMedia.rawValue].contains(error.code) {
                return .other
            }
            // Access or service failures do not establish that a nonempty
            // audio file is disposable. Retry inspection on the next sweep.
            // Pre-upgrade audio also used take.mov. An inspection failure
            // cannot prove that one is a disposable video take.
            return .uncertain
        }
    }

    // MARK: - Sweep

    /// Eligible abandoned and incomplete takes expire. Recoverable audio runs
    /// through the same filesystem discovery the settings view uses.
    func sweep(keeping owned: Set<UUID> = [], now: Date = Date()) async {
        for take in takes() where !owned.contains(take.id) {
            let finished = finishedAt(take)
            let created = try? take.folder.resourceValues(forKeys: [.creationDateKey]).creationDate
            guard !RecorderSupport.orphanTakeIDs([(take.id, finished, created)], now: now).isEmpty,
                  let descriptor = try? lease(take) else { continue }
            defer { close(descriptor) }
            guard finishedAt(take) == finished, !(take.needsRecovery && owns(take)),
                  await audioStatus(take) == .other,
                  ownsFolder(take), finishedAt(take) == finished else { continue }
            try? manager.removeItem(at: take.folder)
        }
    }
}

/// An exclusive, nonblocking lock shared by take cleanup and project saves.
/// The caller owns the descriptor and releases the lease by closing it.
enum RecorderDirectoryLease {
    static func acquire(_ folder: URL) throws -> Int32 {
        let descriptor = open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            let error = errno
            close(descriptor)
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(error))
        }
        return descriptor
    }
}
