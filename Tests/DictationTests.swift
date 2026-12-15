// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The "dictation" suite. Each Dictation part adds its own `run` call here,
/// one line per test type, so `--test-suite=dictation` covers the feature.
enum DictationTests {
    static func run(_ suite: TestSuite) {
        DictationContractTests.run(suite)
        WhisperModelCatalogTests.run(suite)
        WhisperModelStoreTests.run(suite)
        WhisperEngineTests.run(suite)
        DictationAppleTests.run(suite)
        DictationControlTests.run(suite)
        DictationSettingsTests.run(suite)
    }
}

enum DictationContractTests {
    static func run(_ suite: TestSuite) {
        // MARK: Catalog and preferences

        suite.expect(AppFeature.dictation.group == .tools
                     && AppFeature.dictation.enabledKeys == [DefaultsKey.dictationEnabled]
                     && Set(AppFeature.dictation.permissions) == [.microphone, .accessibility]
                     && AppFeature.dictation.onboardingPermissions.isEmpty
                     && !AppFeature.dictation.installedByDefault,
                     "dictation is an opt-in tool that asks for the microphone and Accessibility in context")
        suite.expect(AppFeature.dictation.energyProfile == .idle,
                     "an idle dictation shortcut keeps nothing running")

        let registered = Defaults.registeredDefaults
        suite.expect(registered[DefaultsKey.dictationEnabled] as? Bool == false
                     && registered[DefaultsKey.dictationEngine] as? String == "apple"
                     && registered[DefaultsKey.dictationWhisperModel] as? String == ""
                     && registered[DefaultsKey.dictationLanguage] as? String == "auto"
                     && registered[DefaultsKey.dictationCorrectionEnabled] as? Bool == true
                     && registered[DefaultsKey.dictationActivationMode] as? String == "holdOrTap"
                     && registered[DefaultsKey.dictationPlaySounds] as? Bool == true
                     && registered[DefaultsKey.dictationMaxRecordingSeconds] as? Int
                        == DictationPreferences.defaultMaxRecordingSeconds
                     && registered[DefaultsKey.dictationShortcut] as? String
                        == GlobalShortcut.dictationDefault.storageValue,
                     "dictation preferences register Apple, no model, automatic language and hold or tap")

        let dictationKeys: Set<String> = [
            DefaultsKey.dictationEnabled, DefaultsKey.dictationShortcut, DefaultsKey.dictationEngine,
            DefaultsKey.dictationLanguage,
            DefaultsKey.dictationCorrectionEnabled, DefaultsKey.dictationActivationMode,
            DefaultsKey.dictationPlaySounds, DefaultsKey.dictationMaxRecordingSeconds,
            AppFeature.dictation.availabilityKey,
        ]
        suite.expect(dictationKeys.isSubset(of: SettingsBackupSupport.exportKeys()),
                     "every dictation preference travels in settings backups")
        suite.expect(!SettingsBackupSupport.exportKeys().contains(DefaultsKey.dictationWhisperModel)
                     && SettingsBackupSupport.machineStateKeys.contains(DefaultsKey.dictationWhisperModel)
                     && !SettingsBackupSupport.keysToClear(whenImporting: [:])
                        .contains(DefaultsKey.dictationWhisperModel),
                     "the selected Whisper model names a file on this Mac, so backups neither carry nor clear it")

        let defaults = DictationPreferences.load(
            boolFor: { registered[$0] as? Bool ?? false },
            stringFor: { registered[$0] as? String },
            integerFor: { registered[$0] as? Int ?? 0 })
        suite.expect(defaults == DictationPreferences(
                        isEnabled: false, engine: .apple, whisperModelID: nil, language: .automatic,
                        correctionEnabled: true, activationMode: .holdOrTap, playsSounds: true,
                        maxRecordingDuration: TimeInterval(DictationPreferences.defaultMaxRecordingSeconds)),
                     "registered dictation defaults read back as the documented preferences")

        let edited: [String: Any] = [
            DefaultsKey.dictationEngine: "cloud",
            DefaultsKey.dictationWhisperModel: "  base.en ",
            DefaultsKey.dictationLanguage: "pt_BR",
            DefaultsKey.dictationActivationMode: "sometimes",
            DefaultsKey.dictationMaxRecordingSeconds: 100_000,
        ]
        let sanitized = DictationPreferences.load(boolFor: { _ in true },
                                                  stringFor: { edited[$0] as? String },
                                                  integerFor: { edited[$0] as? Int ?? 0 })
        suite.expect(sanitized.engine == .apple && sanitized.activationMode == .holdOrTap
                     && sanitized.whisperModelID == "base.en"
                     && sanitized.language.identifier == "pt-BR"
                     && sanitized.maxRecordingDuration
                        == TimeInterval(DictationPreferences.maxRecordingSecondsRange.upperBound),
                     "hand-edited dictation preferences fall back to safe values")

        // MARK: Shortcut

        let role = GlobalShortcutRole.dictation
        suite.expect(role.feature == .dictation && role.storageKey == DefaultsKey.dictationShortcut
                     && role.requiredEnableKeys == [DefaultsKey.dictationEnabled]
                     && GlobalShortcut.dictationDefault.isValid,
                     "the dictation shortcut follows the feature's own switch")
        suite.expect(GlobalShortcutRole.allCases.filter {
                        $0 != role && $0.defaultShortcut == GlobalShortcut.dictationDefault
                     }.isEmpty,
                     "the dictation default does not collide with another default shortcut")
        suite.expect(GlobalShortcutRole.featuresToSilenceWhileRecording.contains(.dictation),
                     "the dictation shortcut goes quiet while another shortcut is being recorded")

        // MARK: Value types

        suite.expect(DictationLanguage(identifier: " ").isAutomatic
                     && DictationLanguage(storageValue: "AUTO").isAutomatic
                     && DictationLanguage(storageValue: nil) == .automatic
                     && DictationLanguage(identifier: "en_US").storageValue == "en-US"
                     && DictationLanguage(identifier: "en-US").languageCode == "en"
                     && DictationLanguage.automatic.languageCode == nil,
                     "dictation languages normalize to BCP-47 and keep automatic distinct")
        suite.expect(DictationLanguage(identifier: "it").resolvedLocale().identifier == "it"
                     && DictationLanguage.automatic.resolvedLocale(current: Locale(identifier: "fr_FR"))
                        .identifier == "fr_FR",
                     "an automatic language resolves to the current locale for engines that need one")

        let second = DictationAudio(samples: [Float](repeating: 0.5, count: 16_000))
        suite.expect(abs(second.duration - 1) < 0.0001 && !second.isTooShort
                     && abs(second.rootMeanSquare - 0.5) < 0.0001,
                     "a second of 16 kHz audio measures one second with its level")
        suite.expect(DictationAudio(samples: []).isTooShort
                     && DictationAudio(samples: [], sampleRate: 0).duration == 0
                     && DictationAudio(samples: []).rootMeanSquare == 0,
                     "empty audio is too short and silent")

        suite.expect(!DictationPhase.idle.isBusy && !DictationPhase.failed(.cancelled).isBusy
                     && DictationPhase.recording(.pending).isBusy && DictationPhase.correcting.isBusy,
                     "only an active dictation counts as busy")
        suite.expect(DictationEngineAvailability.available.isAvailable
                     && !DictationEngineAvailability.needsInstall(estimatedBytes: nil).isAvailable
                     && !WhisperModelCompatibility.incompatible(.unsupportedArchitecture).canRun
                     && WhisperModelCompatibility.slow(.limitedProcessor).canRun,
                     "availability and compatibility helpers report what can run")
        suite.expect(DictationEngineKind.sanitized(nil) == .apple
                     && DictationEngineKind.sanitized("whisper") == .whisper
                     && DictationActivationMode.sanitized("tapOnly") == .tapOnly,
                     "stored engine and activation values round-trip")

        // MARK: Strings

        for language in AppLanguage.allCases {
            let strings = FeatureStrings.dictation(language)
            suite.expect(!strings.pageTitle.isEmpty && !strings.hubDescription.isEmpty
                         && !strings.pageCaption.isEmpty && !strings.enableTitle.isEmpty,
                         "dictation strings are filled in for \(language)")
            if language != .enUS {
                suite.expect(strings.hubDescription != DictationStrings.enUS.hubDescription,
                             "the dictation description is translated for \(language)")
            }
        }
    }
}
