// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Pure helpers for offline dictation. Kept free of WhisperKit so unit tests
/// can cover session rules without linking DictationEngine.
enum DictationSupport {
    /// Holds shorter than this are treated as accidental taps and discarded.
    static let minimumHoldDuration: TimeInterval = 0.35

    enum SessionPhase: Equatable {
        case idle
        case preparing
        case listening
        case finalizing
        case inserting
        case failed(String)
    }

    enum ModelState: Equatable {
        case unloaded
        case downloading(progress: Double)
        case downloaded
        case loading
        case ready
        case failed(String)

        var isBusy: Bool {
            switch self {
            case .downloading, .loading: return true
            default: return false
            }
        }
    }

    /// Whether dictation forces the app UI language or auto-detects speech.
    enum LanguageMode: String, CaseIterable, Identifiable {
        case matchApp
        case detect

        var id: String { rawValue }

        static func sanitized(_ raw: String?) -> LanguageMode {
            LanguageMode(rawValue: raw ?? "") ?? .matchApp
        }
    }

    /// How the dictation shortcut starts and stops a session.
    enum ActivationMode: String, CaseIterable, Identifiable {
        /// Hold the shortcut to talk; release to insert.
        case hold
        /// Press once to start; press again (or Escape) to stop and insert.
        case toggle

        var id: String { rawValue }

        static func sanitized(_ raw: String?) -> ActivationMode {
            ActivationMode(rawValue: raw ?? "") ?? .hold
        }
    }

    enum ModelChoice: String, CaseIterable, Identifiable {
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

        var id: String { rawValue }

        static func sanitized(_ raw: String?) -> ModelChoice {
            ModelChoice(rawValue: raw ?? "") ?? .baseEn
        }

        static let englishOnly: [ModelChoice] = [.tinyEn, .baseEn, .smallEn, .mediumEn]
        static let multilingual: [ModelChoice] = [
            .tiny, .base, .small, .medium, .largeTurbo, .large,
        ]

        /// Name WhisperKit uses for download / on-disk folders.
        var whisperKitName: String {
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

        var isMultilingual: Bool {
            switch self {
            case .tinyEn, .baseEn, .smallEn, .mediumEn:
                return false
            case .tiny, .base, .small, .medium, .largeTurbo, .large:
                return true
            }
        }

        var displayName: String {
            switch self {
            case .tinyEn: return "Tiny English"
            case .baseEn: return "Base English"
            case .smallEn: return "Small English"
            case .mediumEn: return "Medium English"
            case .tiny: return "Tiny"
            case .base: return "Base"
            case .small: return "Small"
            case .medium: return "Medium"
            case .largeTurbo: return "Large Turbo"
            case .large: return "Large"
            }
        }

        /// Rough on-disk size for the WhisperKit Core ML package, for settings copy.
        var approximateDownloadSize: String {
            switch self {
            case .tinyEn: return "~75 MB"
            case .baseEn: return "~150 MB"
            case .smallEn: return "~480 MB"
            case .mediumEn: return "~1.5 GB"
            case .tiny: return "~75 MB"
            case .base: return "~150 MB"
            case .small: return "~480 MB"
            case .medium: return "~1.5 GB"
            case .largeTurbo: return "~1.6 GB"
            case .large: return "~626 MB"
            }
        }
    }

    /// Whisper ISO language code for the app UI language.
    static func whisperLanguageCode(for language: AppLanguage) -> String {
        switch language {
        case .enUS: return "en"
        case .nl: return "nl"
        case .ptBR: return "pt"
        case .tr: return "tr"
        case .ru: return "ru"
        case .es: return "es"
        case .sk: return "sk"
        case .cs: return "cs"
        case .de: return "de"
        case .fr: return "fr"
        case .it: return "it"
        case .ja: return "ja"
        case .ko: return "ko"
        case .uk: return "uk"
        case .ca: return "ca"
        case .zhHans, .zhTW, .zhHK: return "zh"
        }
    }

    static func languagePreference(
        mode: LanguageMode,
        appLanguage: AppLanguage,
        model: ModelChoice
    ) -> (code: String?, detectLanguage: Bool) {
        // English-only Core ML builds only accept English; force that so the
        // helper never asks them to detect or decode another language.
        if !model.isMultilingual {
            return ("en", false)
        }
        switch mode {
        case .matchApp:
            return (whisperLanguageCode(for: appLanguage), false)
        case .detect:
            return (nil, true)
        }
    }

    /// Owner-only Application Support folder for Core ML speech models.
    static func modelDownloadBase(
        bundleID: String = Bundle.main.bundleIdentifier ?? "com.vorssaint.utils",
        fileManager: FileManager = .default
    ) -> URL {
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let root = support
            .appendingPathComponent(bundleID, isDirectory: true)
            .appendingPathComponent("SpeechModels", isDirectory: true)
        try? fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        try? fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
        return root
    }

    /// Whether a WhisperKit Core ML folder for `variant` exists under `downloadBase`.
    static func isModelDownloaded(
        _ variant: ModelChoice,
        under downloadBase: URL,
        fileManager: FileManager = .default
    ) -> Bool {
        findLocalModel(variant, under: downloadBase, fileManager: fileManager) != nil
    }

    static func findLocalModel(
        _ variant: ModelChoice,
        under downloadBase: URL,
        fileManager: FileManager = .default
    ) -> URL? {
        let token = variant.whisperKitName.lowercased()
        let candidates = [
            downloadBase
                .appendingPathComponent("models")
                .appendingPathComponent("argmaxinc")
                .appendingPathComponent("whisperkit-coreml"),
            downloadBase,
        ]
        for root in candidates {
            // Skip hidden/.cache trees and Core ML packages — descending into a
            // half-downloaded .mlmodelc on the main actor freezes Settings.
            guard let enumerator = fileManager.enumerator(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }
            for case let url as URL in enumerator {
                let name = url.lastPathComponent.lowercased()
                if name.hasSuffix(".mlmodelc") || name == "tokenizer" {
                    enumerator.skipDescendants()
                    continue
                }
                guard folder(name, matches: token) else { continue }
                let config = url.appendingPathComponent("config.json")
                if fileManager.fileExists(atPath: config.path) {
                    return url
                }
                // Matched the variant folder but download is incomplete —
                // no need to walk its children looking for another match.
                enumerator.skipDescendants()
            }
        }
        return nil
    }

    static func folder(_ name: String, matches token: String) -> Bool {
        guard name.contains(token) else { return false }
        if token.hasSuffix(".en") {
            return name.contains("whisper-\(token)")
                || name.hasSuffix("-\(token)")
                || name.hasSuffix(token)
        }
        if token.contains("-") || token.contains("_") {
            return true
        }
        if name.contains("\(token).en") { return false }
        return name.contains("whisper-\(token)") || name.hasSuffix("-\(token)")
    }

    static func downloadedVariants(
        under downloadBase: URL,
        fileManager: FileManager = .default
    ) -> Set<ModelChoice> {
        Set(ModelChoice.allCases.filter {
            isModelDownloaded($0, under: downloadBase, fileManager: fileManager)
        })
    }

    /// Whether a hold lasting `duration` should produce a paste attempt.
    static func shouldCommit(holdDuration: TimeInterval,
                             transcript: String,
                             automaticPunctuation: Bool = true) -> Bool {
        holdDuration >= minimumHoldDuration
            && !cleanedTranscript(transcript,
                                  automaticPunctuation: automaticPunctuation).isEmpty
    }

    static func cleanedTranscript(_ text: String,
                                  automaticPunctuation: Bool = true) -> String {
        var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !automaticPunctuation else { return result }
        result = String(result.unicodeScalars.filter {
            !CharacterSet.punctuationCharacters.contains($0)
        })
        result = result
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return result
    }

    /// Hold release while still preparing should finish when listening starts,
    /// not abort — aborting unloaded the model and broke back-to-back holds.
    static func shouldDeferHoldReleaseUntilReady(
        phase: SessionPhase,
        activation: ActivationMode
    ) -> Bool {
        activation == .hold && phase == .preparing
    }

    /// Hard-abort the helper only when prepare is in flight and the model is
    /// not ready yet. Soft cancel keeps a warm model for the next press.
    static func shouldHardAbortHelperOnCancel(
        phase: SessionPhase,
        modelReady: Bool
    ) -> Bool {
        phase == .preparing && !modelReady
    }

    /// HUD action during preparing always cancels; during listening it commits
    /// (toggle Stop) or is unused (hold mode uses key release).
    static func hudActionCommitsTranscript(
        phase: SessionPhase,
        activation: ActivationMode
    ) -> Bool {
        phase == .listening && activation == .toggle
    }
}
