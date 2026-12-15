// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import WhisperCpp

// MARK: - Support

enum WhisperModelLookup: Equatable, Sendable {
    case noModelSelected
    case missing(modelID: String)
    case installed(modelID: String, fileURL: URL)

    static func resolve(modelID: String?, installedFileURL: (String) -> URL?) -> Self {
        let id = modelID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !id.isEmpty else { return .noModelSelected }
        guard let url = installedFileURL(id) else { return .missing(modelID: id) }
        return .installed(modelID: id, fileURL: url)
    }
}

enum WhisperEngineSupport {
    static let silenceRootMeanSquare: Float = 0.001

    private static let whisperCodeAliases = ["nb": "no", "iw": "he", "jv": "jw", "fil": "tl", "in": "id", "ji": "yi"]
    private static let bracketAnnotation = try! NSRegularExpression(pattern: #"\s*\[[^\]\n]*\]"#)
    private static let whitespaceRun = try! NSRegularExpression(pattern: #"\s+"#)
    private static let soundOnly = try! NSRegularExpression(pattern: #"^(\([^()]*\)|\*[^*]*\*|[♪♫\s]+)$"#)

    static func availability(
        for lookup: WhisperModelLookup,
        fileExists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }
    ) -> DictationEngineAvailability {
        #if arch(arm64)
        switch lookup {
        case .noModelSelected: return .unsupported(.noModelSelected)
        case .missing: return .unsupported(.modelMissing)
        case .installed(_, let url): return fileExists(url) ? .available : .unsupported(.modelMissing)
        }
        #else
        return .unsupported(.architectureNotSupported)
        #endif
    }

    static func whisperLanguageCode(for language: DictationLanguage) -> String? {
        guard let primary = language.languageCode, !primary.isEmpty else { return nil }
        return primary == "yue" ? "yue" : (whisperCodeAliases[primary] ?? primary)
    }

    static func threadCount(performanceCores: Int?, activeProcessors: Int) -> Int32 {
        let cores = (performanceCores ?? 0) > 0 ? performanceCores! : activeProcessors / 2
        return Int32(min(max(cores, 1), 8))
    }

    static func performanceCoreCount() -> Int? {
        var value: Int32 = 0, size = MemoryLayout<Int32>.size
        return sysctlbyname("hw.perflevel0.physicalcpu", &value, &size, nil, 0) == 0 && value > 0 ? Int(value) : nil
    }

    static func resampled(_ samples: [Float], from sampleRate: Double) -> [Float] {
        let target = DictationAudio.targetSampleRate
        guard sampleRate > 0, sampleRate != target, samples.count > 1 else { return samples }
        let ratio = sampleRate / target
        let count = Int((Double(samples.count) / ratio).rounded(.down))
        guard count > 0 else { return [] }
        let last = samples.count - 1
        return [Float](unsafeUninitializedCapacity: count) { out, initialized in
            for i in 0..<count {
                let pos = Double(i) * ratio
                let lo = min(Int(pos), last), hi = min(lo + 1, last)
                out[i] = samples[lo] + (samples[hi] - samples[lo]) * Float(pos - Double(lo))
            }
            initialized = count
        }
    }

    static func cleanedTranscript(_ raw: String) -> String {
        var text = bracketAnnotation.stringByReplacingMatches(in: raw, range: NSRange(raw.startIndex..., in: raw), withTemplate: "")
        text = whitespaceRun.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return soundOnly.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) == nil ? text : ""
    }
}

// MARK: - Engine

final class WhisperEngine: DictationEngine, @unchecked Sendable {
    struct Configuration: Equatable, Sendable {
        var beamSize: Int32 = 5
        var usesGPU = true
        var idleUnloadDelay: TimeInterval? = 10 * 60
        static let standard = Configuration()
    }

    let kind: DictationEngineKind = .whisper
    static var libraryVersion: String { String(cString: WhisperCppVersion()) }
    static var hasGPUBackend: Bool { WhisperCppHasGPUBackend() }

    private let configuration: Configuration
    private let modelLookup: @Sendable () -> WhisperModelLookup
    private let threadCount: Int32
    private let queue = DispatchQueue(label: "com.vorssaint.dictation.whisper", qos: .userInitiated)
    private let lock = NSLock()
    private var loaded: LoadedModel?
    private var idleUnload: DispatchWorkItem?
    private var activeToken: CancelToken?

    private static let logsSilenced: Void = WhisperCppSilenceLogs()

    init(configuration: Configuration = .standard, modelLookup: @escaping @Sendable () -> WhisperModelLookup) {
        _ = Self.logsSilenced
        self.configuration = configuration
        self.modelLookup = modelLookup
        threadCount = WhisperEngineSupport.threadCount(
            performanceCores: WhisperEngineSupport.performanceCoreCount(),
            activeProcessors: ProcessInfo.processInfo.activeProcessorCount)
    }

    convenience init(configuration: Configuration = .standard,
                     selectedModelID: @escaping @Sendable () -> String? = { DictationPreferences.load().whisperModelID },
                     installedFileURL: @escaping @Sendable (String) -> URL?) {
        self.init(configuration: configuration) {
            WhisperModelLookup.resolve(modelID: selectedModelID(), installedFileURL: installedFileURL)
        }
    }

    func availability() async -> DictationEngineAvailability { WhisperEngineSupport.availability(for: modelLookup()) }
    func knownAvailability() -> DictationEngineAvailability? { WhisperEngineSupport.availability(for: modelLookup()) }
    var isModelLoaded: Bool { queue.sync { loaded != nil } }

    func prepare() async throws {
        let lookup = modelLookup()
        try await perform { _ = try self.loadModel(for: lookup); self.scheduleIdleUnload() }
    }

    func transcribe(_ audio: DictationAudio, language: DictationLanguage) async throws -> String {
        if Task.isCancelled { throw DictationError.cancelled }
        guard !audio.isTooShort else { throw DictationError.audioTooShort }
        guard audio.rootMeanSquare >= WhisperEngineSupport.silenceRootMeanSquare else { throw DictationError.nothingRecognized }
        guard let token = CancelToken() else { throw DictationError.underlying("whisper.cpp: out of memory") }
        let lookup = modelLookup(), code = WhisperEngineSupport.whisperLanguageCode(for: language)

        lock.withLock { activeToken = token }
        defer { lock.withLock { if activeToken === token { activeToken = nil } } }

        let raw = try await withTaskCancellationHandler {
            try await perform {
                let model = try self.loadModel(for: lookup)
                self.idleUnload?.cancel()
                defer { self.scheduleIdleUnload() }
                return try self.run(model, audio: audio, languageCode: code, token: token)
            }
        } onCancel: { token.cancel() }

        let text = WhisperEngineSupport.cleanedTranscript(raw)
        guard !text.isEmpty else { throw DictationError.nothingRecognized }
        return text
    }

    func unload() {
        lock.withLock { activeToken }?.cancel()
        queue.async { self.idleUnload?.cancel(); self.idleUnload = nil; self.loaded = nil }
    }

    private func perform<T: Sendable>(_ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { cont in queue.async { cont.resume(with: Result(catching: work)) } }
    }

    private func loadModel(for lookup: WhisperModelLookup) throws -> LoadedModel {
        switch lookup {
        case .noModelSelected: loaded = nil; throw DictationError.noModelSelected
        case .missing: loaded = nil; throw DictationError.modelMissing
        case let .installed(modelID, fileURL):
            if let loaded, loaded.modelID == modelID, loaded.fileURL == fileURL { return loaded }
            loaded = nil
            guard FileManager.default.fileExists(atPath: fileURL.path),
                  let ptr = fileURL.withUnsafeFileSystemRepresentation({ $0.flatMap { WhisperCppModelLoad($0, configuration.usesGPU) } })
            else { throw DictationError.modelMissing }
            let model = LoadedModel(modelID: modelID, fileURL: fileURL, pointer: ptr)
            loaded = model
            return model
        }
    }

    private func run(_ model: LoadedModel, audio: DictationAudio, languageCode: String?, token: CancelToken) throws -> String {
        let samples = audio.sampleRate == DictationAudio.targetSampleRate
            ? audio.samples : WhisperEngineSupport.resampled(audio.samples, from: audio.sampleRate)
        guard !samples.isEmpty else { throw DictationError.nothingRecognized }
        var output: UnsafeMutablePointer<CChar>?
        defer { WhisperCppFreeText(output) }
        let invoke: (UnsafePointer<CChar>?) -> WhisperCppStatus = { lang in
            samples.withUnsafeBufferPointer { buf in
                let opts = WhisperCppOptions(languageCode: lang, threadCount: self.threadCount,
                                             beamSize: self.configuration.beamSize, cancelToken: token.pointer)
                return WhisperCppTranscribe(model.pointer, buf.baseAddress, buf.count, opts, &output)
            }
        }
        let status = languageCode.map { $0.withCString(invoke) } ?? invoke(nil)
        switch status {
        case WhisperCppStatusOK: return output.map { String(cString: $0) } ?? ""
        case WhisperCppStatusCancelled: throw DictationError.cancelled
        case WhisperCppStatusOutOfMemory: throw DictationError.underlying("whisper.cpp: out of memory")
        default: throw DictationError.underlying("whisper.cpp: transcription failed (\(status.rawValue))")
        }
    }

    private func scheduleIdleUnload() {
        idleUnload?.cancel(); idleUnload = nil
        guard let delay = configuration.idleUnloadDelay else { return }
        let item = DispatchWorkItem { [weak self] in self?.loaded = nil; self?.idleUnload = nil }
        idleUnload = item
        queue.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private final class LoadedModel {
        let modelID: String, fileURL: URL, pointer: OpaquePointer
        init(modelID: String, fileURL: URL, pointer: OpaquePointer) {
            self.modelID = modelID; self.fileURL = fileURL; self.pointer = pointer
        }
        deinit { WhisperCppModelFree(pointer) }
    }

    private final class CancelToken: @unchecked Sendable {
        let pointer: OpaquePointer
        init?() { guard let p = WhisperCppCancelTokenCreate() else { return nil }; pointer = p }
        func cancel() { WhisperCppCancelTokenCancel(pointer) }
        deinit { WhisperCppCancelTokenFree(pointer) }
    }
}
