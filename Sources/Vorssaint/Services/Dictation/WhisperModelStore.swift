// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

/// Bytes received for a model being downloaded.
struct WhisperModelDownloadProgress: Equatable, Sendable {
    var receivedBytes: Int64
    var expectedBytes: Int64

    /// 0...1, or 0 while the size is unknown.
    var fraction: Double {
        guard expectedBytes > 0 else { return 0 }
        return min(1, max(0, Double(receivedBytes) / Double(expectedBytes)))
    }
}

/// Where one catalog model stands on this Mac.
enum WhisperModelInstallState: Equatable, Sendable {
    case notInstalled
    case downloading(WhisperModelDownloadProgress)
    /// Downloaded; its size and SHA-256 are being checked.
    case verifying
    case installed
    /// The last attempt failed. The model is not installed; downloading again
    /// continues where the transfer stopped when the server allows it.
    case failed(WhisperModelStoreError)

    var isBusy: Bool {
        switch self {
        case .downloading, .verifying: return true
        case .notInstalled, .installed, .failed: return false
        }
    }
}

/// The downloaded Whisper models: which are installed, which is selected, and
/// the downloads in flight. Settings drives it; the Whisper engine only needs
/// `WhisperModelFiles.installedURL(forModelID:)` or `modelURL(for:)`.
///
/// A download is staged next to the models, checked against the catalog's
/// size and SHA-256 off the main thread and renamed into place only when it
/// matches, so no partial or unverified file is ever at a model's path. Every
/// failure removes what it staged.
@MainActor
final class WhisperModelStore: ObservableObject {
    let catalog: [WhisperModelDescriptor]
    /// Nil when the Application Support folder cannot be named.
    nonisolated let directory: URL?

    @Published private(set) var installedModelIDs: Set<String> = []
    /// Downloads in flight and the last failure of each model; installed and
    /// not-installed models have no entry.
    @Published private(set) var transientStates: [String: WhisperModelInstallState] = [:]
    /// Mirrors `DefaultsKey.dictationWhisperModel`; nil when none is selected.
    @Published private(set) var selectedModelID: String?
    @Published private(set) var capabilities: DictationSystemCapabilities

    private let container: URL?
    private let downloader: WhisperModelDownloading
    private let defaults: UserDefaults
    private let capabilitiesProvider: (URL?) -> DictationSystemCapabilities
    private let onSelectionChange: (@MainActor () -> Void)?
    private var downloads: [String: (token: UUID, task: Task<Void, Never>)] = [:]
    private var resumeData: [String: Data] = [:]
    private var directoryPrepared = false

    /// - Parameters:
    ///   - directory: The models folder; `WhisperModelFiles.defaultDirectory()` in the app.
    ///   - container: The root `PrivateFileStore` tightens permissions up to.
    ///   - onSelectionChange: Called after the selected model changes, so the
    ///     controller can load the new model or drop the old one.
    init(directory: URL?,
         container: URL? = PrivateFileStore.containerURL,
         catalog: [WhisperModelDescriptor] = WhisperModelCatalog.all,
         downloader: WhisperModelDownloading = URLSessionWhisperModelDownloader(),
         defaults: UserDefaults = .standard,
         capabilitiesProvider: @escaping (URL?) -> DictationSystemCapabilities
            = DictationSystemCapabilities.current(modelsDirectory:),
         onSelectionChange: (@MainActor () -> Void)? = nil) {
        self.directory = directory
        self.container = container
        self.catalog = catalog
        self.downloader = downloader
        self.defaults = defaults
        self.capabilitiesProvider = capabilitiesProvider
        self.onSelectionChange = onSelectionChange
        capabilities = capabilitiesProvider(directory)
    }

    // MARK: - Reading

    func model(id: String?) -> WhisperModelDescriptor? {
        guard let id else { return nil }
        return catalog.first { $0.id == id }
    }

    /// A download in flight or the last failure wins over what is on disk, so
    /// a deletion that failed shows its error; `installedModelIDs` still tells
    /// whether the file is there. `cancelDownload` dismisses a failure.
    func state(for id: String) -> WhisperModelInstallState {
        if let transient = transientStates[id] { return transient }
        return installedModelIDs.contains(id) ? .installed : .notInstalled
    }

    var selectedModel: WhisperModelDescriptor? { model(id: selectedModelID) }

    /// The selected model is on disk and ready for the engine.
    var selectedModelIsInstalled: Bool {
        selectedModelID.map(installedModelIDs.contains) ?? false
    }

    /// Every catalog model's verdict for this Mac, the suggested one marked
    /// `.recommended`. The space downloads in flight still need is taken
    /// from the free space; a model already downloading needs none more.
    func compatibilities(language: DictationLanguage) -> [String: WhisperModelCompatibility] {
        var free = capabilities
        free.availableDiskBytes = freeDiskBytes(capabilities.availableDiskBytes)
        return WhisperModelCompatibilityEvaluator.compatibilities(
            of: catalog, on: free, installedIDs: installedModelIDs.union(downloads.keys), language: language)
    }

    /// Bytes the downloads in flight have yet to write.
    var pendingDownloadBytes: Int64 {
        downloads.keys.reduce(Int64(0)) { total, id in
            guard let model = model(id: id) else { return total }
            switch transientStates[id] {
            case .downloading(let progress)?:
                return total + max(model.sizeBytes - progress.receivedBytes, 0)
            default:
                // Verifying: the whole file is already staged on this volume.
                return total
            }
        }
    }

    private func freeDiskBytes(_ available: Int64?) -> Int64? {
        available.map { max($0 - pendingDownloadBytes, 0) }
    }

    /// The installed file for `id`, nil unless it is there and complete. Safe
    /// from any thread.
    nonisolated func modelURL(for id: String) -> URL? {
        guard let directory, let model = catalog.first(where: { $0.id == id }) else { return nil }
        return WhisperModelFiles.installedURL(for: model, in: directory)
    }

    // MARK: - Refreshing

    /// Rescans the folder, rereads the selection and measures the Mac again.
    /// Cheap enough for every appearance of the Settings page.
    func refresh() {
        capabilities = capabilitiesProvider(directory)
        selectedModelID = DictationPreferences.load(from: defaults).whisperModelID
        guard let directory else {
            installedModelIDs = []
            return
        }
        if FileManager.default.fileExists(atPath: directory.path) {
            if !directoryPrepared, downloads.isEmpty {
                // Clears staging files an interrupted run left behind.
                directoryPrepared = WhisperModelFiles.prepareDirectory(directory, container: container)
            }
            installedModelIDs = WhisperModelFiles.scanInstalledModels(in: directory, catalog: catalog)
        } else {
            installedModelIDs = []
        }
    }

    // MARK: - Selecting

    /// Selects an installed catalog model, or none with nil. Writes the
    /// preference the controller reads. A model that is not installed cannot
    /// be selected: the engine would only find its file missing. Settings
    /// selects through here rather than writing the preference itself, so
    /// `selectedModelID` and the controller follow at once.
    func select(_ id: String?) {
        let next = id.flatMap { model(id: $0)?.id }
        guard id == nil || next.map(installedModelIDs.contains) == true else { return }
        defaults.set(next ?? "", forKey: DefaultsKey.dictationWhisperModel)
        guard selectedModelID != next else { return }
        selectedModelID = next
        onSelectionChange?()
    }

    // MARK: - Downloading

    /// Starts downloading a model, or does nothing when it is installed or
    /// already downloading. The returned task ends when the attempt does;
    /// callers other than tests can ignore it.
    @discardableResult
    func download(_ id: String) -> Task<Void, Never>? {
        guard downloads[id] == nil, !installedModelIDs.contains(id) else { return downloads[id]?.task }
        guard let model = model(id: id) else {
            transientStates[id] = .failed(.unknownModel)
            return nil
        }
        guard let directory else {
            transientStates[id] = .failed(.storageUnavailable)
            return nil
        }
        if !directoryPrepared {
            guard WhisperModelFiles.prepareDirectory(directory, container: container) else {
                transientStates[id] = .failed(.storageUnavailable)
                return nil
            }
            directoryPrepared = true
        }
        capabilities = capabilitiesProvider(directory)
        if let available = freeDiskBytes(capabilities.availableDiskBytes) {
            let required = WhisperModelCompatibilityEvaluator.requiredDiskBytes(for: model)
            if available < required {
                transientStates[id] = .failed(.insufficientDiskSpace(requiredBytes: required,
                                                                     availableBytes: available))
                return nil
            }
        }

        let token = UUID()
        transientStates[id] = .downloading(WhisperModelDownloadProgress(receivedBytes: 0,
                                                                        expectedBytes: model.sizeBytes))
        let task = Task<Void, Never> { [weak self] in
            guard let self else { return }
            await self.runDownload(model, in: directory, token: token)
        }
        downloads[id] = (token, task)
        return task
    }

    /// Stops a download and discards everything it fetched.
    func cancelDownload(_ id: String) {
        resumeData[id] = nil
        guard let download = downloads.removeValue(forKey: id) else {
            if case .failed = transientStates[id] { transientStates[id] = nil }
            return
        }
        download.task.cancel()
        transientStates[id] = nil
    }

    /// Stops every download, for when Dictation is switched off or the app quits.
    func cancelAllDownloads() {
        for id in Array(downloads.keys) { cancelDownload(id) }
        resumeData.removeAll()
    }

    // MARK: - Deleting

    /// Removes a model from disk. Deleting the selected model clears the
    /// selection, so the engine reports that no model is selected rather than
    /// failing to open a missing file.
    func delete(_ id: String) {
        cancelDownload(id)
        guard let model = model(id: id) else { return }
        if let directory {
            do {
                try WhisperModelFiles.remove(model, in: directory)
            } catch let error as WhisperModelStoreError {
                transientStates[id] = .failed(error)
                return
            } catch {
                transientStates[id] = .failed(.fileOperationFailed(error.localizedDescription))
                return
            }
        }
        installedModelIDs.remove(id)
        transientStates[id] = nil
        if selectedModelID == id || DictationPreferences.load(from: defaults).whisperModelID == id {
            select(nil)
        }
    }

    // MARK: - Private

    private func runDownload(_ model: WhisperModelDescriptor, in directory: URL, token: UUID) async {
        let staging = WhisperModelFiles.stagingURL(for: model, in: directory)
        defer { try? FileManager.default.removeItem(at: staging) }
        let previousResumeData = resumeData.removeValue(forKey: model.id)
        let id = model.id

        do {
            try await downloader.download(
                from: model.downloadURL,
                to: staging,
                expectedBytes: model.sizeBytes,
                resumeData: previousResumeData,
                progress: { [weak self] received, expected in
                    Task { @MainActor [weak self] in
                        self?.reportProgress(id: id, token: token, received: received, expected: expected)
                    }
                })
            guard isCurrent(id, token), !Task.isCancelled else { return }

            transientStates[id] = .verifying
            let verification = Task.detached(priority: .utility) {
                try WhisperModelFiles.verify(fileAt: staging, against: model)
                try WhisperModelFiles.install(stagedFile: staging, as: model, in: directory)
            }
            try await withTaskCancellationHandler {
                try await verification.value
            } onCancel: {
                verification.cancel()
            }
            guard isCurrent(id, token) else {
                // Cancelled while the verified file was going in: a cancel
                // leaves nothing behind, so take it back out.
                try? WhisperModelFiles.remove(model, in: directory)
                return
            }
            finishDownload(id, state: nil)
            installedModelIDs.insert(id)
            // Nothing usable is selected (none, or a model that is not on
            // this Mac, such as one named by a restored backup): use this one.
            let stored = DictationPreferences.load(from: defaults).whisperModelID
            if [selectedModelID, stored].allSatisfy({ $0.map { !isUsable($0) } ?? true }) {
                select(id)
            }
        } catch let failure as WhisperModelDownloadFailure {
            guard isCurrent(id, token) else { return }
            if let data = failure.resumeData { resumeData[id] = data }
            switch failure.reason {
            case .cancelled: finishDownload(id, state: nil)
            case .httpStatus(let status): finishDownload(id, state: .failed(.httpStatus(status)))
            case .unexpectedSize: finishDownload(id, state: .failed(.unexpectedSize))
            case .transport(let description): finishDownload(id, state: .failed(.downloadFailed(description)))
            }
        } catch let error as WhisperModelStoreError {
            guard isCurrent(id, token) else { return }
            finishDownload(id, state: .failed(error))
        } catch is CancellationError {
            guard isCurrent(id, token) else { return }
            finishDownload(id, state: nil)
        } catch {
            guard isCurrent(id, token) else { return }
            finishDownload(id, state: .failed(.downloadFailed(error.localizedDescription)))
        }
    }

    /// A catalog model whose file is installed.
    private func isUsable(_ id: String) -> Bool {
        model(id: id) != nil && installedModelIDs.contains(id)
    }

    private func isCurrent(_ id: String, _ token: UUID) -> Bool {
        downloads[id]?.token == token
    }

    private func finishDownload(_ id: String, state: WhisperModelInstallState?) {
        downloads[id] = nil
        transientStates[id] = state
    }

    /// Publishes progress in steps of a tenth of a percent, so a fast
    /// connection does not redraw Settings for every packet.
    private func reportProgress(id: String, token: UUID, received: Int64, expected: Int64) {
        guard isCurrent(id, token), case .downloading(let current)? = transientStates[id] else { return }
        let next = WhisperModelDownloadProgress(receivedBytes: received,
                                                expectedBytes: expected > 0 ? expected : current.expectedBytes)
        guard Int(next.fraction * 1_000) != Int(current.fraction * 1_000) || current.receivedBytes == 0 else { return }
        transientStates[id] = .downloading(next)
    }
}
