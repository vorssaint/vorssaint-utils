// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Darwin
import UniformTypeIdentifiers

enum RecentCaptureDrag {
    static func screenshot(at source: URL, capturedAt: Date, strings: ScreenshotFeatureStrings,
                           clone: (Int32, URL) throws -> Void = cloneFile) -> NSPasteboardWriting? {
        // Open before trying the clone so eviction cannot race the fallback.
        guard let file = try? FileHandle(forReadingFrom: source) else { return nil }
        let name = ScreenshotSupport.fileName(prefix: strings.fileNamePrefix, date: capturedAt)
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
