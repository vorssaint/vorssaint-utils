// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import CryptoKit
import Darwin
import Foundation

enum WhisperModelStoreError: Error, Equatable, Sendable {
    case unknownModel, storageUnavailable, unexpectedSize, checksumMismatch
    case insufficientDiskSpace(requiredBytes: Int64, availableBytes: Int64)
    case httpStatus(Int)
    case downloadFailed(String)
    case sizeMismatch(expectedBytes: Int64, actualBytes: Int64)
    case fileOperationFailed(String)
}

enum WhisperModelFiles {
    static let stagingFolderName = ".downloads"
    static let stagingExtension = "download"

    static func defaultDirectory(container: URL? = PrivateFileStore.containerURL) -> URL? {
        container?.appendingPathComponent("Dictation/Models", isDirectory: true)
    }
    static func stagingDirectory(in dir: URL) -> URL { dir.appendingPathComponent(stagingFolderName, isDirectory: true) }
    static func fileURL(for model: WhisperModelDescriptor, in dir: URL) -> URL { dir.appendingPathComponent(model.fileName) }
    static func stagingURL(for model: WhisperModelDescriptor, in dir: URL) -> URL {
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

    static func installedURL(for model: WhisperModelDescriptor, in dir: URL) -> URL? {
        let url = fileURL(for: model, in: dir)
        return regularFileSize(at: url) == model.sizeBytes ? url : nil
    }

    static func installedURL(forModelID id: String?, catalog: [WhisperModelDescriptor]? = nil,
                             directory: URL? = defaultDirectory()) -> URL? {
        guard let directory, let id else { return nil }
        if catalog == nil { WhisperModelCatalog.loadCache(in: directory) }
        let models = catalog ?? WhisperModelCatalog.all
        guard let model = models.first(where: { $0.id == id }) else { return nil }
        return installedURL(for: model, in: directory)
    }

    static func scanInstalledModels(in dir: URL, catalog: [WhisperModelDescriptor]) -> Set<String> {
        var installed = Set<String>()
        for model in catalog {
            let url = fileURL(for: model, in: dir)
            guard let size = regularFileSize(at: url) else { continue }
            if size == model.sizeBytes { installed.insert(model.id) } else { try? FileManager.default.removeItem(at: url) }
        }
        return installed
    }

    static func sha256Hex(ofFileAt url: URL) throws -> String {
        let fd = open(url.path, O_RDONLY)
        guard fd >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        defer { close(fd) }
        var hasher = SHA256()
        var buf = [UInt8](repeating: 0, count: 1_048_576)
        while true {
            if Task.isCancelled { throw CancellationError() }
            let n = buf.withUnsafeMutableBytes { read(fd, $0.baseAddress!, $0.count) }
            if n < 0 { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
            if n == 0 { break }
            buf.withUnsafeBytes { hasher.update(bufferPointer: UnsafeRawBufferPointer(start: $0.baseAddress, count: n)) }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func verify(fileAt url: URL, against model: WhisperModelDescriptor) throws {
        let size = regularFileSize(at: url) ?? 0
        guard size == model.sizeBytes else { throw WhisperModelStoreError.sizeMismatch(expectedBytes: model.sizeBytes, actualBytes: size) }
        guard try sha256Hex(ofFileAt: url) == model.sha256.lowercased() else { throw WhisperModelStoreError.checksumMismatch }
    }

    static func install(stagedFile: URL, as model: WhisperModelDescriptor, in dir: URL) throws {
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: stagedFile.path)
        guard rename(stagedFile.path, fileURL(for: model, in: dir).path) == 0 else {
            throw WhisperModelStoreError.fileOperationFailed(String(cString: strerror(errno)))
        }
    }

    static func remove(_ model: WhisperModelDescriptor, in dir: URL) throws {
        let url = fileURL(for: model, in: dir)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        do { try FileManager.default.removeItem(at: url) }
        catch { throw WhisperModelStoreError.fileOperationFailed(error.localizedDescription) }
    }
}

struct WhisperModelDownloadFailure: Error, Equatable, Sendable {
    enum Reason: Equatable, Sendable { case cancelled, unexpectedSize, httpStatus(Int), transport(String) }
    var reason: Reason
    var resumeData: Data?
}

protocol WhisperModelDownloading: Sendable {
    func download(from url: URL, to destination: URL, expectedBytes: Int64, resumeData: Data?,
                  progress: @escaping @Sendable (Int64, Int64) -> Void) async throws
}

struct URLSessionWhisperModelDownloader: WhisperModelDownloading {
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
        private var task: URLSessionDownloadTask?, failure: WhisperModelDownloadFailure.Reason?

        init(destination: URL, expectedBytes: Int64, progress: @escaping @Sendable (Int64, Int64) -> Void) {
            self.destination = destination; self.expectedBytes = expectedBytes; self.progress = progress
        }

        func start(in session: URLSession, url: URL, resumeData: Data?, continuation: CheckedContinuation<Void, Error>) {
            gate.install(continuation)
            let task = resumeData.map { session.downloadTask(withResumeData: $0) } ?? session.downloadTask(with: url)
            if lock.withLock({ self.task = task; return failure == .cancelled }) {
                task.cancel()
                gate.finish(.failure(WhisperModelDownloadFailure(reason: .cancelled, resumeData: nil)))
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
            var err: WhisperModelDownloadFailure.Reason?
            if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { err = .httpStatus(http.statusCode) }
            else if (WhisperModelFiles.regularFileSize(at: location) ?? 0) > expectedBytes { err = .unexpectedSize }
            else {
                do { try FileManager.default.moveItem(at: location, to: destination) }
                catch { err = .transport(error.localizedDescription) }
            }
            if let err { lock.withLock { if failure == nil { failure = err } } }
        }

        func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            if let reason = lock.withLock({ failure }) {
                gate.finish(.failure(WhisperModelDownloadFailure(reason: reason, resumeData: nil)))
            } else if let error {
                let data = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data
                gate.finish(.failure(WhisperModelDownloadFailure(reason: .transport(error.localizedDescription), resumeData: data)))
            } else { gate.finish(.success(())) }
        }
    }
}

enum WhisperModelInstallState: Equatable, Sendable {
    case notInstalled
    case downloading(receivedBytes: Int64, expectedBytes: Int64)
    case verifying
    case installed
    case failed(WhisperModelStoreError)

    var isBusy: Bool {
        if case .downloading = self { return true }
        return self == .verifying
    }

    var fraction: Double {
        guard case .downloading(let received, let expected) = self, expected > 0 else { return 0 }
        return min(1, max(0, Double(received) / Double(expected)))
    }
}

@MainActor
final class WhisperModelStore: ObservableObject {
    @Published private(set) var catalog: [WhisperModelDescriptor]
    nonisolated let directory: URL?

    @Published private(set) var installedModelIDs: Set<String> = []
    @Published private(set) var transientStates: [String: WhisperModelInstallState] = [:]
    @Published private(set) var selectedModelID: String?
    @Published private(set) var capabilities: DictationSystemCapabilities
    @Published private(set) var benchmarks: [String: WhisperBenchmark]
    private var catalogRefreshRequested = false
    private var downloadStarts: [String: (uptime: TimeInterval, bytes: Int64)] = [:]

    private let usesSharedCatalog: Bool
    private nonisolated let catalogLock = NSLock()
    private nonisolated(unsafe) var catalogSnapshot: [WhisperModelDescriptor]
    private let container: URL?, downloader: WhisperModelDownloading, defaults: UserDefaults
    private let capabilitiesProvider: (URL?) -> DictationSystemCapabilities
    private let onSelectionChange: (@MainActor () -> Void)?
    private var downloads: [String: (token: UUID, task: Task<Void, Never>)] = [:]
    private var resumeData: [String: Data] = [:]
    private var directoryPrepared = false

    init(directory: URL?, container: URL? = PrivateFileStore.containerURL,
         catalog: [WhisperModelDescriptor]? = nil,
         downloader: WhisperModelDownloading = URLSessionWhisperModelDownloader(),
         defaults: UserDefaults = .standard,
         capabilitiesProvider: @escaping (URL?) -> DictationSystemCapabilities = DictationSystemCapabilities.current(modelsDirectory:),
         onSelectionChange: (@MainActor () -> Void)? = nil) {
        self.directory = directory; self.container = container
        self.usesSharedCatalog = catalog == nil
        if usesSharedCatalog, let directory { WhisperModelCatalog.loadCache(in: directory) }
        let initialCatalog = catalog ?? WhisperModelCatalog.all
        self.catalog = initialCatalog
        self.catalogSnapshot = initialCatalog
        self.benchmarks = usesSharedCatalog ? WhisperModelCatalog.benchmarks : [:]
        self.downloader = downloader; self.defaults = defaults
        self.capabilitiesProvider = capabilitiesProvider; self.onSelectionChange = onSelectionChange
        capabilities = capabilitiesProvider(directory)
    }

    func benchmark(for model: WhisperModelDescriptor) -> WhisperBenchmark? { benchmarks[model.id] }

    /// Refreshes the speech catalog and its benchmarks from the CDN once per launch; a failed fetch
    /// is retried on the next call. Bundled models and benchmarks are already available offline.
    func loadBenchmarks() {
        guard usesSharedCatalog, !catalogRefreshRequested else { return }
        catalogRefreshRequested = true
        let dir = directory
        Task { [weak self] in
            let response = try? await URLSession.shared.data(from: WhisperModelCatalog.catalogURL)
            guard let self else { return }
            guard let data = response?.0, WhisperModelCatalog.update(with: data) else {
                catalogRefreshRequested = false
                return
            }
            if let dir { WhisperModelCatalog.saveCache(data, in: dir) }
            syncSharedCatalog()
            if let dir, FileManager.default.fileExists(atPath: dir.path) {
                installedModelIDs = WhisperModelFiles.scanInstalledModels(in: dir, catalog: catalog)
            }
        }
    }

    private func syncSharedCatalog() {
        guard usesSharedCatalog else { return }
        let latest = WhisperModelCatalog.all
        catalog = latest
        catalogLock.withLock { catalogSnapshot = latest }
        benchmarks = WhisperModelCatalog.benchmarks
    }

    func model(id: String?) -> WhisperModelDescriptor? { id.flatMap { id in catalog.first { $0.id == id } } }
    var selectedModel: WhisperModelDescriptor? { model(id: selectedModelID) }
    var selectedModelIsInstalled: Bool { selectedModelID.map(installedModelIDs.contains) ?? false }
    func state(for id: String) -> WhisperModelInstallState { transientStates[id] ?? (installedModelIDs.contains(id) ? .installed : .notInstalled) }

    var pendingDownloadBytes: Int64 {
        downloads.keys.reduce(0) { total, id in
            guard let model = model(id: id), case .downloading(let received, _)? = transientStates[id] else { return total }
            return total + max(model.sizeBytes - received, 0)
        }
    }

    func compatibilities(languages: [DictationLanguage]) -> [String: WhisperModelCompatibility] {
        var free = capabilities
        free.availableDiskBytes = capabilities.availableDiskBytes.map { max($0 - pendingDownloadBytes, 0) }
        return WhisperModelCompatibilityEvaluator.compatibilities(
            of: catalog, on: free, installedIDs: installedModelIDs.union(downloads.keys), languages: languages)
    }

    nonisolated func modelURL(for id: String) -> URL? {
        let models = catalogLock.withLock { catalogSnapshot }
        guard let directory, let model = models.first(where: { $0.id == id }) else { return nil }
        return WhisperModelFiles.installedURL(for: model, in: directory)
    }

    func refresh() {
        capabilities = capabilitiesProvider(directory)
        if let raw = defaults.string(forKey: DefaultsKey.dictationWhisperModel)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty {
            let migrated = WhisperModelCatalog.migratedModelID(raw)
            if migrated != raw { defaults.set(migrated, forKey: DefaultsKey.dictationWhisperModel) }
        }
        selectedModelID = DictationPreferences.load(from: defaults).whisperModelID
        guard let directory, FileManager.default.fileExists(atPath: directory.path) else { installedModelIDs = []; return }
        if usesSharedCatalog {
            WhisperModelCatalog.loadCache(in: directory)
            syncSharedCatalog()
        }
        if !directoryPrepared, downloads.isEmpty { directoryPrepared = WhisperModelFiles.prepareDirectory(directory, container: container) }
        installedModelIDs = WhisperModelFiles.scanInstalledModels(in: directory, catalog: catalog)
    }

    func select(_ id: String?) {
        let next = id.flatMap { model(id: $0)?.id }
        guard id == nil || next.map(installedModelIDs.contains) == true else { return }
        defaults.set(next ?? "", forKey: DefaultsKey.dictationWhisperModel)
        guard selectedModelID != next else { return }
        selectedModelID = next
        onSelectionChange?()
    }

    @discardableResult
    func download(_ id: String) -> Task<Void, Never>? {
        guard downloads[id] == nil, !installedModelIDs.contains(id) else { return downloads[id]?.task }
        guard let model = model(id: id) else { transientStates[id] = .failed(.unknownModel); return nil }
        guard let directory else { transientStates[id] = .failed(.storageUnavailable); return nil }
        if !directoryPrepared {
            guard WhisperModelFiles.prepareDirectory(directory, container: container) else {
                transientStates[id] = .failed(.storageUnavailable); return nil
            }
            directoryPrepared = true
        }
        capabilities = capabilitiesProvider(directory)
        if let avail = capabilities.availableDiskBytes.map({ max($0 - pendingDownloadBytes, 0) }) {
            let req = WhisperModelCompatibilityEvaluator.requiredDiskBytes(for: model)
            if avail < req { transientStates[id] = .failed(.insufficientDiskSpace(requiredBytes: req, availableBytes: avail)); return nil }
        }
        let token = UUID()
        downloadStarts[id] = nil
        transientStates[id] = .downloading(receivedBytes: 0, expectedBytes: model.sizeBytes)
        let task = Task<Void, Never> { [weak self] in await self?.runDownload(model, in: directory, token: token) }
        downloads[id] = (token, task)
        return task
    }

    /// Seconds left in a download at its average speed so far; nil until there's a second of data.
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
        if let dl = downloads.removeValue(forKey: id) { dl.task.cancel(); transientStates[id] = nil }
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
            do { try WhisperModelFiles.remove(model, in: directory) }
            catch let err as WhisperModelStoreError { transientStates[id] = .failed(err); return }
            catch { transientStates[id] = .failed(.fileOperationFailed(error.localizedDescription)); return }
        }
        installedModelIDs.remove(id); transientStates[id] = nil
        if selectedModelID == id || DictationPreferences.load(from: defaults).whisperModelID == id { select(nil) }
    }

    private func runDownload(_ model: WhisperModelDescriptor, in dir: URL, token: UUID) async {
        let staging = WhisperModelFiles.stagingURL(for: model, in: dir)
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
                try WhisperModelFiles.verify(fileAt: staging, against: model)
            }
            try await withTaskCancellationHandler { try await verify.value } onCancel: { verify.cancel() }
            // Commit on the store's actor so a cancelled attempt cannot overwrite or delete a retry.
            guard downloads[id]?.token == token else { return }
            try Task.checkCancellation()
            try WhisperModelFiles.install(stagedFile: staging, as: model, in: dir)
            downloads[id] = nil; transientStates[id] = nil
            installedModelIDs.insert(id)
            let stored = DictationPreferences.load(from: defaults).whisperModelID
            if [selectedModelID, stored].allSatisfy({ $0.map { self.model(id: $0) == nil || !installedModelIDs.contains($0) } ?? true }) {
                select(id)
            }
        } catch let failure as WhisperModelDownloadFailure {
            guard downloads[id]?.token == token else { return }
            if let data = failure.resumeData { resumeData[id] = data }
            downloads[id] = nil
            switch failure.reason {
            case .cancelled: transientStates[id] = nil
            case .httpStatus(let code): transientStates[id] = .failed(.httpStatus(code))
            case .unexpectedSize: transientStates[id] = .failed(.unexpectedSize)
            case .transport(let msg): transientStates[id] = .failed(.downloadFailed(msg))
            }
        } catch let err as WhisperModelStoreError {
            if downloads[id]?.token == token { downloads[id] = nil; transientStates[id] = .failed(err) }
        } catch is CancellationError {
            if downloads[id]?.token == token { downloads[id] = nil; transientStates[id] = nil }
        } catch {
            if downloads[id]?.token == token { downloads[id] = nil; transientStates[id] = .failed(.downloadFailed(error.localizedDescription)) }
        }
    }

    private func reportProgress(id: String, token: UUID, received: Int64, expected: Int64) {
        guard downloads[id]?.token == token, case .downloading(let prevRecv, let prevExp)? = transientStates[id] else { return }
        if downloadStarts[id] == nil { downloadStarts[id] = (ProcessInfo.processInfo.systemUptime, received) }
        let next = WhisperModelInstallState.downloading(receivedBytes: received, expectedBytes: expected > 0 ? expected : prevExp)
        guard Int(next.fraction * 1_000) != Int((transientStates[id]?.fraction ?? 0) * 1_000) || prevRecv == 0 else { return }
        transientStates[id] = next
    }
}
