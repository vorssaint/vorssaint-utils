// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import CryptoKit
import Foundation
import WhisperCpp

enum DictationTests {
    static func run(_ suite: TestSuite) {
        contracts(suite)
        catalogAndCompatibility(suite)
        MainActor.assumeIsolated { modelStore(suite) }
        whisperEngine(suite)
        DictationAppleTests.run(suite)
        DictationControlTests.run(suite)
    }

    // MARK: - Contracts & preferences

    private static func contracts(_ suite: TestSuite) {
        let expectedOnboarding: [AppPermission]
        if #available(macOS 26.0, *) {
            expectedOnboarding = [.accessibility, .microphone]
        } else {
            expectedOnboarding = [.accessibility, .microphone, .speechRecognition]
        }
        suite.expect(AppFeature.dictation.group == .tools
                     && AppFeature.dictation.enabledKeys == [DefaultsKey.dictationEnabled]
                     && Set(AppFeature.dictation.permissions) == [.microphone, .accessibility, .speechRecognition]
                     && Set(AppFeature.dictation.onboardingPermissions) == Set(expectedOnboarding)
                     && AppFeature.onboardingPermissions(for: [.dictation]) == expectedOnboarding
                     && !AppFeature.dictation.installedByDefault
                     && AppFeature.dictation.energyProfile == .idle,
                     "dictation is an idle opt-in tool surfacing its required permissions during onboarding")

        let reg = Defaults.registeredDefaults
        suite.expect(reg[DefaultsKey.dictationEnabled] as? Bool == false
                     && reg[DefaultsKey.dictationEngine] as? String == "apple"
                     && reg[DefaultsKey.dictationWhisperModel] as? String == ""
                     && reg[DefaultsKey.dictationLanguage] as? String == "auto"
                     && reg[DefaultsKey.dictationCorrectionEnabled] as? Bool == true
                     && reg[DefaultsKey.dictationActivationMode] as? String == "holdOrTap"
                     && reg[DefaultsKey.dictationPlaySounds] as? Bool == true
                     && reg[DefaultsKey.dictationMaxRecordingSeconds] as? Int == DictationPreferences.defaultMaxRecordingSeconds
                     && reg[DefaultsKey.dictationShortcut] as? String == GlobalShortcut.dictationDefault.storageValue,
                     "dictation defaults register Apple, no model, auto language and hold-or-tap")

        let exportKeys = SettingsBackupSupport.exportKeys()
        let backupKeys: Set<String> = [
            DefaultsKey.dictationEnabled, DefaultsKey.dictationShortcut, DefaultsKey.dictationEngine,
            DefaultsKey.dictationLanguage, DefaultsKey.dictationCorrectionEnabled, DefaultsKey.dictationActivationMode,
            DefaultsKey.dictationPlaySounds, DefaultsKey.dictationMaxRecordingSeconds, AppFeature.dictation.availabilityKey,
        ]
        suite.expect(backupKeys.isSubset(of: exportKeys)
                     && !exportKeys.contains(DefaultsKey.dictationWhisperModel)
                     && SettingsBackupSupport.machineStateKeys.contains(DefaultsKey.dictationWhisperModel)
                     && !SettingsBackupSupport.keysToClear(whenImporting: [:]).contains(DefaultsKey.dictationWhisperModel),
                     "dictation preferences back up while whisper model selection stays local")

        let loaded = DictationPreferences.load(boolFor: { reg[$0] as? Bool ?? false },
                                               stringFor: { reg[$0] as? String },
                                               integerFor: { reg[$0] as? Int ?? 0 })
        suite.expect(loaded == DictationPreferences(isEnabled: false, engine: .apple, whisperModelID: nil, language: .automatic,
                                                    correctionEnabled: true, activationMode: .holdOrTap, playsSounds: true,
                                                    maxRecordingDuration: TimeInterval(DictationPreferences.defaultMaxRecordingSeconds)),
                     "registered defaults round-trip through DictationPreferences.load")

        let edited: [String: Any] = [
            DefaultsKey.dictationEngine: "cloud", DefaultsKey.dictationWhisperModel: "  base.en ",
            DefaultsKey.dictationLanguage: "pt_BR", DefaultsKey.dictationActivationMode: "bad",
            DefaultsKey.dictationMaxRecordingSeconds: 100_000,
        ]
        let sanitized = DictationPreferences.load(boolFor: { _ in true }, stringFor: { edited[$0] as? String },
                                                  integerFor: { edited[$0] as? Int ?? 0 })
        suite.expect(sanitized.engine == .apple && sanitized.activationMode == .holdOrTap
                     && sanitized.whisperModelID == "base.en" && sanitized.language.identifier == "pt-BR"
                     && sanitized.maxRecordingDuration == TimeInterval(DictationPreferences.maxRecordingSecondsRange.upperBound),
                     "invalid preference values sanitize safely")

        let role = GlobalShortcutRole.dictation
        suite.expect(role.feature == .dictation && role.storageKey == DefaultsKey.dictationShortcut
                     && role.requiredEnableKeys == [DefaultsKey.dictationEnabled] && GlobalShortcut.dictationDefault.isValid
                     && GlobalShortcutRole.allCases.filter { $0 != role && $0.defaultShortcut == GlobalShortcut.dictationDefault }.isEmpty
                     && GlobalShortcutRole.featuresToSilenceWhileRecording.contains(.dictation),
                     "dictation shortcut is valid, unique and silenced during capture")

        suite.expect(DictationLanguage(identifier: " ").isAutomatic && DictationLanguage(storageValue: "AUTO").isAutomatic
                     && DictationLanguage(storageValue: nil) == .automatic
                     && DictationLanguage(identifier: "en_US").storageValue == "en-US"
                     && DictationLanguage(identifier: "en-US").languageCode == "en"
                     && DictationLanguage.automatic.resolvedLocale(current: Locale(identifier: "fr_FR")).identifier == "fr_FR",
                     "DictationLanguage normalizes BCP-47 and automatic")

        let second = DictationAudio(samples: [Float](repeating: 0.5, count: 16_000))
        suite.expect(abs(second.duration - 1) < 0.0001 && !second.isTooShort && abs(second.rootMeanSquare - 0.5) < 0.0001
                     && DictationAudio(samples: []).isTooShort && DictationAudio(samples: [], sampleRate: 0).duration == 0
                     && DictationAudio(samples: []).rootMeanSquare == 0
                     && abs(DictationAudio.rootMeanSquare([0.5, .nan, -0.5, 0.5]) - (0.75 / 4).squareRoot()) < 0.0001,
                     "DictationAudio duration and SIMD/NaN-safe RMS are accurate")

        suite.expect(!DictationPhase.idle.isBusy && !DictationPhase.failed(.cancelled).isBusy
                     && DictationPhase.recording(.pending).isBusy && DictationPhase.correcting.isBusy
                     && DictationEngineAvailability.available.isAvailable
                     && !DictationEngineAvailability.needsInstall(estimatedBytes: nil).isAvailable
                     && !WhisperModelCompatibility.incompatible(.unsupportedArchitecture).canRun
                     && WhisperModelCompatibility.slow(.limitedProcessor).canRun,
                     "phase, availability and compatibility helpers report accurately")
    }

    // MARK: - Whisper catalog & compatibility

    private static func catalogAndCompatibility(_ suite: TestSuite) {
        let all = WhisperModelCatalog.all
        let hex = CharacterSet(charactersIn: "0123456789abcdef")
        let required = ["tiny", "tiny.en", "base", "base.en", "small", "small.en", "medium", "medium.en",
                        "large-v3", "large-v3-turbo", "large-v3-turbo-q5_0", "medium-q5_0", "small-q5_1"]
        suite.expect(Set(all.map(\.id)).count == all.count && Set(all.map(\.sha256)).count == all.count
                     && required.allSatisfy { WhisperModelCatalog.model(id: $0) != nil },
                     "catalog ids and digests are unique and cover standard, English-only and quantized models")
        for m in all {
            let suffix = m.id.split(separator: "-").last.map(String.init) ?? ""
            suite.expect(m.fileName == "ggml-\(m.id).bin"
                         && m.downloadURL.scheme == "https" && m.downloadURL.host == "huggingface.co"
                         && m.sizeBytes > 0 && m.requiredMemoryBytes > m.sizeBytes
                         && m.sha256.count == 64 && m.sha256.unicodeScalars.allSatisfy(hex.contains)
                         && m.isMultilingual == !m.id.contains(".en")
                         && m.quantization == (WhisperQuantization(rawValue: suffix) ?? .none),
                         "catalog entry \(m.id) metadata is valid")
        }
        suite.expect(WhisperModelCatalog.model(id: "base")?.sizeBytes == 147_951_465
                     && WhisperModelCatalog.model(id: "base")?.sha256 == "60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe"
                     && WhisperModelCatalog.model(id: "large-v3")?.accuracyRank == all.map(\.accuracyRank).min()
                     && WhisperModelCatalog.model(id: "tiny")?.speedRank == all.map(\.speedRank).min()
                     && WhisperModelCatalog.model(id: nil) == nil && WhisperModelCatalog.model(id: "unknown") == nil
                     && !WhisperModelCatalog.isHeavy(WhisperModelCatalog.model(id: "small")!)
                     && WhisperModelCatalog.isHeavy(WhisperModelCatalog.model(id: "large-v3-turbo-q5_0")!),
                     "catalog digests, rankings and heavy classification hold")

        typealias Eval = WhisperModelCompatibilityEvaluator
        let gib: Int64 = 1_073_741_824
        func mac(mem: Int64 = 16 * gib, disk: Int64? = 500_000_000_000, arch: DictationCPUArchitecture = .appleSilicon,
                 os: Int = 15, cores: Int = 8) -> DictationSystemCapabilities {
            DictationSystemCapabilities(physicalMemoryBytes: mem, availableDiskBytes: disk,
                                        architecture: arch, operatingSystemMajorVersion: os, activeProcessorCount: cores)
        }
        let medium = WhisperModelCatalog.model(id: "medium")!, req = medium.requiredMemoryBytes
        let neededDisk = Eval.requiredDiskBytes(for: medium)
        suite.expect(Eval.evaluate(medium, on: mac()) == .compatible
                     && Eval.evaluate(medium, on: mac(mem: req * 2)) == .slow(.limitedMemory(requiredBytes: req, physicalBytes: req * 2))
                     && Eval.evaluate(medium, on: mac(mem: req * 2 - 2)) == .incompatible(.insufficientMemory(requiredBytes: req, physicalBytes: req * 2 - 2))
                     && Eval.evaluate(medium, on: mac(mem: req * 4)) == .compatible
                     && Eval.evaluate(medium, on: mac(mem: req * 4 - 4)) == .slow(.limitedMemory(requiredBytes: req, physicalBytes: req * 4 - 4))
                     && Eval.evaluate(medium, on: mac(mem: 0)) == .incompatible(.insufficientMemory(requiredBytes: req, physicalBytes: 0)),
                     "memory thresholds classify compatible, slow and incompatible")
        suite.expect(Eval.evaluate(medium, on: mac(disk: neededDisk)) == .compatible
                     && Eval.evaluate(medium, on: mac(disk: neededDisk - 1)) == .incompatible(.insufficientDiskSpace(requiredBytes: neededDisk, availableBytes: neededDisk - 1))
                     && Eval.evaluate(medium, on: mac(disk: 0), isInstalled: true) == .compatible
                     && Eval.evaluate(medium, on: mac(disk: nil)) == .compatible,
                     "disk checks require headroom unless installed or unknown")
        suite.expect(Eval.evaluate(medium, on: mac(arch: .intel)) == .slow(.limitedProcessor)
                     && Eval.evaluate(WhisperModelCatalog.model(id: "small")!, on: mac(arch: .intel)) == .compatible
                     && Eval.evaluate(medium, on: mac(cores: 3)) == .slow(.limitedProcessor)
                     && Eval.evaluate(medium, on: mac(arch: .unknown)) == .incompatible(.unsupportedArchitecture)
                     && Eval.evaluate(medium, on: mac(os: 13)) == .incompatible(.operatingSystemTooOld(minimumMajorVersion: 14))
                     && Eval.evaluate(medium, on: mac(mem: 1, disk: 0, arch: .unknown, os: 1)) == .incompatible(.unsupportedArchitecture)
                     && Eval.evaluate(medium, on: mac(mem: 1, disk: 0)) == .incompatible(.insufficientMemory(requiredBytes: req, physicalBytes: 1)),
                     "processor, OS and precedence rules hold")

        let turbo = WhisperModelCatalog.model(id: "large-v3-turbo-q5_0")!
        let lowDisk = mac(disk: Eval.requiredDiskBytes(for: turbo) - 1)
        let verdicts = Eval.compatibilities(of: all, on: mac())
        let slowOnly = Eval.compatibilities(of: all, on: mac(mem: 600_000_000))
        suite.expect(Eval.recommendedModel(in: all, on: mac(mem: 8 * gib))?.id == "large-v3-turbo-q5_0"
                     && Eval.recommendedModel(in: all, on: mac(arch: .intel))?.id == "small-q5_1"
                     && Eval.recommendedModel(in: all, on: mac(arch: .intel), language: DictationLanguage(identifier: "en-GB"))?.id == "small.en"
                     && Eval.recommendedModel(in: all, on: lowDisk)?.id == "small-q5_1"
                     && Eval.recommendedModel(in: all, on: lowDisk, installedIDs: [turbo.id])?.id == turbo.id
                     && Eval.recommendedModel(in: all, on: mac(arch: .unknown)) == nil
                     && verdicts.values.filter { $0 == .recommended }.count == 1
                     && !slowOnly.values.contains(.recommended),
                     "recommendations choose the best compatible model for the Mac and language")

        let probe = DictationSystemCapabilities.current(
            modelsDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("WhisperCap-\(UUID().uuidString)/Models"))
        suite.expect(probe.physicalMemoryBytes > 1_000_000_000 && probe.activeProcessorCount > 0
                     && probe.operatingSystemMajorVersion >= 14 && (probe.availableDiskBytes ?? -1) >= 0
                     && DictationSystemCapabilities.current(modelsDirectory: nil).availableDiskBytes == nil,
                     "live system capabilities probe reads memory, cores, OS and disk")
    }

    // MARK: - Whisper model store

    private final class StubDownloader: WhisperModelDownloading, @unchecked Sendable {
        enum Behavior { case deliver(Data), fail(WhisperModelDownloadFailure), hang }
        private let lock = NSLock()
        private var behavior: Behavior
        private var _calls = 0
        private var _resumes: [Data?] = []

        init(_ behavior: Behavior) { self.behavior = behavior }
        var calls: Int { lock.withLock { _calls } }
        var resumes: [Data?] { lock.withLock { _resumes } }
        func set(_ b: Behavior) { lock.withLock { behavior = b } }

        func download(from url: URL, to destination: URL, expectedBytes: Int64, resumeData: Data?,
                      progress: @escaping @Sendable (Int64, Int64) -> Void) async throws {
            let b = lock.withLock { () -> Behavior in _calls += 1; _resumes.append(resumeData); return behavior }
            switch b {
            case .deliver(let data):
                progress(Int64(data.count / 2), expectedBytes)
                try data.write(to: destination)
                progress(Int64(data.count), expectedBytes)
            case .fail(let failure):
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
    private static func modelStore(_ suite: TestSuite) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("WhisperStoreTests-\(UUID().uuidString)")
        let dir = root.appendingPathComponent("Dictation/Models", isDirectory: true)
        let suiteName = "vorss.tests.whisper-model-store"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defer { try? FileManager.default.removeItem(at: root); defaults.removePersistentDomain(forName: suiteName) }

        let payload = Data((0..<4_096).map { UInt8($0 % 251) })
        let otherPayload = Data(repeating: 7, count: 128)
        func desc(_ id: String, _ data: Data) -> WhisperModelDescriptor {
            WhisperModelDescriptor(
                id: id, displayName: id, fileName: "ggml-\(id).bin",
                downloadURL: URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-\(id).bin")!,
                sizeBytes: Int64(data.count),
                sha256: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(),
                requiredMemoryBytes: 1_000, isMultilingual: true, quantization: .none, speedRank: 1, accuracyRank: 1)
        }
        let m1 = desc("fixture", payload), m2 = desc("fixture.en", otherPayload)
        func staged() -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: WhisperModelFiles.stagingDirectory(in: dir).path)) ?? [] }
        func spin(_ cond: () -> Bool) {
            let end = Date().addingTimeInterval(5)
            while !cond() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        func makeStore(_ dl: StubDownloader, disk: Int64? = 10_000_000_000, onChange: (() -> Void)? = nil) -> WhisperModelStore {
            WhisperModelStore(directory: dir, container: root, catalog: [m1, m2], downloader: dl, defaults: defaults,
                              capabilitiesProvider: { _ in DictationSystemCapabilities(physicalMemoryBytes: 16_000_000_000,
                                  availableDiskBytes: disk, architecture: .appleSilicon, operatingSystemMajorVersion: 15, activeProcessorCount: 8) },
                              onSelectionChange: onChange)
        }

        // File preparation, Time Machine exclusion, stale cleanup, scan & verification
        suite.expect(WhisperModelFiles.prepareDirectory(dir, container: root)
                     && (try? dir.resourceValues(forKeys: [.isExcludedFromBackupKey]))?.isExcludedFromBackup == true
                     && ((try? FileManager.default.attributesOfItem(atPath: dir.path))?[.posixPermissions] as? NSNumber)?.intValue == 0o700,
                     "models folder is created 0700 and excluded from Time Machine")
        let leftover = WhisperModelFiles.stagingURL(for: m1, in: dir)
        try? Data([1]).write(to: leftover)
        WhisperModelFiles.prepareDirectory(dir, container: root)
        suite.expect(!FileManager.default.fileExists(atPath: leftover.path), "prepareDirectory sweeps unfinished downloads")

        let truncPath = WhisperModelFiles.fileURL(for: m2, in: dir)
        try? Data([1, 2]).write(to: truncPath)
        suite.expect(WhisperModelFiles.scanInstalledModels(in: dir, catalog: [m1, m2]).isEmpty
                     && !FileManager.default.fileExists(atPath: truncPath.path),
                     "truncated model files are removed on scan")

        let verifyFile = WhisperModelFiles.stagingURL(for: m1, in: dir)
        try? payload.write(to: verifyFile)
        suite.expect((try? WhisperModelFiles.sha256Hex(ofFileAt: verifyFile)) == m1.sha256
                     && (try? WhisperModelFiles.verify(fileAt: verifyFile, against: m1)) != nil,
                     "streamed SHA-256 verifies valid file")
        var tampered = payload; tampered[0] ^= 0xFF
        try? tampered.write(to: verifyFile)
        var verifyErr: WhisperModelStoreError?
        do { try WhisperModelFiles.verify(fileAt: verifyFile, against: m1) } catch let e as WhisperModelStoreError { verifyErr = e } catch {}
        suite.expect(verifyErr == .checksumMismatch, "tampered file fails checksum verification")
        try? payload.dropLast().write(to: verifyFile)
        do { try WhisperModelFiles.verify(fileAt: verifyFile, against: m1) } catch let e as WhisperModelStoreError { verifyErr = e } catch {}
        suite.expect(verifyErr == .sizeMismatch(expectedBytes: m1.sizeBytes, actualBytes: m1.sizeBytes - 1),
                     "short file fails size verification before hashing")
        try? FileManager.default.removeItem(at: root)

        // Download, install, auto-select, second download, relaunch
        var changes = 0
        let dl = StubDownloader(.deliver(payload))
        let store = makeStore(dl, onChange: { changes += 1 })
        store.refresh()
        suite.expect(store.installedModelIDs.isEmpty && store.selectedModelID == nil, "fresh store has no installed or selected model")
        _ = store.download(m1.id)
        _ = store.download(m1.id) // duplicate ignored
        spin { store.state(for: m1.id) == .installed }
        let url = store.modelURL(for: m1.id)
        suite.expect(store.installedModelIDs == [m1.id] && dl.calls == 1 && staged().isEmpty
                     && url.flatMap { try? Data(contentsOf: $0) } == payload
                     && ((try? FileManager.default.attributesOfItem(atPath: url?.path ?? ""))?[.posixPermissions] as? NSNumber)?.intValue == 0o600
                     && store.selectedModelID == m1.id && changes == 1,
                     "verified download installs 0600, clears staging and auto-selects when none selected")

        dl.set(.deliver(otherPayload))
        store.download(m2.id)
        spin { store.state(for: m2.id) == .installed }
        suite.expect(store.installedModelIDs == [m1.id, m2.id] && store.selectedModelID == m1.id && changes == 1,
                     "subsequent downloads keep current selection")

        // Selection & deletion
        store.select("unknown")
        suite.expect(store.selectedModelID == m1.id, "unknown model cannot be selected")
        store.delete(m1.id)
        suite.expect(store.installedModelIDs == [m2.id] && store.selectedModelID == nil && changes == 2,
                     "deleting the selected model removes it and clears selection")
        store.delete(m2.id)

        // Failures: tampered, wrong size, transport + resume, HTTP, disk space, unknown, nil dir
        dl.set(.deliver(tampered))
        store.download(m1.id); spin { !store.state(for: m1.id).isBusy }
        suite.expect(store.state(for: m1.id) == .failed(.checksumMismatch) && staged().isEmpty, "checksum mismatch cleans staging")

        let resumeToken = Data("resume".utf8)
        dl.set(.fail(WhisperModelDownloadFailure(reason: .transport("offline"), resumeData: resumeToken)))
        store.download(m1.id); spin { !store.state(for: m1.id).isBusy }
        suite.expect(store.state(for: m1.id) == .failed(.downloadFailed("offline")), "transport failure recorded")
        dl.set(.deliver(payload))
        store.download(m1.id); spin { store.state(for: m1.id) == .installed }
        suite.expect(dl.resumes.last == resumeToken, "retry passes resumeData")
        store.delete(m1.id)

        dl.set(.fail(WhisperModelDownloadFailure(reason: .httpStatus(404), resumeData: nil)))
        store.download(m1.id); spin { !store.state(for: m1.id).isBusy }
        suite.expect(store.state(for: m1.id) == .failed(.httpStatus(404)), "HTTP failure recorded")
        store.cancelDownload(m1.id)
        suite.expect(store.state(for: m1.id) == .notInstalled, "cancelDownload dismisses failure")

        // Disk reservation for in-flight download + cancelAllDownloads
        let tightDisk = WhisperModelCompatibilityEvaluator.requiredDiskBytes(for: m1) + m2.sizeBytes / 2
        let tightStore = makeStore(StubDownloader(.hang), disk: tightDisk)
        tightStore.refresh()
        tightStore.download(m1.id); spin { !staged().isEmpty }
        suite.expect(tightStore.pendingDownloadBytes == m1.sizeBytes
                     && tightStore.download(m2.id) == nil
                     && tightStore.compatibilities(language: .automatic)[m2.id]?.canRun == false,
                     "in-flight download reserves disk space against concurrent downloads")
        tightStore.cancelAllDownloads()
        spin { staged().isEmpty }
        suite.expect(tightStore.pendingDownloadBytes == 0 && staged().isEmpty, "cancelAllDownloads frees space and sweeps staging")

        // Stale selection replaced on install
        defaults.set("stale-model", forKey: DefaultsKey.dictationWhisperModel)
        store.refresh()
        dl.set(.deliver(payload))
        store.download(m1.id); spin { store.state(for: m1.id) == .installed }
        suite.expect(store.selectedModelID == m1.id, "newly installed model replaces uninstalled/stale selection")

        let homeless = WhisperModelStore(directory: nil, container: nil, catalog: [m1], downloader: dl, defaults: defaults)
        suite.expect(homeless.download(m1.id) == nil && homeless.state(for: m1.id) == .failed(.storageUnavailable),
                     "missing directory reports storageUnavailable")
    }

    // MARK: - Whisper engine

    private static func whisperEngine(_ suite: TestSuite) {
        let url = URL(fileURLWithPath: "/tmp/ggml-base.en.bin")
        suite.expect(WhisperModelLookup.resolve(modelID: nil, installedFileURL: { _ in url }) == .noModelSelected
                     && WhisperModelLookup.resolve(modelID: " base.en ", installedFileURL: { _ in nil }) == .missing(modelID: "base.en")
                     && WhisperModelLookup.resolve(modelID: "base.en", installedFileURL: { _ in url }) == .installed(modelID: "base.en", fileURL: url)
                     && WhisperEngineSupport.availability(for: .noModelSelected) == .unsupported(.noModelSelected)
                     && WhisperEngineSupport.availability(for: .installed(modelID: "t", fileURL: url), fileExists: { _ in true }) == .available,
                     "Whisper lookup and availability rules hold")

        suite.expect(WhisperEngineSupport.whisperLanguageCode(for: .automatic) == nil
                     && WhisperEngineSupport.whisperLanguageCode(for: DictationLanguage(identifier: "en-US")) == "en"
                     && WhisperEngineSupport.whisperLanguageCode(for: DictationLanguage(identifier: "nb-NO")) == "no"
                     && WhisperEngineSupport.whisperLanguageCode(for: DictationLanguage(identifier: "fil")) == "tl"
                     && WhisperEngineSupport.whisperLanguageCode(for: DictationLanguage(identifier: "yue-HK")) == "yue"
                     && WhisperEngineSupport.threadCount(performanceCores: 4, activeProcessors: 10) == 4
                     && WhisperEngineSupport.threadCount(performanceCores: 16, activeProcessors: 32) == 8
                     && WhisperEngineSupport.threadCount(performanceCores: nil, activeProcessors: 10) == 5,
                     "Whisper language codes and thread counts map cleanly")

        let ramp = (0..<48).map(Float.init)
        let down = WhisperEngineSupport.resampled(ramp, from: 48_000)
        let up = WhisperEngineSupport.resampled([0, 1, 2, 3], from: 8_000)
        suite.expect(down.count == 16 && down[1] == 3 && up.count == 8 && up[1] == 0.5
                     && WhisperEngineSupport.resampled(ramp, from: 16_000) == ramp,
                     "Whisper resampler scales down, up and passes 16 kHz through")

        suite.expect(WhisperEngineSupport.cleanedTranscript(" Hello, world.") == "Hello, world."
                     && WhisperEngineSupport.cleanedTranscript(" [BLANK_AUDIO]") == ""
                     && WhisperEngineSupport.cleanedTranscript(" (wind blowing)") == ""
                     && WhisperEngineSupport.cleanedTranscript(" ♪ ♪") == ""
                     && WhisperEngineSupport.cleanedTranscript(" Hello [Music]. Again") == "Hello. Again"
                     && WhisperEngineSupport.cleanedTranscript(" Ça va ? Oui !") == "Ça va ? Oui !",
                     "Whisper transcript cleanup strips annotations and keeps speech")

        // Native library checks
        suite.expect(WhisperEngine.libraryVersion == "1.9.6" && WhisperEngine.hasGPUBackend,
                     "vendored whisper.cpp 1.9.6 links with Metal backend")
        let unsafe = ["GGML_BACKTRACE_LLDB", "GGML_BACKEND_PATH", "ANEFORGE_ENCODER"]
        unsafe.forEach { setenv($0, "/tmp/bad", 1) }
        WhisperCppClearUnsafeEnvironment()
        suite.expect(unsafe.allSatisfy { getenv($0) == nil }, "unsafe ggml environment variables are cleared")

        let tone = (0..<16_000).map { 0.2 * sin(Float($0) * 2 * .pi * 440 / 16_000) }
        let none = WhisperEngine { .noModelSelected }
        suite.expect(runAsync { await none.availability() } == .unsupported(.noModelSelected)
                     && runAsyncError { try await none.prepare() } == .noModelSelected
                     && runAsyncError { try await none.transcribe(DictationAudio(samples: Array(tone.prefix(1_600))), language: .automatic) } == .audioTooShort
                     && runAsyncError { try await none.transcribe(DictationAudio(samples: [Float](repeating: 0, count: 16_000)), language: .automatic) } == .nothingRecognized,
                     "WhisperEngine rejects missing model, short audio and silence before decoding")

        let garbageURL = FileManager.default.temporaryDirectory.appendingPathComponent("vorssaint-garbage-\(UUID().uuidString).bin")
        defer { try? FileManager.default.removeItem(at: garbageURL) }
        try? Data("not a model".utf8).write(to: garbageURL)
        let garbage = WhisperEngine { .installed(modelID: "tiny", fileURL: garbageURL) }
        suite.expect(runAsyncError { try await garbage.prepare() } == .modelMissing && !garbage.isModelLoaded,
                     "corrupt model file fails cleanly as modelMissing")

        // Optional real-model smoke test
        let env = ProcessInfo.processInfo.environment
        if let modelPath = env["VORSSAINT_WHISPER_TEST_MODEL"], let audioPath = env["VORSSAINT_WHISPER_TEST_AUDIO"] {
            let modelURL = URL(fileURLWithPath: modelPath), audioURL = URL(fileURLWithPath: audioPath)
            guard let file = try? AVAudioFile(forReading: audioURL),
                  let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
                  (try? file.read(into: buf)) != nil, let ch = buf.floatChannelData?[0] else {
                suite.expect(false, "could not read \(audioPath)")
                return
            }
            let audio = DictationAudio(samples: Array(UnsafeBufferPointer(start: ch, count: Int(buf.frameLength))),
                                       sampleRate: file.processingFormat.sampleRate)
            let engine = WhisperEngine { .installed(modelID: modelURL.lastPathComponent, fileURL: modelURL) }
            let result = runAsyncResult { try await engine.transcribe(audio, language: .automatic) }
            if case .success(let text) = result {
                print("whisper transcript: \(text)")
                suite.expect(!text.isEmpty && text == text.trimmingCharacters(in: .whitespacesAndNewlines),
                             "real Whisper transcription is non-empty and trimmed")
                if let expected = env["VORSSAINT_WHISPER_TEST_EXPECT"] {
                    suite.expect(text.lowercased().contains(expected.lowercased()), "transcript contains \"\(expected)\"")
                }
            } else {
                suite.expect(false, "real Whisper transcription failed: \(result)")
            }
            suite.expect(engine.isModelLoaded, "model stays loaded after transcription")
            let cancelled = runAsyncError { () async throws -> String in
                let task = Task { try await engine.transcribe(audio, language: .automatic) }
                task.cancel()
                return try await task.value
            }
            suite.expect(cancelled == .cancelled, "cancelled transcription throws cancelled")
            engine.unload()
            suite.expect(!engine.isModelLoaded, "unload releases the model")
        } else {
            print("whisper engine transcription: SKIPPED (set VORSSAINT_WHISPER_TEST_MODEL and VORSSAINT_WHISPER_TEST_AUDIO)")
        }
    }

    // MARK: - Shared async test helpers

    private final class Box<T>: @unchecked Sendable { var value: T? }

    static func runAsyncResult<T>(_ body: @escaping @Sendable () async throws -> T) -> Result<T, Error> {
        let box = Box<Result<T, Error>>(), done = DispatchSemaphore(value: 0)
        Task.detached {
            do { box.value = .success(try await body()) } catch { box.value = .failure(error) }
            done.signal()
        }
        guard done.wait(timeout: .now() + 120) == .success, let value = box.value else {
            return .failure(DictationError.underlying("timed out"))
        }
        return value
    }

    static func runAsync<T>(_ body: @escaping @Sendable () async -> T) -> T? {
        try? runAsyncResult { await body() }.get()
    }

    static func runAsyncError<T>(_ body: @escaping @Sendable () async throws -> T) -> DictationError? {
        if case .failure(let e) = runAsyncResult(body) { return e as? DictationError }
        return nil
    }
}
