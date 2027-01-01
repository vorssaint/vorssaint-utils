// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import Combine
import Foundation
import Speech

// MARK: - Locale matching, transcript assembly & routing rules

enum AppleSpeechLocaleMatcher {
    private static let homeRegion: [String: String] = [
        "en": "us", "pt": "br", "es": "es", "zh": "cn", "ar": "sa", "ko": "kr",
        "ja": "jp", "uk": "ua", "cs": "cz", "sv": "se", "da": "dk", "el": "gr",
        "he": "il", "hi": "in", "nb": "no", "ms": "my", "vi": "vn", "ca": "es",
    ]

    static func normalized(_ id: String) -> String {
        (id.split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "_", with: "-").lowercased()
    }
    static func languageCode(of id: String) -> String { normalized(id).split(separator: "-").first.map(String.init) ?? "" }
    static func regionCode(of id: String) -> String? {
        let parts = normalized(id).split(separator: "-").dropFirst()
        return parts.first { $0.count == 2 || ($0.count == 3 && $0.allSatisfy(\.isNumber)) }.map(String.init)
    }
    static func scriptCode(of id: String) -> String? {
        let parts = normalized(id).split(separator: "-").dropFirst()
        return parts.first { $0.count == 4 }.map(String.init)
    }

    static func bestMatch(for requested: String, among supported: [String], preferredRegion: String? = nil) -> String? {
        let wanted = normalized(requested), language = languageCode(of: wanted)
        guard !language.isEmpty else { return nil }
        if let exact = supported.first(where: { normalized($0) == wanted }) { return exact }
        let same = supported.filter { languageCode(of: $0) == language }.sorted { normalized($0) < normalized($1) }
        guard !same.isEmpty else { return nil }
        let scriptOf: (String) -> String? = { id in
            scriptCode(of: id) ?? (language == "zh" ? regionCode(of: id).map { ["tw", "hk", "mo"].contains($0) ? "hant" : "hans" } : nil)
        }
        let wantedScript = scriptOf(wanted)
        let byScript = wantedScript == nil ? same : same.filter { let s = scriptOf($0); return s == nil || s == wantedScript }
        let pool = byScript.isEmpty ? same : byScript
        for region in [regionCode(of: wanted), preferredRegion.map(normalized), homeRegion[language], language].compactMap({ $0 }) {
            if let match = pool.first(where: { regionCode(of: $0) == region }) { return match }
        }
        return pool.first
    }
}

enum AppleSpeechTranscriptAssembler {
    static func assemble(_ segments: [String]) -> String {
        let joined = segments.reduce("") { acc, seg in
            guard !seg.isEmpty else { return acc }
            guard let last = acc.last, let first = seg.first else { return acc + seg }
            if last.isWhitespace || first.isWhitespace || ",.;:!?)]}…%、。，！？：；".contains(first)
                || last.isUnspacedOrFullWidth || first.isUnspacedOrFullWidth { return acc + seg }
            return acc + " " + seg
        }
        var out = ""; out.reserveCapacity(joined.count); var prevSpace = false
        for ch in joined {
            let space = ch == " " || ch == "\t"
            if space && prevSpace { continue }
            out.append(space ? " " : ch); prevSpace = space
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum AppleSpeechAssetState: Equatable, Sendable {
    case unsupported, supported, downloading, installed
    func effective(installedOnSystem: Bool) -> Self { self == .supported && installedOnSystem ? .installed : self }
}

enum AppleSpeechBackend: Equatable, Sendable {
    case speechTranscriber, dictationTranscriber, speechRecognizer
    var usesSpeechAnalyzer: Bool { self != .speechRecognizer }
    var requiresSpeechRecognitionPermission: Bool { self == .speechRecognizer }

    static func choose(speechTranscriberLocale: String?, dictationTranscriberLocale: String?,
                       recognizerLocale: String?) -> (backend: Self, locale: String)? {
        if let l = speechTranscriberLocale { return (.speechTranscriber, l) }
        if let l = dictationTranscriberLocale { return (.dictationTranscriber, l) }
        if let l = recognizerLocale { return (.speechRecognizer, l) }
        return nil
    }
}

enum AppleSpeechAvailabilityRules {
    static func availability(assetState: AppleSpeechAssetState, localeIdentifier: String, installProgress: Double?) -> DictationEngineAvailability {
        if let p = installProgress, assetState != .installed { return .installing(progress: min(max(p, 0), 1)) }
        switch assetState {
        case .installed: return .available
        case .supported: return .needsInstall(estimatedBytes: nil)
        case .downloading: return .installing(progress: 0)
        case .unsupported: return .unsupported(.languageNotSupported(localeIdentifier))
        }
    }
    static func legacyAvailability(recognizerExists: Bool, supportsOnDevice: Bool, localeIdentifier: String) -> DictationEngineAvailability {
        guard recognizerExists else { return .unsupported(.languageNotSupported(localeIdentifier)) }
        return supportsOnDevice ? .available : .unsupported(.onDeviceRecognitionUnavailable)
    }
    static func timeout(forAudioDuration duration: TimeInterval) -> TimeInterval { 30 + max(duration, 0) * 2 }
}

// MARK: - Engine

final class AppleSpeechEngine: DictationEngine, ObservableObject, @unchecked Sendable {
    static let shared = AppleSpeechEngine()

    // Speech exists on older SDKs too. FoundationModels marks the macOS 26
    // SDK generation that introduced SpeechAnalyzer. No AI hardware is required.
    static var supportsAnalyzerAPI: Bool {
        #if compiler(>=6.2) && canImport(FoundationModels)
        if #available(macOS 26.0, *) { return true }
        #endif
        return false
    }

    enum InstallState: Equatable, Sendable { case idle, installing(progress: Double), failed(DictationError) }
    struct Route: Equatable, Sendable { let backend: AppleSpeechBackend; let localeIdentifier: String }

    let kind: DictationEngineKind = .apple
    @Published private(set) var installState: InstallState = .idle
    var languageProvider: () -> DictationLanguage = { DictationPreferences.load().language }
    var vocabularyProvider: () -> [DictationVocabularyEntry] = { DictationPreferences.load().vocabulary }

    private static let routeLock = NSLock()
    private static var routeCache: [String: Route] = [:]

    private let lock = NSLock()
    private var installTask: Task<Void, Never>?
    private var installActive = false
    private var installRequestProgress: Progress?
    private var installObservation: NSKeyValueObservation?
    private var installProgress: Double?
    private var lastAvailability: [String: DictationEngineAvailability] = [:]

    static func route(for language: DictationLanguage) async -> Route? {
        let key = language.resolvedLocale().identifier
        if let cached = routeLock.withLock({ routeCache[key] }) { return cached }
        var speechLocale: String?, dictationLocale: String?
        #if compiler(>=6.2) && canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            let req = language.resolvedLocale()
            if SpeechTranscriber.isAvailable {
                speechLocale = match(req, equivalent: await SpeechTranscriber.supportedLocale(equivalentTo: req),
                                     supported: await SpeechTranscriber.supportedLocales)
            }
            if speechLocale == nil {
                dictationLocale = match(req, equivalent: await DictationTranscriber.supportedLocale(equivalentTo: req),
                                        supported: await DictationTranscriber.supportedLocales)
            }
        }
        #endif
        let legacyLocale: String? = (speechLocale == nil && dictationLocale == nil) ? {
            guard let id = AppleSpeechLocaleMatcher.bestMatch(
                for: language.resolvedLocale().identifier, among: SFSpeechRecognizer.supportedLocales().map(\.identifier),
                preferredRegion: Locale.current.region?.identifier) else { return nil }
            return SFSpeechRecognizer(locale: Locale(identifier: id))?.locale.identifier
        }() : nil
        let found = AppleSpeechBackend.choose(speechTranscriberLocale: speechLocale, dictationTranscriberLocale: dictationLocale,
                                              recognizerLocale: legacyLocale).map { Route(backend: $0.backend, localeIdentifier: $0.locale) }
        if let found { routeLock.withLock { routeCache[key] = found } }
        return found
    }

    static func knownRoute(for language: DictationLanguage) -> Route? { routeLock.withLock { routeCache[language.resolvedLocale().identifier] } }

    static func speechAuthorization() -> DictationAuthorization {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: return .granted
        case .notDetermined: return .undetermined
        default: return .denied
        }
    }

    static func requestSpeechAuthorization() async -> Bool {
        switch speechAuthorization() {
        case .granted: return true
        case .denied: return false
        case .undetermined:
            guard Bundle.main.object(forInfoDictionaryKey: "NSSpeechRecognitionUsageDescription") != nil else { return false }
            return await withCheckedContinuation { cont in SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0 == .authorized) } }
        }
    }

    static func supportedLocaleIdentifiers() async -> [String] {
        var ids = Set(SFSpeechRecognizer.supportedLocales()
            .filter { SFSpeechRecognizer(locale: $0)?.supportsOnDeviceRecognition == true }.map(\.identifier))
        #if compiler(>=6.2) && canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            if SpeechTranscriber.isAvailable { ids.formUnion(await SpeechTranscriber.supportedLocales.map(\.identifier)) }
            ids.formUnion(await DictationTranscriber.supportedLocales.map(\.identifier))
        }
        #endif
        var seen = Set<String>()
        return ids.sorted().filter { seen.insert(AppleSpeechLocaleMatcher.normalized($0)).inserted }
    }

    private static func match(_ requested: Locale, equivalent: Locale?, supported: [Locale]) -> String? {
        if let equivalent { return equivalent.identifier }
        return AppleSpeechLocaleMatcher.bestMatch(
            for: requested.identifier, among: supported.map(\.identifier), preferredRegion: Locale.current.region?.identifier)
    }

    func availability() async -> DictationEngineAvailability { await availability(for: languageProvider()) }

    func availability(for language: DictationLanguage) async -> DictationEngineAvailability {
        let result: DictationEngineAvailability
        if let route = await Self.route(for: language) {
            if #available(macOS 26.0, *), route.backend.usesSpeechAnalyzer {
                #if compiler(>=6.2) && canImport(FoundationModels)
                result = AppleSpeechAvailabilityRules.availability(
                    assetState: await Self.assetState(for: route), localeIdentifier: route.localeIdentifier,
                    installProgress: lock.withLock { installProgress })
                #else
                result = .unsupported(.languageNotSupported(route.localeIdentifier))
                #endif
            } else {
                let rec = SFSpeechRecognizer(locale: Locale(identifier: route.localeIdentifier))
                result = AppleSpeechAvailabilityRules.legacyAvailability(
                    recognizerExists: rec != nil, supportsOnDevice: rec?.supportsOnDeviceRecognition ?? false, localeIdentifier: route.localeIdentifier)
            }
        } else {
            result = .unsupported(.languageNotSupported(language.resolvedLocale().identifier))
        }
        lock.withLock { lastAvailability[language.resolvedLocale().identifier] = result }
        return result
    }

    func knownAvailability() -> DictationEngineAvailability? { lock.withLock { lastAvailability[languageProvider().resolvedLocale().identifier] } }

    func startInstall() {
        guard !lock.withLock({ defer { installActive = true; lastAvailability.removeAll() }; return installActive }) else { return }
        let language = languageProvider()
        let task = Task { [weak self] in
            guard let self else { return }
            do {
                guard let route = await Self.route(for: language) else { throw DictationError.engineUnavailable }
                try await self.install(route: route, reportsProgress: true)
                await self.finishInstall(.idle)
            } catch {
                await self.finishInstall(Task.isCancelled ? .idle : .failed(Self.dictationError(from: error)))
            }
        }
        lock.withLock { installTask = task }
    }

    func cancelInstall() {
        let (task, progress) = lock.withLock { (installTask, installRequestProgress) }
        progress?.cancel(); task?.cancel()
    }

    private func install(route: Route, reportsProgress: Bool) async throws {
        #if compiler(>=6.2) && canImport(FoundationModels)
        guard #available(macOS 26.0, *), route.backend.usesSpeechAnalyzer else { return }
        let locale = Locale(identifier: route.localeIdentifier)
        if reportsProgress { lock.withLock { installProgress = 0 }; await publishInstall(.installing(progress: 0)) }
        let reserved = await AssetInventory.reservedLocales
        if !reserved.contains(where: { $0.identifier == locale.identifier }), reserved.count < AssetInventory.maximumReservedLocales {
            _ = try? await AssetInventory.reserve(locale: locale)
        }
        guard let mod = Self.analyzerModule(route.backend, locale: locale),
              let req = try await AssetInventory.assetInstallationRequest(supporting: [mod.module]) else { return }
        if reportsProgress {
            let obs = req.progress.observe(\.fractionCompleted, options: [.initial, .new]) { [weak self] p, _ in
                guard let self, p.fractionCompleted.isFinite else { return }
                let clamped = min(max(p.fractionCompleted, 0), 1)
                self.lock.withLock { self.installProgress = clamped }
                Task { await self.publishInstall(.installing(progress: clamped)) }
            }
            lock.withLock { installRequestProgress = req.progress; installObservation = obs }
        }
        try Task.checkCancellation()
        try await req.downloadAndInstall()
        #endif
    }

    private func finishInstall(_ state: InstallState) async {
        lock.withLock {
            installObservation?.invalidate(); installObservation = nil; installRequestProgress = nil
            installProgress = nil; installTask = nil; installActive = false; lastAvailability.removeAll()
        }
        await publishInstall(state)
    }

    @MainActor
    private func publishInstall(_ state: InstallState) {
        if case .installing = state, !lock.withLock({ installActive }) { return }
        if installState != state { installState = state }
    }

    func prepare() async throws {
        let language = languageProvider()
        switch await availability(for: language) {
        case .available: break
        case .needsInstall: throw DictationError.speechModelNotInstalled
        case .installing, .unsupported: throw DictationError.engineUnavailable
        }
        if await Self.route(for: language)?.backend.requiresSpeechRecognitionPermission == true,
           !(await Self.requestSpeechAuthorization()) { throw DictationError.speechPermissionDenied }
    }

    func transcribe(_ audio: DictationAudio, language: DictationLanguage) async throws -> String {
        guard audio.hasAudio else { throw DictationError.nothingRecognized }
        if Task.isCancelled { throw DictationError.cancelled }
        let text: String?
        do {
            text = try await DictationDeadline.run(seconds: AppleSpeechAvailabilityRules.timeout(forAudioDuration: audio.duration)) { [self] in
                guard let route = await Self.route(for: language) else { throw DictationError.engineUnavailable }
                #if compiler(>=6.2) && canImport(FoundationModels)
                if #available(macOS 26.0, *), route.backend.usesSpeechAnalyzer { return try await transcribeWithAnalyzer(audio, route: route) }
                #endif
                return try await transcribeWithRecognizer(audio, localeIdentifier: route.localeIdentifier)
            }
        } catch { throw Self.dictationError(from: error) }
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) else {
            throw DictationError.underlying("speech recognition timed out")
        }
        guard !trimmed.isEmpty else { throw DictationError.nothingRecognized }
        return trimmed
    }

    func unload() {
        #if compiler(>=6.2) && canImport(FoundationModels)
        if #available(macOS 26.0, *) { Task.detached(priority: .utility) { await SpeechModels.endRetention() } }
        #endif
    }

    #if compiler(>=6.2) && canImport(FoundationModels)
    @available(macOS 26.0, *)
    private static func analyzerModule(_ backend: AppleSpeechBackend, locale: Locale)
        -> (module: any SpeechModule, installedLocales: () async -> [Locale], collect: @Sendable () async throws -> [String])? {
        switch backend {
        case .speechTranscriber:
            let t = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [])
            return (t, { await SpeechTranscriber.installedLocales }, {
                var out: [String] = []; for try await r in t.results { out.append(String(r.text.characters)) }; return out
            })
        case .dictationTranscriber:
            let t = DictationTranscriber(locale: locale, contentHints: [], transcriptionOptions: [.punctuation], reportingOptions: [], attributeOptions: [])
            return (t, { await DictationTranscriber.installedLocales }, {
                var out: [String] = []; for try await r in t.results { out.append(String(r.text.characters)) }; return out
            })
        case .speechRecognizer: return nil
        }
    }

    @available(macOS 26.0, *)
    private static func assetState(for route: Route) async -> AppleSpeechAssetState {
        let locale = Locale(identifier: route.localeIdentifier)
        guard let mod = analyzerModule(route.backend, locale: locale) else { return .unsupported }
        let state: AppleSpeechAssetState = switch await AssetInventory.status(forModules: [mod.module]) {
        case .installed: .installed; case .downloading: .downloading; case .supported: .supported; default: .unsupported
        }
        guard state == .supported else { return state }
        let norm = AppleSpeechLocaleMatcher.normalized(locale.identifier)
        return state.effective(installedOnSystem: await mod.installedLocales().contains { AppleSpeechLocaleMatcher.normalized($0.identifier) == norm })
    }

    @available(macOS 26.0, *)
    private func ensureAnalyzerAssets(modules: [any SpeechModule], route: Route) async throws {
        guard await AssetInventory.status(forModules: modules) != .installed else { return }
        guard await Self.assetState(for: route) == .installed else { throw DictationError.modelMissing }
        try await install(route: route, reportsProgress: false)
    }

    @available(macOS 26.0, *)
    private static func applyContext(_ terms: [String], to analyzer: SpeechAnalyzer) async {
        guard !terms.isEmpty else { return }
        let context = AnalysisContext()
        context.contextualStrings[.general] = terms
        try? await analyzer.setContext(context)
    }
    #endif

    private static func makeRecognizerRequest(partial: Bool, terms: [String])
        -> (request: SFSpeechAudioBufferRecognitionRequest, format: AVAudioFormat) {
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.requiresOnDeviceRecognition = true; req.shouldReportPartialResults = partial
        req.addsPunctuation = true; req.taskHint = .dictation; req.contextualStrings = terms
        let fmt = DictationAudioConversion.isUsableInput(req.nativeAudioFormat) ? req.nativeAudioFormat : DictationAudioConversion.targetFormat
        return (req, fmt)
    }

    private static func makeRecognizerQueue() -> OperationQueue {
        let queue = OperationQueue(); queue.maxConcurrentOperationCount = 1; queue.qualityOfService = .userInitiated
        return queue
    }

    #if compiler(>=6.2) && canImport(FoundationModels)
    @available(macOS 26.0, *)
    private func transcribeWithAnalyzer(_ audio: DictationAudio, route: Route) async throws -> String {
        guard let mod = Self.analyzerModule(route.backend, locale: Locale(identifier: route.localeIdentifier)) else {
            throw DictationError.engineUnavailable
        }
        let modules = [mod.module]
        try await ensureAnalyzerAssets(modules: modules, route: route)
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: modules, considering: DictationAudioConversion.targetFormat)
        else { throw DictationError.engineUnavailable }
        let (inputs, feed) = AsyncStream<AnalyzerInput>.makeStream()
        for buf in try DictationAudioConversion.pcmBuffers(for: audio, in: format) { feed.yield(AnalyzerInput(buffer: buf)) }
        feed.finish()

        let analyzer = SpeechAnalyzer(modules: modules, options: .init(priority: .userInitiated, modelRetention: .lingering))
        let collector = Task { try await mod.collect() }
        return try await withTaskCancellationHandler {
            do {
                await Self.applyContext(DictationVocabulary.hintTerms(vocabularyProvider()), to: analyzer)
                try await analyzer.start(inputSequence: inputs)
                try await analyzer.finalizeAndFinishThroughEndOfInput()
                let segments = try await collector.value
                if Task.isCancelled { throw DictationError.cancelled }
                return AppleSpeechTranscriptAssembler.assemble(segments)
            } catch { collector.cancel(); await analyzer.cancelAndFinishNow(); throw error }
        } onCancel: { collector.cancel(); Task { await analyzer.cancelAndFinishNow() } }
    }
    #endif

    private func transcribeWithRecognizer(_ audio: DictationAudio, localeIdentifier: String) async throws -> String {
        guard await Self.requestSpeechAuthorization() else { throw DictationError.speechPermissionDenied }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier)),
              recognizer.supportsOnDeviceRecognition else { throw DictationError.engineUnavailable }
        let (req, fmt) = Self.makeRecognizerRequest(partial: false, terms: DictationVocabulary.hintTerms(vocabularyProvider()))
        let buffers = try DictationAudioConversion.pcmBuffers(for: audio, in: fmt)
        recognizer.queue = Self.makeRecognizerQueue()
        let gate = DictationOneShot<String>()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { cont in
                gate.install(cont)
                let task = recognizer.recognitionTask(with: req) { result, error in
                    if let result, result.isFinal { gate.finish(.success(result.bestTranscription.formattedString)) }
                    else if let error {
                        let ns = error as NSError
                        gate.finish(.failure(ns.domain == "kAFAssistantErrorDomain" && ns.code == 1110
                                             ? DictationError.nothingRecognized : .underlying("speech recognizer: \(ns.domain) \(ns.code)")))
                    }
                }
                gate.onFinish { task.cancel() }
                for buf in buffers { req.append(buf) }
                req.endAudio()
            }
        } onCancel: { gate.finish(.failure(DictationError.cancelled)) }
    }

    static func dictationError(from error: Error) -> DictationError {
        if let e = error as? DictationError { return e }
        if error is CancellationError { return .cancelled }
        if let e = error as? DictationAudioConversion.ConversionError { return .underlying("audio conversion: \(e)") }
        let ns = error as NSError
        return ns.domain == NSCocoaErrorDomain && ns.code == NSUserCancelledError ? .cancelled : .underlying("\(ns.domain) \(ns.code)")
    }
}

// MARK: - Live transcription (preview while recording)

/// Finalized segments plus the current volatile guess, as one string.
struct AppleSpeechLiveTranscript {
    private var finalized: [String] = []
    mutating func update(_ text: String, isFinal: Bool) -> String {
        if isFinal { finalized.append(text) }
        return AppleSpeechTranscriptAssembler.assemble(isFinal ? finalized : finalized + [text])
    }
}

/// 16 kHz mono chunks into buffers of `format`, through one converter so
/// resampling stays continuous across chunks.
final class AppleSpeechLiveConverter {
    private let format: AVAudioFormat, converter: AVAudioConverter?

    init?(to format: AVAudioFormat) {
        let source = DictationAudioConversion.targetFormat
        self.format = format
        if DictationAudioConversion.isSameLayout(source, format) { converter = nil; return }
        guard let c = AVAudioConverter(from: source, to: format) else { return nil }
        c.downmix = true; converter = c
    }

    func buffer(_ chunk: [Float]) -> AVAudioPCMBuffer? {
        let source = DictationAudioConversion.targetFormat
        guard !chunk.isEmpty, let input = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: AVAudioFrameCount(chunk.count)),
              let channel = input.floatChannelData?[0] else { return nil }
        chunk.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: chunk.count) }
        input.frameLength = AVAudioFrameCount(chunk.count)
        guard let converter else { return input }
        let capacity = AVAudioFrameCount((Double(chunk.count) * format.sampleRate / source.sampleRate).rounded(.up)) + 64
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        var fed = false, error: NSError?
        let status = converter.convert(to: out, error: &error) { _, inputStatus in
            if fed { inputStatus.pointee = .noDataNow; return nil }
            fed = true; inputStatus.pointee = .haveData; return input
        }
        return status == .error || out.frameLength == 0 ? nil : out
    }
}

extension AppleSpeechEngine {
    /// Streams the microphone into a second, preview-only recognizer. Anything
    /// it can't do (no route, model not installed, no permission) just shows
    /// nothing; the inserted text still comes from `transcribe`.
    func startLiveTranscription(language: DictationLanguage, onText: @escaping @Sendable (String) -> Void) -> DictationLiveTranscription? {
        // Bounded so an unlimited recording never piles up preview audio if recognition stalls.
        let (chunks, input) = AsyncStream<[Float]>.makeStream(bufferingPolicy: .bufferingNewest(256))
        let terms = DictationVocabulary.hintTerms(vocabularyProvider())
        let task = Task(priority: .userInitiated) { [self] in
            defer { input.finish() }
            guard let route = await Self.route(for: language), !Task.isCancelled else { return }
            #if compiler(>=6.2) && canImport(FoundationModels)
            if #available(macOS 26.0, *), route.backend.usesSpeechAnalyzer {
                await streamWithAnalyzer(chunks, route: route, terms: terms, onText: onText)
                return
            }
            #endif
            await Self.streamWithRecognizer(chunks, localeIdentifier: route.localeIdentifier, terms: terms,
                                            finish: { input.finish() }, onText: onText)
        }
        return DictationLiveTranscription(append: { input.yield($0) }, stop: { input.finish(); task.cancel() })
    }

    #if compiler(>=6.2) && canImport(FoundationModels)
    private static func pumpLiveResults<S: AsyncSequence>(
        _ results: S, extract: (S.Element) -> (String, Bool), onText: @Sendable (String) -> Void
    ) async throws {
        var live = AppleSpeechLiveTranscript()
        for try await r in results {
            let (segment, isFinal) = extract(r)
            let text = live.update(segment, isFinal: isFinal)
            if !text.isEmpty { onText(text) }
        }
    }

    @available(macOS 26.0, *)
    private static func liveModule(_ backend: AppleSpeechBackend, locale: Locale, onText: @escaping @Sendable (String) -> Void)
        -> (module: any SpeechModule, read: @Sendable () async throws -> Void)? {
        switch backend {
        case .speechTranscriber:
            let t = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
            return (t, { try await pumpLiveResults(t.results, extract: { (String($0.text.characters), $0.isFinal) }, onText: onText) })
        case .dictationTranscriber:
            let t = DictationTranscriber(locale: locale, contentHints: [], transcriptionOptions: [.punctuation], reportingOptions: [.volatileResults], attributeOptions: [])
            return (t, { try await pumpLiveResults(t.results, extract: { (String($0.text.characters), $0.isFinal) }, onText: onText) })
        case .speechRecognizer: return nil
        }
    }

    @available(macOS 26.0, *)
    private func streamWithAnalyzer(_ chunks: AsyncStream<[Float]>, route: Route, terms: [String],
                                    onText: @escaping @Sendable (String) -> Void) async {
        guard let mod = Self.liveModule(route.backend, locale: Locale(identifier: route.localeIdentifier), onText: onText) else { return }
        let modules = [mod.module]
        guard (try? await ensureAnalyzerAssets(modules: modules, route: route)) != nil,
              !Task.isCancelled,
              let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: modules, considering: DictationAudioConversion.targetFormat),
              let converter = AppleSpeechLiveConverter(to: format) else { return }
        let (inputs, feed) = AsyncStream<AnalyzerInput>.makeStream()
        let analyzer = SpeechAnalyzer(modules: modules, options: .init(priority: .userInitiated, modelRetention: .lingering))
        await Self.applyContext(terms, to: analyzer)
        guard !Task.isCancelled else { return }
        let read = mod.read
        let reader = Task { try? await read() }
        await withTaskCancellationHandler {
            if (try? await analyzer.start(inputSequence: inputs)) != nil {
                for await chunk in chunks {
                    guard !Task.isCancelled else { break }
                    if let buf = converter.buffer(chunk) { feed.yield(AnalyzerInput(buffer: buf)) }
                }
            }
            feed.finish(); reader.cancel()
            await analyzer.cancelAndFinishNow()
        } onCancel: {
            feed.finish(); reader.cancel()
            Task { await analyzer.cancelAndFinishNow() }
        }
    }
    #endif

    private static func streamWithRecognizer(_ chunks: AsyncStream<[Float]>, localeIdentifier: String, terms: [String],
                                             finish: @escaping @Sendable () -> Void,
                                             onText: @escaping @Sendable (String) -> Void) async {
        guard speechAuthorization() == .granted,
              let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier)),
              recognizer.supportsOnDeviceRecognition else { return }
        let (req, fmt) = makeRecognizerRequest(partial: true, terms: terms)
        guard let converter = AppleSpeechLiveConverter(to: fmt) else { return }
        recognizer.queue = makeRecognizerQueue()
        let task = recognizer.recognitionTask(with: req) { result, error in
            if let text = result?.bestTranscription.formattedString, !text.isEmpty { onText(text) }
            if error != nil || result?.isFinal == true { finish() }
        }
        defer { req.endAudio(); task.cancel() }
        for await chunk in chunks {
            guard !Task.isCancelled else { break }
            if let buf = converter.buffer(chunk) { req.append(buf) }
        }
    }
}
