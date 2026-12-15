// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import Combine
import Foundation
import Speech

/// Apple's on-device speech recognition as a Dictation engine.
///
/// Each language goes to the first recognizer that knows it
/// (`AppleSpeechBackend`): on macOS 26 and newer SpeechAnalyzer with
/// SpeechTranscriber, then SpeechAnalyzer with DictationTranscriber, whose
/// per-language models the system downloads once through AssetInventory
/// (`startInstall()`, shown in Settings); otherwise SFSpeechRecognizer with
/// on-device recognition required. A language no recognizer can transcribe
/// on the Mac is reported as unsupported, never sent to a server. Only
/// SFSpeechRecognizer needs the Speech Recognition permission.
///
/// `transcribe` runs off the main thread; `installState` is published on the
/// main thread for Settings.
final class AppleSpeechEngine: DictationEngine, ObservableObject, @unchecked Sendable {
    static let shared = AppleSpeechEngine()

    let kind: DictationEngineKind = .apple

    /// The app's own speech model install, for Settings. The system can also
    /// be downloading the same model for another app; `availability()` reports
    /// that as `.installing`.
    enum InstallState: Equatable, Sendable {
        case idle
        case installing(progress: Double)
        case failed(DictationError)
    }

    @Published private(set) var installState: InstallState = .idle

    /// The language `availability()`, `prepare()` and `startInstall()` use.
    /// Reads the saved preference unless replaced (tests, or a Settings
    /// preview of another language).
    var languageProvider: () -> DictationLanguage = { DictationPreferences.load().language }

    private let lock = NSLock()
    private var installTask: Task<Void, Never>?
    private var installActive = false
    private var installRequestProgress: Progress?
    private var installProgressObservation: NSKeyValueObservation?
    private var installProgress: Double?
    /// The last `availability(for:)` answer per resolved locale, for
    /// `knownAvailability()`. Cleared when an install starts or ends.
    private var lastAvailability: [String: DictationEngineAvailability] = [:]

    init() {}

    // MARK: Routing

    /// The recognizer and locale that serve a language on this Mac.
    struct Route: Equatable, Sendable {
        let backend: AppleSpeechBackend
        let localeIdentifier: String
    }

    /// Which recognizer would transcribe `language`, or nil when none has a
    /// locale for it. Remembered per locale: the recognizers' language lists
    /// do not change while the app runs.
    static func route(for language: DictationLanguage) async -> Route? {
        let key = language.resolvedLocale().identifier
        if let cached = routeCache.route(for: key) { return cached }
        let route = await findRoute(for: language)
        if let route { routeCache.store(route, for: key) }
        return route
    }

    /// The route `route(for:)` already worked out for `language`, without
    /// waiting; nil until it has been asked once.
    static func knownRoute(for language: DictationLanguage) -> Route? {
        routeCache.route(for: language.resolvedLocale().identifier)
    }

    private static let routeCache = RouteCache()

    private final class RouteCache: @unchecked Sendable {
        private let lock = NSLock()
        private var routes: [String: Route] = [:]
        func route(for key: String) -> Route? { lock.withLock { routes[key] } }
        func store(_ route: Route, for key: String) { lock.withLock { routes[key] = route } }
    }

    private static func findRoute(for language: DictationLanguage) async -> Route? {
        var speechTranscriberLocale: String?
        var dictationTranscriberLocale: String?
        if #available(macOS 26.0, *) {
            let requested = language.resolvedLocale()
            if SpeechTranscriber.isAvailable {
                speechTranscriberLocale = Self.match(
                    requested, equivalent: await SpeechTranscriber.supportedLocale(equivalentTo: requested),
                    supported: await SpeechTranscriber.supportedLocales)?.identifier
            }
            if speechTranscriberLocale == nil {
                dictationTranscriberLocale = Self.match(
                    requested, equivalent: await DictationTranscriber.supportedLocale(equivalentTo: requested),
                    supported: await DictationTranscriber.supportedLocales)?.identifier
            }
        }
        let recognizerLocale = (speechTranscriberLocale == nil && dictationTranscriberLocale == nil)
            ? legacyRecognizer(for: language)?.locale.identifier : nil
        return AppleSpeechBackend.choose(speechTranscriberLocale: speechTranscriberLocale,
                                         dictationTranscriberLocale: dictationTranscriberLocale,
                                         recognizerLocale: recognizerLocale)
            .map { Route(backend: $0.backend, localeIdentifier: $0.locale) }
    }

    private static func match(_ requested: Locale, equivalent: Locale?, supported: [Locale]) -> Locale? {
        if let equivalent { return equivalent }
        guard let match = AppleSpeechLocaleMatcher.bestMatch(
            for: requested.identifier, among: supported.map(\.identifier),
            preferredRegion: Locale.current.region?.identifier)
        else { return nil }
        return supported.first { $0.identifier == match }
    }

    // MARK: Permission

    enum SpeechAuthorization: Equatable, Sendable {
        case authorized, denied, notDetermined
    }

    /// The Speech Recognition permission, which only SFSpeechRecognizer uses.
    static func speechAuthorization() -> SpeechAuthorization {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: return .authorized
        case .notDetermined: return .notDetermined
        case .denied, .restricted: return .denied
        @unknown default: return .denied
        }
    }

    /// Whether dictating in `language` asks for Speech Recognition, so
    /// Settings shows that permission only when it matters.
    static func requiresSpeechRecognitionPermission(for language: DictationLanguage) async -> Bool {
        await route(for: language)?.backend.requiresSpeechRecognitionPermission ?? false
    }

    /// Asks for Speech Recognition when undecided and returns whether it is
    /// granted. Without a usage description in Info.plist macOS would end
    /// the app at the request, so it then reports false instead of asking.
    static func requestSpeechAuthorization() async -> Bool {
        switch speechAuthorization() {
        case .authorized:
            return true
        case .denied:
            return false
        case .notDetermined:
            guard Bundle.main.object(forInfoDictionaryKey: "NSSpeechRecognitionUsageDescription") != nil else {
                return false
            }
            return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                SFSpeechRecognizer.requestAuthorization { status in
                    continuation.resume(returning: status == .authorized)
                }
            }
        }
    }

    // MARK: Availability

    func availability() async -> DictationEngineAvailability {
        await availability(for: languageProvider())
    }

    func availability(for language: DictationLanguage) async -> DictationEngineAvailability {
        let result = await currentAvailability(for: language)
        let key = language.resolvedLocale().identifier
        lock.withLock { lastAvailability[key] = result }
        return result
    }

    /// The last answer worked out for the chosen language, without waiting;
    /// nil until one was (Settings and every dictation ask).
    func knownAvailability() -> DictationEngineAvailability? {
        let key = languageProvider().resolvedLocale().identifier
        return lock.withLock { lastAvailability[key] }
    }

    private func currentAvailability(for language: DictationLanguage) async -> DictationEngineAvailability {
        guard let route = await Self.route(for: language) else {
            return .unsupported(.languageNotSupported(language.resolvedLocale().identifier))
        }
        if #available(macOS 26.0, *), route.backend.usesSpeechAnalyzer {
            let state = await Self.assetState(for: route)
            return AppleSpeechAvailabilityRules.availability(
                assetState: state, localeIdentifier: route.localeIdentifier,
                installProgress: lock.withLock { installProgress })
        }
        let recognizer = SFSpeechRecognizer(locale: Locale(identifier: route.localeIdentifier))
        return AppleSpeechAvailabilityRules.legacyAvailability(
            recognizerExists: recognizer != nil,
            supportsOnDevice: recognizer?.supportsOnDeviceRecognition ?? false,
            localeIdentifier: route.localeIdentifier)
    }

    /// The recognizer locale that will serve `language`, for Settings to
    /// show ("English (United States)"), or nil when it is not supported.
    func resolvedLocaleIdentifier(for language: DictationLanguage) async -> String? {
        await Self.route(for: language)?.localeIdentifier
    }

    /// Every locale this Mac can transcribe on device, as identifiers, for a
    /// language picker. On macOS 26 a listed locale may still need its model
    /// installed.
    static func supportedLocaleIdentifiers() async -> [String] {
        var identifiers = Set(SFSpeechRecognizer.supportedLocales()
            .filter { SFSpeechRecognizer(locale: $0)?.supportsOnDeviceRecognition == true }
            .map(\.identifier))
        if #available(macOS 26.0, *) {
            if SpeechTranscriber.isAvailable {
                identifiers.formUnion(await SpeechTranscriber.supportedLocales.map(\.identifier))
            }
            identifiers.formUnion(await DictationTranscriber.supportedLocales.map(\.identifier))
        }
        // "en-US" and "en_US" are the same locale; keep one spelling.
        var seen = Set<String>()
        return identifiers.sorted().filter { seen.insert(AppleSpeechLocaleMatcher.normalized($0)).inserted }
    }

    // MARK: Model install (macOS 26)

    /// Downloads and installs the speech model for the chosen language in the
    /// background, publishing progress through `installState`. Does nothing
    /// when the language's recognizer installs nothing (SFSpeechRecognizer)
    /// or while an install already runs.
    func startInstall() {
        let alreadyRunning = lock.withLock { () -> Bool in
            defer {
                installActive = true
                lastAvailability.removeAll()
            }
            return installActive
        }
        guard !alreadyRunning else { return }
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

    /// Stops an install started with `startInstall()`.
    func cancelInstall() {
        let (task, progress) = lock.withLock { (installTask, installRequestProgress) }
        progress?.cancel()
        task?.cancel()
    }

    private func install(route: Route, reportsProgress: Bool) async throws {
        guard #available(macOS 26.0, *), route.backend.usesSpeechAnalyzer else { return }
        let locale = Locale(identifier: route.localeIdentifier)
        if reportsProgress {
            lock.withLock { installProgress = 0 }
            await publishInstall(.installing(progress: 0))
        }
        // A reserved locale keeps its model on the Mac. Reservations are
        // limited per app; installing works without one.
        let reserved = await AssetInventory.reservedLocales
        if !reserved.contains(where: { $0.identifier == locale.identifier }),
           reserved.count < AssetInventory.maximumReservedLocales {
            _ = try? await AssetInventory.reserve(locale: locale)
        }
        guard let module = Self.analyzerModule(route.backend, locale: locale),
              let request = try await AssetInventory.assetInstallationRequest(supporting: [module.module])
        else { return }
        if reportsProgress {
            let observation = request.progress.observe(\.fractionCompleted, options: [.initial, .new]) {
                [weak self] progress, _ in
                let fraction = progress.fractionCompleted
                guard let self, fraction.isFinite else { return }
                self.lock.withLock { self.installProgress = fraction }
                Task { await self.publishInstall(.installing(progress: min(max(fraction, 0), 1))) }
            }
            lock.withLock {
                installRequestProgress = request.progress
                installProgressObservation = observation
            }
        }
        try Task.checkCancellation()
        try await request.downloadAndInstall()
    }

    private func finishInstall(_ state: InstallState) async {
        lock.withLock {
            installProgressObservation?.invalidate()
            installProgressObservation = nil
            installRequestProgress = nil
            installProgress = nil
            installTask = nil
            installActive = false
            lastAvailability.removeAll()
        }
        await publishInstall(state)
    }

    @MainActor
    private func publishInstall(_ state: InstallState) {
        // A late progress report must not overwrite the final state.
        if case .installing = state, !lock.withLock({ installActive }) { return }
        if installState != state { installState = state }
    }

    // MARK: DictationEngine

    func prepare() async throws {
        let language = languageProvider()
        switch await availability(for: language) {
        case .available:
            break
        case .needsInstall:
            throw DictationError.speechModelNotInstalled
        case .installing:
            throw DictationError.engineUnavailable
        case .unsupported:
            throw DictationError.engineUnavailable
        }
        if await Self.requiresSpeechRecognitionPermission(for: language),
           !(await Self.requestSpeechAuthorization()) {
            throw DictationError.speechPermissionDenied
        }
    }

    func transcribe(_ audio: DictationAudio, language: DictationLanguage) async throws -> String {
        guard !audio.isTooShort else { throw DictationError.audioTooShort }
        if Task.isCancelled { throw DictationError.cancelled }
        let timeout = AppleSpeechAvailabilityRules.timeout(forAudioDuration: audio.duration)
        let text: String?
        do {
            text = try await DictationDeadline.run(seconds: timeout) { [self] in
                guard let route = await Self.route(for: language) else { throw DictationError.engineUnavailable }
                if #available(macOS 26.0, *), route.backend.usesSpeechAnalyzer {
                    return try await transcribeWithAnalyzer(audio, route: route)
                }
                return try await transcribeWithRecognizer(audio, localeIdentifier: route.localeIdentifier)
            }
        } catch {
            throw Self.dictationError(from: error)
        }
        guard let text else { throw DictationError.underlying("speech recognition timed out") }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw DictationError.nothingRecognized }
        return trimmed
    }

    func unload() {
        guard #available(macOS 26.0, *) else { return }
        Task.detached(priority: .utility) { await SpeechModels.endRetention() }
    }

    // MARK: SpeechAnalyzer (macOS 26)

    /// A SpeechAnalyzer module and the way to read its final results.
    @available(macOS 26.0, *)
    private struct AnalyzerModule {
        let module: any SpeechModule
        let installedLocales: () async -> [Locale]
        let collectResults: @Sendable () async throws -> [String]
    }

    /// Final results only, without alternatives or timing: one finished
    /// recording is transcribed at once, so nothing is shown live.
    @available(macOS 26.0, *)
    private static func analyzerModule(_ backend: AppleSpeechBackend, locale: Locale) -> AnalyzerModule? {
        switch backend {
        case .speechTranscriber:
            let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [],
                                                reportingOptions: [], attributeOptions: [])
            return AnalyzerModule(
                module: transcriber,
                installedLocales: { await SpeechTranscriber.installedLocales },
                collectResults: {
                    var segments: [String] = []
                    for try await result in transcriber.results { segments.append(String(result.text.characters)) }
                    return segments
                })
        case .dictationTranscriber:
            let transcriber = DictationTranscriber(locale: locale, contentHints: [],
                                                   transcriptionOptions: [.punctuation],
                                                   reportingOptions: [], attributeOptions: [])
            return AnalyzerModule(
                module: transcriber,
                installedLocales: { await DictationTranscriber.installedLocales },
                collectResults: {
                    var segments: [String] = []
                    for try await result in transcriber.results { segments.append(String(result.text.characters)) }
                    return segments
                })
        case .speechRecognizer:
            return nil
        }
    }

    @available(macOS 26.0, *)
    private static func assetState(for route: Route) async -> AppleSpeechAssetState {
        let locale = Locale(identifier: route.localeIdentifier)
        guard let module = analyzerModule(route.backend, locale: locale) else { return .unsupported }
        let state = assetState(await AssetInventory.status(forModules: [module.module]))
        guard state == .supported else { return state }
        let onSystem = await module.installedLocales().contains {
            AppleSpeechLocaleMatcher.normalized($0.identifier) == AppleSpeechLocaleMatcher.normalized(locale.identifier)
        }
        return state.effective(installedOnSystem: onSystem)
    }

    @available(macOS 26.0, *)
    private static func assetState(_ status: AssetInventory.Status) -> AppleSpeechAssetState {
        switch status {
        case .installed: return .installed
        case .downloading: return .downloading
        case .supported: return .supported
        case .unsupported: return .unsupported
        @unknown default: return .unsupported
        }
    }

    @available(macOS 26.0, *)
    private func transcribeWithAnalyzer(_ audio: DictationAudio, route: Route) async throws -> String {
        let locale = Locale(identifier: route.localeIdentifier)
        guard let module = Self.analyzerModule(route.backend, locale: locale) else {
            throw DictationError.engineUnavailable
        }
        let modules = [module.module]
        if await AssetInventory.status(forModules: modules) != .installed {
            // Installed for keyboard dictation or another app: asking for it
            // registers this app's use without a download.
            guard await Self.assetState(for: route) == .installed else { throw DictationError.modelMissing }
            try await install(route: route, reportsProgress: false)
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(
            compatibleWith: modules, considering: DictationAudioConversion.targetFormat)
        else { throw DictationError.engineUnavailable }
        let buffers = try DictationAudioConversion.pcmBuffers(for: audio, in: format)

        let (inputs, feed) = AsyncStream<AnalyzerInput>.makeStream()
        for buffer in buffers { feed.yield(AnalyzerInput(buffer: buffer)) }
        feed.finish()

        let analyzer = SpeechAnalyzer(modules: modules,
                                      options: .init(priority: .userInitiated, modelRetention: .lingering))
        let collector = Task { try await module.collectResults() }
        return try await withTaskCancellationHandler {
            do {
                try await analyzer.start(inputSequence: inputs)
                try await analyzer.finalizeAndFinishThroughEndOfInput()
                let segments = try await collector.value
                if Task.isCancelled { throw DictationError.cancelled }
                return AppleSpeechTranscriptAssembler.assemble(segments)
            } catch {
                collector.cancel()
                await analyzer.cancelAndFinishNow()
                throw error
            }
        } onCancel: {
            collector.cancel()
            Task { await analyzer.cancelAndFinishNow() }
        }
    }

    // MARK: SFSpeechRecognizer (fallback)

    private static func legacyRecognizer(for language: DictationLanguage) -> SFSpeechRecognizer? {
        let requested = language.resolvedLocale()
        let supported = SFSpeechRecognizer.supportedLocales().map(\.identifier)
        guard let match = AppleSpeechLocaleMatcher.bestMatch(
            for: requested.identifier, among: supported, preferredRegion: Locale.current.region?.identifier)
        else { return nil }
        return SFSpeechRecognizer(locale: Locale(identifier: match))
    }

    private func transcribeWithRecognizer(_ audio: DictationAudio, localeIdentifier: String) async throws -> String {
        guard await Self.requestSpeechAuthorization() else { throw DictationError.speechPermissionDenied }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier)),
              recognizer.supportsOnDeviceRecognition
        else { throw DictationError.engineUnavailable }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false
        request.addsPunctuation = true
        request.taskHint = .dictation
        let native = request.nativeAudioFormat
        let format = DictationAudioConversion.isUsableInput(native) ? native : DictationAudioConversion.targetFormat
        let buffers = try DictationAudioConversion.pcmBuffers(for: audio, in: format)

        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        recognizer.queue = queue

        let recognition = LegacyRecognition()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
                recognition.install(continuation)
                let task = recognizer.recognitionTask(with: request) { result, error in
                    if let result, result.isFinal {
                        recognition.finish(.success(result.bestTranscription.formattedString))
                    } else if let error {
                        recognition.finish(.failure(Self.legacyError(error)))
                    }
                }
                recognition.attach(task)
                for buffer in buffers { request.append(buffer) }
                request.endAudio()
            }
        } onCancel: {
            recognition.finish(.failure(DictationError.cancelled))
        }
    }

    /// "No speech detected" from the recognizer is an empty recording, not a
    /// failure.
    private static func legacyError(_ error: Error) -> DictationError {
        let nsError = error as NSError
        if nsError.domain == "kAFAssistantErrorDomain", nsError.code == 1110 { return .nothingRecognized }
        return .underlying("speech recognizer: \(nsError.domain) \(nsError.code)")
    }

    // MARK: Errors

    static func dictationError(from error: Error) -> DictationError {
        if let error = error as? DictationError { return error }
        if error is CancellationError { return .cancelled }
        if let error = error as? DictationAudioConversion.ConversionError {
            return .underlying("audio conversion: \(error)")
        }
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain, nsError.code == NSUserCancelledError { return .cancelled }
        return .underlying("\(nsError.domain) \(nsError.code)")
    }
}

/// One SFSpeechRecognizer request bridged to async: whichever of the result,
/// an error or cancellation comes first resumes the caller, once, and the
/// recognition task is cancelled when it is no longer wanted.
private final class LegacyRecognition: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<String, Error>?
    private var outcome: Result<String, Error>?
    private var task: SFSpeechRecognitionTask?
    private var finished = false

    func install(_ continuation: CheckedContinuation<String, Error>) {
        let early = lock.withLock { () -> Result<String, Error>? in
            if let outcome { return outcome }
            self.continuation = continuation
            return nil
        }
        if let early { continuation.resume(with: early) }
    }

    func attach(_ task: SFSpeechRecognitionTask) {
        let cancelNow = lock.withLock { () -> Bool in
            self.task = task
            return finished
        }
        if cancelNow { task.cancel() }
    }

    func finish(_ result: Result<String, Error>) {
        let (continuation, task) = lock.withLock { () -> (CheckedContinuation<String, Error>?, SFSpeechRecognitionTask?) in
            guard !finished else { return (nil, nil) }
            finished = true
            outcome = result
            defer { self.continuation = nil }
            return (self.continuation, self.task)
        }
        if case .failure = result { task?.cancel() }
        continuation?.resume(with: result)
    }
}
