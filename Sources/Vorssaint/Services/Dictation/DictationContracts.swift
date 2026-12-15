// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

// The shared vocabulary of Dictation. Engines, the corrector, the controller,
// the HUD and Settings all speak these types, so each part can be built and
// tested on its own. Nothing here imports a speech, model or UI framework and
// nothing here carries user-facing text: views turn the typed states into
// words through `DictationStrings`. Raw values persist in preferences and
// settings backups, so cases can be added but never renamed.

// MARK: - Preferences vocabulary

/// Which recognizer turns speech into text.
enum DictationEngineKind: String, CaseIterable, Codable, Sendable {
    /// Apple's on-device speech recognition: SpeechAnalyzer on macOS 26 and
    /// newer, on-device SFSpeechRecognizer before that.
    case apple
    /// A ggml Whisper model the user downloaded, run through whisper.cpp.
    case whisper

    static let defaultValue: DictationEngineKind = .apple

    static func sanitized(_ raw: String?) -> DictationEngineKind {
        DictationEngineKind(rawValue: raw ?? "") ?? defaultValue
    }
}

/// How the shortcut starts and ends a recording.
enum DictationActivationMode: String, CaseIterable, Codable, Sendable {
    /// A press shorter than `holdThreshold` latches a toggle recording that
    /// the next press ends; a longer press records until the key is let go.
    case holdOrTap
    /// Records only while the shortcut is held.
    case holdOnly
    /// One press starts, the next press ends.
    case tapOnly

    static let defaultValue: DictationActivationMode = .holdOrTap

    /// Where a tap ends and a hold begins in `holdOrTap`.
    static let holdThreshold: TimeInterval = 0.3

    static func sanitized(_ raw: String?) -> DictationActivationMode {
        DictationActivationMode(rawValue: raw ?? "") ?? defaultValue
    }
}

/// How the recording in progress will end, as the trigger has resolved it so
/// far.
enum DictationRecordingMode: Equatable, Sendable {
    /// `holdOrTap` with the key still down and shorter than the threshold:
    /// not yet known whether this is a tap or a hold.
    case pending
    /// Push to talk: letting go of the shortcut ends the recording.
    case hold
    /// Latched: the next press of the shortcut ends the recording.
    case toggle
}

/// The spoken language. `automatic` lets the engine choose: Whisper detects
/// it, while Apple's recognizers fall back to the Mac's current locale.
struct DictationLanguage: Codable, Hashable, Sendable {
    /// A BCP-47 identifier such as "en-US" or "it", or nil for automatic.
    let identifier: String?

    static let automatic = DictationLanguage(identifier: nil)

    /// The stored form of `automatic`.
    static let automaticStorageValue = "auto"

    /// Normalizes the identifier: surrounding space is trimmed, underscores
    /// become hyphens, and an empty value or "auto" means automatic.
    init(identifier: String?) {
        let trimmed = identifier?.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "_", with: "-") ?? ""
        if trimmed.isEmpty || trimmed.caseInsensitiveCompare(Self.automaticStorageValue) == .orderedSame {
            self.identifier = nil
        } else {
            self.identifier = trimmed
        }
    }

    /// Reads the value kept in `DefaultsKey.dictationLanguage`.
    init(storageValue: String?) {
        self.init(identifier: storageValue)
    }

    var isAutomatic: Bool { identifier == nil }

    /// The value to keep in `DefaultsKey.dictationLanguage`.
    var storageValue: String { identifier ?? Self.automaticStorageValue }

    /// The primary language subtag in lower case ("en" for "en-US"), the
    /// form Whisper takes. Nil when automatic.
    var languageCode: String? {
        guard let identifier else { return nil }
        return identifier.split(separator: "-").first.map { $0.lowercased() }
    }

    /// The locale an engine that cannot detect the language should use.
    func resolvedLocale(current: Locale = .current) -> Locale {
        identifier.map(Locale.init(identifier:)) ?? current
    }
}

// MARK: - Audio

/// One finished recording, ready for an engine: 16 kHz mono Float32 samples
/// in -1...1, the format both Whisper and Apple's recognizers accept.
struct DictationAudio: Sendable, Equatable {
    static let targetSampleRate: Double = 16_000

    /// Recordings shorter than this are treated as an accidental press and
    /// end with `DictationError.audioTooShort` instead of reaching an engine.
    static let minimumDuration: TimeInterval = 0.3

    var samples: [Float]
    var sampleRate: Double

    init(samples: [Float], sampleRate: Double = DictationAudio.targetSampleRate) {
        self.samples = samples
        self.sampleRate = sampleRate
    }

    var duration: TimeInterval {
        sampleRate > 0 ? Double(samples.count) / sampleRate : 0
    }

    var isTooShort: Bool { duration < Self.minimumDuration }

    /// Root mean square level in 0...1, for telling silence from speech.
    var rootMeanSquare: Float {
        guard !samples.isEmpty else { return 0 }
        let sum = samples.reduce(Float(0)) { $0 + $1 * $1 }
        return (sum / Float(samples.count)).squareRoot()
    }
}

// MARK: - Engines

/// Why an engine cannot run on this Mac or in this configuration.
enum DictationUnsupportedReason: Equatable, Sendable {
    /// The engine needs a newer macOS than this one.
    case operatingSystemTooOld(minimumMajorVersion: Int)
    /// The recognizer exists but cannot run without a network connection
    /// here, and Dictation never sends audio off the Mac.
    case onDeviceRecognitionUnavailable
    /// The engine has no model for this language. Carries the identifier.
    case languageNotSupported(String)
    /// Whisper is chosen but no model is selected.
    case noModelSelected
    /// The selected Whisper model is not on disk (or failed verification).
    case modelMissing
    /// The engine or model does not run on this CPU architecture.
    case architectureNotSupported
    /// The model needs more memory than this Mac has.
    case insufficientMemory
    /// The system reports that the speech assets cannot be installed here.
    case assetsUnavailable
}

enum DictationEngineAvailability: Equatable, Sendable {
    case available
    /// Ready once something is downloaded or installed. The size is shown
    /// beside the install button when known.
    case needsInstall(estimatedBytes: Int64?)
    /// An install is in progress, 0...1.
    case installing(progress: Double)
    case unsupported(DictationUnsupportedReason)

    var isAvailable: Bool { self == .available }
}

/// A speech-to-text engine. `transcribe` is called once per recording, off
/// the main thread; implementations keep their own model loaded between
/// calls until `unload`, which the controller calls when the feature is
/// switched off or the engine changes.
protocol DictationEngine: AnyObject {
    var kind: DictationEngineKind { get }
    func availability() async -> DictationEngineAvailability
    /// Loads whatever the first transcription would otherwise wait for. Safe
    /// to call repeatedly; throws `DictationError` when the engine cannot run.
    func prepare() async throws
    /// The raw transcript, trimmed. Throws `DictationError.nothingRecognized`
    /// when the audio held no speech, and `DictationError.cancelled` when the
    /// surrounding task was cancelled.
    func transcribe(_ audio: DictationAudio, language: DictationLanguage) async throws -> String
    /// Releases the model and any memory it holds.
    func unload()
    /// What `availability()` would say, answered at once from what the
    /// engine can check without waiting (a file on disk, the last answer it
    /// worked out), or nil when it cannot tell without waiting. Lets a
    /// dictation that cannot run be refused before the microphone opens.
    func knownAvailability() -> DictationEngineAvailability?
}

extension DictationEngine {
    func knownAvailability() -> DictationEngineAvailability? { nil }
}

// MARK: - Correction

/// Whether Apple's on-device language model can run the correction pass.
enum DictationCorrectorAvailability: Equatable, Sendable {
    case available
    case appleIntelligenceDisabled
    case deviceNotEligible
    case modelNotReady
    /// FoundationModels needs macOS 26 or newer.
    case unsupportedOS
    case unknown

    var isAvailable: Bool { self == .available }
}

/// The second pass that fixes spelling, punctuation and misheard words. It
/// must never answer, summarize, translate or add content; when its output
/// does not look like a corrected copy of the input, implementations return
/// the input unchanged rather than throwing.
protocol DictationTextCorrector: AnyObject {
    func availability() -> DictationCorrectorAvailability
    /// `appName` is the app the text goes to, when known, which helps pick
    /// the likely word ("commit" in a terminal).
    func correct(_ text: String, language: DictationLanguage, appName: String?) async throws -> String
    /// Gets the model ready while the user is still speaking, so the pass
    /// after the recording answers sooner. Returns at once; optional.
    func prewarm(language: DictationLanguage, appName: String?)
}

extension DictationTextCorrector {
    func prewarm(language: DictationLanguage, appName: String?) {}
}

// MARK: - Errors and phases

/// Every way a dictation can end without text. Typed only: the HUD and
/// Settings turn these into words through `DictationStrings`.
enum DictationError: Error, Equatable, Sendable {
    case microphonePermissionDenied
    case speechPermissionDenied
    case accessibilityPermissionDenied
    /// No audio input device is available.
    case noInputDevice
    case noModelSelected
    case modelMissing
    /// Apple's speech model for the language is not installed yet.
    case speechModelNotInstalled
    case engineUnavailable
    case audioTooShort
    case nothingRecognized
    /// A password field (or another secure input session) is focused, so no
    /// text is inserted anywhere.
    case secureInputActive
    /// The transcript could not be pasted into the frontmost app.
    case insertionFailed
    case cancelled
    /// A failure with no typed case, carrying a diagnostic description for
    /// logs. Not meant to be shown verbatim.
    case underlying(String)
}

/// What the dictation pipeline is doing right now, for the HUD and the menu.
enum DictationPhase: Equatable, Sendable {
    case idle
    case recording(DictationRecordingMode)
    case transcribing
    case correcting
    case inserting
    case failed(DictationError)

    /// True while a recording or its processing is under way, so a second
    /// trigger is not started on top of it.
    var isBusy: Bool {
        switch self {
        case .idle, .failed: return false
        case .recording, .transcribing, .correcting, .inserting: return true
        }
    }
}

// MARK: - Whisper model catalog

enum WhisperQuantization: String, CaseIterable, Codable, Sendable {
    /// The full-precision (f16) ggml release.
    case none
    case q5_0
    case q5_1
    case q8_0
}

/// One downloadable ggml Whisper model. The catalog itself lives in
/// `WhisperModelCatalog`; this is only its shape.
struct WhisperModelDescriptor: Identifiable, Hashable, Codable, Sendable {
    /// Stable id persisted in `DefaultsKey.dictationWhisperModel`, the ggml
    /// file stem such as "base.en" or "large-v3-turbo-q5_0".
    let id: String
    /// A proper name such as "Large v3 Turbo"; not localized.
    let displayName: String
    /// "ggml-<id>.bin".
    let fileName: String
    let downloadURL: URL
    let sizeBytes: Int64
    /// Lower-case hex SHA-256 of the file.
    let sha256: String
    /// Approximate memory needed while transcribing.
    let requiredMemoryBytes: Int64
    /// False for the ".en" English-only models.
    let isMultilingual: Bool
    let quantization: WhisperQuantization
    /// Relative speed among catalog models: 1 is the fastest.
    let speedRank: Int
    /// Relative accuracy among catalog models: 1 is the most accurate.
    let accuracyRank: Int
}

/// Why a model is slow or cannot run on this Mac.
enum WhisperModelCompatibilityReason: Equatable, Sendable {
    /// Not enough physical memory to load the model at all.
    case insufficientMemory(requiredBytes: Int64, physicalBytes: Int64)
    /// It loads, but leaves too little memory for the rest of the Mac.
    case limitedMemory(requiredBytes: Int64, physicalBytes: Int64)
    /// Not enough free disk space to download it.
    case insufficientDiskSpace(requiredBytes: Int64, availableBytes: Int64)
    case unsupportedArchitecture
    case operatingSystemTooOld(minimumMajorVersion: Int)
    /// Few CPU cores for a model of this size.
    case limitedProcessor
}

enum WhisperModelCompatibility: Equatable, Sendable {
    /// The best fit for this Mac.
    case recommended
    case compatible
    case slow(WhisperModelCompatibilityReason)
    case incompatible(WhisperModelCompatibilityReason)

    var canRun: Bool {
        if case .incompatible = self { return false }
        return true
    }
}

// MARK: - Preferences snapshot

/// Every Dictation preference read at once, sanitized. Readers are injected
/// so tests never touch real defaults. Views write the keys directly with
/// `@AppStorage(DefaultsKey.dictation…)`, using the raw and storage values
/// of the types above.
struct DictationPreferences: Equatable, Sendable {
    static let defaultMaxRecordingSeconds = 120
    static let maxRecordingSecondsRange: ClosedRange<Int> = 10...600

    var isEnabled: Bool
    var engine: DictationEngineKind
    /// Nil when no Whisper model is selected.
    var whisperModelID: String?
    var language: DictationLanguage
    var correctionEnabled: Bool
    var activationMode: DictationActivationMode
    var playsSounds: Bool
    var maxRecordingDuration: TimeInterval

    /// The recording limit a stored value stands for: the default when unset
    /// or invalid, otherwise clamped to `maxRecordingSecondsRange`.
    static func sanitizedMaxRecordingSeconds(_ seconds: Int) -> Int {
        seconds <= 0
            ? defaultMaxRecordingSeconds
            : min(max(seconds, maxRecordingSecondsRange.lowerBound), maxRecordingSecondsRange.upperBound)
    }

    static func load(boolFor: (String) -> Bool,
                     stringFor: (String) -> String?,
                     integerFor: (String) -> Int) -> DictationPreferences {
        let model = stringFor(DefaultsKey.dictationWhisperModel)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let clamped = sanitizedMaxRecordingSeconds(integerFor(DefaultsKey.dictationMaxRecordingSeconds))
        return DictationPreferences(
            isEnabled: boolFor(DefaultsKey.dictationEnabled),
            engine: .sanitized(stringFor(DefaultsKey.dictationEngine)),
            whisperModelID: model.isEmpty ? nil : model,
            language: DictationLanguage(storageValue: stringFor(DefaultsKey.dictationLanguage)),
            correctionEnabled: boolFor(DefaultsKey.dictationCorrectionEnabled),
            activationMode: .sanitized(stringFor(DefaultsKey.dictationActivationMode)),
            playsSounds: boolFor(DefaultsKey.dictationPlaySounds),
            maxRecordingDuration: TimeInterval(clamped))
    }

    static func load(from defaults: UserDefaults = .standard) -> DictationPreferences {
        load(boolFor: defaults.bool(forKey:),
             stringFor: defaults.string(forKey:),
             integerFor: defaults.integer(forKey:))
    }
}
