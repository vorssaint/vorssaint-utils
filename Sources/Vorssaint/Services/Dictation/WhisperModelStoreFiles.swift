// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CryptoKit
import Darwin
import Foundation

/// Why a model could not be downloaded, verified, installed or removed.
/// Typed only: Settings turns these into words through `DictationStrings`.
enum WhisperModelStoreError: Error, Equatable, Sendable {
    /// The id is not in the catalog.
    case unknownModel
    /// The Application Support folder could not be found or created.
    case storageUnavailable
    case insufficientDiskSpace(requiredBytes: Int64, availableBytes: Int64)
    /// The server answered with this HTTP status instead of the file.
    case httpStatus(Int)
    /// The server sent more bytes than the catalog says the file has.
    case unexpectedSize
    /// The connection failed. Carries a diagnostic description for logs.
    case downloadFailed(String)
    /// The downloaded file is not the published size.
    case sizeMismatch(expectedBytes: Int64, actualBytes: Int64)
    /// The downloaded file is the right size but not the published file.
    case checksumMismatch
    /// Moving or removing a file failed. Carries a diagnostic description.
    case fileOperationFailed(String)
}

/// The models folder and everything done to files in it. Static and free of
/// UI state so the engine can find a model from any thread and tests can run
/// against a temporary folder.
///
/// Layout: `<Application Support>/<bundle id>/Dictation/Models/ggml-<id>.bin`,
/// with downloads staged in `Models/.downloads` on the same volume, so the
/// verified file is renamed into place in one atomic step. The bundle id keeps
/// the Developer variant's models apart from the official app's. Models are
/// not preferences, so settings backups never include them; the folder is also
/// excluded from Time Machine, since every file can be downloaded again.
enum WhisperModelFiles {
    static let stagingFolderName = ".downloads"
    static let stagingExtension = "download"

    /// `<container>/Dictation/Models`, nil outside a real bundle.
    static func defaultDirectory(container: URL? = PrivateFileStore.containerURL) -> URL? {
        container?
            .appendingPathComponent("Dictation", isDirectory: true)
            .appendingPathComponent("Models", isDirectory: true)
    }

    static func stagingDirectory(in directory: URL) -> URL {
        directory.appendingPathComponent(stagingFolderName, isDirectory: true)
    }

    static func fileURL(for model: WhisperModelDescriptor, in directory: URL) -> URL {
        directory.appendingPathComponent(model.fileName, isDirectory: false)
    }

    /// Creates the folder and its staging folder owner-only, excludes it from
    /// Time Machine and clears downloads an earlier run left unfinished.
    /// `container` bounds the permission tightening, as in `PrivateFileStore`.
    @discardableResult
    static func prepareDirectory(_ directory: URL, container: URL?) -> Bool {
        let staging = stagingDirectory(in: directory)
        guard PrivateFileStore.createDirectory(at: directory, container: container),
              PrivateFileStore.createDirectory(at: staging, container: container)
        else { return false }
        excludeFromBackup(directory)
        removeStagedFiles(in: directory)
        return true
    }

    static func excludeFromBackup(_ directory: URL) {
        var url = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    /// Unfinished and unverified downloads. Only this folder's own staging
    /// files are touched.
    static func removeStagedFiles(in directory: URL) {
        let staging = stagingDirectory(in: directory)
        let entries = (try? FileManager.default.contentsOfDirectory(
            at: staging, includingPropertiesForKeys: nil)) ?? []
        for entry in entries where entry.pathExtension == stagingExtension {
            try? FileManager.default.removeItem(at: entry)
        }
    }

    /// A fresh staging path for one download attempt.
    static func stagingURL(for model: WhisperModelDescriptor, in directory: URL) -> URL {
        stagingDirectory(in: directory)
            .appendingPathComponent("\(model.fileName).\(UUID().uuidString).\(stagingExtension)")
    }

    /// The file's size in bytes, nil when it is missing or not a regular file.
    static func regularFileSize(at url: URL) -> Int64? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              let size = attributes[.size] as? NSNumber
        else { return nil }
        return size.int64Value
    }

    /// The installed file for `model`, nil unless it is there at the
    /// published size. The digest was checked before the file was moved in,
    /// so a stat is enough here.
    static func installedURL(for model: WhisperModelDescriptor, in directory: URL) -> URL? {
        let url = fileURL(for: model, in: directory)
        return regularFileSize(at: url) == model.sizeBytes ? url : nil
    }

    /// The installed file for a stored model id, in the app's own folder.
    /// What the Whisper engine calls before loading a model.
    static func installedURL(forModelID id: String?,
                             catalog: [WhisperModelDescriptor] = WhisperModelCatalog.all,
                             directory: URL? = defaultDirectory()) -> URL? {
        guard let directory, let id, let model = catalog.first(where: { $0.id == id }) else { return nil }
        return installedURL(for: model, in: directory)
    }

    /// Ids of every catalog model installed in `directory`. A catalog file at
    /// the wrong size cannot have come from a finished install, so it is
    /// removed to give the space back.
    static func scanInstalledModels(in directory: URL, catalog: [WhisperModelDescriptor]) -> Set<String> {
        var installed = Set<String>()
        for model in catalog {
            let url = fileURL(for: model, in: directory)
            guard let size = regularFileSize(at: url) else { continue }
            if size == model.sizeBytes {
                installed.insert(model.id)
            } else {
                try? FileManager.default.removeItem(at: url)
            }
        }
        return installed
    }

    /// Lower-case hex SHA-256 of a file, read in chunks so a 3 GB model never
    /// sits in memory. Stops with `CancellationError` when the task running it
    /// is cancelled.
    static func sha256Hex(ofFileAt url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            if Task.isCancelled { throw CancellationError() }
            let chunk = try autoreleasepool { try handle.read(upToCount: 4 * 1_024 * 1_024) } ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Checks a downloaded file against the catalog: size first, as it is
    /// free, then the digest. Runs off the main thread.
    static func verify(fileAt url: URL, against model: WhisperModelDescriptor) throws {
        let size = regularFileSize(at: url) ?? 0
        guard size == model.sizeBytes else {
            throw WhisperModelStoreError.sizeMismatch(expectedBytes: model.sizeBytes, actualBytes: size)
        }
        guard try sha256Hex(ofFileAt: url) == model.sha256.lowercased() else {
            throw WhisperModelStoreError.checksumMismatch
        }
    }

    /// Moves a verified staging file into place. `rename` replaces any file
    /// already there in one step, so the engine never sees half a model.
    static func install(stagedFile: URL, as model: WhisperModelDescriptor, in directory: URL) throws {
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: stagedFile.path)
        let destination = fileURL(for: model, in: directory)
        guard rename(stagedFile.path, destination.path) == 0 else {
            let reason = String(cString: strerror(errno))
            throw WhisperModelStoreError.fileOperationFailed(reason)
        }
    }

    /// Removes an installed model. A file that is already gone is not an error.
    static func remove(_ model: WhisperModelDescriptor, in directory: URL) throws {
        let url = fileURL(for: model, in: directory)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            throw WhisperModelStoreError.fileOperationFailed(error.localizedDescription)
        }
    }
}
