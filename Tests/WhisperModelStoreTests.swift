// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CryptoKit
import Foundation

/// The Whisper model store against a temporary folder and a stubbed
/// downloader: verification, atomic install, cleanup, selection and deletion.
enum WhisperModelStoreTests {
    static func run(_ suite: TestSuite) {
        MainActor.assumeIsolated {
            files(suite)
            downloads(suite)
            failures(suite)
            cancellation(suite)
            selectionAndDeletion(suite)
            diskReservations(suite)
            staleSelection(suite)
        }
    }

    // MARK: - Fixtures

    /// Stands in for URLSession: writes the configured bytes, or fails, or
    /// waits until it is cancelled.
    final class StubDownloader: WhisperModelDownloading, @unchecked Sendable {
        enum Behavior {
            case deliver(Data)
            case fail(WhisperModelDownloadFailure)
            case hang
        }

        private let lock = NSLock()
        private var behavior: Behavior
        private var _calls = 0
        private var _resumeData: [Data?] = []

        init(_ behavior: Behavior) { self.behavior = behavior }

        var calls: Int { lock.withLock { _calls } }
        var receivedResumeData: [Data?] { lock.withLock { _resumeData } }
        func set(_ behavior: Behavior) { lock.withLock { self.behavior = behavior } }

        func download(from url: URL, to destination: URL, expectedBytes: Int64, resumeData: Data?,
                      progress: @escaping @Sendable (Int64, Int64) -> Void) async throws {
            let behavior = lock.withLock { () -> Behavior in
                _calls += 1
                _resumeData.append(resumeData)
                return self.behavior
            }
            switch behavior {
            case .deliver(let data):
                progress(Int64(data.count / 2), expectedBytes)
                try data.write(to: destination)
                progress(Int64(data.count), expectedBytes)
            case .fail(let failure):
                // A real transfer leaves its partial bytes at the staging path.
                try Data([1, 2, 3]).write(to: destination)
                throw failure
            case .hang:
                try Data([1, 2, 3]).write(to: destination)
                while !Task.isCancelled { try? await Task.sleep(nanoseconds: 5_000_000) }
                throw WhisperModelDownloadFailure(reason: .cancelled, resumeData: nil)
            }
        }
    }

    @MainActor
    final class Flag {
        var isSet = false
    }

    struct Fixture {
        let root: URL
        let directory: URL
        let defaults: UserDefaults
        let model: WhisperModelDescriptor
        let other: WhisperModelDescriptor
        let payload: Data
    }

    private static func makeFixture() -> Fixture {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("WhisperModelStoreTests-\(UUID().uuidString)", isDirectory: true)
        let defaults = UserDefaults(suiteName: "vorss.tests.whisper-model-store")!
        defaults.removePersistentDomain(forName: "vorss.tests.whisper-model-store")
        let payload = Data((0..<4_096).map { UInt8($0 % 251) })
        func descriptor(_ id: String, _ data: Data) -> WhisperModelDescriptor {
            WhisperModelDescriptor(
                id: id, displayName: id, fileName: "ggml-\(id).bin",
                downloadURL: URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-\(id).bin")!,
                sizeBytes: Int64(data.count),
                sha256: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(),
                requiredMemoryBytes: 1_000, isMultilingual: true, quantization: .none,
                speedRank: 1, accuracyRank: 1)
        }
        return Fixture(root: root,
                       directory: root.appendingPathComponent("Dictation/Models", isDirectory: true),
                       defaults: defaults,
                       model: descriptor("fixture", payload),
                       other: descriptor("fixture.en", Data(repeating: 7, count: 128)),
                       payload: payload)
    }

    private static func tearDown(_ fixture: Fixture) {
        try? FileManager.default.removeItem(at: fixture.root)
        fixture.defaults.removePersistentDomain(forName: "vorss.tests.whisper-model-store")
    }

    @MainActor
    private static func makeStore(_ fixture: Fixture, downloader: StubDownloader,
                                  disk: Int64? = 10_000_000_000,
                                  onSelectionChange: (() -> Void)? = nil) -> WhisperModelStore {
        WhisperModelStore(
            directory: fixture.directory, container: fixture.root,
            catalog: [fixture.model, fixture.other], downloader: downloader, defaults: fixture.defaults,
            capabilitiesProvider: { _ in
                DictationSystemCapabilities(physicalMemoryBytes: 16_000_000_000, availableDiskBytes: disk,
                                            architecture: .appleSilicon, operatingSystemMajorVersion: 15,
                                            activeProcessorCount: 8)
            },
            onSelectionChange: onSelectionChange)
    }

    private static func wait(until condition: () -> Bool) {
        let end = Date().addingTimeInterval(5)
        while !condition() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    }

    private static func stagedFiles(_ fixture: Fixture) -> [String] {
        (try? FileManager.default.contentsOfDirectory(
            atPath: WhisperModelFiles.stagingDirectory(in: fixture.directory).path)) ?? []
    }

    // MARK: - Files

    @MainActor
    private static func files(_ suite: TestSuite) {
        let fixture = makeFixture()
        defer { tearDown(fixture) }

        let container = URL(fileURLWithPath: "/tmp/container", isDirectory: true)
        suite.expect(WhisperModelFiles.defaultDirectory(container: container)?.path
                        == "/tmp/container/Dictation/Models"
                     && WhisperModelFiles.defaultDirectory(container: nil) == nil,
                     "models live in the app's own Application Support container")

        suite.expect(WhisperModelFiles.prepareDirectory(fixture.directory, container: fixture.root),
                     "the models folder is created")
        let values = try? fixture.directory.resourceValues(forKeys: [.isExcludedFromBackupKey])
        suite.expect(values?.isExcludedFromBackup == true, "the models folder is excluded from Time Machine")
        let mode = (try? FileManager.default.attributesOfItem(atPath: fixture.directory.path))?[.posixPermissions]
            as? NSNumber
        suite.expect(mode?.intValue == 0o700, "the models folder is owner-only")

        // Leftover staging files from an interrupted run are cleared.
        let leftover = WhisperModelFiles.stagingURL(for: fixture.model, in: fixture.directory)
        try? Data([1]).write(to: leftover)
        let unrelated = WhisperModelFiles.stagingDirectory(in: fixture.directory).appendingPathComponent("keep.txt")
        try? Data([1]).write(to: unrelated)
        WhisperModelFiles.prepareDirectory(fixture.directory, container: fixture.root)
        suite.expect(!FileManager.default.fileExists(atPath: leftover.path)
                     && FileManager.default.fileExists(atPath: unrelated.path),
                     "preparing the folder removes only unfinished downloads")

        // Discovery trusts the size and removes a truncated catalog file.
        let installed = WhisperModelFiles.fileURL(for: fixture.model, in: fixture.directory)
        let truncated = WhisperModelFiles.fileURL(for: fixture.other, in: fixture.directory)
        try? fixture.payload.write(to: installed)
        try? Data([1, 2]).write(to: truncated)
        let foreign = fixture.directory.appendingPathComponent("notes.txt")
        try? Data([1]).write(to: foreign)
        suite.expect(WhisperModelFiles.scanInstalledModels(in: fixture.directory,
                                                           catalog: [fixture.model, fixture.other])
                        == [fixture.model.id],
                     "a catalog file at the published size counts as installed")
        suite.expect(!FileManager.default.fileExists(atPath: truncated.path)
                     && FileManager.default.fileExists(atPath: foreign.path),
                     "a truncated model is removed and unrelated files are left alone")
        suite.expect(WhisperModelFiles.installedURL(for: fixture.model, in: fixture.directory) == installed
                     && WhisperModelFiles.installedURL(for: fixture.other, in: fixture.directory) == nil,
                     "only a complete model has a URL")
        suite.expect(WhisperModelFiles.installedURL(forModelID: fixture.model.id, catalog: [fixture.model],
                                                    directory: fixture.directory) == installed
                     && WhisperModelFiles.installedURL(forModelID: nil, catalog: [fixture.model],
                                                       directory: fixture.directory) == nil
                     && WhisperModelFiles.installedURL(forModelID: "unknown", catalog: [fixture.model],
                                                       directory: fixture.directory) == nil,
                     "the engine finds a model by its stored id")

        // Verification.
        let staged = WhisperModelFiles.stagingURL(for: fixture.model, in: fixture.directory)
        try? fixture.payload.write(to: staged)
        suite.expect((try? WhisperModelFiles.sha256Hex(ofFileAt: staged)) == fixture.model.sha256,
                     "the streamed digest matches a one-shot SHA-256")
        suite.expect((try? WhisperModelFiles.verify(fileAt: staged, against: fixture.model)) != nil,
                     "the published file verifies")
        var tampered = fixture.payload
        tampered[0] ^= 0xFF
        try? tampered.write(to: staged)
        suite.expect(verifyError(staged, fixture.model) == .checksumMismatch,
                     "a file of the right size with other bytes is rejected")
        try? fixture.payload.dropLast().write(to: staged)
        suite.expect(verifyError(staged, fixture.model) == .sizeMismatch(
                        expectedBytes: fixture.model.sizeBytes, actualBytes: fixture.model.sizeBytes - 1),
                     "a short file is rejected by size before hashing")
        suite.expect(verifyError(fixture.root.appendingPathComponent("missing"), fixture.model)
                        == .sizeMismatch(expectedBytes: fixture.model.sizeBytes, actualBytes: 0),
                     "a missing file is rejected")

        // Removal of a file that is already gone succeeds.
        suite.expect((try? WhisperModelFiles.remove(fixture.other, in: fixture.directory)) != nil,
                     "removing a missing model is not an error")
    }

    private static func verifyError(_ url: URL, _ model: WhisperModelDescriptor) -> WhisperModelStoreError? {
        do {
            try WhisperModelFiles.verify(fileAt: url, against: model)
            return nil
        } catch {
            return error as? WhisperModelStoreError
        }
    }

    // MARK: - Downloads

    @MainActor
    private static func downloads(_ suite: TestSuite) {
        let fixture = makeFixture()
        defer { tearDown(fixture) }
        var selectionChanges = 0
        let downloader = StubDownloader(.deliver(fixture.payload))
        let store = makeStore(fixture, downloader: downloader, onSelectionChange: { selectionChanges += 1 })
        store.refresh()
        suite.expect(store.installedModelIDs.isEmpty && store.selectedModelID == nil
                     && !FileManager.default.fileExists(atPath: fixture.directory.path),
                     "a fresh store has nothing installed and creates nothing until a download")
        suite.expect(store.state(for: fixture.model.id) == .notInstalled
                     && store.modelURL(for: fixture.model.id) == nil,
                     "a model that was never downloaded has no file")

        let task = store.download(fixture.model.id)
        suite.expect(task != nil && store.state(for: fixture.model.id).isBusy,
                     "a download starts in the downloading state")
        suite.expect(store.download(fixture.model.id) != nil && downloader.calls <= 1,
                     "starting the same download twice reuses the first")
        wait { store.state(for: fixture.model.id) == .installed }
        suite.expect(store.state(for: fixture.model.id) == .installed
                     && store.installedModelIDs == [fixture.model.id] && downloader.calls == 1,
                     "a verified download is installed")
        let url = store.modelURL(for: fixture.model.id)
        suite.expect(url.flatMap { try? Data(contentsOf: $0) } == fixture.payload,
                     "the installed file is the downloaded file")
        suite.expect(stagedFiles(fixture).isEmpty, "no staging file remains after an install")
        suite.expect(store.selectedModelID == fixture.model.id
                     && fixture.defaults.string(forKey: DefaultsKey.dictationWhisperModel) == fixture.model.id
                     && selectionChanges == 1,
                     "the first downloaded model is selected when none was")
        let mode = (try? FileManager.default.attributesOfItem(atPath: url?.path ?? ""))?[.posixPermissions]
            as? NSNumber
        suite.expect(mode?.intValue == 0o600, "an installed model is owner-only")

        suite.expect(store.download(fixture.model.id) == nil && downloader.calls == 1,
                     "an installed model is not downloaded again")

        // A second download does not take over the selection.
        downloader.set(.deliver(Data(repeating: 7, count: 128)))
        store.download(fixture.other.id)
        wait { store.state(for: fixture.other.id) == .installed }
        suite.expect(store.installedModelIDs == [fixture.model.id, fixture.other.id]
                     && store.selectedModelID == fixture.model.id && selectionChanges == 1,
                     "later downloads leave the selection alone")

        // A second store over the same folder discovers both.
        let reopened = makeStore(fixture, downloader: StubDownloader(.hang))
        reopened.refresh()
        suite.expect(reopened.installedModelIDs == [fixture.model.id, fixture.other.id]
                     && reopened.selectedModelID == fixture.model.id && reopened.selectedModelIsInstalled,
                     "installed models and the selection survive a relaunch")
        suite.expect(reopened.compatibilities(language: .automatic).count == 2,
                     "the store reports a verdict for every catalog model")
    }

    // MARK: - Failures

    @MainActor
    private static func failures(_ suite: TestSuite) {
        let fixture = makeFixture()
        defer { tearDown(fixture) }
        let modelPath = WhisperModelFiles.fileURL(for: fixture.model, in: fixture.directory).path

        var tampered = fixture.payload
        tampered[10] ^= 0x01
        let downloader = StubDownloader(.deliver(tampered))
        let store = makeStore(fixture, downloader: downloader)
        store.refresh()
        store.download(fixture.model.id)
        wait { !store.state(for: fixture.model.id).isBusy }
        suite.expect(store.state(for: fixture.model.id) == .failed(.checksumMismatch)
                     && !FileManager.default.fileExists(atPath: modelPath) && stagedFiles(fixture).isEmpty,
                     "a download with the wrong digest is discarded entirely")
        suite.expect(store.selectedModelID == nil, "a failed download selects nothing")

        downloader.set(.deliver(fixture.payload + Data([0])))
        store.download(fixture.model.id)
        wait { !store.state(for: fixture.model.id).isBusy }
        suite.expect(store.state(for: fixture.model.id) == .failed(.sizeMismatch(
                        expectedBytes: fixture.model.sizeBytes, actualBytes: fixture.model.sizeBytes + 1))
                     && !FileManager.default.fileExists(atPath: modelPath) && stagedFiles(fixture).isEmpty,
                     "a download of the wrong size is discarded entirely")

        let resume = Data("resume".utf8)
        downloader.set(.fail(WhisperModelDownloadFailure(reason: .transport("offline"), resumeData: resume)))
        store.download(fixture.model.id)
        wait { !store.state(for: fixture.model.id).isBusy }
        suite.expect(store.state(for: fixture.model.id) == .failed(.downloadFailed("offline"))
                     && stagedFiles(fixture).isEmpty,
                     "a dropped connection fails and leaves no partial file")
        downloader.set(.deliver(fixture.payload))
        store.download(fixture.model.id)
        wait { store.state(for: fixture.model.id) == .installed }
        suite.expect(store.state(for: fixture.model.id) == .installed
                     && downloader.receivedResumeData.last == resume,
                     "retrying after a dropped connection resumes the transfer")

        store.delete(fixture.model.id)
        downloader.set(.fail(WhisperModelDownloadFailure(reason: .httpStatus(404), resumeData: nil)))
        store.download(fixture.model.id)
        wait { !store.state(for: fixture.model.id).isBusy }
        suite.expect(store.state(for: fixture.model.id) == .failed(.httpStatus(404)),
                     "a server error is reported with its status")
        suite.expect(downloader.receivedResumeData.last == .some(nil),
                     "resume data is used once")
        downloader.set(.fail(WhisperModelDownloadFailure(reason: .unexpectedSize, resumeData: nil)))
        store.download(fixture.model.id)
        wait { !store.state(for: fixture.model.id).isBusy }
        suite.expect(store.state(for: fixture.model.id) == .failed(.unexpectedSize),
                     "an oversized response is reported")

        let calls = downloader.calls
        let full = makeStore(fixture, downloader: downloader, disk: fixture.model.sizeBytes)
        full.refresh()
        let required = WhisperModelCompatibilityEvaluator.requiredDiskBytes(for: fixture.model)
        suite.expect(full.download(fixture.model.id) == nil
                     && full.state(for: fixture.model.id) == .failed(.insufficientDiskSpace(
                        requiredBytes: required, availableBytes: fixture.model.sizeBytes))
                     && downloader.calls == calls,
                     "a download that would not fit never starts")

        suite.expect(store.download("unknown") == nil && store.state(for: "unknown") == .failed(.unknownModel),
                     "an unknown model cannot be downloaded")
        let homeless = WhisperModelStore(directory: nil, container: nil, catalog: [fixture.model],
                                         downloader: downloader, defaults: fixture.defaults)
        suite.expect(homeless.download(fixture.model.id) == nil
                     && homeless.state(for: fixture.model.id) == .failed(.storageUnavailable)
                     && homeless.modelURL(for: fixture.model.id) == nil,
                     "without Application Support nothing is downloaded")
    }

    // MARK: - Cancellation

    @MainActor
    private static func cancellation(_ suite: TestSuite) {
        let fixture = makeFixture()
        defer { tearDown(fixture) }
        let downloader = StubDownloader(.hang)
        let store = makeStore(fixture, downloader: downloader)
        store.refresh()

        let task = store.download(fixture.model.id)
        wait { !stagedFiles(fixture).isEmpty }
        suite.expect(!stagedFiles(fixture).isEmpty, "a running download stages its bytes")
        store.cancelDownload(fixture.model.id)
        suite.expect(store.state(for: fixture.model.id) == .notInstalled,
                     "a cancelled download returns to not installed at once")
        let finished = Flag()
        Task { @MainActor in
            await task?.value
            finished.isSet = true
        }
        wait { finished.isSet }
        suite.expect(finished.isSet && stagedFiles(fixture).isEmpty
                     && store.state(for: fixture.model.id) == .notInstalled
                     && store.modelURL(for: fixture.model.id) == nil,
                     "a cancelled download leaves no file behind")

        store.download(fixture.model.id)
        store.download(fixture.other.id)
        wait { stagedFiles(fixture).count == 2 }
        store.cancelAllDownloads()
        wait { stagedFiles(fixture).isEmpty }
        suite.expect(stagedFiles(fixture).isEmpty
                     && !store.state(for: fixture.model.id).isBusy && !store.state(for: fixture.other.id).isBusy,
                     "switching Dictation off stops every download")

        // A failure is cleared by cancelling it.
        downloader.set(.fail(WhisperModelDownloadFailure(reason: .httpStatus(500), resumeData: nil)))
        store.download(fixture.model.id)
        wait { !store.state(for: fixture.model.id).isBusy }
        store.cancelDownload(fixture.model.id)
        suite.expect(store.state(for: fixture.model.id) == .notInstalled,
                     "dismissing a failure returns the model to not installed")
    }

    // MARK: - Disk space of downloads in flight

    @MainActor
    private static func diskReservations(_ suite: TestSuite) {
        let fixture = makeFixture()
        defer { tearDown(fixture) }
        typealias Evaluator = WhisperModelCompatibilityEvaluator
        // Room for the big model, or the small one, but not both.
        let disk = Evaluator.requiredDiskBytes(for: fixture.model) + fixture.other.sizeBytes / 2
        let downloader = StubDownloader(.hang)
        let store = makeStore(fixture, downloader: downloader, disk: disk)
        store.refresh()
        suite.expect(store.compatibilities(language: .automatic)[fixture.other.id]?.canRun == true,
                     "with nothing downloading, the small model fits")

        store.download(fixture.model.id)
        wait { !stagedFiles(fixture).isEmpty }
        suite.expect(store.pendingDownloadBytes == fixture.model.sizeBytes,
                     "a download in flight still needs the rest of its file")
        let verdicts = store.compatibilities(language: .automatic)
        suite.expect(verdicts[fixture.other.id] == .incompatible(.insufficientDiskSpace(
                        requiredBytes: Evaluator.requiredDiskBytes(for: fixture.other),
                        availableBytes: disk - fixture.model.sizeBytes))
                     && verdicts[fixture.model.id]?.canRun == true,
                     "the space a download in flight will take counts against other models, not itself")
        let calls = downloader.calls
        suite.expect(store.download(fixture.other.id) == nil
                     && store.state(for: fixture.other.id) == .failed(.insufficientDiskSpace(
                        requiredBytes: Evaluator.requiredDiskBytes(for: fixture.other),
                        availableBytes: disk - fixture.model.sizeBytes))
                     && downloader.calls == calls,
                     "a second download that would not fit beside the first never starts")

        store.cancelAllDownloads()
        store.cancelDownload(fixture.other.id)
        suite.expect(store.pendingDownloadBytes == 0
                     && store.compatibilities(language: .automatic)[fixture.other.id]?.canRun == true,
                     "a cancelled download gives its space back")
    }

    // MARK: - A selection that is not on this Mac

    @MainActor
    private static func staleSelection(_ suite: TestSuite) {
        let fixture = makeFixture()
        defer { tearDown(fixture) }
        var selectionChanges = 0
        let downloader = StubDownloader(.deliver(fixture.payload))
        let store = makeStore(fixture, downloader: downloader, onSelectionChange: { selectionChanges += 1 })
        // A restored backup names a model this Mac never downloaded.
        fixture.defaults.set(fixture.other.id, forKey: DefaultsKey.dictationWhisperModel)
        store.refresh()
        suite.expect(store.selectedModelID == fixture.other.id && !store.selectedModelIsInstalled,
                     "a selection whose file is not here is kept until something replaces it")
        store.download(fixture.model.id)
        wait { store.state(for: fixture.model.id) == .installed }
        suite.expect(store.selectedModelID == fixture.model.id && store.selectedModelIsInstalled
                     && fixture.defaults.string(forKey: DefaultsKey.dictationWhisperModel) == fixture.model.id
                     && selectionChanges == 1,
                     "a finished download replaces a selection that is not installed")

        fixture.defaults.set("removed-from-catalog", forKey: DefaultsKey.dictationWhisperModel)
        store.refresh()
        downloader.set(.deliver(Data(repeating: 7, count: 128)))
        store.download(fixture.other.id)
        wait { store.state(for: fixture.other.id) == .installed }
        suite.expect(store.selectedModelID == fixture.other.id && selectionChanges == 2,
                     "a finished download replaces a selection that is no longer in the catalog")
    }

    // MARK: - Selection and deletion

    @MainActor
    private static func selectionAndDeletion(_ suite: TestSuite) {
        let fixture = makeFixture()
        defer { tearDown(fixture) }
        var selectionChanges = 0
        let downloader = StubDownloader(.deliver(fixture.payload))
        let store = makeStore(fixture, downloader: downloader, onSelectionChange: { selectionChanges += 1 })
        store.refresh()
        store.download(fixture.model.id)
        wait { store.state(for: fixture.model.id) == .installed }
        suite.expect(store.selectedModelID == fixture.model.id && selectionChanges == 1,
                     "the downloaded model is selected")

        store.select("not-in-catalog")
        suite.expect(store.selectedModelID == fixture.model.id && selectionChanges == 1,
                     "an id outside the catalog cannot be selected")
        store.select(fixture.model.id)
        suite.expect(selectionChanges == 1, "selecting the selected model changes nothing")
        store.select(fixture.other.id)
        suite.expect(store.selectedModelID == fixture.model.id && selectionChanges == 1
                     && fixture.defaults.string(forKey: DefaultsKey.dictationWhisperModel) == fixture.model.id,
                     "a catalog model that is not installed cannot be selected")

        // A deletion the file system refuses keeps the model and shows why.
        let directoryPath = fixture.directory.path
        try? FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: directoryPath)
        store.delete(fixture.model.id)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directoryPath)
        var deletionFailed = false
        if case .failed(.fileOperationFailed) = store.state(for: fixture.model.id) { deletionFailed = true }
        suite.expect(deletionFailed && store.installedModelIDs == [fixture.model.id]
                     && store.modelURL(for: fixture.model.id) != nil
                     && store.selectedModelID == fixture.model.id && selectionChanges == 1,
                     "a failed deletion reports its error and keeps the model and the selection")
        store.cancelDownload(fixture.model.id)
        suite.expect(store.state(for: fixture.model.id) == .installed,
                     "dismissing a failed deletion shows the model installed again")

        store.delete(fixture.other.id)
        suite.expect(store.selectedModelID == fixture.model.id && store.installedModelIDs == [fixture.model.id],
                     "deleting another model keeps the selection")

        store.delete(fixture.model.id)
        suite.expect(store.installedModelIDs.isEmpty && store.modelURL(for: fixture.model.id) == nil
                     && store.state(for: fixture.model.id) == .notInstalled,
                     "a deleted model is gone from disk")
        suite.expect(store.selectedModelID == nil
                     && fixture.defaults.string(forKey: DefaultsKey.dictationWhisperModel) == ""
                     && DictationPreferences.load(from: fixture.defaults).whisperModelID == nil
                     && selectionChanges == 2,
                     "deleting the selected model clears the selection and tells the controller")

        // A model selected elsewhere (a restored backup) whose file is gone
        // stays selected: the engine reports it missing.
        fixture.defaults.set(fixture.other.id, forKey: DefaultsKey.dictationWhisperModel)
        store.refresh()
        suite.expect(store.selectedModelID == fixture.other.id && !store.selectedModelIsInstalled,
                     "a selection restored from a backup is kept even without its file")
        store.select(nil)
        suite.expect(store.selectedModelID == nil && selectionChanges == 3,
                     "the selection can be cleared")

        // Deleting during a download cancels it.
        downloader.set(.hang)
        store.download(fixture.model.id)
        wait { !stagedFiles(fixture).isEmpty }
        store.delete(fixture.model.id)
        wait { stagedFiles(fixture).isEmpty }
        suite.expect(stagedFiles(fixture).isEmpty && store.state(for: fixture.model.id) == .notInstalled,
                     "deleting a model that is downloading cancels the download")
    }
}
