// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import WhisperCpp

/// Transcribes with a downloaded ggml Whisper model through the vendored
/// whisper.cpp (Metal when the GPU is usable, the CPU with Accelerate
/// otherwise). Nothing leaves the Mac and nothing is downloaded here: the
/// model store owns the files, and `modelLookup` tells this engine which one
/// is selected and where it is.
///
/// The model is loaded on first use (or by `prepare`), kept between
/// dictations, and released by `unload`, when another model is selected, or
/// after `Configuration.idleUnloadDelay` without a transcription, since the
/// larger models hold gigabytes.
final class WhisperEngine: DictationEngine, @unchecked Sendable {
    struct Configuration: Equatable, Sendable {
        /// Beam search width; 1 decodes greedily. Five is Whisper's
        /// reference setting and noticeably better on names and rare words.
        var beamSize: Int32 = 5
        /// Asks for the Metal backend; whisper.cpp uses the CPU without it.
        var usesGPU = true
        /// Releases an unused model after this long; nil keeps it loaded.
        var idleUnloadDelay: TimeInterval? = 10 * 60

        static let standard = Configuration()
    }

    let kind: DictationEngineKind = .whisper
    private let configuration: Configuration
    private let modelLookup: @Sendable () -> WhisperModelLookup
    private let threadCount: Int32

    /// Loads, transcriptions and releases run here one at a time: a
    /// whisper.cpp context is not safe to use from two threads at once.
    private let queue = DispatchQueue(label: "com.vorssaint.dictation.whisper", qos: .userInitiated)
    // Touched only on `queue`.
    private var loaded: LoadedModel?
    private var idleUnload: DispatchWorkItem?

    private let lock = NSLock()
    // Guarded by `lock`: the transcription in flight, so `unload` can stop it.
    private var activeToken: CancelToken?

    private static let logsSilenced: Void = WhisperCppSilenceLogs()

    /// `modelLookup` is called on every availability check, preparation and
    /// transcription, from any thread; see `WhisperModelLookup.resolve`.
    init(configuration: Configuration = .standard,
         modelLookup: @escaping @Sendable () -> WhisperModelLookup) {
        _ = Self.logsSilenced
        self.configuration = configuration
        self.modelLookup = modelLookup
        threadCount = WhisperEngineSupport.threadCount(
            performanceCores: WhisperEngineSupport.performanceCoreCount(),
            activeProcessors: ProcessInfo.processInfo.activeProcessorCount)
    }

    /// The engine the app uses: the model selected in preferences, read
    /// again on every call so a new selection is picked up without a new
    /// engine, resolved to a file by the model store (for example
    /// `{ WhisperModelFiles.installedURL(forModelID: $0) }`).
    convenience init(configuration: Configuration = .standard,
                     selectedModelID: @escaping @Sendable () -> String? = {
                         DictationPreferences.load().whisperModelID
                     },
                     installedFileURL: @escaping @Sendable (String) -> URL?) {
        self.init(configuration: configuration) {
            WhisperModelLookup.resolve(modelID: selectedModelID(), installedFileURL: installedFileURL)
        }
    }

    /// The vendored whisper.cpp release, for diagnostics.
    static var libraryVersion: String { String(cString: WhisperCppVersion()) }

    /// Whether the Metal backend is compiled in.
    static var hasGPUBackend: Bool { WhisperCppHasGPUBackend() }

    // MARK: DictationEngine

    func availability() async -> DictationEngineAvailability {
        WhisperEngineSupport.availability(for: modelLookup())
    }

    /// The same answer as `availability()`: the lookup is a preference read
    /// and a file size check, so it never needs to wait.
    func knownAvailability() -> DictationEngineAvailability? {
        WhisperEngineSupport.availability(for: modelLookup())
    }

    func prepare() async throws {
        let lookup = modelLookup()
        try await perform {
            _ = try self.loadModel(for: lookup)
            self.scheduleIdleUnload()
        }
    }

    func transcribe(_ audio: DictationAudio, language: DictationLanguage) async throws -> String {
        if Task.isCancelled { throw DictationError.cancelled }
        guard !audio.isTooShort else { throw DictationError.audioTooShort }
        guard audio.rootMeanSquare >= WhisperEngineSupport.silenceRootMeanSquare else {
            throw DictationError.nothingRecognized
        }
        guard let token = CancelToken() else { throw DictationError.underlying("whisper.cpp: out of memory") }
        let lookup = modelLookup()
        let languageCode = WhisperEngineSupport.whisperLanguageCode(for: language)

        lock.withLock { activeToken = token }
        defer { lock.withLock { if activeToken === token { activeToken = nil } } }

        let raw = try await withTaskCancellationHandler {
            try await perform {
                let model = try self.loadModel(for: lookup)
                self.idleUnload?.cancel()
                defer { self.scheduleIdleUnload() }
                return try self.run(model, audio: audio, languageCode: languageCode, token: token)
            }
        } onCancel: {
            token.cancel()
        }
        let text = WhisperEngineSupport.cleanedTranscript(raw)
        guard !text.isEmpty else { throw DictationError.nothingRecognized }
        return text
    }

    /// Stops a transcription in flight (it ends with `.cancelled`) and
    /// releases the model once it has returned.
    func unload() {
        lock.withLock { activeToken }?.cancel()
        queue.async {
            self.idleUnload?.cancel()
            self.idleUnload = nil
            self.loaded = nil
        }
    }

    /// Whether a model is in memory now. Waits for queued work; never call
    /// it from a transcription.
    var isModelLoaded: Bool {
        queue.sync { loaded != nil }
    }

    // MARK: Work on the queue

    private func perform<T: Sendable>(_ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result(catching: work))
            }
        }
    }

    private func loadModel(for lookup: WhisperModelLookup) throws -> LoadedModel {
        dispatchPrecondition(condition: .onQueue(queue))
        switch lookup {
        case .noModelSelected:
            loaded = nil
            throw DictationError.noModelSelected
        case .missing:
            loaded = nil
            throw DictationError.modelMissing
        case let .installed(modelID, fileURL):
            if let loaded, loaded.modelID == modelID, loaded.fileURL == fileURL {
                return loaded
            }
            // Never hold two models at once: the old one goes first.
            loaded = nil
            guard FileManager.default.fileExists(atPath: fileURL.path) else {
                throw DictationError.modelMissing
            }
            let pointer = fileURL.withUnsafeFileSystemRepresentation { path in
                path.flatMap { WhisperCppModelLoad($0, configuration.usesGPU) }
            }
            // A file whisper.cpp cannot read is as good as missing: the
            // store re-downloads it.
            guard let pointer else { throw DictationError.modelMissing }
            let model = LoadedModel(modelID: modelID, fileURL: fileURL, pointer: pointer)
            loaded = model
            return model
        }
    }

    private func run(_ model: LoadedModel, audio: DictationAudio, languageCode: String?,
                     token: CancelToken) throws -> String {
        dispatchPrecondition(condition: .onQueue(queue))
        let samples = audio.sampleRate == DictationAudio.targetSampleRate
            ? audio.samples
            : WhisperEngineSupport.resampled(audio.samples, from: audio.sampleRate)
        guard !samples.isEmpty else { throw DictationError.nothingRecognized }

        var output: UnsafeMutablePointer<CChar>?
        defer { WhisperCppFreeText(output) }
        let status = samples.withUnsafeBufferPointer { buffer in
            withOptionalCString(languageCode) { language in
                let options = WhisperCppOptions(languageCode: language,
                                                threadCount: threadCount,
                                                beamSize: configuration.beamSize,
                                                cancelToken: token.pointer)
                return WhisperCppTranscribe(model.pointer, buffer.baseAddress, buffer.count,
                                            options, &output)
            }
        }
        switch status {
        case WhisperCppStatusOK:
            return output.map { String(cString: $0) } ?? ""
        case WhisperCppStatusCancelled:
            throw DictationError.cancelled
        case WhisperCppStatusOutOfMemory:
            throw DictationError.underlying("whisper.cpp: out of memory")
        default:
            throw DictationError.underlying("whisper.cpp: transcription failed (\(status.rawValue))")
        }
    }

    private func scheduleIdleUnload() {
        dispatchPrecondition(condition: .onQueue(queue))
        idleUnload?.cancel()
        idleUnload = nil
        guard let delay = configuration.idleUnloadDelay else { return }
        let item = DispatchWorkItem { [weak self] in
            self?.loaded = nil
            self?.idleUnload = nil
        }
        idleUnload = item
        queue.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func withOptionalCString<Result>(_ string: String?,
                                             _ body: (UnsafePointer<CChar>?) -> Result) -> Result {
        guard let string else { return body(nil) }
        return string.withCString { body($0) }
    }
}

/// A loaded whisper.cpp context, freed with its last reference.
private final class LoadedModel {
    let modelID: String
    let fileURL: URL
    let pointer: OpaquePointer

    init(modelID: String, fileURL: URL, pointer: OpaquePointer) {
        self.modelID = modelID
        self.fileURL = fileURL
        self.pointer = pointer
    }

    deinit { WhisperCppModelFree(pointer) }
}

/// The native flag a cancelled task raises to stop whisper.cpp between
/// encoder and decoder steps.
private final class CancelToken: @unchecked Sendable {
    let pointer: OpaquePointer

    init?() {
        guard let pointer = WhisperCppCancelTokenCreate() else { return nil }
        self.pointer = pointer
    }

    func cancel() { WhisperCppCancelTokenCancel(pointer) }

    deinit { WhisperCppCancelTokenFree(pointer) }
}
