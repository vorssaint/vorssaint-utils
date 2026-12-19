// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import CryptoKit
import Darwin
import Foundation

// Downloads, verifies and deletes the local language models. It works like the speech
// models' store on purpose (staging folder, size and SHA-256 check, atomic rename, ETA)
// but keeps its own code so either can change alone; once both settle, the download and
// verification parts can move into one shared model-file store.

enum LocalLanguageModelStoreError: Error, Equatable, Sendable {
    case unknownModel, storageUnavailable, unexpectedSize, checksumMismatch
    case insufficientDiskSpace(requiredBytes: Int64, availableBytes: Int64)
    case httpStatus(Int)
    case downloadFailed(String)
    case fileOperationFailed(String)
}

enum LocalLanguageModelInstallState: Equatable, Sendable {
    case notInstalled
    case downloading(receivedBytes: Int64, expectedBytes: Int64)
    case verifying
    case installed
    case failed(LocalLanguageModelStoreError)

    var isBusy: Bool {
        if case .downloading = self { return true }
        return self == .verifying
    }

    var fraction: Double {
        guard case .downloading(let received, let expected) = self, expected > 0 else { return 0 }
        return min(1, max(0, Double(received) / Double(expected)))
    }
}

enum LocalLanguageModelFiles {
    static let stagingFolderName = ".downloads"
    static let stagingExtension = "download"
    /// Room left over after a download, so a model never fills the disk.
    static let diskMargin: Int64 = 500_000_000

    static func defaultDirectory(container: URL? = PrivateFileStore.containerURL) -> URL? {
        container?.appendingPathComponent("Dictation/LanguageModels", isDirectory: true)
    }
    static func stagingDirectory(in dir: URL) -> URL { dir.appendingPathComponent(stagingFolderName, isDirectory: true) }
    static func fileURL(for model: LocalLanguageModelDescriptor, in dir: URL) -> URL { dir.appendingPathComponent(model.fileName) }
    static func stagingURL(for model: LocalLanguageModelDescriptor, in dir: URL) -> URL {
        stagingDirectory(in: dir).appendingPathComponent("\(model.fileName).\(UUID().uuidString).\(stagingExtension)")
    }

    @discardableResult
    static func prepareDirectory(_ dir: URL, container: URL?) -> Bool {
        let staging = stagingDirectory(in: dir)
        guard PrivateFileStore.createDirectory(at: dir, container: container),
              PrivateFileStore.createDirectory(at: staging, container: container) else { return false }
        var url = dir; var values = URLResourceValues(); values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        for entry in (try? FileManager.default.contentsOfDirectory(at: staging, includingPropertiesForKeys: nil)) ?? []
        where entry.pathExtension == stagingExtension { try? FileManager.default.removeItem(at: entry) }
        return true
    }

    static func regularFileSize(at url: URL) -> Int64? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              attrs[.type] as? FileAttributeType == .typeRegular,
              let size = attrs[.size] as? NSNumber else { return nil }
        return size.int64Value
    }

    static func installedURL(for model: LocalLanguageModelDescriptor, in dir: URL) -> URL? {
        let url = fileURL(for: model, in: dir)
        return regularFileSize(at: url) == model.sizeBytes ? url : nil
    }

    static func installedURL(forModelID id: String?, catalog: [LocalLanguageModelDescriptor] = LocalLanguageModelCatalog.all,
                             directory: URL? = defaultDirectory()) -> URL? {
        guard let directory, let model = LocalLanguageModelCatalog.model(id: id, in: catalog) else { return nil }
        return installedURL(for: model, in: directory)
    }

    /// The catalog's models on disk; a file of the wrong size is a leftover and is removed.
    static func scanInstalledModels(in dir: URL, catalog: [LocalLanguageModelDescriptor]) -> Set<String> {
        var installed = Set<String>()
        for model in catalog {
            let url = fileURL(for: model, in: dir)
            guard let size = regularFileSize(at: url) else { continue }
            if size == model.sizeBytes { installed.insert(model.id) } else { try? FileManager.default.removeItem(at: url) }
        }
        return installed
    }

    static func availableDiskBytes(at url: URL) -> Int64? {
        var probe = url
        while !FileManager.default.fileExists(atPath: probe.path), probe.pathComponents.count > 1 { probe.deleteLastPathComponent() }
        return (try? probe.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage
    }

    static func sha256Hex(ofFileAt url: URL) throws -> String {
        let fd = open(url.path, O_RDONLY)
        guard fd >= 0 else { throw LocalLanguageModelStoreError.fileOperationFailed(String(cString: strerror(errno))) }
        defer { close(fd) }
        var hasher = SHA256()
        var buffer = [UInt8](repeating: 0, count: 4 << 20)
        while true {
            if Task.isCancelled { throw CancellationError() }
            let count = buffer.withUnsafeMutableBytes { read(fd, $0.baseAddress!, $0.count) }
            if count < 0 { throw LocalLanguageModelStoreError.fileOperationFailed(String(cString: strerror(errno))) }
            if count == 0 { break }
            buffer.withUnsafeBytes { hasher.update(bufferPointer: UnsafeRawBufferPointer(start: $0.baseAddress, count: count)) }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func verify(fileAt url: URL, against model: LocalLanguageModelDescriptor) throws {
        guard regularFileSize(at: url) == model.sizeBytes else { throw LocalLanguageModelStoreError.unexpectedSize }
        guard try sha256Hex(ofFileAt: url) == model.sha256.lowercased() else { throw LocalLanguageModelStoreError.checksumMismatch }
    }

    static func install(stagedFile: URL, as model: LocalLanguageModelDescriptor, in dir: URL) throws {
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: stagedFile.path)
        guard rename(stagedFile.path, fileURL(for: model, in: dir).path) == 0 else {
            throw LocalLanguageModelStoreError.fileOperationFailed(String(cString: strerror(errno)))
        }
    }

    static func remove(_ model: LocalLanguageModelDescriptor, in dir: URL) throws {
        let url = fileURL(for: model, in: dir)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        do { try FileManager.default.removeItem(at: url) }
        catch { throw LocalLanguageModelStoreError.fileOperationFailed(error.localizedDescription) }
    }
}

// MARK: - Downloading

struct LocalLanguageModelDownloadFailure: Error, Equatable, Sendable {
    enum Reason: Equatable, Sendable { case cancelled, unexpectedSize, httpStatus(Int), transport(String) }
    var reason: Reason
    var resumeData: Data?
}

protocol LocalLanguageModelDownloading: Sendable {
    func download(from url: URL, to destination: URL, expectedBytes: Int64, resumeData: Data?,
                  progress: @escaping @Sendable (Int64, Int64) -> Void) async throws
}

struct URLSessionLocalLanguageModelDownloader: LocalLanguageModelDownloading {
    func download(from url: URL, to destination: URL, expectedBytes: Int64, resumeData: Data?,
                  progress: @escaping @Sendable (Int64, Int64) -> Void) async throws {
        let delegate = Delegate(destination: destination, expectedBytes: expectedBytes, progress: progress)
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60; config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil; config.httpCookieStorage = nil; config.httpShouldSetCookies = false
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { delegate.start(in: session, url: url, resumeData: resumeData, continuation: $0) }
        } onCancel: { delegate.cancel() }
    }

    private final class Delegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
        private let destination: URL, expectedBytes: Int64, progress: @Sendable (Int64, Int64) -> Void
        private let gate = DictationOneShot<Void>(), lock = NSLock()
        private var task: URLSessionDownloadTask?, failure: LocalLanguageModelDownloadFailure.Reason?

        init(destination: URL, expectedBytes: Int64, progress: @escaping @Sendable (Int64, Int64) -> Void) {
            self.destination = destination; self.expectedBytes = expectedBytes; self.progress = progress
        }

        func start(in session: URLSession, url: URL, resumeData: Data?, continuation: CheckedContinuation<Void, Error>) {
            gate.install(continuation)
            let task = resumeData.map { session.downloadTask(withResumeData: $0) } ?? session.downloadTask(with: url)
            if lock.withLock({ self.task = task; return failure == .cancelled }) {
                task.cancel()
                gate.finish(.failure(LocalLanguageModelDownloadFailure(reason: .cancelled, resumeData: nil)))
            } else { task.resume() }
        }

        func cancel() { lock.withLock { () -> URLSessionDownloadTask? in failure = .cancelled; return task }?.cancel() }

        func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didWriteData _: Int64,
                        totalBytesWritten: Int64, totalBytesExpectedToWrite _: Int64) {
            if totalBytesWritten > expectedBytes {
                lock.withLock { if failure != .cancelled { failure = .unexpectedSize } }
                downloadTask.cancel()
            } else { progress(totalBytesWritten, expectedBytes) }
        }

        func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didResumeAtOffset offset: Int64, expectedTotalBytes _: Int64) {
            progress(offset, expectedBytes)
        }

        func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
            var err: LocalLanguageModelDownloadFailure.Reason?
            if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { err = .httpStatus(http.statusCode) }
            else if (LocalLanguageModelFiles.regularFileSize(at: location) ?? 0) > expectedBytes { err = .unexpectedSize }
            else {
                do { try FileManager.default.moveItem(at: location, to: destination) }
                catch { err = .transport(error.localizedDescription) }
            }
            if let err { lock.withLock { if failure == nil { failure = err } } }
        }

        func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            if let reason = lock.withLock({ failure }) {
                gate.finish(.failure(LocalLanguageModelDownloadFailure(reason: reason, resumeData: nil)))
            } else if let error {
                let data = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data
                gate.finish(.failure(LocalLanguageModelDownloadFailure(reason: .transport(error.localizedDescription), resumeData: data)))
            } else { gate.finish(.success(())) }
        }
    }
}

// MARK: - Store

@MainActor
final class LocalLanguageModelStore: ObservableObject {
    let catalog: [LocalLanguageModelDescriptor]
    nonisolated let directory: URL?

    @Published private(set) var installedModelIDs: Set<String> = []
    @Published private(set) var transientStates: [String: LocalLanguageModelInstallState] = [:]
    @Published private(set) var selectedModelID: String?

    private let container: URL?, downloader: LocalLanguageModelDownloading, defaults: UserDefaults
    private let availableDiskBytes: (URL) -> Int64?
    private let onSelectionChange: (@MainActor () -> Void)?
    private var downloads: [String: (token: UUID, task: Task<Void, Never>)] = [:]
    private var downloadStarts: [String: (uptime: TimeInterval, bytes: Int64)] = [:]
    private var resumeData: [String: Data] = [:]
    private var directoryPrepared = false

    init(directory: URL?, container: URL? = PrivateFileStore.containerURL,
         catalog: [LocalLanguageModelDescriptor] = LocalLanguageModelCatalog.all,
         downloader: LocalLanguageModelDownloading = URLSessionLocalLanguageModelDownloader(),
         defaults: UserDefaults = .standard,
         availableDiskBytes: @escaping (URL) -> Int64? = LocalLanguageModelFiles.availableDiskBytes(at:),
         onSelectionChange: (@MainActor () -> Void)? = nil) {
        self.directory = directory; self.container = container; self.catalog = catalog
        self.downloader = downloader; self.defaults = defaults
        self.availableDiskBytes = availableDiskBytes; self.onSelectionChange = onSelectionChange
    }

    func model(id: String?) -> LocalLanguageModelDescriptor? { LocalLanguageModelCatalog.model(id: id, in: catalog) }
    var selectedModel: LocalLanguageModelDescriptor? { model(id: selectedModelID) }
    var selectedModelIsInstalled: Bool { selectedModelID.map(installedModelIDs.contains) ?? false }
    func state(for id: String) -> LocalLanguageModelInstallState {
        transientStates[id] ?? (installedModelIDs.contains(id) ? .installed : .notInstalled)
    }

    nonisolated func modelURL(for id: String?) -> URL? {
        guard let directory, let model = LocalLanguageModelCatalog.model(id: id, in: catalog) else { return nil }
        return LocalLanguageModelFiles.installedURL(for: model, in: directory)
    }

    func refresh() {
        selectedModelID = DictationPreferences.load(from: defaults).correctorModelID
        guard let directory, FileManager.default.fileExists(atPath: directory.path) else { installedModelIDs = []; return }
        if !directoryPrepared, downloads.isEmpty {
            directoryPrepared = LocalLanguageModelFiles.prepareDirectory(directory, container: container)
        }
        installedModelIDs = LocalLanguageModelFiles.scanInstalledModels(in: directory, catalog: catalog)
    }

    /// Only an installed model (or none) can be selected.
    func select(_ id: String?) {
        let next = model(id: id)?.id
        guard id == nil || next.map(installedModelIDs.contains) == true else { return }
        defaults.set(next ?? "", forKey: DefaultsKey.dictationCorrectorModel)
        guard selectedModelID != next else { return }
        selectedModelID = next
        onSelectionChange?()
    }

    private var pendingDownloadBytes: Int64 {
        downloads.keys.reduce(0) { total, id in
            guard let model = model(id: id), case .downloading(let received, _)? = transientStates[id] else { return total }
            return total + max(model.sizeBytes - received, 0)
        }
    }

    @discardableResult
    func download(_ id: String) -> Task<Void, Never>? {
        guard downloads[id] == nil, !installedModelIDs.contains(id) else { return downloads[id]?.task }
        guard let model = model(id: id) else { transientStates[id] = .failed(.unknownModel); return nil }
        guard let directory else { transientStates[id] = .failed(.storageUnavailable); return nil }
        if !directoryPrepared {
            guard LocalLanguageModelFiles.prepareDirectory(directory, container: container) else {
                transientStates[id] = .failed(.storageUnavailable); return nil
            }
            directoryPrepared = true
        }
        if let free = availableDiskBytes(directory).map({ max($0 - pendingDownloadBytes, 0) }) {
            let required = model.sizeBytes + LocalLanguageModelFiles.diskMargin
            if free < required {
                transientStates[id] = .failed(.insufficientDiskSpace(requiredBytes: required, availableBytes: free)); return nil
            }
        }
        let token = UUID()
        downloadStarts[id] = nil
        transientStates[id] = .downloading(receivedBytes: 0, expectedBytes: model.sizeBytes)
        let task = Task<Void, Never> { [weak self] in await self?.runDownload(model, in: directory, token: token) }
        downloads[id] = (token, task)
        return task
    }

    /// Seconds left at the download's average speed so far; nil until there's a second of data.
    func remainingSeconds(for id: String, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> TimeInterval? {
        guard case .downloading(let received, let expected)? = transientStates[id], let start = downloadStarts[id] else { return nil }
        return Self.remainingSeconds(elapsed: now - start.uptime, downloaded: received - start.bytes, left: expected - received)
    }

    nonisolated static func remainingSeconds(elapsed: TimeInterval, downloaded: Int64, left: Int64) -> TimeInterval? {
        guard elapsed >= 1, downloaded > 0 else { return nil }
        return elapsed * Double(max(left, 0)) / Double(downloaded)
    }

    func cancelDownload(_ id: String) {
        resumeData[id] = nil
        if let download = downloads.removeValue(forKey: id) { download.task.cancel(); transientStates[id] = nil }
        else if case .failed = transientStates[id] { transientStates[id] = nil }
    }

    func cancelAllDownloads() {
        for id in Array(downloads.keys) { cancelDownload(id) }
        resumeData.removeAll()
    }

    func delete(_ id: String) {
        cancelDownload(id)
        guard let model = model(id: id) else { return }
        if let directory {
            do { try LocalLanguageModelFiles.remove(model, in: directory) }
            catch let err as LocalLanguageModelStoreError { transientStates[id] = .failed(err); return }
            catch { transientStates[id] = .failed(.fileOperationFailed(error.localizedDescription)); return }
        }
        installedModelIDs.remove(id); transientStates[id] = nil
        if selectedModelID == id || DictationPreferences.load(from: defaults).correctorModelID == id { select(nil) }
    }

    private func runDownload(_ model: LocalLanguageModelDescriptor, in dir: URL, token: UUID) async {
        let staging = LocalLanguageModelFiles.stagingURL(for: model, in: dir)
        defer { try? FileManager.default.removeItem(at: staging) }
        let id = model.id
        do {
            try Task.checkCancellation()
            try await downloader.download(
                from: model.downloadURL, to: staging, expectedBytes: model.sizeBytes,
                resumeData: resumeData.removeValue(forKey: id),
                progress: { [weak self] received, expected in
                    Task { @MainActor [weak self] in self?.reportProgress(id: id, token: token, received: received, expected: expected) }
                })
            guard downloads[id]?.token == token else { return }
            try Task.checkCancellation()
            transientStates[id] = .verifying
            let verify = Task.detached(priority: .utility) {
                try LocalLanguageModelFiles.verify(fileAt: staging, against: model)
            }
            try await withTaskCancellationHandler { try await verify.value } onCancel: { verify.cancel() }
            // Commit on the store's actor so a cancelled attempt cannot overwrite or delete a retry.
            guard downloads[id]?.token == token else { return }
            try Task.checkCancellation()
            try LocalLanguageModelFiles.install(stagedFile: staging, as: model, in: dir)
            downloads[id] = nil; transientStates[id] = nil
            installedModelIDs.insert(id)
            // The first model downloaded (or one replacing a missing selection) is put to use.
            let stored = DictationPreferences.load(from: defaults).correctorModelID
            if [selectedModelID, stored].allSatisfy({ $0.map { self.model(id: $0) == nil || !installedModelIDs.contains($0) } ?? true }) {
                select(id)
            }
        } catch let failure as LocalLanguageModelDownloadFailure {
            guard downloads[id]?.token == token else { return }
            if let data = failure.resumeData { resumeData[id] = data }
            downloads[id] = nil
            switch failure.reason {
            case .cancelled: transientStates[id] = nil
            case .httpStatus(let code): transientStates[id] = .failed(.httpStatus(code))
            case .unexpectedSize: transientStates[id] = .failed(.unexpectedSize)
            case .transport(let message): transientStates[id] = .failed(.downloadFailed(message))
            }
        } catch let err as LocalLanguageModelStoreError {
            if downloads[id]?.token == token { downloads[id] = nil; transientStates[id] = .failed(err) }
        } catch is CancellationError {
            if downloads[id]?.token == token { downloads[id] = nil; transientStates[id] = nil }
        } catch {
            if downloads[id]?.token == token { downloads[id] = nil; transientStates[id] = .failed(.downloadFailed(error.localizedDescription)) }
        }
    }

    private func reportProgress(id: String, token: UUID, received: Int64, expected: Int64) {
        guard downloads[id]?.token == token, case .downloading(let previous, let previousExpected)? = transientStates[id] else { return }
        if downloadStarts[id] == nil { downloadStarts[id] = (ProcessInfo.processInfo.systemUptime, received) }
        let next = LocalLanguageModelInstallState.downloading(receivedBytes: received, expectedBytes: expected > 0 ? expected : previousExpected)
        guard Int(next.fraction * 1_000) != Int((transientStates[id]?.fraction ?? 0) * 1_000) || previous == 0 else { return }
        transientStates[id] = next
    }
}
