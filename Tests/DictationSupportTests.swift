// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum DictationSupportTests {
    static func run(_ suite: TestSuite) {
        suite.expect(DictationSupport.ModelChoice.sanitized(nil) == .baseEn,
                     "missing model choice defaults to base English")
        suite.expect(DictationSupport.ModelChoice.sanitized("tiny") == .tiny,
                     "tiny model choice parses")
        suite.expect(DictationSupport.ModelChoice.sanitized("baseEn") == .baseEn,
                     "base English model choice parses")
        suite.expect(DictationSupport.ModelChoice.sanitized("largeTurbo") == .largeTurbo,
                     "large turbo model choice parses")
        suite.expect(DictationSupport.ModelChoice.sanitized("nope") == .baseEn,
                     "unknown model choice falls back to base English")
        suite.expect(DictationSupport.ModelChoice.englishOnly.map(\.id)
                        == ["tinyEn", "baseEn", "smallEn", "mediumEn"],
                     "English-only picker lists specialized English models")
        suite.expect(DictationSupport.ModelChoice.multilingual.map(\.id)
                        == ["tiny", "base", "small", "medium", "largeTurbo", "large"],
                     "multilingual picker lists shared-language models")
        suite.expect(!DictationSupport.ModelChoice.baseEn.isMultilingual,
                     "base English is single-language")
        suite.expect(DictationSupport.ModelChoice.base.isMultilingual,
                     "base is multilingual")
        suite.expect(DictationSupport.ModelChoice.baseEn.whisperKitName == "base.en",
                     "English models map to WhisperKit .en names")
        suite.expect(DictationSupport.ModelChoice.large.whisperKitName.contains("626MB"),
                     "large model maps to compressed large-v3 package")

        suite.expect(!DictationSupport.shouldCommit(holdDuration: 0.1, transcript: "hello"),
                     "short holds are discarded even with text")
        suite.expect(!DictationSupport.shouldCommit(holdDuration: 1.0, transcript: "   "),
                     "empty transcripts are discarded")
        suite.expect(DictationSupport.shouldCommit(holdDuration: 0.4, transcript: "hello"),
                     "long enough holds with text commit")

        suite.expect(DictationSupport.cleanedTranscript("  hi \n") == "hi",
                     "transcript cleanup trims whitespace")

        suite.expect(DictationSupport.whisperLanguageCode(for: .enUS) == "en",
                     "English app language maps to Whisper en")
        suite.expect(DictationSupport.whisperLanguageCode(for: .ptBR) == "pt",
                     "Portuguese app language maps to Whisper pt")
        suite.expect(DictationSupport.whisperLanguageCode(for: .zhHans) == "zh",
                     "Simplified Chinese maps to Whisper zh")
        suite.expect(DictationSupport.ActivationMode.sanitized(nil) == .hold,
                     "activation mode defaults to hold")
        suite.expect(DictationSupport.ActivationMode.sanitized("toggle") == .toggle,
                     "toggle activation mode parses")
        suite.expect(DictationSupport.ActivationMode.sanitized("nope") == .hold,
                     "unknown activation mode falls back to hold")

        let matched = DictationSupport.languagePreference(
            mode: .matchApp, appLanguage: .ja, model: .base)
        suite.expect(matched.code == "ja" && matched.detectLanguage == false,
                     "match-app mode forces Japanese on multilingual models")
        let englishOnly = DictationSupport.languagePreference(
            mode: .matchApp, appLanguage: .ja, model: .baseEn)
        suite.expect(englishOnly.code == "en" && englishOnly.detectLanguage == false,
                     "English-only models always force English")
        let detected = DictationSupport.languagePreference(
            mode: .detect, appLanguage: .ja, model: .small)
        suite.expect(detected.code == nil && detected.detectLanguage,
                     "detect mode ignores app language code on multilingual models")

        suite.expect(DictationSupport.folder("openai_whisper-base", matches: "base"),
                     "base folder matches base token")
        suite.expect(!DictationSupport.folder("openai_whisper-base.en", matches: "base"),
                     "English-only base folder is ignored for multilingual base")
        suite.expect(DictationSupport.folder("openai_whisper-base.en", matches: "base.en"),
                     "English-only base folder matches base.en")
        suite.expect(!DictationSupport.folder("openai_whisper-base", matches: "base.en"),
                     "multilingual base folder does not satisfy base.en")
        suite.expect(DictationSupport.folder("openai_whisper-large-v3-v20240930_turbo",
                                             matches: "large-v3-v20240930_turbo"),
                     "turbo folder matches turbo token")

        let root = DictationSupport.modelDownloadBase(
            bundleID: "com.vorssaint.utils.dictation-test")
        suite.expect(root.lastPathComponent == "SpeechModels",
                     "models live under SpeechModels")
        suite.expect(FileManager.default.fileExists(atPath: root.path),
                     "model folder is created")
        suite.expect(DictationSupport.downloadedVariants(under: root).isEmpty,
                     "fresh model folder has no downloaded variants")

        let fake = root
            .appendingPathComponent("models")
            .appendingPathComponent("argmaxinc")
            .appendingPathComponent("whisperkit-coreml")
            .appendingPathComponent("openai_whisper-base.en")
        try? FileManager.default.createDirectory(at: fake, withIntermediateDirectories: true)
        try? "{}".write(to: fake.appendingPathComponent("config.json"),
                        atomically: true, encoding: .utf8)
        suite.expect(DictationSupport.isModelDownloaded(.baseEn, under: root),
                     "config.json under a base.en folder counts as downloaded")
        suite.expect(!DictationSupport.isModelDownloaded(.base, under: root),
                     "base.en download does not satisfy multilingual base")
        suite.expect(DictationSupport.downloadedVariants(under: root) == [.baseEn],
                     "downloadedVariants reports only present models")

        try? FileManager.default.removeItem(at: root.deletingLastPathComponent())
    }
}
