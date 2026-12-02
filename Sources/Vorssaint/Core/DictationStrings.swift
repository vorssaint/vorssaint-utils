// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct DictationFeatureStrings {
    let pageTitle: String
    let hubDescription: String
    let settingsIntro: String
    let shortcutSection: String
    let shortcutToggle: String
    let activationSection: String
    let activationCaption: String
    let activationHold: String
    let activationHoldDetail: String
    let activationToggle: String
    let activationToggleDetail: String
    let transcriptSection: String
    let automaticPunctuation: String
    let automaticPunctuationCaption: String
    let modelSection: String
    let modelCaption: String
    let modelEnglishSection: String
    let modelEnglishCaption: String
    let modelMultilingualSection: String
    let modelMultilingualCaption: String
    let modelEnglishBadge: String
    let modelMultilingualBadge: String
    let modelRecommendedBadge: String
    let modelTinyEn: String
    let modelBaseEn: String
    let modelSmallEn: String
    let modelMediumEn: String
    let modelTiny: String
    let modelBase: String
    let modelSmall: String
    let modelMedium: String
    let modelLargeTurbo: String
    let modelLarge: String
    let modelTinyEnDetail: String
    let modelBaseEnDetail: String
    let modelSmallEnDetail: String
    let modelMediumEnDetail: String
    let modelTinyDetail: String
    let modelBaseDetail: String
    let modelSmallDetail: String
    let modelMediumDetail: String
    let modelLargeTurboDetail: String
    let modelLargeDetail: String
    let modelEnglishOnlyWarning: String
    let modelUse: String
    let modelInUse: String
    let modelDownloaded: String
    let modelNotDownloaded: String
    let downloadModel: String
    let downloadingModel: String
    let prepareModel: String
    let clearModels: String
    let modelsCleared: String
    let modelReady: String
    let modelNeeded: String
    let modelDownloading: String
    let modelLoading: String
    let modelStatusReady: String
    let modelStatusMissing: String
    let prepareTimedOut: String
    let permissionsSection: String
    let micNeeded: String
    let listening: String
    let inserting: String
    let holdLonger: String
    let cancelled: String
    let privacyNote: String
    let hudPreparingTitle: String
    let hudPreparingSubtitle: String
    let hudPreparingHint: String
    let hudListeningTitle: String
    let hudListeningSubtitle: String
    let hudListeningLiveSubtitle: String
    let hudListeningHint: String
    let hudListeningHintToggle: String
    let hudPreparingHintToggle: String
    let hudStop: String
    let hudCancel: String
    let hudProcessingTitle: String
    let hudProcessingSubtitle: String
    let hudProcessingHint: String
    let hudInsertingTitle: String
    let hudInsertingSubtitle: String
    let hudInsertingHint: String
    let hudWaitingForSpeech: String
}

extension FeatureStrings {
    static func dictation(_ language: AppLanguage) -> DictationFeatureStrings {
        switch language {
        case .enUS: return .enUS
        case .ptBR: return .ptBR
        case .tr: return .tr
        case .ru: return .ru
        case .es: return .es
        case .sk: return .sk
        case .de: return .de
        case .fr: return .fr
        case .it: return .it
        case .ja: return .ja
        case .ko: return .ko
        case .zhHans: return .zhHans
        case .zhTW: return .zhTW
        case .zhHK: return .zhHK
        case .uk: return .uk
        }
    }
}

extension DictationFeatureStrings {
    static let enUS = DictationFeatureStrings(
        pageTitle: "Dictation",
        hubDescription: "Use a shortcut to speak and paste offline speech-to-text into the focused app",
        settingsIntro: "Dictation turns your speech into text on this Mac and pastes it into the focused app. Models run entirely on-device — nothing is uploaded — so slower Macs may feel laggy or struggle with larger models.",
        shortcutSection: "Shortcut",
        shortcutToggle: "Enable dictation shortcut",
        activationSection: "Activation",
        activationCaption: "Pick how the shortcut starts and stops dictation.",
        activationHold: "Hold to dictate",
        activationHoldDetail: "Hold the shortcut while you speak. Release to insert the transcript.",
        activationToggle: "Press again to stop",
        activationToggleDetail: "Press once to start listening. Press again to stop and insert. Escape cancels.",
        transcriptSection: "Transcript",
        automaticPunctuation: "Automatic punctuation",
        automaticPunctuationCaption: "Keep periods, commas and question marks in the pasted text. Turn off for plain words only.",
        modelSection: "Speech models",
        modelCaption: "Download the models you want, then choose which one dictation uses. WhisperKit runs on Apple Silicon only.",
        modelEnglishSection: "English-only (recommended for English)",
        modelEnglishCaption: "Specialized English models are faster and more accurate than multilingual ones of the same size. Prefer these when you dictate in English.",
        modelMultilingualSection: "Multilingual",
        modelMultilingualCaption: "Use these when you dictate in languages other than English. They are slower than English-only models at the same size.",
        modelEnglishBadge: "English only · faster",
        modelMultilingualBadge: "Multilingual",
        modelRecommendedBadge: "Recommended",
        modelTinyEn: "Tiny English",
        modelBaseEn: "Base English",
        modelSmallEn: "Small English",
        modelMediumEn: "Medium English",
        modelTiny: "Tiny",
        modelBase: "Base",
        modelSmall: "Small",
        modelMedium: "Medium",
        modelLargeTurbo: "Large Turbo",
        modelLarge: "Large",
        modelTinyEnDetail: "Fastest English dictation; lighter accuracy",
        modelBaseEnDetail: "Best default for English — faster and sharper than multilingual Base",
        modelSmallEnDetail: "Higher English accuracy; still quicker than multilingual Small",
        modelMediumEnDetail: "Strongest English-only option before jumping to large multilingual models",
        modelTinyDetail: "Fastest multilingual option; lighter accuracy",
        modelBaseDetail: "Balanced multilingual speed and accuracy",
        modelSmallDetail: "More accurate multilingual transcripts; slower than Small English",
        modelMediumDetail: "Higher multilingual accuracy; needs more disk and memory",
        modelLargeTurboDetail: "Best multilingual speed/accuracy on Apple Silicon",
        modelLargeDetail: "Compressed large-v3 for maximum multilingual accuracy in a smaller download",
        modelEnglishOnlyWarning: "This model only understands English. Choose a multilingual model to dictate in other languages.",
        modelUse: "Use",
        modelInUse: "In use",
        modelDownloaded: "Downloaded",
        modelNotDownloaded: "Not downloaded",
        downloadModel: "Download",
        downloadingModel: "Downloading…",
        prepareModel: "Load and prewarm",
        clearModels: "Remove downloaded models",
        modelsCleared: "Speech models removed",
        modelReady: "Speech model ready",
        modelNeeded: "Download a speech model in Dictation settings first",
        modelDownloading: "Downloading speech model…",
        modelLoading: "Loading speech model…",
        modelStatusReady: "Model ready on this Mac",
        modelStatusMissing: "Model not downloaded yet",
        prepareTimedOut: "Speech model took too long to load. Try again, or pick a smaller model.",
        permissionsSection: "Permissions",
        micNeeded: "Microphone access is required for dictation",
        listening: "Listening…",
        inserting: "Inserting…",
        holdLonger: "Hold a little longer to dictate",
        cancelled: "Dictation cancelled",
        privacyNote: "Audio is processed on this Mac only. Model downloads come from Hugging Face when you ask.",
        hudPreparingTitle: "Preparing dictation",
        hudPreparingSubtitle: "Loading the on-device speech model",
        hudPreparingHint: "Cancel if this takes too long · Esc also cancels",
        hudListeningTitle: "Dictating",
        hudListeningSubtitle: "Speak now",
        hudListeningLiveSubtitle: "Live transcript",
        hudListeningHint: "Release to insert · Esc to cancel",
        hudListeningHintToggle: "Press the shortcut again to insert · Esc to cancel",
        hudPreparingHintToggle: "Cancel if this takes too long · Esc also cancels",
        hudStop: "Stop",
        hudCancel: "Cancel",
        hudProcessingTitle: "Transcribing",
        hudProcessingSubtitle: "Turning your speech into text",
        hudProcessingHint: "Almost done — text will paste into the focused app",
        hudInsertingTitle: "Inserting",
        hudInsertingSubtitle: "Pasting into the focused app",
        hudInsertingHint: "Stay in the app you want the text to land in",
        hudWaitingForSpeech: "Waiting for speech…"
    )

    // Non-English locales reuse clear English until full translations land;
    // FeatureCatalogTests and locale coverage still require every case.
    static let ptBR = enUS
    static let tr = enUS
    static let ru = enUS
    static let es = enUS
    static let sk = enUS
    static let de = enUS
    static let fr = enUS
    static let it = enUS
    static let ja = enUS
    static let ko = enUS
    static let zhHans = enUS
    static let zhTW = enUS
    static let zhHK = enUS
    static let uk = enUS
}
