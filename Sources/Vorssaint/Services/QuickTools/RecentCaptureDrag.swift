// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Darwin
import UniformTypeIdentifiers

struct RecentCaptureSelection {
    private(set) var ids: Set<UUID> = []
    private var anchor: UUID?

    mutating func toggle(_ id: UUID) {
        if !ids.insert(id).inserted { ids.remove(id) }
        anchor = ids.isEmpty ? nil : id
    }

    mutating func extend(to id: UUID, in historyOrder: [UUID]) {
        let range = ShelfSelectionSupport.rangeSelectionIDs(allIDs: historyOrder, anchorID: anchor, targetID: id)
        guard !range.isEmpty else { return }
        ids.formUnion(range)
        anchor = id
    }

    mutating func retain(_ historyIDs: [UUID]) {
        ids.formIntersection(historyIDs)
        if ids.isEmpty || anchor.map({ !historyIDs.contains($0) }) == true { anchor = nil }
    }

    func entriesToDrag(from id: UUID, in entries: [RecentCaptureEntry]) -> [RecentCaptureEntry] {
        guard entries.contains(where: { $0.id == id }) else { return [] }
        let draggedIDs: Set<UUID> = ids.contains(id) ? ids : [id]
        let ordered = entries.filter { draggedIDs.contains($0.id) }
        return ordered.count == draggedIDs.count ? ordered : []
    }
}

enum RecentCaptureDrag {
    /// A missing file must cancel the whole drag before AppKit starts a session.
    static func payloads<Payload>(for entries: [RecentCaptureEntry],
                                  make: (RecentCaptureEntry) -> Payload?) -> [Payload] {
        var result: [Payload] = []
        for entry in entries {
            guard let payload = make(entry) else { return [] }
            result.append(payload)
        }
        return result
    }

    static func screenshot(at source: URL, capturedAt: Date, strings: ScreenshotFeatureStrings,
                           usedNames: inout Set<String>,
                           clone: (Int32, URL) throws -> Void = cloneFile) -> NSPasteboardWriting? {
        // Open before trying the clone so eviction cannot race the fallback.
        guard let file = try? FileHandle(forReadingFrom: source) else { return nil }
        let originalName = ScreenshotSupport.fileName(prefix: strings.fileNamePrefix, date: capturedAt)
        let stem = (originalName as NSString).deletingPathExtension
        var name = originalName
        var suffix = 2
        // Several captures may share a timestamp to the second. Give them
        // distinct names when they are all going to the same destination.
        while !usedNames.insert(name).inserted {
            name = "\(stem) \(suffix).png"
            suffix += 1
        }
        if let url = try? ScreenshotSupport.temporaryDragFile(name: name, write: {
            try clone(file.fileDescriptor, $0)
        }) {
            return url as NSURL
        }

        let provider = NSFilePromiseProvider(fileType: UTType.png.identifier, delegate: PromiseDelegate.shared)
        provider.userInfo = Promise(name: name, file: file)
        return provider
    }

    private static func cloneFile(_ descriptor: Int32, to url: URL) throws {
        try url.withUnsafeFileSystemRepresentation { path in
            guard let path else { throw CocoaError(.fileWriteInvalidFileName) }
            guard fclonefileat(descriptor, AT_FDCWD, path, 0) == 0 else {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            }
        }
    }

    private struct Promise {
        let name: String
        let file: FileHandle

        func write(to url: URL) throws {
            // Write beside the destination so a failed copy leaves it intact.
            let temporary = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).tmp")
            let descriptor = try temporary.withUnsafeFileSystemRepresentation { path in
                guard let path else { throw CocoaError(.fileWriteInvalidFileName) }
                return open(path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o666)
            }
            guard descriptor >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
            let output = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            defer { try? FileManager.default.removeItem(at: temporary) }
            try file.seek(toOffset: 0)
            guard fcopyfile(file.fileDescriptor, output.fileDescriptor, nil, copyfile_flags_t(COPYFILE_DATA)) == 0 else {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            }
            try output.close()
            try temporary.withUnsafeFileSystemRepresentation { from in
                try url.withUnsafeFileSystemRepresentation { to in
                    guard let from, let to else { throw CocoaError(.fileWriteInvalidFileName) }
                    guard renamex_np(from, to, UInt32(RENAME_EXCL)) == 0 else {
                        throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
                    }
                }
            }
        }
    }

    private final class PromiseDelegate: NSObject, NSFilePromiseProviderDelegate {
        static let shared = PromiseDelegate()

        private let queue: OperationQueue = {
            let queue = OperationQueue()
            queue.qualityOfService = .userInitiated
            queue.maxConcurrentOperationCount = 1
            return queue
        }()

        func filePromiseProvider(_ provider: NSFilePromiseProvider, fileNameForType fileType: String) -> String {
            (provider.userInfo as? Promise)?.name ?? "Screenshot.png"
        }

        func operationQueue(for provider: NSFilePromiseProvider) -> OperationQueue { queue }

        func filePromiseProvider(_ provider: NSFilePromiseProvider, writePromiseTo url: URL,
                                 completionHandler: @escaping (Error?) -> Void) {
            do {
                guard let promise = provider.userInfo as? Promise else { throw CocoaError(.fileReadUnknown) }
                try promise.write(to: url)
                completionHandler(nil)
            } catch {
                completionHandler(error)
            }
        }
    }
}
