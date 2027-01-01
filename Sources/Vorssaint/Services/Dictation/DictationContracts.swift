// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Accelerate
import Foundation

// MARK: - Preferences vocabulary

enum DictationEngineKind: String, CaseIterable, Codable, Sendable {
    case apple, whisper, cloud
    static let defaultValue: Self = .apple
    static func sanitized(_ raw: String?) -> Self { Self(rawValue: raw ?? "") ?? defaultValue }
}

enum DictationActivationMode: String, CaseIterable, Codable, Sendable {
    case holdOnly, tapOnly
    // Old "holdOrTap" preferences also fall back to push-to-talk, so a tap cannot leave the mic open.
    static let defaultValue: Self = .holdOnly
    static func sanitized(_ raw: String?) -> Self { Self(rawValue: raw ?? "") ?? defaultValue }
}

enum DictationRecordingMode: Equatable, Sendable {
    case hold, toggle
}

struct DictationLanguage: Codable, Hashable, Sendable {
    let identifier: String?
    static let automatic = DictationLanguage(identifier: nil)
    static let automaticStorageValue = "auto"

    init(identifier: String?) {
        let trimmed = identifier?.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "_", with: "-") ?? ""
        self.identifier = (trimmed.isEmpty || trimmed.caseInsensitiveCompare(Self.automaticStorageValue) == .orderedSame)
            ? nil : trimmed
    }

    init(storageValue: String?) { self.init(identifier: storageValue) }

    var isAutomatic: Bool { identifier == nil }
    var storageValue: String { identifier ?? Self.automaticStorageValue }
    var languageCode: String? { identifier?.split(separator: "-").first.map { $0.lowercased() } }
    func resolvedLocale(current: Locale = .current) -> Locale { identifier.map(Locale.init(identifier:)) ?? current }
}

/// The languages the user speaks, stored comma-separated in `DefaultsKey.dictationLanguage`.
/// None means Automatic; a single value saved before the list reads as a one-element list.
extension Array where Element == DictationLanguage {
    init(storageValue: String?) {
        var seen = Set<DictationLanguage>()
        self = (storageValue ?? "").split(separator: ",").map { DictationLanguage(identifier: String($0)) }
            .filter { !$0.isAutomatic && seen.insert($0).inserted }
    }

    var storageValue: String { isEmpty ? DictationLanguage.automaticStorageValue : map(\.storageValue).joined(separator: ",") }
    var isEnglishOnly: Bool { !isEmpty && allSatisfy { $0.languageCode == "en" } }
}

/// Where the recording pill appears on screen (`hidden` shows nothing).
enum DictationHUDPosition: String, CaseIterable, Codable, Sendable {
    case bottom, top, center, left, right, hidden
    static let defaultValue: Self = .bottom
    static func sanitized(_ raw: String?) -> Self { Self(rawValue: raw ?? "") ?? defaultValue }
}

/// Start/stop sound set, built from the alert sounds every Mac ships (`none` = silent).
enum DictationSoundTheme: String, CaseIterable, Codable, Sendable {
    case classic, soft, glass, bubble, none
    static let defaultValue: Self = .classic
    /// Cues sit under the system alert volume so they never startle.
    static let volume: Float = 0.6
    static func sanitized(_ raw: String?) -> Self { Self(rawValue: raw ?? "") ?? defaultValue }

    /// The `NSSound` name this theme plays for a cue, or nil when silent.
    func soundName(for cue: DictationSoundCue) -> String? {
        let names: (start: String, stop: String, failure: String)
        switch self {
        case .classic: names = ("Tink", "Pop", "Funk")
        case .soft: names = ("Purr", "Blow", "Basso")
        case .glass: names = ("Glass", "Ping", "Sosumi")
        case .bubble: names = ("Bottle", "Submarine", "Frog")
        case .none: return nil
        }
        switch cue {
        case .start: return names.start
        case .stop: return names.stop
        case .failure: return names.failure
        }
    }
}

/// One custom dictionary term, plus what the engine may mishear it as.
struct DictationVocabularyEntry: Codable, Hashable, Sendable {
    var term: String
    var soundsLike: [String] = []
}

// MARK: - Audio

struct DictationAudio: Sendable, Equatable {
    static let targetSampleRate: Double = 16_000

    var samples: [Float]
    var sampleRate: Double

    init(samples: [Float], sampleRate: Double = DictationAudio.targetSampleRate) {
        self.samples = samples
        self.sampleRate = sampleRate
    }

    var duration: TimeInterval { sampleRate > 0 ? Double(samples.count) / sampleRate : 0 }
    var hasAudio: Bool { !samples.isEmpty && sampleRate.isFinite && sampleRate > 0 }
    var rootMeanSquare: Float { Self.rootMeanSquare(samples) }

    static func rootMeanSquare(_ buffer: UnsafeBufferPointer<Float>) -> Float {
        guard let base = buffer.baseAddress, !buffer.isEmpty else { return 0 }
        var rms: Float = 0
        vDSP_rmsqv(base, 1, &rms, vDSP_Length(buffer.count))
        if rms.isFinite { return rms }
        var sum: Float = 0
        for sample in buffer where sample.isFinite { sum += sample * sample }
        return (sum / Float(buffer.count)).squareRoot()
    }

    static func rootMeanSquare(_ samples: [Float]) -> Float {
        samples.withUnsafeBufferPointer(rootMeanSquare)
    }
}

// MARK: - Engines and correction

enum DictationUnsupportedReason: Equatable, Sendable {
    case operatingSystemTooOld(minimumMajorVersion: Int)
    case onDeviceRecognitionUnavailable
    case languageNotSupported(String)
    case noModelSelected
    case modelMissing
    case architectureNotSupported
    case insufficientMemory
    case assetsUnavailable
    case cloudNotConfigured
}

enum DictationEngineAvailability: Equatable, Sendable {
    case available
    case needsInstall(estimatedBytes: Int64?)
    case installing(progress: Double)
    case unsupported(DictationUnsupportedReason)

    var isAvailable: Bool { self == .available }
}

protocol DictationEngine: AnyObject {
    var kind: DictationEngineKind { get }
    func availability() async -> DictationEngineAvailability
    func prepare() async throws
    func transcribe(_ audio: DictationAudio, language: DictationLanguage) async throws -> String
    func unload()
    func knownAvailability() -> DictationEngineAvailability?
    /// Preview-only text while recording; nil when this engine can't stream.
    /// `onText` gets the whole partial transcript so far, on any thread.
    func startLiveTranscription(language: DictationLanguage, onText: @escaping @Sendable (String) -> Void) -> DictationLiveTranscription?
    /// Transcribes in the first of `languages` (Automatic when empty) and returns the language used.
    /// A local model detects which of several languages was spoken instead.
    func transcribe(_ audio: DictationAudio, languages: [DictationLanguage]) async throws -> (text: String, language: DictationLanguage)
}

extension DictationEngine {
    func knownAvailability() -> DictationEngineAvailability? { nil }
    func transcribe(_ audio: DictationAudio, languages: [DictationLanguage]) async throws -> (text: String, language: DictationLanguage) {
        let language = languages.first ?? .automatic
        return (try await transcribe(audio, language: language), language)
    }
    func startLiveTranscription(language: DictationLanguage, onText: @escaping @Sendable (String) -> Void) -> DictationLiveTranscription? { nil }
}

/// A running live transcription. `append` takes 16 kHz mono chunks from any
/// thread; `stop` tears it down. Both are safe to call after `stop`.
struct DictationLiveTranscription: Sendable {
    let append: @Sendable ([Float]) -> Void
    let stop: @Sendable () -> Void
}


enum DictationCorrectorAvailability: Equatable, Sendable {
    case available, appleIntelligenceDisabled, deviceNotEligible, modelNotReady, unsupportedOS, unknown
    /// Local model: none chosen, or the chosen one isn't downloaded.
    case noLocalModel
    /// Local model: the app's llama.cpp helper is missing.
    case localRunnerMissing
    /// Cloud AI: no API key or valid custom endpoint configured for the selected provider.
    case cloudNotConfigured
    var isAvailable: Bool { self == .available }
}

/// How long a local model stays loaded after its last use, so the next dictation starts right away.
/// `never` unloads it as soon as the dictation is done.
enum DictationKeepLoaded: String, CaseIterable, Codable, Sendable {
    case never = "0", minutes3 = "3", minutes5 = "5", minutes10 = "10", minutes15 = "15"
    /// With `never`, a model loaded ahead of a dictation that hasn't used it yet waits at most this
    /// long, so a recording still finds it ready.
    static let unusedWarmupLimit: TimeInterval = 15 * 60
    static let speechDefault: Self = .minutes10
    static let correctorDefault: Self = .minutes5
    static func sanitized(_ raw: String?, default fallback: Self) -> Self { Self(rawValue: raw ?? "") ?? fallback }
    var seconds: TimeInterval { (Double(rawValue) ?? 5) * 60 }
    /// How long to wait before unloading: right away after a use with `never`, otherwise `seconds`.
    static func delay(_ seconds: TimeInterval, afterUse: Bool) -> TimeInterval {
        seconds > 0 || afterUse ? seconds : unusedWarmupLimit
    }
}

/// Which language model corrects and tidies the transcript.
enum DictationCorrectorKind: String, CaseIterable, Codable, Sendable {
    case appleIntelligence, local, cloud
    static let defaultValue: Self = .appleIntelligence
    static func sanitized(_ raw: String?) -> Self { Self(rawValue: raw ?? "") ?? defaultValue }
}

protocol DictationTextCorrector: AnyObject {
    func availability() -> DictationCorrectorAvailability
    func correct(_ text: String, language: DictationLanguage, appName: String?) async throws -> String
    func prewarm(language: DictationLanguage, appName: String?)
}

extension DictationTextCorrector {
    func prewarm(language: DictationLanguage, appName: String?) {}
}

// MARK: - Errors and phases

enum DictationError: Error, Equatable, Sendable {
    case microphonePermissionDenied, speechPermissionDenied, accessibilityPermissionDenied
    case noInputDevice, noModelSelected, modelMissing, speechModelNotInstalled, engineUnavailable
    case nothingRecognized, secureInputActive, insertionFailed, cancelled
    case cloudNotConfigured, cloudAuthenticationFailed, cloudRateLimited, cloudRequestFailed
    case underlying(String)
}

enum DictationPhase: Equatable, Sendable {
    case idle
    case recording(DictationRecordingMode)
    case transcribing, correcting, inserting
    case failed(DictationError)

    var isBusy: Bool {
        switch self {
        case .idle, .failed: return false
        case .recording, .transcribing, .correcting, .inserting: return true
        }
    }
}

// MARK: - Whisper catalog types

/// A local speech model transcribe.cpp runs: one GGUF file from the speech catalog.
/// The company or lab that made a downloadable model, so the speech and language model lists
/// can be filtered by it. Fine-tunes by individuals and small groups count as community.
enum DictationModelVendor: String, CaseIterable, Hashable, Sendable {
    case alibaba, cohere, deepSeek, google, huggingFace, ibm, mediaTek, meta, microsoft, mistral
    case moonshine, nvidia, openAI, openMOSS, sber, community

    /// The brand as the company writes it; nil for community, which is translated.
    var brandName: String? {
        switch self {
        case .alibaba: "Qwen (Alibaba)"
        case .cohere: "Cohere"
        case .deepSeek: "DeepSeek"
        case .google: "Google"
        case .huggingFace: "Hugging Face"
        case .ibm: "IBM"
        case .mediaTek: "MediaTek"
        case .meta: "Meta"
        case .microsoft: "Microsoft"
        case .mistral: "Mistral AI"
        case .moonshine: "Moonshine AI"
        case .nvidia: "NVIDIA"
        case .openAI: "OpenAI"
        case .openMOSS: "OpenMOSS"
        case .sber: "Sber"
        case .community: nil
        }
    }
}

struct WhisperModelDescriptor: Identifiable, Hashable, Codable, Sendable {
    let id: String
    let displayName: String
    let summary: String
    let family: String
    let fileName: String
    let downloadURL: URL
    let sizeBytes: Int64
    let sha256: String
    let requiredMemoryBytes: Int64
    /// The languages it understands, by `WhisperModelCatalog.languageIdentity`.
    let languages: [String]
    let supportsLanguageDetection: Bool
    let supportsStreaming: Bool
    let isCurated: Bool

    var isMultilingual: Bool { languages.count > 1 }
}

enum WhisperModelCompatibilityReason: Equatable, Sendable {
    case insufficientMemory(requiredBytes: Int64, physicalBytes: Int64)
    case limitedMemory(requiredBytes: Int64, physicalBytes: Int64)
    case insufficientDiskSpace(requiredBytes: Int64, availableBytes: Int64)
    case unsupportedArchitecture
    case operatingSystemTooOld(minimumMajorVersion: Int)
    case limitedProcessor
}

enum WhisperModelCompatibility: Equatable, Sendable {
    case recommended, compatible
    case slow(WhisperModelCompatibilityReason)
    case incompatible(WhisperModelCompatibilityReason)

    var canRun: Bool {
        if case .incompatible = self { return false }
        return true
    }
}

// MARK: - Preferences snapshot

struct DictationPreferences: Equatable, Sendable {
    var isEnabled: Bool
    var engine: DictationEngineKind
    var whisperModelID: String?
    /// The languages the user speaks; empty means Automatic.
    var languages: [DictationLanguage]
    var correctionEnabled: Bool
    var corrector: DictationCorrectorKind = .defaultValue
    /// The local language model's id, when `corrector` is `.local`.
    var correctorModelID: String? = nil
    /// The user's correction guide; empty means `DictationCorrectionPrompt.defaultGuide`.
    var correctionGuide: String = ""
    var activationMode: DictationActivationMode
    var hudPosition: DictationHUDPosition = .defaultValue
    var soundTheme: DictationSoundTheme = .defaultValue
    var liveTranscriptionEnabled: Bool = false
    var speechKeepLoaded: DictationKeepLoaded = .speechDefault
    var correctorKeepLoaded: DictationKeepLoaded = .correctorDefault
    var vocabulary: [DictationVocabularyEntry] = []
    var cloudSpeechProvider: CloudAIProvider = .defaultSpeech
    var cloudSpeechModel: String? = nil
    var cloudCorrectorProvider: CloudAIProvider = .defaultText
    var cloudCorrectorModel: String? = nil
    var cloudCustomBaseURL: String = ""

    /// The primary (first) language: Apple speech recognizes one locale at a time.
    var language: DictationLanguage { languages.first ?? .automatic }

    static func load(boolFor: (String) -> Bool, stringFor: (String) -> String?) -> DictationPreferences {
        let model = stringFor(DefaultsKey.dictationWhisperModel)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let correctorModel = stringFor(DefaultsKey.dictationCorrectorModel)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let cloudSpeechModel = stringFor(DefaultsKey.dictationCloudSpeechModel)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let cloudCorrectorModel = stringFor(DefaultsKey.dictationCloudCorrectorModel)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return DictationPreferences(
            isEnabled: boolFor(DefaultsKey.dictationEnabled),
            engine: .sanitized(stringFor(DefaultsKey.dictationEngine)),
            whisperModelID: model.isEmpty ? nil : WhisperModelCatalog.migratedModelID(model),
            languages: [DictationLanguage](storageValue: stringFor(DefaultsKey.dictationLanguage)),
            correctionEnabled: boolFor(DefaultsKey.dictationCorrectionEnabled),
            corrector: .sanitized(stringFor(DefaultsKey.dictationCorrector)),
            correctorModelID: correctorModel.isEmpty ? nil : correctorModel,
            correctionGuide: stringFor(DefaultsKey.dictationCorrectionPrompt) ?? "",
            activationMode: .sanitized(stringFor(DefaultsKey.dictationActivationMode)),
            hudPosition: .sanitized(stringFor(DefaultsKey.dictationHUDPosition)),
            soundTheme: .sanitized(stringFor(DefaultsKey.dictationSoundTheme)),
            liveTranscriptionEnabled: boolFor(DefaultsKey.dictationLiveTranscription),
            speechKeepLoaded: .sanitized(stringFor(DefaultsKey.dictationSpeechKeepLoaded), default: .speechDefault),
            correctorKeepLoaded: .sanitized(stringFor(DefaultsKey.dictationCorrectorKeepLoaded), default: .correctorDefault),
            vocabulary: DictationVocabulary.decode(stringFor(DefaultsKey.dictationVocabulary)),
            cloudSpeechProvider: .sanitizedSpeech(stringFor(DefaultsKey.dictationCloudSpeechProvider)),
            cloudSpeechModel: cloudSpeechModel.isEmpty ? nil : cloudSpeechModel,
            cloudCorrectorProvider: .sanitized(stringFor(DefaultsKey.dictationCloudCorrectorProvider), default: .defaultText),
            cloudCorrectorModel: cloudCorrectorModel.isEmpty ? nil : cloudCorrectorModel,
            cloudCustomBaseURL: stringFor(DefaultsKey.dictationCloudCustomBaseURL)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
    }

    static func load(from defaults: UserDefaults = .standard) -> DictationPreferences {
        load(boolFor: defaults.bool(forKey:), stringFor: defaults.string(forKey:))
    }
}

// MARK: - Shared utilities

extension Character {
    var isUnspacedScript: Bool {
        unicodeScalars.contains {
            switch $0.value {
            case 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x0E00...0x0E7F: return true
            default: return false
            }
        }
    }

    var isUnspacedOrFullWidth: Bool {
        isUnspacedScript || unicodeScalars.contains { (0x3000...0x303F).contains($0.value) || (0xFF00...0xFFEF).contains($0.value) }
    }
}

/// Thread-safe one-shot bridge between callbacks/races and a `CheckedContinuation`.
final class DictationOneShot<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Error>?
    private var outcome: Result<T, Error>?
    private var cleanup: (() -> Void)?

    func install(_ continuation: CheckedContinuation<T, Error>) {
        let early = lock.withLock { () -> Result<T, Error>? in
            if let outcome { return outcome }
            self.continuation = continuation
            return nil
        }
        if let early { continuation.resume(with: early) }
    }

    func onFinish(_ cleanup: @escaping () -> Void) {
        let done = lock.withLock { () -> Bool in
            self.cleanup = cleanup
            return outcome != nil
        }
        if done { cleanup() }
    }

    func finish(_ result: Result<T, Error>) {
        let (continuation, cleanup) = lock.withLock { () -> (CheckedContinuation<T, Error>?, (() -> Void)?) in
            guard outcome == nil else { return (nil, nil) }
            outcome = result
            defer { self.continuation = nil; self.cleanup = nil }
            return (self.continuation, self.cleanup)
        }
        cleanup?()
        continuation?.resume(with: result)
    }
}

enum DictationDeadline {
    static func run<T>(seconds: TimeInterval,
                       operation: @escaping @Sendable () async throws -> T) async throws -> T? {
        let gate = DictationOneShot<T?>()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                gate.install(continuation)
                let work = Task {
                    do { gate.finish(.success(try await operation())) } catch { gate.finish(.failure(error)) }
                }
                let timer = Task {
                    try? await Task.sleep(nanoseconds: UInt64(max(seconds, 0) * 1_000_000_000))
                    gate.finish(.success(nil))
                }
                gate.onFinish { work.cancel(); timer.cancel() }
            }
        } onCancel: {
            gate.finish(.failure(CancellationError()))
        }
    }
}
