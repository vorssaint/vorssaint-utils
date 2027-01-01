// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Lifecycle of an on-device speech model, independent of WhisperKit types.
public enum SpeechModelState: Equatable, Sendable {
    case unloaded
    case downloading(progress: Double)
    case downloaded
    case loading
    case ready
    case failed(String)

    public var isBusy: Bool {
        switch self {
        case .downloading, .loading: return true
        default: return false
        }
    }
}

/// Whisper variants offered for dictation. English-only (`.en`) builds are
/// faster and more accurate for English; multilingual builds cover other
/// languages. `baseEn` is the default balance on Apple Silicon.
public enum SpeechModelVariant: String, CaseIterable, Sendable {
    case tinyEn
    case baseEn
    case smallEn
    case mediumEn
    case tiny
    case base
    case small
    case medium
    case largeTurbo
    case large

    /// Name passed to WhisperKit's downloader / folder search.
    public var whisperKitName: String {
        switch self {
        case .tinyEn: return "tiny.en"
        case .baseEn: return "base.en"
        case .smallEn: return "small.en"
        case .mediumEn: return "medium.en"
        case .tiny: return "tiny"
        case .base: return "base"
        case .small: return "small"
        case .medium: return "medium"
        case .largeTurbo: return "large-v3-v20240930_turbo"
        case .large: return "large-v3-v20240930_626MB"
        }
    }

    public var isMultilingual: Bool {
        switch self {
        case .tinyEn, .baseEn, .smallEn, .mediumEn:
            return false
        case .tiny, .base, .small, .medium, .largeTurbo, .large:
            return true
        }
    }
}

/// How the helper should pick the spoken language for a session.
public struct SpeechLanguagePreference: Equatable, Sendable {
    /// Whisper ISO-639-1 code such as `en`, `pt`, `zh`. Nil when auto-detecting.
    public var code: String?
    /// When true, WhisperKit detects the spoken language instead of forcing `code`.
    public var detectLanguage: Bool

    public init(code: String?, detectLanguage: Bool) {
        self.code = code
        self.detectLanguage = detectLanguage
    }

    public static func appLanguage(code: String) -> SpeechLanguagePreference {
        SpeechLanguagePreference(code: code, detectLanguage: false)
    }

    public static let detect = SpeechLanguagePreference(code: nil, detectLanguage: true)
    public static let english = SpeechLanguagePreference(code: "en", detectLanguage: false)
}

/// Thin STT surface the app (and later recording transcripts / captions) use.
/// WhisperKit types must not leak through this protocol.
public protocol SpeechTranscriber: AnyObject, Sendable {
    var modelState: SpeechModelState { get }
    var onModelStateChange: (@Sendable (SpeechModelState) -> Void)? { get set }
    var onPartialText: (@Sendable (String) -> Void)? { get set }

    /// Ensures the chosen variant is on disk under `downloadBase`, then loads
    /// and prewarms it. Pass `download: true` only from an explicit user action.
    func prepare(variant: SpeechModelVariant, downloadBase: URL, download: Bool) async throws

    /// Starts live microphone streaming transcription.
    func startStreaming(language: SpeechLanguagePreference) async throws

    /// Stops capture and returns the finalized transcript (confirmed + trailing
    /// unconfirmed text). Empty when nothing useful was heard.
    func stopAndFinalize() async -> String

    /// Drops models from memory. Downloaded files stay on disk.
    func unload() async
}

public enum SpeechTranscriberError: Error, LocalizedError, Sendable {
    case modelMissing
    case notReady
    case alreadyStreaming
    case microphoneDenied
    case engine(String)

    public var errorDescription: String? {
        switch self {
        case .modelMissing: return "The speech model is not downloaded yet."
        case .notReady: return "The speech engine is not ready."
        case .alreadyStreaming: return "Dictation is already in progress."
        case .microphoneDenied: return "Microphone access was not granted."
        case .engine(let message): return message
        }
    }
}
