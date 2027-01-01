// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Carbon.HIToolbox
import Foundation

/// Pure dictation rules: model/language sanitizing, hold commit policy,
/// finish-when-ready vs hard-abort, and on-disk model discovery — no helper
/// process and no WhisperKit link.
enum DictationSupportTests {
    static func run(_ suite: TestSuite) {
        modelChoices(suite)
        languageModes(suite)
        activationModes(suite)
        whisperLanguageCodes(suite)
        languagePreferences(suite)
        holdCommitPolicy(suite)
        sessionCancelPolicy(suite)
        modelStateBusy(suite)
        modelFolderMatching(suite)
        modelDownloadDiscovery(suite)
        registeredDefaults(suite)
        featureCatalogWiring(suite)
        shortcutRole(suite)
    }

    private static func modelChoices(_ suite: TestSuite) {
        suite.expect(DictationSupport.ModelChoice.sanitized(nil) == .baseEn,
                     "missing model choice defaults to base English")
        suite.expect(DictationSupport.ModelChoice.sanitized("") == .baseEn,
                     "empty model choice falls back to base English")
        suite.expect(DictationSupport.ModelChoice.sanitized("tiny") == .tiny,
                     "tiny model choice parses")
        suite.expect(DictationSupport.ModelChoice.sanitized("baseEn") == .baseEn,
                     "base English model choice parses")
        suite.expect(DictationSupport.ModelChoice.sanitized("largeTurbo") == .largeTurbo,
                     "large turbo model choice parses")
        suite.expect(DictationSupport.ModelChoice.sanitized("nope") == .baseEn,
                     "unknown model choice falls back to base English")
        for choice in DictationSupport.ModelChoice.allCases {
            suite.expect(DictationSupport.ModelChoice.sanitized(choice.rawValue) == choice,
                         "\(choice.rawValue) round-trips through sanitized")
            suite.expect(!choice.displayName.isEmpty, "\(choice.rawValue) has a display name")
            suite.expect(!choice.approximateDownloadSize.isEmpty,
                         "\(choice.rawValue) reports an approximate download size")
            suite.expect(!choice.whisperKitName.isEmpty,
                         "\(choice.rawValue) maps to a WhisperKit name")
        }
        suite.expect(DictationSupport.ModelChoice.englishOnly.map(\.id)
                        == ["tinyEn", "baseEn", "smallEn", "mediumEn"],
                     "English-only picker lists specialized English models")
        suite.expect(DictationSupport.ModelChoice.multilingual.map(\.id)
                        == ["tiny", "base", "small", "medium", "largeTurbo", "large"],
                     "multilingual picker lists shared-language models")
        suite.expect(
            Set(DictationSupport.ModelChoice.englishOnly)
                .union(DictationSupport.ModelChoice.multilingual)
                == Set(DictationSupport.ModelChoice.allCases),
            "English-only and multilingual pickers cover every model")
        suite.expect(
            Set(DictationSupport.ModelChoice.englishOnly)
                .isDisjoint(with: DictationSupport.ModelChoice.multilingual),
            "English-only and multilingual pickers do not overlap")
        for choice in DictationSupport.ModelChoice.englishOnly {
            suite.expect(!choice.isMultilingual
                            && choice.whisperKitName.hasSuffix(".en"),
                         "\(choice.rawValue) is English-only with a .en WhisperKit name")
        }
        for choice in DictationSupport.ModelChoice.multilingual {
            suite.expect(choice.isMultilingual
                            && !choice.whisperKitName.hasSuffix(".en"),
                         "\(choice.rawValue) is multilingual without a .en suffix")
        }
        suite.expect(DictationSupport.ModelChoice.baseEn.whisperKitName == "base.en",
                     "English models map to WhisperKit .en names")
        suite.expect(DictationSupport.ModelChoice.large.whisperKitName.contains("626MB"),
                     "large model maps to compressed large-v3 package")
        suite.expect(DictationSupport.ModelChoice.largeTurbo.whisperKitName.contains("turbo"),
                     "turbo model maps to the turbo WhisperKit package")
    }

    private static func languageModes(_ suite: TestSuite) {
        suite.expect(DictationSupport.LanguageMode.sanitized(nil) == .matchApp,
                     "missing language mode defaults to match-app")
        suite.expect(DictationSupport.LanguageMode.sanitized("") == .matchApp,
                     "empty language mode falls back to match-app")
        suite.expect(DictationSupport.LanguageMode.sanitized("detect") == .detect,
                     "detect language mode parses")
        suite.expect(DictationSupport.LanguageMode.sanitized("matchApp") == .matchApp,
                     "match-app language mode parses")
        suite.expect(DictationSupport.LanguageMode.sanitized("nope") == .matchApp,
                     "unknown language mode falls back to match-app")
        for mode in DictationSupport.LanguageMode.allCases {
            suite.expect(DictationSupport.LanguageMode.sanitized(mode.rawValue) == mode,
                         "\(mode.rawValue) round-trips through sanitized")
        }
    }

    private static func activationModes(_ suite: TestSuite) {
        suite.expect(DictationSupport.ActivationMode.sanitized(nil) == .hold,
                     "activation mode defaults to hold")
        suite.expect(DictationSupport.ActivationMode.sanitized("") == .hold,
                     "empty activation mode falls back to hold")
        suite.expect(DictationSupport.ActivationMode.sanitized("toggle") == .toggle,
                     "toggle activation mode parses")
        suite.expect(DictationSupport.ActivationMode.sanitized("hold") == .hold,
                     "hold activation mode parses")
        suite.expect(DictationSupport.ActivationMode.sanitized("nope") == .hold,
                     "unknown activation mode falls back to hold")
        for mode in DictationSupport.ActivationMode.allCases {
            suite.expect(DictationSupport.ActivationMode.sanitized(mode.rawValue) == mode,
                         "\(mode.rawValue) round-trips through sanitized")
        }
    }

    private static func whisperLanguageCodes(_ suite: TestSuite) {
        let expected: [AppLanguage: String] = [
            .enUS: "en", .nl: "nl", .ptBR: "pt", .tr: "tr", .ru: "ru",
            .es: "es", .sk: "sk", .cs: "cs", .de: "de", .fr: "fr", .it: "it",
            .ja: "ja", .ko: "ko", .uk: "uk", .ca: "ca",
            .zhHans: "zh", .zhTW: "zh", .zhHK: "zh",
        ]
        suite.expect(Set(expected.keys) == Set(AppLanguage.allCases),
                     "every app language has an expected Whisper code")
        for language in AppLanguage.allCases {
            suite.expect(DictationSupport.whisperLanguageCode(for: language) == expected[language],
                         "\(language.rawValue) maps to Whisper \(expected[language] ?? "?")")
        }
    }

    private static func languagePreferences(_ suite: TestSuite) {
        let matched = DictationSupport.languagePreference(
            mode: .matchApp, appLanguage: .ja, model: .base)
        suite.expect(matched.code == "ja" && matched.detectLanguage == false,
                     "match-app mode forces Japanese on multilingual models")
        let englishOnly = DictationSupport.languagePreference(
            mode: .matchApp, appLanguage: .ja, model: .baseEn)
        suite.expect(englishOnly.code == "en" && englishOnly.detectLanguage == false,
                     "English-only models always force English")
        let detectOnEnglishOnly = DictationSupport.languagePreference(
            mode: .detect, appLanguage: .fr, model: .smallEn)
        suite.expect(detectOnEnglishOnly.code == "en"
                        && detectOnEnglishOnly.detectLanguage == false,
                     "detect mode cannot override English-only models")
        let detected = DictationSupport.languagePreference(
            mode: .detect, appLanguage: .ja, model: .small)
        suite.expect(detected.code == nil && detected.detectLanguage,
                     "detect mode ignores app language code on multilingual models")
        let chinese = DictationSupport.languagePreference(
            mode: .matchApp, appLanguage: .zhTW, model: .tiny)
        suite.expect(chinese.code == "zh" && chinese.detectLanguage == false,
                     "Traditional Chinese app language still asks Whisper for zh")
    }

    private static func holdCommitPolicy(_ suite: TestSuite) {
        let minimum = DictationSupport.minimumHoldDuration
        suite.expect(minimum == 0.35, "accidental taps shorter than 350ms are discarded")
        suite.expect(!DictationSupport.shouldCommit(holdDuration: 0.1, transcript: "hello"),
                     "short holds are discarded even with text")
        suite.expect(!DictationSupport.shouldCommit(holdDuration: minimum - 0.001,
                                                    transcript: "hello"),
                     "holds just under the minimum are discarded")
        suite.expect(DictationSupport.shouldCommit(holdDuration: minimum, transcript: "hello"),
                     "holds exactly at the minimum with text commit")
        suite.expect(DictationSupport.shouldCommit(holdDuration: 0.4, transcript: "hello"),
                     "long enough holds with text commit")
        suite.expect(!DictationSupport.shouldCommit(holdDuration: 1.0, transcript: "   "),
                     "empty transcripts are discarded")
        suite.expect(!DictationSupport.shouldCommit(holdDuration: 1.0, transcript: "\n\t"),
                     "whitespace-only transcripts are discarded")
        suite.expect(!DictationSupport.shouldCommit(holdDuration: 0.0, transcript: "hello"),
                     "zero-length holds never commit")
        suite.expect(DictationSupport.cleanedTranscript("  hi \n") == "hi",
                     "transcript cleanup trims whitespace")
        suite.expect(DictationSupport.cleanedTranscript("").isEmpty,
                     "empty transcript cleans to empty")
        suite.expect(DictationSupport.cleanedTranscript("Hello, world!",
                                                       automaticPunctuation: true)
                        == "Hello, world!",
                     "automatic punctuation keeps commas and marks")
        suite.expect(DictationSupport.cleanedTranscript("Hello, world!",
                                                       automaticPunctuation: false)
                        == "Hello world",
                     "turning punctuation off strips marks and collapses spaces")
        suite.expect(DictationSupport.cleanedTranscript("…wait…",
                                                       automaticPunctuation: false)
                        == "wait",
                     "ellipsis is stripped when punctuation is off")
        suite.expect(!DictationSupport.shouldCommit(holdDuration: 1.0,
                                                    transcript: "…",
                                                    automaticPunctuation: false),
                     "punctuation-only speech does not paste when punctuation is off")
    }

    private static func sessionCancelPolicy(_ suite: TestSuite) {
        suite.expect(DictationSupport.shouldDeferHoldReleaseUntilReady(
                        phase: .preparing, activation: .hold),
                     "hold release during prepare finishes when listening starts")
        suite.expect(!DictationSupport.shouldDeferHoldReleaseUntilReady(
                        phase: .listening, activation: .hold),
                     "hold release while listening commits immediately")
        suite.expect(!DictationSupport.shouldDeferHoldReleaseUntilReady(
                        phase: .preparing, activation: .toggle),
                     "toggle mode never defers on a key release")
        suite.expect(!DictationSupport.shouldDeferHoldReleaseUntilReady(
                        phase: .idle, activation: .hold),
                     "idle sessions have nothing to defer")

        suite.expect(DictationSupport.shouldHardAbortHelperOnCancel(
                        phase: .preparing, modelReady: false),
                     "cancel during an in-flight prepare hard-aborts the helper")
        suite.expect(!DictationSupport.shouldHardAbortHelperOnCancel(
                        phase: .preparing, modelReady: true),
                     "cancel with a warm model keeps the helper loaded")
        suite.expect(!DictationSupport.shouldHardAbortHelperOnCancel(
                        phase: .listening, modelReady: false),
                     "cancel while listening soft-stops instead of aborting")
        suite.expect(!DictationSupport.shouldHardAbortHelperOnCancel(
                        phase: .listening, modelReady: true),
                     "cancel while listening with a ready model soft-stops")
        suite.expect(!DictationSupport.shouldHardAbortHelperOnCancel(
                        phase: .idle, modelReady: false),
                     "idle cancel does not abort the helper")

        suite.expect(DictationSupport.hudActionCommitsTranscript(
                        phase: .listening, activation: .toggle),
                     "toggle Stop while listening commits the transcript")
        suite.expect(!DictationSupport.hudActionCommitsTranscript(
                        phase: .preparing, activation: .toggle),
                     "toggle Cancel while preparing aborts instead of committing")
        suite.expect(!DictationSupport.hudActionCommitsTranscript(
                        phase: .preparing, activation: .hold),
                     "hold Cancel while preparing aborts instead of committing")
        suite.expect(!DictationSupport.hudActionCommitsTranscript(
                        phase: .listening, activation: .hold),
                     "hold mode commits on key release, not the HUD action")
        suite.expect(!DictationSupport.hudActionCommitsTranscript(
                        phase: .finalizing, activation: .toggle),
                     "HUD action does nothing once finalizing has begun")
    }

    private static func modelStateBusy(_ suite: TestSuite) {
        suite.expect(DictationSupport.ModelState.downloading(progress: 0.5).isBusy,
                     "downloading counts as busy")
        suite.expect(DictationSupport.ModelState.loading.isBusy,
                     "loading counts as busy")
        suite.expect(!DictationSupport.ModelState.unloaded.isBusy,
                     "unloaded is not busy")
        suite.expect(!DictationSupport.ModelState.downloaded.isBusy,
                     "downloaded idle is not busy")
        suite.expect(!DictationSupport.ModelState.ready.isBusy,
                     "ready is not busy")
        suite.expect(!DictationSupport.ModelState.failed("boom").isBusy,
                     "failed is not busy")
    }

    private static func modelFolderMatching(_ suite: TestSuite) {
        suite.expect(DictationSupport.folder("openai_whisper-base", matches: "base"),
                     "base folder matches base token")
        suite.expect(!DictationSupport.folder("openai_whisper-base.en", matches: "base"),
                     "English-only base folder is ignored for multilingual base")
        suite.expect(DictationSupport.folder("openai_whisper-base.en", matches: "base.en"),
                     "English-only base folder matches base.en")
        suite.expect(!DictationSupport.folder("openai_whisper-base", matches: "base.en"),
                     "multilingual base folder does not satisfy base.en")
        suite.expect(DictationSupport.folder("openai_whisper-tiny.en", matches: "tiny.en"),
                     "tiny.en folder matches tiny.en")
        suite.expect(!DictationSupport.folder("openai_whisper-tiny.en", matches: "tiny"),
                     "tiny.en folder is ignored for multilingual tiny")
        suite.expect(DictationSupport.folder("openai_whisper-large-v3-v20240930_turbo",
                                             matches: "large-v3-v20240930_turbo"),
                     "turbo folder matches turbo token")
        suite.expect(DictationSupport.folder("openai_whisper-large-v3-v20240930_626MB",
                                             matches: "large-v3-v20240930_626MB"),
                     "compressed large folder matches large token")
        suite.expect(!DictationSupport.folder("readme.txt", matches: "base"),
                     "non-matching names never satisfy a token")
    }

    private static func modelDownloadDiscovery(_ suite: TestSuite) {
        let root = DictationSupport.modelDownloadBase(
            bundleID: "com.vorssaint.utils.dictation-test.\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }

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
        let found = DictationSupport.findLocalModel(.baseEn, under: root)
        suite.expect(
            found.map { $0.resolvingSymlinksInPath().path } == fake.resolvingSymlinksInPath().path,
            "findLocalModel returns the folder that holds config.json")
        suite.expect(DictationSupport.findLocalModel(.tinyEn, under: root) == nil,
                     "findLocalModel returns nil when the variant is absent")

        // A sibling folder without config.json must not count as downloaded.
        let incomplete = fake.deletingLastPathComponent()
            .appendingPathComponent("openai_whisper-tiny.en")
        try? FileManager.default.createDirectory(at: incomplete, withIntermediateDirectories: true)
        // Nested Core ML packages must not be walked (that path froze Settings).
        let nestedPackage = incomplete
            .appendingPathComponent("AudioEncoder.mlmodelc")
            .appendingPathComponent("analytics")
        try? FileManager.default.createDirectory(at: nestedPackage, withIntermediateDirectories: true)
        try? "{}".write(to: nestedPackage.appendingPathComponent("config.json"),
                        atomically: true, encoding: .utf8)
        suite.expect(!DictationSupport.isModelDownloaded(.tinyEn, under: root),
                     "a model folder without config.json is not downloaded")
        suite.expect(DictationSupport.findLocalModel(.tinyEn, under: root) == nil,
                     "nested config.json inside .mlmodelc does not count as the model")
    }

    private static func registeredDefaults(_ suite: TestSuite) {
        suite.expect(Defaults.registeredDefaults[DefaultsKey.dictationShortcutEnabled] as? Bool == true,
                     "dictation shortcut ships enabled once the feature is installed")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.dictationShortcut] as? String
                        == GlobalShortcut.dictationDefault.storageValue,
                     "dictation shortcut default matches Super Key + Space")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.dictationModelVariant] as? String
                        == DictationSupport.ModelChoice.baseEn.rawValue,
                     "dictation defaults to the base English model")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.dictationLanguageMode] as? String
                        == DictationSupport.LanguageMode.matchApp.rawValue,
                     "dictation defaults to matching the app language")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.dictationActivationMode] as? String
                        == DictationSupport.ActivationMode.hold.rawValue,
                     "dictation defaults to hold-to-talk")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.dictationAutomaticPunctuation] as? Bool
                        == true,
                     "dictation keeps automatic punctuation on by default")
    }

    private static func featureCatalogWiring(_ suite: TestSuite) {
        suite.expect(!AppFeature.dictation.installedByDefault,
                     "dictation stays opt-in on the Features page")
        suite.expect(AppFeature.availabilityDefaults[AppFeature.dictation.availabilityKey] as? Bool
                        == false,
                     "registered availability leaves dictation uninstalled")
        suite.expect(AppFeature.dictation.group == .tools,
                     "dictation lives with the other tools")
        suite.expect(AppFeature.dictation.symbolName == "waveform.badge.mic",
                     "dictation uses the waveform mic symbol")
        suite.expect(AppFeature.dictation.enabledKeys == [DefaultsKey.dictationShortcutEnabled],
                     "dictation engagement follows the shortcut toggle")
        suite.expect(AppFeature.dictation.permissions == [.microphone, .accessibility],
                     "dictation needs the mic for capture and Accessibility for paste")
        suite.expect(AppFeature.dictation.onboardingPermissions.isEmpty,
                     "dictation asks for permissions when used, not at first run")
    }

    private static func shortcutRole(_ suite: TestSuite) {
        let role = GlobalShortcutRole.dictation
        suite.expect(role.feature == .dictation, "dictation shortcut belongs to dictation")
        suite.expect(role.storageKey == DefaultsKey.dictationShortcut,
                     "dictation shortcut stores under its Defaults key")
        suite.expect(role.requiredEnableKeys == [DefaultsKey.dictationShortcutEnabled],
                     "dictation shortcut follows its enable toggle")
        suite.expect(role.defaultShortcut == .dictationDefault,
                     "dictation shortcut defaults to Super Key + Space")
        suite.expect(GlobalShortcut.dictationDefault.keyCode == Int64(kVK_Space)
                        && GlobalShortcut.dictationDefault.modifiers
                            == SuperKeySupport.defaultModifiers
                        && GlobalShortcut.dictationDefault.modifiers == .validMask,
                     "Super Key + Space is the built-in dictation chord")
        suite.expect(GlobalShortcut.dictationDefault.superKeyAlternative(
                        sourceLabel: "Caps Lock",
                        superKeyModifiers: SuperKeySupport.defaultModifiers)
                        == "Caps Lock + Space",
                     "dictation displays as Caps Lock + Space when Super Key is Caps Lock")
        suite.expect(role.assignedShortcut(storedValue: { _ in nil }) == .dictationDefault,
                     "dictation retains Super Key + Space when the preference is absent")
        suite.expect(role.assignedShortcut(storedValue: { _ in "invalid" }) == .dictationDefault,
                     "dictation retains Super Key + Space when the preference is corrupt")
        suite.expect(role.assignedShortcut(storedValue: { _ in
                        GlobalShortcut.dictationDefault.storageValue
                     }) == .dictationDefault,
                     "dictation accepts its own stored default")
        suite.expect(!role.supportsClearing,
                     "dictation keeps a chord rather than offering a cleared state")
        suite.expect(GlobalShortcut.dictationDefault != GlobalShortcut.commandBarDefault
                        && GlobalShortcut.dictationDefault != GlobalShortcut.radialMenuDefault,
                     "dictation does not collide with Command Bar or Radial Menu Space chords")
        suite.expect(!GlobalShortcutRole.activeRoles(
                        isOn: { $0 != DefaultsKey.dictationShortcutEnabled }
                     ).contains(role),
                     "dictation releases its key when the shortcut toggle is off")
        suite.expect(!GlobalShortcutRole.activeRoles(
                        isOn: { _ in true },
                        isAvailable: { $0 != .dictation }
                     ).contains(role),
                     "dictation releases its key when the feature is uninstalled")
        suite.expect(GlobalShortcutRole.activeRoles(
                        isOn: { _ in true },
                        isAvailable: { _ in true }
                     ).contains(role),
                     "dictation claims its key when installed and enabled")
        suite.expect((Defaults.registeredDefaults[role.storageKey] as? String)
                        == role.defaultShortcut.storageValue,
                     "dictation shortcut default matches its registered preference")
    }
}
