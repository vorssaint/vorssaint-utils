// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import CryptoKit
import Darwin
import Foundation

/// Projects own permanent media. An editor always works on an independent
/// take, so closing, undoing or sweeping a take cannot remove a saved master.
struct RecorderProject: Equatable {
    static let didSave = Notification.Name("Vorssaint.RecorderProject.didSave")

    enum State {
        case untitled
        case writing(RecorderProject?)
        case saved(RecorderProject)
        case failed(RecorderProject?)

        var project: RecorderProject? {
            switch self {
            case .untitled: return nil
            case .writing(let previous), .failed(let previous): return previous
            case .saved(let saved): return saved
            }
        }

        var isWriting: Bool {
            if case .writing = self { return true }
            return false
        }

        var failedToSave: Bool {
            if case .failed = self { return true }
            return false
        }
    }

    enum Destination {
        case new(String)
        case existing(RecorderProject)

        func write(_ document: RecorderEditDocument, from take: RecorderTakeStore.Take) throws -> RecorderProject {
            switch self {
            case .new(let name): return try RecorderProject.create(named: name, from: take, document: document)
            case .existing(let project): return try project.update(from: take, document: document)
            }
        }
    }

    private struct Manifest: Codable {
        var version = 1
        var revision = UUID()
        var document: RecorderEditDocument
    }

    struct Entry: Identifiable {
        let folder: URL
        let modified: Date
        let canOpen: Bool
        var id: URL { folder }
    }

    static var library: URL {
        let manager = FileManager.default
        let movies = manager.urls(for: .moviesDirectory, in: .userDomainMask).first
            ?? manager.homeDirectoryForCurrentUser.appendingPathComponent("Movies")
        return movies.appendingPathComponent("Vorssaint Projects", isDirectory: true)
    }

    private static let manifestName = "project.json"
    private static let master = RecorderSupport.takeVideoName
    private static let sidecars = [RecorderSupport.takePointerName, RecorderSupport.takeTypingName]
    private static let manager = FileManager.default
    private static let invalid = CocoaError(.fileReadCorruptFile)

    let folder: URL
    private let revision: UUID

    static func entries(in root: URL = library) throws -> [Entry] {
        guard manager.fileExists(atPath: root.path) else { return [] }
        guard isDirectory(root) else { throw invalid }
        let children = try manager.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                                       options: .skipsHiddenFiles)
        return children.compactMap { folder in
            guard isDirectory(folder) else { return nil }
            let url = folder.appendingPathComponent(manifestName)
            guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isSymbolicLinkKey]),
                  values.isSymbolicLink == false, let date = values.contentModificationDate else { return nil }
            let canOpen = (try? file(master, in: folder)) != nil && (try? read(folder)) != nil
            return Entry(folder: folder, modified: date, canOpen: canOpen)
        }.sorted {
            if $0.modified != $1.modified { return $0.modified > $1.modified }
            return $0.folder.lastPathComponent.localizedStandardCompare($1.folder.lastPathComponent) == .orderedAscending
        }
    }

    static func preview(_ entry: Entry) async -> CGImage? {
        guard entry.canOpen, isDirectory(entry.folder), let url = try? file(master, in: entry.folder) else { return nil }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 240, height: 150)
        return try? await generator.image(at: .zero).image
    }

    /// Publish a new folder only after the master and all referenced files
    /// have arrived. A same-name project is never overwritten.
    static func create(named name: String, from take: RecorderTakeStore.Take,
                       document: RecorderEditDocument, in root: URL = library) throws -> Self {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.hasPrefix("."), !name.contains("/"), !name.contains(":"),
              !name.contains("\0") else { throw CocoaError(.fileWriteInvalidFileName) }
        let destination = root.appendingPathComponent(name, isDirectory: true)
        guard !manager.fileExists(atPath: destination.path) else { throw CocoaError(.fileWriteFileExists) }
        let staging = root.appendingPathComponent("." + UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard isDirectory(root) else { throw invalid }
        try manager.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? manager.removeItem(at: staging) }
        try copyMaster(from: take.folder, to: staging)
        let revision = try write(document, from: take, to: staging)
        try manager.moveItem(at: staging, to: destination)
        return Self(folder: destination, revision: revision)
    }

    /// Only the manifest is mutable. Publish it last, atomically, and
    /// refuse to overwrite changes from another editor or a renamed folder.
    func update(from take: RecorderTakeStore.Take, document: RecorderEditDocument) throws -> Self {
        // Two instances can both have the same starting revision. Check and
        // publish under one directory lease so only one can commit.
        let lease = try RecorderDirectoryLease.acquire(folder)
        defer { close(lease) }
        guard try Self.read(folder).revision == revision else { throw CocoaError(.fileWriteFileExists) }
        _ = try Self.file(Self.master, in: folder)
        let revision = try Self.write(document, from: take, to: folder)
        return Self(folder: folder, revision: revision)
    }

    static func open(_ folder: URL, store: RecorderTakeStore = .shared) async throws -> (Self, RecorderTakeStore.Take) {
        let manifest = try read(folder)
        guard let take = store.makeTake() else { throw CocoaError(.fileWriteUnknown) }
        do {
            try copyMaster(from: folder, to: take.folder)
            var edit = manifest.document
            try mapPictures(&edit) { name in
                guard name.count == 64, name.allSatisfy({ $0.isHexDigit }) else { throw invalid }
                let target = take.folder.appendingPathComponent(name)
                if !manager.fileExists(atPath: target.path) {
                    try manager.copyItem(at: file(name, in: folder), to: target)
                }
                return target.path
            }
            try copyAudio(edit, from: folder, to: take.folder)
            let asset = AVURLAsset(url: take.videoURL)
            guard try await !asset.loadTracks(withMediaType: .video).isEmpty,
                  try await asset.load(.duration).seconds > 0 else { throw invalid }
            for url in edit.audioFiles(in: take.folder).values {
                guard try await !AVURLAsset(url: url).loadTracks(withMediaType: .audio).isEmpty else { throw invalid }
            }
            try JSONEncoder().encode(edit).write(to: take.editURL, options: .atomic)
            return (Self(folder: folder, revision: manifest.revision), take)
        } catch {
            store.delete(take)
            throw error
        }
    }

    private static func read(_ folder: URL) throws -> Manifest {
        guard isDirectory(folder), isDirectory(folder.deletingLastPathComponent()) else { throw invalid }
        let url = try file(manifestName, in: folder)
        guard (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= 16 * 1024 * 1024
        else { throw invalid }
        let manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: url))
        guard manifest.version == 1 else { throw invalid }
        return manifest
    }

    private static func write(_ document: RecorderEditDocument, from take: RecorderTakeStore.Take,
                              to folder: URL) throws -> UUID {
        var edit = document
        try mapPictures(&edit) { path in
            let url = URL(fileURLWithPath: path)
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            let name = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            let destination = folder.appendingPathComponent(name)
            if !manager.fileExists(atPath: destination.path) {
                try data.write(to: destination, options: .atomic)
            }
            _ = try file(name, in: folder)
            return name
        }
        try copyAudio(edit, from: take.folder, to: folder)
        let manifest = Manifest(document: edit)
        let data = try JSONEncoder().encode(manifest)
        guard data.count <= 16 * 1024 * 1024 else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: folder.appendingPathComponent(manifestName), options: .atomic)
        return manifest.revision
    }

    private static func mapPictures(_ edit: inout RecorderEditDocument, map: (String) throws -> String) throws {
        for i in edit.images.indices { edit.images[i].path = try map(edit.images[i].path) }
        var style = edit.resolvedBackdrop
        if style.kind == .image, let path = style.imagePath {
            style.imagePath = try map(path)
            edit.backdrop = style.encoded()
        } else if style.imagePath != nil {
            style.imagePath = nil
            edit.backdrop = style.encoded()
        }
    }

    private static func copyMaster(from source: URL, to target: URL) throws {
        for name in [master] + sidecars {
            if name != master && !manager.fileExists(atPath: source.appendingPathComponent(name).path) { continue }
            try manager.copyItem(at: file(name, in: source), to: target.appendingPathComponent(name))
        }
    }

    private static func copyAudio(_ document: RecorderEditDocument, from source: URL, to target: URL) throws {
        for url in document.audioFiles(in: source).values {
            let name = url.lastPathComponent
            let destination = target.appendingPathComponent(name)
            if !manager.fileExists(atPath: destination.path) {
                let temporary = target.appendingPathComponent("." + UUID().uuidString)
                defer { try? manager.removeItem(at: temporary) }
                try manager.copyItem(at: file(name, in: source), to: temporary)
                try manager.moveItem(at: temporary, to: destination)
            }
            _ = try file(name, in: target)
        }
    }

    private static func isDirectory(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        return values?.isDirectory == true && values?.isSymbolicLink == false
    }

    private static func file(_ name: String, in folder: URL) throws -> URL {
        let url = folder.appendingPathComponent(name)
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink == false,
              (values.fileSize ?? 0) > 0 else { throw invalid }
        return url
    }
}

extension RecorderProject {
    /// Decouple edits from the picked file and normalize imported audio
    /// to the same on-disk format as narration.
    static func importAudio(_ source: URL, to destination: URL) async throws {
        guard !manager.fileExists(atPath: destination.path) else { throw CocoaError(.fileWriteFileExists) }
        let asset = AVURLAsset(url: source)
        guard try await !asset.loadTracks(withMediaType: .audio).isEmpty,
              let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A)
        else { throw CocoaError(.fileReadCorruptFile) }
        do {
            if #available(macOS 15, *) {
                try await exporter.export(to: destination, as: .m4a)
            } else {
                exporter.outputURL = destination
                exporter.outputFileType = .m4a
                await exporter.export()
                guard exporter.status == .completed else { throw CocoaError(.fileWriteUnknown) }
            }
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }
}
