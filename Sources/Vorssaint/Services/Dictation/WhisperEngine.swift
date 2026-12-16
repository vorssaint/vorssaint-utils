// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import TranscribeCpp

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
    static let minimumBisectSamples = 4_000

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

    /// Maps a user language to the exact spelling the loaded model advertises (e.g. `de` → `de-DE`
    /// for Nemotron Streaming, or `nb-NO` → `no` for Whisper). Nil for Automatic or unsupported.
    static func nativeLanguage(for language: DictationLanguage, advertised: [String]) -> String? {
        guard let raw = language.identifier, !raw.isEmpty else { return nil }
        guard !advertised.isEmpty else { return language.languageCode }
        func tag(_ value: String) -> String { value.lowercased().replacingOccurrences(of: "_", with: "-") }
        let wanted = tag(raw)
        if let exact = advertised.first(where: { $0 == raw }) { return exact }
        if let sameTag = advertised.first(where: { tag($0) == wanted }) { return sameTag }
        let identity = WhisperModelCatalog.languageIdentity(raw)
        if let sameBase = advertised.first(where: { tag($0).split(separator: "-").first.map(String.init) == wanted }) {
            return sameBase
        }
        if let sameIdentity = advertised.first(where: { WhisperModelCatalog.languageIdentity($0) == identity }) {
            return sameIdentity
        }
        return nil
    }

    /// The language code to pass to `transcribe_run`, or nil to let the model auto-detect (or use its
    /// sole language). With several selected languages, families with language detection get nil so
    /// they detect what was spoken; other families use the primary (first supported) language.
    static func languageRequest(for languages: [DictationLanguage],
                                supportsLanguageDetection: Bool,
                                advertised: [String]) -> String? {
        guard !languages.isEmpty else { return nil }
        if languages.count == 1 { return nativeLanguage(for: languages[0], advertised: advertised) }
        if supportsLanguageDetection { return nil }
        for language in languages {
            if let match = nativeLanguage(for: language, advertised: advertised) { return match }
        }
        return nil
    }

    /// Resolves the language the model heard (or was asked for) back to the user's selected list, or
    /// Automatic when none match.
    static func resolvedLanguage(detected: String?, requested: String?, in languages: [DictationLanguage]) -> DictationLanguage {
        let code = (detected?.isEmpty == false ? detected : nil) ?? (requested?.isEmpty == false ? requested : nil)
        guard let code else { return .automatic }
        let id = WhisperModelCatalog.languageIdentity(code)
        if let match = languages.first(where: { WhisperModelCatalog.languageIdentity($0) == id }) { return match }
        return languages.isEmpty ? DictationLanguage(identifier: code) : .automatic
    }

    static func threadCount(performanceCores: Int?, activeProcessors: Int) -> Int32 {
        let cores = (performanceCores ?? 0) > 0 ? performanceCores! : activeProcessors / 2
        return Int32(min(max(cores, 1), 8))
    }

    static func performanceCoreCount() -> Int? {
        var value: Int32 = 0, size = MemoryLayout<Int32>.size
        return sysctlbyname("hw.perflevel0.physicalcpu", &value, &size, nil, 0) == 0 && value > 0 ? Int(value) : nil
    }

    /// Some encoders need several frames. Pad only the decoder input, after checking for silence.
    static func decoderSamples(for audio: DictationAudio) -> [Float] {
        var samples = resampled(audio.samples, from: audio.sampleRate)
        let halfSecond = Int(DictationAudio.targetSampleRate / 2)
        if !samples.isEmpty, samples.count < halfSecond {
            samples.append(contentsOf: repeatElement(0, count: halfSecond - samples.count))
        }
        return samples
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

    /// Splits unlimited-length 16 kHz audio into bounded chunks when the model doesn't handle long-form
    /// audio itself, respecting `maxAudioMilliseconds` with the same half-window headroom T3 Code uses.
    /// Cuts at the quietest pause window near the target chunk length so words aren't sliced in half.
    static func chunkBounds(sampleCount: Int, supportsLongForm: Bool, maxAudioMilliseconds: Int64,
                            samples: [Float]? = nil) -> [Range<Int>] {
        guard sampleCount > 0 else { return [] }
        guard !supportsLongForm else { return [0..<sampleCount] }
        let rate = Int(DictationAudio.targetSampleRate)
        let capFromModel = maxAudioMilliseconds > 0
            ? max(1, Int((maxAudioMilliseconds * Int64(rate)) / 2_000))
            : 40 * rate
        let maximum = min(40 * rate, capFromModel)
        guard sampleCount > maximum else { return [0..<sampleCount] }
        let minimum = min(5 * rate, max(1, maximum / 4))
        let target = min(30 * rate, max(minimum, Int(Double(maximum) * 0.75)))

        var bounds: [Range<Int>] = []
        var start = 0
        while sampleCount - start > maximum {
            let remaining = sampleCount - start
            let hard = start + (remaining < maximum + minimum ? remaining / 2 : maximum)
            let cut: Int
            if let samples, samples.count >= sampleCount, maximum > minimum {
                cut = quietestCut(in: samples, start: start, sampleCount: sampleCount,
                                  minimum: minimum, target: target, maximum: maximum) ?? hard
            } else {
                cut = hard
            }
            let clamped = max(start + 1, min(cut, sampleCount))
            bounds.append(start..<clamped)
            start = clamped
        }
        if start < sampleCount { bounds.append(start..<sampleCount) }
        return bounds
    }

    private static func quietestCut(in samples: [Float], start: Int, sampleCount: Int,
                                    minimum: Int, target: Int, maximum: Int) -> Int? {
        let rate = Int(DictationAudio.targetSampleRate)
        let window = max(1, rate / 5) // 200 ms window
        let stride = max(1, rate / 10) // 100 ms step
        let lo = start + minimum
        let hi = min(start + maximum, sampleCount - window)
        guard hi >= lo else { return nil }

        // Prefer a cut that leaves at least `minimum` samples for the tail when possible.
        let idealHi = min(hi, sampleCount - minimum)
        var bestPos: Int?
        var bestScore = Double.infinity
        var fallbackPos: Int?
        var fallbackScore = Double.infinity

        var pos = lo
        while pos <= hi {
            let rms = samples[pos..<(pos + window)].withUnsafeBufferPointer { DictationAudio.rootMeanSquare($0) }
            let offTarget = Double(pos - (start + target)) / Double(rate)
            // Lower is better: quiet window + gentle pull toward the target duration.
            let score = Double(rms) + abs(offTarget) * (offTarget > 0 ? 0.004 : 0.002)
            if score < fallbackScore { fallbackScore = score; fallbackPos = pos + window / 2 }
            if pos <= idealHi, score < bestScore { bestScore = score; bestPos = pos + window / 2 }
            pos += stride
        }
        return bestPos ?? fallbackPos
    }

    /// Joins chunk transcripts with spaces except between unspaced scripts (CJK, Thai).
    static func joinTranscripts(_ parts: [String]) -> String {
        var result = ""
        for raw in parts {
            let part = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !part.isEmpty else { continue }
            if result.isEmpty {
                result = part
            } else if result.last?.isUnspacedOrFullWidth == true && part.first?.isUnspacedOrFullWidth == true {
                result += part
            } else {
                result += " " + part
            }
        }
        return result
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
        var usesGPU = true
        /// How long the model stays loaded after its last use; nil follows the Keep loaded setting.
        var idleUnloadDelay: TimeInterval? = nil
        static let standard = Configuration()
    }

    let kind: DictationEngineKind = .whisper
    static var libraryVersion: String { String(cString: TranscribeCppVersion()) }
    static var hasGPUBackend: Bool {
        _ = Self.logsSilenced
        return TranscribeCppHasGPUBackend()
    }

    private let configuration: Configuration
    private let modelLookup: @Sendable () -> WhisperModelLookup
    private let vocabulary: @Sendable () -> [DictationVocabularyEntry]
    private let threadCount: Int32
    private let queue = DispatchQueue(label: "com.vorssaint.dictation.whisper", qos: .userInitiated)
    private let lock = NSLock()
    private var loaded: LoadedModel?
    private var idleUnload: DispatchWorkItem?
    private var activeToken: CancelToken?

    private static let logsSilenced: Void = TranscribeCppSilenceLogs()

    init(configuration: Configuration = .standard,
         vocabulary: @escaping @Sendable () -> [DictationVocabularyEntry] = { DictationPreferences.load().vocabulary },
         modelLookup: @escaping @Sendable () -> WhisperModelLookup) {
        _ = Self.logsSilenced
        self.configuration = configuration
        self.modelLookup = modelLookup
        self.vocabulary = vocabulary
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
        try await perform { _ = try self.loadModel(for: lookup); self.scheduleIdleUnload(afterUse: false) }
    }

    func transcribe(_ audio: DictationAudio, language: DictationLanguage) async throws -> String {
        try await transcribe(audio, languages: language.isAutomatic ? [] : [language]).text
    }

    /// Passes the selected language (in the model's own spelling) when one is chosen. With several
    /// languages, models that support language ID auto-detect what was spoken; others use the primary
    /// language. Long recordings are chunked cleanly for models that don't handle long-form audio.
    func transcribe(_ audio: DictationAudio, languages: [DictationLanguage]) async throws -> (text: String, language: DictationLanguage) {
        if Task.isCancelled { throw DictationError.cancelled }
        guard audio.hasAudio, audio.rootMeanSquare >= WhisperEngineSupport.silenceRootMeanSquare else { throw DictationError.nothingRecognized }
        guard let token = CancelToken() else { throw DictationError.underlying("transcribe.cpp: out of memory") }
        let lookup = modelLookup()
        let vocabEntries = vocabulary()

        lock.withLock { activeToken = token }
        defer { lock.withLock { if activeToken === token { activeToken = nil } } }

        let (raw, detected, requested) = try await withTaskCancellationHandler {
            try await perform { () -> (String, String?, String?) in
                let model = try self.loadModel(for: lookup)
                self.idleUnload?.cancel()
                defer { self.scheduleIdleUnload(afterUse: true) }
                let samples = WhisperEngineSupport.decoderSamples(for: audio)
                guard !samples.isEmpty else { throw DictationError.nothingRecognized }

                let requested = WhisperEngineSupport.languageRequest(
                    for: languages,
                    supportsLanguageDetection: model.info.supportsLanguageDetection,
                    advertised: model.languages)
                let vocabTerms = model.info.supportsVocabulary ? DictationVocabulary.hintTerms(vocabEntries) : []
                let chunks = WhisperEngineSupport.chunkBounds(
                    sampleCount: samples.count,
                    supportsLongForm: model.info.supportsLongForm,
                    maxAudioMilliseconds: model.info.maxAudioMilliseconds,
                    samples: samples)

                var texts: [String] = []
                var detected: String?
                for range in chunks {
                    let (chunkText, chunkLang) = try self.transcribeSlice(
                        model, samples: samples, range: range, language: requested, vocabulary: vocabTerms, token: token)
                    if !chunkText.isEmpty { texts.append(chunkText) }
                    if detected == nil, let chunkLang, !chunkLang.isEmpty { detected = chunkLang }
                }
                return (WhisperEngineSupport.joinTranscripts(texts), detected, requested)
            }
        } onCancel: { token.cancel() }

        let text = WhisperEngineSupport.cleanedTranscript(raw)
        guard !text.isEmpty else { throw DictationError.nothingRecognized }
        return (text, WhisperEngineSupport.resolvedLanguage(detected: detected, requested: requested, in: languages))
    }

    func unload() {
        lock.withLock { activeToken }?.cancel()
        queue.async { self.idleUnload?.cancel(); self.idleUnload = nil; self.loaded = nil }
    }

    /// Streams the microphone into the selected model's own live session, for models that stream
    /// (`WhisperModelDescriptor.supportsStreaming`). Preview only: the inserted text still comes from
    /// `transcribe`. A model that can't stream, or a stream that fails, just shows nothing.
    func startLiveTranscription(language: DictationLanguage, onText: @escaping @Sendable (String) -> Void) -> DictationLiveTranscription? {
        #if arch(arm64)
        let lookup = modelLookup()
        guard case .installed = lookup, let token = CancelToken() else { return nil }
        let live = LiveStream(token: token, onText: onText)
        let drain: @Sendable () -> Void = { [weak self, live] in
            guard let self else { return }
            self.queue.async { self.feed(live, lookup: lookup, language: language) }
        }
        return DictationLiveTranscription(
            append: { chunk in if live.enqueue(chunk) { drain() } },
            stop: { [weak self, live] in
                live.stop()
                // After any feed already queued, and before a transcription queued later.
                self?.queue.async { live.close() }
            })
        #else
        return nil
        #endif
    }

    /// Runs on `queue`, like every other use of the loaded model.
    private func feed(_ live: LiveStream, lookup: WhisperModelLookup, language: DictationLanguage) {
        guard let samples = live.takePending() else { return }
        if live.stream == nil {
            guard let model = try? loadModel(for: lookup), model.info.supportsStreaming else { return live.fail() }
            scheduleIdleUnload(afterUse: false)
            let code = WhisperEngineSupport.nativeLanguage(for: language, advertised: model.languages)
            guard let stream = Self.withCString(code, { TranscribeCppStreamBegin(model.pointer, $0, live.token.pointer) })
            else { return live.fail() }
            live.open(stream, model: model)
        }
        guard let stream = live.stream else { return }
        var textPtr: UnsafeMutablePointer<CChar>?
        defer { TranscribeCppFreeText(textPtr) }
        let status = samples.withUnsafeBufferPointer { TranscribeCppStreamFeed(stream, $0.baseAddress, $0.count, &textPtr) }
        guard status == TranscribeCppStatusOK else { return live.fail() }
        if let textPtr { live.publish(WhisperEngineSupport.cleanedTranscript(String(cString: textPtr))) }
    }

    /// One live preview. The microphone thread queues audio; `queue` feeds it in batches, so a slow
    /// model takes bigger bites instead of falling behind one buffer at a time.
    private final class LiveStream: @unchecked Sendable {
        /// Past this backlog the preview gives up rather than buffer an unlimited recording.
        static let maximumBacklog = 30 * Int(DictationAudio.targetSampleRate)
        let token: CancelToken
        private let onText: @Sendable (String) -> Void
        private let lock = NSLock()
        private var pending: [Float] = []
        private var scheduled = false, finished = false
        private var lastText = ""
        // Touched only on the engine's queue.
        private(set) var stream: OpaquePointer?
        private var model: LoadedModel?

        init(token: CancelToken, onText: @escaping @Sendable (String) -> Void) { self.token = token; self.onText = onText }

        /// Queues a chunk; true when the caller should schedule a feed.
        func enqueue(_ chunk: [Float]) -> Bool {
            lock.withLock {
                guard !finished, !chunk.isEmpty else { return false }
                pending.append(contentsOf: chunk.lazy.map { $0.isFinite ? $0 : 0 })
                if pending.count > Self.maximumBacklog { finished = true; pending = []; token.cancel(); return false }
                guard !scheduled else { return false }
                scheduled = true
                return true
            }
        }

        func takePending() -> [Float]? {
            lock.withLock {
                scheduled = false
                guard !finished, !pending.isEmpty else { return nil }
                defer { pending = [] }
                return pending
            }
        }

        func publish(_ text: String) {
            let changed = lock.withLock { () -> Bool in
                guard !finished, text != lastText else { return false }
                lastText = text
                return true
            }
            if changed, !text.isEmpty { onText(text) }
        }

        func open(_ stream: OpaquePointer, model: LoadedModel) { self.stream = stream; self.model = model }
        func stop() { lock.withLock { finished = true; pending = [] }; token.cancel() }
        func fail() { stop(); close() }

        func close() {
            if let stream { TranscribeCppStreamFree(stream) }
            stream = nil; model = nil
        }

        deinit { if let stream { TranscribeCppStreamFree(stream) } }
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
                  let ptr = fileURL.withUnsafeFileSystemRepresentation({ $0.flatMap {
                      TranscribeCppModelLoad($0, configuration.usesGPU, threadCount)
                  } })
            else { throw DictationError.modelMissing }
            let model = LoadedModel(modelID: modelID, fileURL: fileURL, pointer: ptr)
            loaded = model
            return model
        }
    }

    private func transcribeSlice(_ model: LoadedModel, samples: [Float], range: Range<Int>,
                                 language: String?, vocabulary: [String],
                                 token: CancelToken) throws -> (text: String, detectedLanguage: String?) {
        let outcome = try runOnce(model, samples: samples, range: range, language: language, vocabulary: vocabulary, token: token)
        switch outcome.status {
        case TranscribeCppStatusOK:
            return (outcome.text, outcome.detectedLanguage)
        case TranscribeCppStatusInputTooLong, TranscribeCppStatusOutputTruncated:
            if range.count > WhisperEngineSupport.minimumBisectSamples {
                let mid = range.lowerBound + range.count / 2
                let left = try transcribeSlice(model, samples: samples, range: range.lowerBound..<mid,
                                               language: language, vocabulary: vocabulary, token: token)
                let right = try transcribeSlice(model, samples: samples, range: mid..<range.upperBound,
                                                language: language, vocabulary: vocabulary, token: token)
                return (WhisperEngineSupport.joinTranscripts([left.text, right.text]),
                        left.detectedLanguage ?? right.detectedLanguage)
            }
            if outcome.status == TranscribeCppStatusOutputTruncated {
                return (outcome.text, outcome.detectedLanguage)
            }
            throw DictationError.underlying("transcribe.cpp: input too long")
        case TranscribeCppStatusUnsupportedLanguage where language != nil:
            return try transcribeSlice(model, samples: samples, range: range, language: nil, vocabulary: vocabulary, token: token)
        case TranscribeCppStatusCancelled:
            throw DictationError.cancelled
        case TranscribeCppStatusOutOfMemory:
            throw DictationError.underlying("transcribe.cpp: out of memory")
        default:
            throw DictationError.underlying("transcribe.cpp: transcription failed (\(outcome.status.rawValue))")
        }
    }

    private func runOnce(_ model: LoadedModel, samples: [Float], range: Range<Int>,
                         language: String?, vocabulary: [String],
                         token: CancelToken) throws -> (status: TranscribeCppStatus, text: String, detectedLanguage: String?) {
        var textPtr: UnsafeMutablePointer<CChar>?
        var langPtr: UnsafeMutablePointer<CChar>?
        defer { TranscribeCppFreeText(textPtr); TranscribeCppFreeText(langPtr) }

        let cStrings = vocabulary.map { strdup($0) }
        defer { cStrings.forEach { free($0) } }
        let vocabPtrs: [UnsafePointer<CChar>?] = cStrings.compactMap { $0.map { UnsafePointer($0) } }

        let status: TranscribeCppStatus = Self.withCString(language) { lang in
            samples.withUnsafeBufferPointer { buf in
                let sliceBase = buf.baseAddress?.advanced(by: range.lowerBound)
                if vocabPtrs.isEmpty {
                    let opts = TranscribeCppOptions(language: lang, vocabulary: nil, vocabularyCount: 0, cancelToken: token.pointer)
                    return TranscribeCppTranscribe(model.pointer, sliceBase, range.count, opts, &textPtr, &langPtr)
                }
                return vocabPtrs.withUnsafeBufferPointer { vocabBuf in
                    let opts = TranscribeCppOptions(
                        language: lang,
                        vocabulary: vocabBuf.baseAddress,
                        vocabularyCount: Int32(vocabBuf.count),
                        cancelToken: token.pointer)
                    return TranscribeCppTranscribe(model.pointer, sliceBase, range.count, opts, &textPtr, &langPtr)
                }
            }
        }
        return (status, textPtr.map { String(cString: $0) } ?? "", langPtr.map { String(cString: $0) })
    }

    private static func withCString<R>(_ text: String?, _ body: (UnsafePointer<CChar>?) -> R) -> R {
        text.map { $0.withCString(body) } ?? body(nil)
    }

    /// `afterUse` is false while the model waits for the dictation it was loaded for.
    private func scheduleIdleUnload(afterUse: Bool) {
        idleUnload?.cancel(); idleUnload = nil
        let delay = DictationKeepLoaded.delay(
            configuration.idleUnloadDelay ?? DictationPreferences.load().speechKeepLoaded.seconds, afterUse: afterUse)
        let item = DispatchWorkItem { [weak self] in self?.loaded = nil; self?.idleUnload = nil }
        idleUnload = item
        queue.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private final class LoadedModel {
        let modelID: String, fileURL: URL, pointer: OpaquePointer
        let info: TranscribeCppModelInfo
        let languages: [String]
        init(modelID: String, fileURL: URL, pointer: OpaquePointer) {
            self.modelID = modelID; self.fileURL = fileURL; self.pointer = pointer
            let info = TranscribeCppModelGetInfo(pointer)
            self.info = info
            var langs: [String] = []
            langs.reserveCapacity(Int(info.languageCount))
            for i in 0..<info.languageCount {
                if let cStr = TranscribeCppModelLanguage(pointer, i) { langs.append(String(cString: cStr)) }
            }
            self.languages = langs
        }
        deinit { TranscribeCppModelFree(pointer) }
    }

    private final class CancelToken: @unchecked Sendable {
        let pointer: OpaquePointer
        init?() { guard let p = TranscribeCppCancelTokenCreate() else { return nil }; pointer = p }
        func cancel() { TranscribeCppCancelTokenCancel(pointer) }
        deinit { TranscribeCppCancelTokenFree(pointer) }
    }
}
