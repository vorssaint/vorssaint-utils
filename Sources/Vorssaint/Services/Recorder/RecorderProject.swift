// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import CryptoKit
import Darwin
import Foundation

/// Projects own permanent media. An editor always works on an independent
/// take, so closing, undoing or sweeping a take cannot remove a saved master.
struct RecorderProject: Equatable {
    static let libraryDidChange = Notification.Name("Vorssaint.RecorderProject.libraryDidChange")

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
        var history: [Version]?
    }

    struct Version: Codable, Identifiable {
        let id: UUID
        let date: Date
    }

    enum Selection: Hashable {
        case project(URL, version: UUID? = nil)
        case draft(RecorderTakeStore.Take)

        func prepare(store: RecorderTakeStore = .shared) async throws -> (RecorderProject?, RecorderTakeStore.Take) {
            switch self {
            case .project(let folder, let version):
                let (project, take) = try await RecorderProject.open(folder, version: version, store: store)
                // A past version opens untitled so autosave cannot replace the current one.
                return (version == nil ? project : nil, take)
            case .draft(let take):
                try store.claimDraft(take)
                do {
                    try await RecorderProject.validateDraft(take)
                    return (nil, take)
                } catch {
                    store.release(take)
                    throw error
                }
            }
        }

        var folder: URL {
            switch self {
            case .project(let url, _): return url
            case .draft(let take): return take.folder
            }
        }
    }

    struct Entry: Identifiable {
        let selection: Selection
        let versions: [Version]
        var folder: URL { selection.folder }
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

    static func browserEntries(in root: URL = library, store: RecorderTakeStore = .shared) async throws -> [Entry] {
        var drafts: [Entry] = []
        for take in store.videoDrafts() {
            let date = try? take.editURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            let valid = (try? await validateDraft(take)) != nil
            drafts.append(Entry(selection: .draft(take), versions: [],
                                modified: date ?? store.finishedAt(take) ?? .distantPast, canOpen: valid))
        }
        drafts.sort { $0.modified > $1.modified }
        // Losing access to the library must not hide a private draft.
        do { return try drafts + entries(in: root) }
        catch {
            guard !drafts.isEmpty else { throw error }
            return drafts
        }
    }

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
            let manifest = try? read(folder)
            return Entry(selection: .project(folder), versions: manifest?.history ?? [], modified: date,
                         canOpen: manifest != nil && (try? file(master, in: folder)) != nil)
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
        let current = try Self.read(folder)
        guard current.revision == revision else { throw CocoaError(.fileWriteFileExists) }
        _ = try Self.file(Self.master, in: folder)
        let revision = try Self.write(document, from: take, to: folder, replacing: current)
        return Self(folder: folder, revision: revision)
    }

    static func open(_ folder: URL, version: UUID? = nil,
                     store: RecorderTakeStore = .shared) async throws -> (Self, RecorderTakeStore.Take) {
        var manifest = try read(folder)
        if let version {
            guard manifest.history?.contains(where: { $0.id == version }) == true else { throw invalid }
            manifest = try read(folder.appendingPathComponent("Versions"), name: version.uuidString + ".json")
            guard manifest.revision == version else { throw invalid }
        }
        guard let take = store.makeVideoTake(recoverable: version != nil) else { throw CocoaError(.fileWriteUnknown) }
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
            try await validateMedia(take, edit: edit)
            try JSONEncoder().encode(edit).write(to: take.editURL, options: .atomic)
            return (Self(folder: folder, revision: manifest.revision), take)
        } catch {
            store.delete(take)
            throw error
        }
    }

    /// A damaged edit must not silently unmute the original soundtrack.
    private static func validateDraft(_ take: RecorderTakeStore.Take) async throws {
        var edit = RecorderEditDocument()
        let names = try manager.contentsOfDirectory(atPath: take.folder.path)
        for name in sidecars where names.contains(name) { _ = try file(name, in: take.folder) }
        if names.contains(take.editURL.lastPathComponent) {
            let url = try file(take.editURL.lastPathComponent, in: take.folder)
            edit = try JSONDecoder().decode(RecorderEditDocument.self, from: boundedData(url))
            for image in edit.images {
                let path = URL(fileURLWithPath: image.path).resolvingSymlinksInPath().path
                guard path.hasPrefix(take.folder.resolvingSymlinksInPath().path + "/") else { throw invalid }
            }
        }
        try await validateMedia(take, edit: edit)
    }

    private static func validateMedia(_ take: RecorderTakeStore.Take, edit: RecorderEditDocument) async throws {
        let asset = AVURLAsset(url: take.videoURL)
        guard try await !asset.loadTracks(withMediaType: .video).isEmpty,
              try await asset.load(.duration).seconds > 0 else { throw invalid }
        for url in edit.audioFiles(in: take.folder).values {
            _ = try file(url.lastPathComponent, in: take.folder)
            guard try await !AVURLAsset(url: url).loadTracks(withMediaType: .audio).isEmpty else { throw invalid }
        }
    }

    private static func boundedData(_ url: URL) throws -> Data {
        guard (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= 16 * 1024 * 1024
        else { throw invalid }
        return try Data(contentsOf: url)
    }

    private static func read(_ folder: URL, name: String = manifestName) throws -> Manifest {
        guard isDirectory(folder), isDirectory(folder.deletingLastPathComponent()) else { throw invalid }
        let url = try file(name, in: folder)
        let manifest = try JSONDecoder().decode(Manifest.self, from: boundedData(url))
        let ids = manifest.history?.map(\.id) ?? []
        guard manifest.version == 1, ids.count <= historyLimit, Set(ids).count == ids.count,
              !ids.contains(manifest.revision) else { throw invalid }
        return manifest
    }

    private static func write(_ document: RecorderEditDocument, from take: RecorderTakeStore.Take,
                              to folder: URL, replacing current: Manifest? = nil) throws -> UUID {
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
        if let current, current.document == edit { return current.revision }
        return try publish(edit, in: folder, replacing: current)
    }

    static let historyLimit = 30

    /// One small snapshot per changed save. All versions reference the same
    /// immutable media. The atomic manifest is the sole index of visible versions.
    private static func publish(_ edit: RecorderEditDocument, in folder: URL,
                                replacing current: Manifest?) throws -> UUID {
        let url = folder.appendingPathComponent(manifestName)
        let versions = folder.appendingPathComponent("Versions", isDirectory: true)
        var history = current?.history ?? []
        if let current {
            try manager.createDirectory(at: versions, withIntermediateDirectories: true,
                                        attributes: [.posixPermissions: 0o700])
            guard isDirectory(versions),
                  let date = try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            else { throw invalid }
            let snapshot = versions.appendingPathComponent(current.revision.uuidString + ".json")
            var previous = current
            previous.history = nil
            try JSONEncoder().encode(previous).write(to: snapshot, options: .atomic)
            history.insert(Version(id: current.revision, date: date), at: 0)
        }
        let manifest = Manifest(document: edit, history: Array(history.prefix(historyLimit)))
        let data = try JSONEncoder().encode(manifest)
        guard data.count <= 16 * 1024 * 1024 else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: url, options: .atomic)
        for expired in history.dropFirst(historyLimit) {
            let name = expired.id.uuidString + ".json"
            if let file = try? file(name, in: versions) { try? manager.removeItem(at: file) }
        }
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
