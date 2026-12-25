// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CryptoKit
import Foundation

enum LocalLanguageModelTests {
    static func run(_ suite: TestSuite) {
        catalog(suite)
        MainActor.assumeIsolated { store(suite) }
        protocolParsing(suite)
        correctorAndRunner(suite)
        MainActor.assumeIsolated { sessionCorrectorSwitching(suite) }
        realModelIfConfigured(suite)
    }

    // MARK: - Catalog

    private static func catalog(_ suite: TestSuite) {
        let all = LocalLanguageModelCatalog.all
        let ids = Set(all.map(\.id))
        let hex = CharacterSet(charactersIn: "0123456789abcdef")
        let allValid = all.allSatisfy { model in
            !model.displayName.isEmpty && model.sizeBytes > 0 && model.requiredMemoryBytes > model.sizeBytes
                && model.sha256.count == 64 && model.sha256.unicodeScalars.allSatisfy { hex.contains($0) }
                && model.downloadURL.scheme == "https" && model.downloadURL.host == "huggingface.co"
                && model.downloadURL.path.contains(model.revision)
        }
        suite.expect(!all.isEmpty && ids.count == all.count && allValid,
                     "local language model catalog has unique ids, pinned Hugging Face URLs and valid SHA-256 digests")

        let rec8 = LocalLanguageModelCatalog.recommendedID(physicalMemory: 8 * 1_000_000_000)
        let rec16 = LocalLanguageModelCatalog.recommendedID(physicalMemory: 16 * 1_000_000_000)
        let rec4 = LocalLanguageModelCatalog.recommendedID(physicalMemory: 4 * 1_000_000_000)
        let rec2 = LocalLanguageModelCatalog.recommendedID(physicalMemory: 2 * 1_000_000_000)
        let rec128 = LocalLanguageModelCatalog.recommendedID(physicalMemory: 128 * 1_000_000_000)
        suite.expect(rec8 == "qwen3.5-2b-q4_k_m" && rec16 == "gemma-3-4b-it-qat-q4_0" && rec4 == "qwen3.5-0.8b-q4_k_m"
                     && rec2 == "qwen3.5-0.8b-q4_k_m" && rec128 == "gemma-3-4b-it-qat-q4_0",
                     "recommended local language model scales with physical memory, never picks a large one and falls back to lightest")

        let vendors = Set(all.map(\.vendor))
        suite.expect(vendors.isSuperset(of: [.openAI, .google, .alibaba, .meta, .deepSeek, .nvidia, .mistral,
                                             .microsoft, .ibm, .huggingFace])
                     && !vendors.contains(.community) && !vendors.contains(.cohere),
                     "local language models come from the major open-weight companies, none with a non-commercial license")
        let gptOSS = LocalLanguageModelCatalog.model(id: "gpt-oss-20b-mxfp4")!
        suite.expect(gptOSS.vendor == .openAI && gptOSS.profile == .large
                     && LocalLanguageModelCatalog.exceedsMemory(gptOSS, physicalMemory: 8 * 1_000_000_000)
                     && !LocalLanguageModelCatalog.exceedsMemory(gptOSS, physicalMemory: 16 * 1_000_000_000)
                     && all.filter { $0.profile == .large }.allSatisfy { $0.requiredMemoryBytes > 4_500_000_000 },
                     "large local language models are flagged and can't be downloaded on Macs without the memory")

        let biggest = all.max(by: { $0.requiredMemoryBytes < $1.requiredMemoryBytes })!
        let smallest = all.min(by: { $0.requiredMemoryBytes < $1.requiredMemoryBytes })!
        suite.expect(LocalLanguageModelCatalog.isHeavy(biggest, physicalMemory: 4 * 1_000_000_000)
                     && !LocalLanguageModelCatalog.isHeavy(smallest, physicalMemory: 16 * 1_000_000_000),
                     "heavy memory check flags models exceeding half of physical RAM")

        let ordered = LocalLanguageModelCatalog.ordered(all, installed: [biggest.id])
        suite.expect(ordered.first?.id == biggest.id
                     && ordered.dropFirst().map(\.sizeBytes) == ordered.dropFirst().map(\.sizeBytes).sorted(),
                     "catalog ordering puts installed local models first, then ascending by size")

        func listed(_ sort: WhisperModelSort, filter: [String] = [], vendor: DictationModelVendor? = nil,
                 downloadedOnly: Bool = false, installed: Set<String> = [], selected: String? = nil,
                 matches: (LocalLanguageModelDescriptor) -> Bool = { _ in true }) -> [String] {
            LocalLanguageModelCatalog.filterAndSort(all, filterLanguages: filter, vendor: vendor,
                                                    downloadedOnly: downloadedOnly, sort: sort,
                                                    recommendedID: "qwen3.5-2b-q4_k_m", selectedID: selected,
                                                    installed: installed, physicalMemory: 16 * 1_000_000_000,
                                                    matches: matches).map(\.id)
        }
        let recommended = listed(.recommended, installed: ["gemma-3-1b-it-q4_k_m", "qwen3-4b-instruct-2507-q4_k_m"],
                              selected: "qwen3-4b-instruct-2507-q4_k_m")
        suite.expect(Array(recommended.prefix(3)) == ["qwen3-4b-instruct-2507-q4_k_m", "gemma-3-1b-it-q4_k_m", "qwen3.5-2b-q4_k_m"]
                     && recommended.count == all.count,
                     "language model list puts the active model, then downloaded ones, then the recommendation first")
        suite.expect(listed(.size).map { id in all.first { $0.id == id }!.sizeBytes } == all.map(\.sizeBytes).sorted()
                     && listed(.accuracy).first == "gpt-oss-20b-mxfp4"
                     && listed(.speed).first == "qwen3.5-0.8b-q4_k_m",
                     "language model sort orders by size, accuracy and speed")
        suite.expect(listed(.recommended, filter: ["ca"]).contains("llama-3.2-3b-instruct-q4_k_m") == false
                     && listed(.recommended, filter: ["es"]) == listed(.recommended).filter { $0 != "nemotron-3-nano-4b-q4_k_m" }
                     && listed(.recommended, downloadedOnly: true, installed: ["gemma-3-1b-it-q4_k_m"]) == ["gemma-3-1b-it-q4_k_m"]
                     && Set(listed(.recommended) { $0.displayName.contains("Llama") })
                        == ["llama-3.2-1b-instruct-q4_k_m", "llama-3.2-3b-instruct-q4_k_m", "llama-3.1-8b-instruct-q4_k_m"],
                     "language model list filters by language, downloaded state and search")
        let googleModels = listed(.recommended, vendor: .google)
        suite.expect(googleModels.count == all.filter { $0.vendor == .google }.count && googleModels.count > 3
                     && googleModels.allSatisfy { id in all.first { $0.id == id }?.vendor == .google },
                     "language model list filters by company")
        // gpt-oss and DeepSeek R1's model cards don't say which languages they cover.
        let unstated: Set<String> = ["gpt-oss-20b-mxfp4", "deepseek-r1-0528-qwen3-8b-q4_k_m"]
        suite.expect(all.allSatisfy { !$0.languageCountText.isEmpty || unstated.contains($0.id) },
                     "every local language model whose card lists its languages states how many it covers")
    }

    // MARK: - Store

    private final class MockDownloader: LocalLanguageModelDownloading, @unchecked Sendable {
        var handler: @Sendable (URL, URL, Int64, @escaping @Sendable (Int64, Int64) -> Void) async throws -> Void
        init(handler: @escaping @Sendable (URL, URL, Int64, @escaping @Sendable (Int64, Int64) -> Void) async throws -> Void) {
            self.handler = handler
        }
        func download(from url: URL, to destination: URL, expectedBytes: Int64, resumeData _: Data?,
                      progress: @escaping @Sendable (Int64, Int64) -> Void) async throws {
            try await handler(url, destination, expectedBytes, progress)
        }
    }

    @MainActor
    private static func store(_ suite: TestSuite) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("vorssaint-llm-store-\(UUID().uuidString)", isDirectory: true)
        let dir = root.appendingPathComponent("LanguageModels", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let payloadA = Data("alpha-gguf-payload".utf8)
        let shaA = SHA256.hash(data: payloadA).map { String(format: "%02x", $0) }.joined()
        let payloadB = Data("beta-gguf-payload-longer".utf8)
        let shaB = SHA256.hash(data: payloadB).map { String(format: "%02x", $0) }.joined()

        let modelA = LocalLanguageModelDescriptor(
            id: "test-a", displayName: "Test A", vendor: .google, repository: "org/a", revision: "rev1", fileName: "a.gguf",
            sizeBytes: Int64(payloadA.count), sha256: shaA, requiredMemoryBytes: 100_000_000, profile: .fastest, qualityRank: 1)
        let modelB = LocalLanguageModelDescriptor(
            id: "test-b", displayName: "Test B", vendor: .meta, repository: "org/b", revision: "rev2", fileName: "b.gguf",
            sizeBytes: Int64(payloadB.count), sha256: shaB, requiredMemoryBytes: 200_000_000, profile: .quality, qualityRank: 2)

        let suiteName = "com.vorssaint.tests.llm-store.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var selectionChanges = 0
        let downloader = MockDownloader { url, destination, expected, progress in
            let data = url.lastPathComponent == "a.gguf" ? payloadA : payloadB
            progress(expected / 2, expected)
            try data.write(to: destination)
            progress(expected, expected)
        }
        let store = LocalLanguageModelStore(
            directory: dir, container: root, catalog: [modelA, modelB], downloader: downloader,
            defaults: defaults, availableDiskBytes: { _ in 10_000_000_000 },
            onSelectionChange: { selectionChanges += 1 })

        func spin(_ cond: () -> Bool) {
            let end = Date().addingTimeInterval(5)
            while !cond() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }

        // Selecting an uninstalled model is ignored.
        store.select(modelA.id)
        suite.expect(store.selectedModelID == nil && !store.selectedModelIsInstalled,
                     "local language model store refuses selecting an uninstalled model")

        store.download(modelA.id)?.cancel()
        spin { !store.state(for: modelA.id).isBusy }
        suite.expect(store.state(for: modelA.id) == .notInstalled && store.modelURL(for: modelA.id) == nil,
                     "cancelling the returned download task leaves the local model ready for retry")

        // Download A: verifies sha256, installs atomically, and auto-selects as first model.
        _ = store.download(modelA.id)
        spin { store.state(for: modelA.id) == .installed }
        suite.expect(store.state(for: modelA.id) == .installed
                     && store.selectedModelID == modelA.id
                     && store.selectedModelIsInstalled
                     && store.modelURL(for: modelA.id)?.lastPathComponent == "a.gguf"
                     && defaults.string(forKey: DefaultsKey.dictationCorrectorModel) == modelA.id
                     && selectionChanges == 1,
                     "downloading first local language model verifies SHA-256, installs and selects it")

        // Corrupt checksum fails and leaves nothing installed.
        let badDownloader = MockDownloader { _, destination, expected, _ in
            try Data(repeating: 0xFF, count: Int(expected)).write(to: destination)
        }
        let badStore = LocalLanguageModelStore(
            directory: dir, container: root, catalog: [modelA, modelB], downloader: badDownloader,
            defaults: defaults, availableDiskBytes: { _ in 10_000_000_000 })
        badStore.refresh()
        _ = badStore.download(modelB.id)
        spin { !badStore.state(for: modelB.id).isBusy && badStore.state(for: modelB.id) != .notInstalled }
        suite.expect(badStore.state(for: modelB.id) == .failed(.checksumMismatch)
                     && !badStore.installedModelIDs.contains(modelB.id),
                     "checksum mismatch fails verification without installing the file")

        // Insufficient disk space fails before starting download.
        let tightStore = LocalLanguageModelStore(
            directory: dir, container: root, catalog: [modelA, modelB], downloader: downloader,
            defaults: defaults, availableDiskBytes: { _ in 1024 })
        tightStore.refresh()
        _ = tightStore.download(modelB.id)
        if case .failed(.insufficientDiskSpace) = tightStore.state(for: modelB.id) {
            suite.expect(true, "insufficient disk space prevents starting download")
        } else {
            suite.expect(false, "expected insufficientDiskSpace failure")
        }

        // Delete removes file and clears selection.
        store.delete(modelA.id)
        suite.expect(store.state(for: modelA.id) == .notInstalled
                     && store.selectedModelID == nil
                     && store.modelURL(for: modelA.id) == nil
                     && (defaults.string(forKey: DefaultsKey.dictationCorrectorModel) ?? "").isEmpty,
                     "deleting selected local language model removes file and clears selection")

        // Wrong-size leftover file is cleaned up on scan.
        try? Data("corrupt".utf8).write(to: LocalLanguageModelFiles.fileURL(for: modelA, in: dir))
        let scanned = LocalLanguageModelFiles.scanInstalledModels(in: dir, catalog: [modelA])
        suite.expect(scanned.isEmpty && !FileManager.default.fileExists(atPath: LocalLanguageModelFiles.fileURL(for: modelA, in: dir).path),
                     "scanning installed local models removes wrong-size leftovers")

        // ETA calculation.
        suite.expect(LocalLanguageModelStore.remainingSeconds(elapsed: 0.5, downloaded: 100, left: 100) == nil
                     && LocalLanguageModelStore.remainingSeconds(elapsed: 10, downloaded: 0, left: 100) == nil
                     && LocalLanguageModelStore.remainingSeconds(elapsed: 10, downloaded: 500, left: 1_500) == 30,
                     "local language model download ETA waits for 1s of data and scales linearly")
    }

    // MARK: - Protocol parsing & thought stripping

    private static func protocolParsing(_ suite: TestSuite) {
        typealias P = LocalLanguageModelProtocol

        let encoded = P.encode(.init(op: "generate", id: 7, system: "sys", user: "hi", maxTokens: 128, stop: ["</transcript>"], noThink: true))
        let text = String(decoding: encoded, as: UTF8.self)
        suite.expect(text.hasSuffix("\n") && text.contains("\"max_tokens\":128") && text.contains("\"no_think\":true")
                     && text.contains("\"stop\":[\"</transcript>\"]"),
                     "helper protocol encodes snake_case JSON terminated by newline")

        let ready = P.decode(Data(#"{"ready":true,"llama":"1.1.1"}"#.utf8))
        let reply = P.decode(Data(#"{"id":7,"ok":true,"text":"Hello.","finish":"end","prompt_tokens":40,"reused_tokens":30,"generated_tokens":4,"prompt_ms":12,"generate_ms":55}"#.utf8))
        let err = P.decode(Data(#"{"id":7,"ok":false,"error":"cancelled"}"#.utf8))
        suite.expect(ready?.ready == true && ready?.llama == "1.1.1"
                     && reply?.id == 7 && reply?.ok == true && reply?.text == "Hello."
                     && reply?.promptTokens == 40 && reply?.reusedTokens == 30 && reply?.generatedTokens == 4
                     && reply?.promptMs == 12 && reply?.generateMs == 55
                     && err?.ok == false && err?.error == "cancelled"
                     && P.decode(Data("not json".utf8)) == nil,
                     "helper protocol decodes ready, reply metrics, errors and rejects malformed lines")

        var buffer = Data("{\"id\":1}\n\n{\"id\":2}\n{\"partial".utf8)
        let lines = P.takeLines(from: &buffer)
        suite.expect(lines.count == 2 && String(decoding: buffer, as: UTF8.self) == "{\"partial",
                     "line framing extracts complete non-empty lines and keeps trailing partial data")

        suite.expect(P.strippingThoughts("<|channel>thought\nhmm<channel|>Clean text.") == "Clean text."
                     && P.strippingThoughts("<|channel|>analysis<|message|>plan<|end|><|start|>assistant<|channel|>final<|message|>Clean text.")
                        == "Clean text."
                     && P.strippingThoughts("Clean text.") == "Clean text.",
                     "Gemma 4 thought channels and gpt-oss analysis are removed from local model replies")
        suite.expect(P.strippingThoughts("<think>reasoning</think>Clean text.") == "Clean text."
                     && P.strippingThoughts("<think>a</think>Hello <think>b</think>world.") == "Hello world."
                     && P.strippingThoughts("Start<think>unclosed reasoning") == "Start"
                     && P.strippingThoughts("prompt opened thinking</think>\n\nClean answer.") == "\n\nClean answer.",
                     "thought stripping removes closed, multiple, unclosed and prompt-opened think blocks")
    }

    // MARK: - Corrector & Runner

    private static func makeFakeHelperScript(at url: URL) throws {
        let script = """
        #!/bin/zsh
        print -r -- '{"ready":true,"llama":"test"}'
        while IFS= read -r line; do
          id=""
          if [[ "$line" == *'"id":'* ]]; then
            rest="${line#*\\"id\\":}"
            id="${rest%%[^0-9]*}"
          fi
          case "$line" in
            *'"op":"quit"'*) exit 0 ;;
            *'"op":"load"'*) print -r -- "{\\"id\\":$id,\\"ok\\":true,\\"thinks\\":true,\\"template\\":\\"model\\"}" ;;
            *'"op":"warm"'*) print -r -- "{\\"id\\":$id,\\"ok\\":true,\\"tokens\\":12}" ;;
            *'"op":"generate"'*)
              if [[ "$line" == *"TRIGGER_LENGTH"* ]]; then
                print -r -- "{\\"id\\":$id,\\"ok\\":true,\\"text\\":\\"cut off\\",\\"finish\\":\\"length\\",\\"prompt_tokens\\":10,\\"reused_tokens\\":0,\\"generated_tokens\\":10,\\"prompt_ms\\":5,\\"generate_ms\\":20}"
              elif [[ "$line" == *"TRIGGER_CRASH"* ]]; then
                exit 2
              else
                print -r -- "{\\"id\\":$id,\\"ok\\":true,\\"text\\":\\"<think>hmm</think>We should meet at six tomorrow.\\",\\"finish\\":\\"end\\",\\"prompt_tokens\\":20,\\"reused_tokens\\":10,\\"generated_tokens\\":8,\\"prompt_ms\\":4,\\"generate_ms\\":15}"
              fi
              ;;
          esac
        done
        """
        try script.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    private static func correctorAndRunner(_ suite: TestSuite) {
        suite.expect(DictationCorrectorChoice.corrector(for: .appleIntelligence) === FoundationModelsCorrector.shared
                     && DictationCorrectorChoice.corrector(for: .local) === LocalLanguageModelCorrector.shared,
                     "corrector choice maps Apple Intelligence and Local model to their correctors")

        suite.expect(LocalLanguageModelCorrector.timeout(for: "short", modelLoaded: true) < LocalLanguageModelCorrector.timeout(for: "short", modelLoaded: false)
                     && LocalLanguageModelCorrector.timeout(for: String(repeating: "a", count: 5_000), modelLoaded: true) == 45
                     && LocalLanguageModelCorrector.timeout(for: String(repeating: "a", count: 5_000), modelLoaded: false) == 57,
                     "local corrector timeout scales with input length and adds load allowance when cold")

        let missingCorrector = LocalLanguageModelCorrector(runner: LocalLanguageModelRunner(helperURL: nil))
        suite.expect(missingCorrector.availability() == .localRunnerMissing,
                     "missing helper reports localRunnerMissing")

        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("vorssaint-llm-helper-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let helperURL = tmp.appendingPathComponent("fake-llm")
        let fakeModel = tmp.appendingPathComponent("model.gguf")
        try? Data("gguf".utf8).write(to: fakeModel)
        do { try makeFakeHelperScript(at: helperURL) } catch {
            suite.expect(false, "failed to create fake helper script: \(error)")
            return
        }

        let runner = LocalLanguageModelRunner(helperURL: helperURL, idleTimeout: 0.25, cancelGrace: 0.2)
        defer { runner.shutDown() }
        let corrector = LocalLanguageModelCorrector(runner: runner)
        corrector.contextProvider = { .init(vocabulary: [], guide: "", modelID: nil) }
        corrector.modelURLProvider = { $0 == "m1" ? fakeModel : nil }

        suite.expect(corrector.availability() == .noLocalModel,
                     "local corrector reports noLocalModel when none is installed/selected")

        corrector.contextProvider = { .init(vocabulary: [], guide: "", modelID: "m1") }
        suite.expect(corrector.availability() == .available,
                     "local corrector reports available when helper and selected model exist")

        // Prewarm + normal correction strips <think> and passes guard.
        corrector.prewarm(language: DictationLanguage(identifier: "en"), appName: "Notes")
        let input = "um so like we should meet at five wait no at six tomorrow"
        let fixed = try? DictationTests.runAsyncResult {
            try await corrector.correct(input, language: DictationLanguage(identifier: "en"), appName: "Notes")
        }.get()
        suite.expect(fixed == "We should meet at six tomorrow." && runner.isRunning,
                     "local corrector strips think blocks and returns guarded correction")

        // Truncated (finish == "length") falls back cleanly to original text.
        let truncated = try? DictationTests.runAsyncResult {
            try await corrector.correct("TRIGGER_LENGTH keep original text please", language: .automatic, appName: nil)
        }.get()
        suite.expect(truncated == "TRIGGER_LENGTH keep original text please",
                     "length-truncated local model reply falls back to original transcript")

        // Helper crash falls back cleanly and next call restarts it automatically.
        let afterCrash = try? DictationTests.runAsyncResult {
            try await corrector.correct("TRIGGER_CRASH keep original text please", language: .automatic, appName: nil)
        }.get()
        let restarted = try? DictationTests.runAsyncResult {
            try await corrector.correct(input, language: DictationLanguage(identifier: "en"), appName: nil)
        }.get()
        suite.expect(afterCrash == "TRIGGER_CRASH keep original text please"
                     && restarted == "We should meet at six tomorrow.",
                     "helper crash falls back cleanly and runner restarts on next request")

        // Idle timeout stops the helper automatically.
        Thread.sleep(forTimeInterval: 0.5)
        suite.expect(!runner.isRunning, "runner shuts down helper after idle timeout")
    }

    // MARK: - Session corrector caching

    private final class StubCorrector: DictationTextCorrector {
        var calls = 0
        func availability() -> DictationCorrectorAvailability { .available }
        func correct(_ text: String, language _: DictationLanguage, appName _: String?) async throws -> String {
            calls += 1; return text
        }
    }

    private final class StubEngine: DictationEngine {
        var kind: DictationEngineKind { .apple }
        func availability() async -> DictationEngineAvailability { .available }
        func prepare() async throws {}
        func transcribe(_ audio: DictationAudio, language _: DictationLanguage) async throws -> String { "hello world" }
        func unload() {}
    }

    private final class StubRecorder: DictationAudioRecording {
        func start(levelHandler _: @escaping @Sendable (Float) -> Void, endedHandler _: @escaping @Sendable () -> Void) async throws {}
        func stop() async throws -> DictationAudio { DictationAudio(samples: [Float](repeating: 0.1, count: 8_000)) }
        func cancel() {}
    }

    @MainActor
    private static func sessionCorrectorSwitching(_ suite: TestSuite) {
        var makeCount = 0
        var prefs = DictationPreferences(
            isEnabled: true, engine: .apple, whisperModelID: nil, languages: [],
            correctionEnabled: true, corrector: .appleIntelligence, correctorModelID: nil,
            correctionGuide: "", activationMode: .tapOnly)

        let session = DictationSession(preferences: prefs, environment: .init(
            makeRecorder: { StubRecorder() },
            makeEngine: { _, _ in StubEngine() },
            makeCorrector: { makeCount += 1; return StubCorrector() },
            captureTarget: { .init(name: nil, isCurrent: { true }, insert: { _ in }) },
            microphoneAuthorization: { .granted },
            requestMicrophone: {},
            isAccessibilityTrusted: { true },
            requestAccessibility: {},
            isSecureInputActive: { false },
            showPhase: { _ in },
            showInputLevel: { _ in },
            playSound: { _ in },
            schedule: { _, _ in {} },
            setEscapeArmed: { _ in }))

        // Start & cancel to trigger prewarm (which acquires currentCorrector()).
        session.handle(.keyDown(at: 0)); session.handle(.keyUp(at: 0.05)); session.handle(.escape)
        let afterFirst = makeCount
        // Same preferences -> cached corrector reused.
        session.handle(.keyDown(at: 1)); session.handle(.keyUp(at: 1.05)); session.handle(.escape)
        let afterSame = makeCount
        // Switch to .local -> drops cached corrector.
        prefs.corrector = .local; prefs.correctorModelID = "gemma-3-1b-it-q4_k_m"
        session.apply(prefs)
        session.handle(.keyDown(at: 2)); session.handle(.keyUp(at: 2.05)); session.handle(.escape)
        let afterSwitchKind = makeCount
        // Switch local model id -> drops cached corrector.
        prefs.correctorModelID = "qwen3.5-2b-q4_k_m"
        session.apply(prefs)
        session.handle(.keyDown(at: 3)); session.handle(.keyUp(at: 3.05)); session.handle(.escape)
        let afterSwitchModel = makeCount

        suite.expect(afterFirst == 1 && afterSame == 1 && afterSwitchKind == 2 && afterSwitchModel == 3,
                     "session caches corrector and recreates it when corrector kind or local model changes")
    }

    // MARK: - Opt-in real model verification

    private static func realModelIfConfigured(_ suite: TestSuite) {
        let env = ProcessInfo.processInfo.environment
        guard let modelPath = env["VORSSAINT_LLM_TEST_MODEL"], !modelPath.isEmpty else { return }
        let helperPath = env["VORSSAINT_LLM_TEST_HELPER"] ?? "build/objects/llama-cpp/vorssaint-llm"
        let helperURL = URL(fileURLWithPath: helperPath)
        let modelURL = URL(fileURLWithPath: modelPath)
        guard FileManager.default.isExecutableFile(atPath: helperURL.path),
              FileManager.default.fileExists(atPath: modelURL.path) else {
            suite.expect(false, "VORSSAINT_LLM_TEST_MODEL or helper missing at \(modelPath) / \(helperPath)")
            return
        }

        let runner = LocalLanguageModelRunner(helperURL: helperURL)
        defer { runner.shutDown() }
        let corrector = LocalLanguageModelCorrector(runner: runner)
        corrector.contextProvider = { .init(vocabulary: [], guide: "", modelID: "e2e") }
        corrector.modelURLProvider = { $0 == "e2e" ? modelURL : nil }

        let spanishIn = "eh este hola juan queria saber si nos vemos mañana a las cinco no perdon a las seis en el cafe del centro"
        let englishIn = "um so like i wanted to ask if we can move the meeting to tuesday wait no sorry wednesday morning at ten"

        let t0 = Date()
        let spanishOut = try? DictationTests.runAsyncResult {
            try await corrector.correct(spanishIn, language: DictationLanguage(identifier: "es"), appName: "Messages")
        }.get()
        let esMs = Int(Date().timeIntervalSince(t0) * 1000)

        let t1 = Date()
        let englishOut = try? DictationTests.runAsyncResult {
            try await corrector.correct(englishIn, language: DictationLanguage(identifier: "en"), appName: "Mail")
        }.get()
        let enMs = Int(Date().timeIntervalSince(t1) * 1000)

        print("  [LLM E2E es \(esMs)ms] \(spanishOut ?? "<nil>")")
        print("  [LLM E2E en \(enMs)ms] \(englishOut ?? "<nil>")")

        suite.expect((spanishOut ?? "").isEmpty == false && spanishOut != spanishIn
                     && (englishOut ?? "").isEmpty == false && englishOut != englishIn,
                     "real local language model corrects messy Spanish and English transcripts")
    }
}
