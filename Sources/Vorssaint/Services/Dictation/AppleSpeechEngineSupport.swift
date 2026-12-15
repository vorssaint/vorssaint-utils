// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

// Decisions behind `AppleSpeechEngine` that need no recognizer: which of the
// recognizer's locales serves the chosen language, how its result segments
// join into one transcript, and how the speech asset state reads as engine
// availability. Kept apart so the tests can drive them directly.

/// Picks the recognizer locale for a requested language.
enum AppleSpeechLocaleMatcher {
    /// Lower-case BCP-47 with hyphens: "en_US" and "en-us" both become "en-us".
    /// Keywords after "@" ("en_US@rg=itzzzz", as `Locale.current` reports a
    /// region override) are dropped.
    static func normalized(_ identifier: String) -> String {
        let base = identifier.split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        return base.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "_", with: "-")
            .lowercased()
    }

    /// The language subtag ("pt" for "pt-BR").
    static func languageCode(of identifier: String) -> String {
        normalized(identifier).split(separator: "-").first.map(String.init) ?? ""
    }

    /// The region subtag ("br" for "pt-BR", "tw" for "zh-Hant-TW"), lower
    /// case, or nil when there is none.
    static func regionCode(of identifier: String) -> String? {
        let parts = normalized(identifier).split(separator: "-").dropFirst()
        return parts.first { $0.count == 2 || ($0.count == 3 && $0.allSatisfy(\.isNumber)) }.map(String.init)
    }

    /// The script subtag ("hant" for "zh-Hant-TW"), lower case, or nil.
    static func scriptCode(of identifier: String) -> String? {
        let parts = normalized(identifier).split(separator: "-").dropFirst()
        return parts.first { $0.count == 4 }.map(String.init)
    }

    /// The supported identifier that best serves `requested`, in order:
    /// the same identifier; the same language in the same region (scripts
    /// aside); the same language in `preferredRegion` (the Mac's region);
    /// the language's home region ("it-IT" for "it", "en-US" for "en"); any
    /// other region of the language, alphabetically. Nil when the language
    /// is not supported at all.
    static func bestMatch(for requested: String, among supported: [String],
                          preferredRegion: String? = nil) -> String? {
        let wanted = normalized(requested)
        let language = languageCode(of: wanted)
        guard !language.isEmpty else { return nil }
        if let exact = supported.first(where: { normalized($0) == wanted }) { return exact }

        let sameLanguage = supported
            .filter { languageCode(of: $0) == language }
            .sorted { normalized($0) < normalized($1) }
        guard !sameLanguage.isEmpty else { return nil }

        // Chinese scripts are not interchangeable: keep Traditional for
        // Traditional and Simplified for Simplified when the request says so.
        let wantedScript = scriptCode(of: wanted) ?? impliedScript(language: language, region: regionCode(of: wanted))
        let scriptMatches = sameLanguage.filter { candidate in
            guard let wantedScript else { return true }
            let script = scriptCode(of: candidate) ?? impliedScript(language: language, region: regionCode(of: candidate))
            return script == nil || script == wantedScript
        }
        let pool = scriptMatches.isEmpty ? sameLanguage : scriptMatches

        if let region = regionCode(of: wanted),
           let match = pool.first(where: { regionCode(of: $0) == region }) { return match }
        if let region = preferredRegion.map(normalized),
           let match = pool.first(where: { regionCode(of: $0) == region }) { return match }
        if let home = homeRegion[language],
           let match = pool.first(where: { regionCode(of: $0) == home }) { return match }
        if let match = pool.first(where: { regionCode(of: $0) == language }) { return match }
        return pool.first
    }

    /// Regions that stand for a language when only the language is given.
    private static let homeRegion: [String: String] = [
        "en": "us", "pt": "br", "es": "es", "zh": "cn", "ar": "sa", "ko": "kr",
        "ja": "jp", "uk": "ua", "cs": "cz", "sv": "se", "da": "dk", "el": "gr",
        "he": "il", "hi": "in", "nb": "no", "ms": "my", "vi": "vn", "ca": "es",
    ]

    private static func impliedScript(language: String, region: String?) -> String? {
        guard language == "zh" else { return nil }
        switch region {
        case "tw", "hk", "mo": return "hant"
        case .some: return "hans"
        case nil: return nil
        }
    }
}

/// Joins the final segments a recognizer reports into one transcript.
enum AppleSpeechTranscriptAssembler {
    /// Appends `segment` to `transcript`, adding a space only where neither
    /// side brings its own and the segment does not open with punctuation
    /// that attaches to the previous word. Scripts written without spaces
    /// (Chinese, Japanese, Thai) are joined as they are.
    static func appending(_ segment: String, to transcript: String) -> String {
        guard !segment.isEmpty else { return transcript }
        guard let last = transcript.last, let first = segment.first else { return transcript + segment }
        if last.isWhitespace || first.isWhitespace { return transcript + segment }
        if ",.;:!?)]}…%、。，！？：；".contains(first) { return transcript + segment }
        if isUnspacedScript(last) || isUnspacedScript(first) { return transcript + segment }
        return transcript + " " + segment
    }

    /// The whole transcript: segments joined, surrounding space trimmed and
    /// runs of spaces inside collapsed.
    static func assemble(_ segments: [String]) -> String {
        let joined = segments.reduce("") { appending($1, to: $0) }
        return collapsingSpaces(joined).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func collapsingSpaces(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        var previousWasSpace = false
        for character in text {
            let isSpace = character == " " || character == "\t"
            if isSpace && previousWasSpace { continue }
            result.append(isSpace ? " " : character)
            previousWasSpace = isSpace
        }
        return result
    }

    private static func isUnspacedScript(_ character: Character) -> Bool {
        character.unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0x3040...0x30FF,   // Hiragana, Katakana
                 0x3400...0x4DBF,   // CJK Extension A
                 0x4E00...0x9FFF,   // CJK Unified Ideographs
                 0xF900...0xFAFF,   // CJK Compatibility Ideographs
                 0x3000...0x303F,   // CJK punctuation
                 0xFF00...0xFFEF,   // Full-width forms
                 0x0E00...0x0E7F:   // Thai
                return true
            default:
                return false
            }
        }
    }
}

/// The on-device speech model state, mirrored from `AssetInventory.Status` so
/// the mapping can be tested on any macOS.
enum AppleSpeechAssetState: Equatable, Sendable {
    case unsupported
    case supported
    case downloading
    case installed

    /// The state that matters to this app. A model another app or keyboard
    /// dictation already installed reads as `supported` to this app until it
    /// asks for it, which costs no download, so it counts as installed.
    func effective(installedOnSystem: Bool) -> AppleSpeechAssetState {
        self == .supported && installedOnSystem ? .installed : self
    }
}

/// Which recognizer serves a language on this Mac.
enum AppleSpeechBackend: Equatable, Sendable {
    /// SpeechAnalyzer with SpeechTranscriber, Apple's newest on-device model
    /// (macOS 26 and newer, on hardware that runs it).
    case speechTranscriber
    /// SpeechAnalyzer with DictationTranscriber, the model behind keyboard
    /// dictation (macOS 26 and newer). It covers more languages.
    case dictationTranscriber
    /// SFSpeechRecognizer with on-device recognition required: macOS 14 and
    /// 15, or a language neither SpeechAnalyzer model has.
    case speechRecognizer

    /// SpeechAnalyzer models are installed through AssetInventory.
    var usesSpeechAnalyzer: Bool { self != .speechRecognizer }

    /// Only SFSpeechRecognizer asks for the Speech Recognition permission;
    /// SpeechAnalyzer runs without it.
    var requiresSpeechRecognitionPermission: Bool { self == .speechRecognizer }

    /// The first recognizer, in order of preference, that has a locale for
    /// the language. Each argument is the matched locale identifier, or nil
    /// when that recognizer cannot serve the language (or does not exist on
    /// this Mac).
    static func choose(speechTranscriberLocale: String?, dictationTranscriberLocale: String?,
                       recognizerLocale: String?) -> (backend: AppleSpeechBackend, locale: String)? {
        if let speechTranscriberLocale { return (.speechTranscriber, speechTranscriberLocale) }
        if let dictationTranscriberLocale { return (.dictationTranscriber, dictationTranscriberLocale) }
        if let recognizerLocale { return (.speechRecognizer, recognizerLocale) }
        return nil
    }
}

enum AppleSpeechAvailabilityRules {
    /// Engine availability from the speech asset state of the chosen locale.
    /// `installProgress` is set while this app's own install runs.
    static func availability(assetState: AppleSpeechAssetState, localeIdentifier: String,
                             installProgress: Double?) -> DictationEngineAvailability {
        if let installProgress, assetState != .installed {
            return .installing(progress: min(max(installProgress, 0), 1))
        }
        switch assetState {
        case .installed: return .available
        case .supported: return .needsInstall(estimatedBytes: nil)
        case .downloading: return .installing(progress: 0)
        case .unsupported: return .unsupported(.languageNotSupported(localeIdentifier))
        }
    }

    /// Availability of the legacy recognizer, which installs nothing: either
    /// it recognizes the language on this Mac or it cannot be used.
    static func legacyAvailability(recognizerExists: Bool, supportsOnDevice: Bool,
                                   localeIdentifier: String) -> DictationEngineAvailability {
        guard recognizerExists else { return .unsupported(.languageNotSupported(localeIdentifier)) }
        guard supportsOnDevice else { return .unsupported(.onDeviceRecognitionUnavailable) }
        return .available
    }

    /// How long a recognition may take before it is abandoned: well beyond
    /// real time so a slow Mac still finishes, but never forever.
    static func timeout(forAudioDuration duration: TimeInterval) -> TimeInterval {
        30 + max(duration, 0) * 2
    }
}
