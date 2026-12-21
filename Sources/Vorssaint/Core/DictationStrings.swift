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
        case .nl: return .nl
        case .ptBR: return .ptBR
        case .tr: return .tr
        case .ru: return .ru
        case .es: return .es
        case .sk: return .sk
        case .cs: return .cs
        case .de: return .de
        case .fr: return .fr
        case .it: return .it
        case .ja: return .ja
        case .ko: return .ko
        case .zhHans: return .zhHans
        case .zhTW: return .zhTW
        case .zhHK: return .zhHK
        case .uk: return .uk
        case .ca: return .ca
        }
    }
}

extension DictationFeatureStrings {
    static let enUS = DictationFeatureStrings(
        pageTitle: "Dictation",
        hubDescription: "Use a shortcut to speak and paste offline speech-to-text into the focused app",
        settingsIntro: "Dictation turns your speech into text on this Mac and pastes it into the focused app. Models run entirely on-device; nothing is uploaded. Slower Macs may feel laggy or struggle with larger models.",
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
        modelBaseEnDetail: "Best default for English; faster and sharper than multilingual Base",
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
        hudProcessingHint: "Almost done. Text will paste into the focused app",
        hudInsertingTitle: "Inserting",
        hudInsertingSubtitle: "Pasting into the focused app",
        hudInsertingHint: "Stay in the app you want the text to land in",
        hudWaitingForSpeech: "Waiting for speech…"
    )

    static let nl = DictationFeatureStrings(
        pageTitle: "Dicteren",
        hubDescription: "Gebruik een sneltoets om te spreken en offline spraak-naar-tekst in de actieve app te plakken",
        settingsIntro: "Dicteren zet je spraak om in tekst op deze Mac en plakt deze in de actieve app. Modellen draaien volledig op het apparaat; er wordt niets geüpload. Oudere Macs kunnen trager aanvoelen of moeite hebben met grotere modellen.",
        shortcutSection: "Sneltoets",
        shortcutToggle: "Sneltoets voor dicteren inschakelen",
        activationSection: "Activering",
        activationCaption: "Kies hoe de sneltoets het dicteren start en stopt.",
        activationHold: "Ingedrukt houden om te dicteren",
        activationHoldDetail: "Houd de sneltoets ingedrukt terwijl je spreekt. Laat los om de tekst in te voegen.",
        activationToggle: "Nogmaals drukken om te stoppen",
        activationToggleDetail: "Druk eenmaal om te luisteren. Druk nogmaals om te stoppen en in te voegen. Escape annuleert.",
        transcriptSection: "Transcript",
        automaticPunctuation: "Automatische interpunctie",
        automaticPunctuationCaption: "Behoud punten, komma’s en vraagtekens in de geplakte tekst. Schakel uit voor alleen losse woorden.",
        modelSection: "Spraakmodellen",
        modelCaption: "Download de gewenste modellen en kies daarna welk model dicteren gebruikt. WhisperKit werkt alleen op Apple Silicon.",
        modelEnglishSection: "Alleen Engels (aanbevolen voor Engels)",
        modelEnglishCaption: "Gespecialiseerde Engelse modellen zijn sneller en nauwkeuriger dan meertalige modellen van dezelfde grootte. Kies deze wanneer je in het Engels dicteert.",
        modelMultilingualSection: "Meertalig",
        modelMultilingualCaption: "Gebruik deze wanneer je in andere talen dan Engels dicteert. Ze zijn trager dan alleen-Engelse modellen van dezelfde grootte.",
        modelEnglishBadge: "Alleen Engels · sneller",
        modelMultilingualBadge: "Meertalig",
        modelRecommendedBadge: "Aanbevolen",
        modelTinyEn: "Tiny Engels",
        modelBaseEn: "Base Engels",
        modelSmallEn: "Small Engels",
        modelMediumEn: "Medium Engels",
        modelTiny: "Tiny",
        modelBase: "Base",
        modelSmall: "Small",
        modelMedium: "Medium",
        modelLargeTurbo: "Large Turbo",
        modelLarge: "Large",
        modelTinyEnDetail: "Snelste Engelse dicteeroptie; lichtere nauwkeurigheid",
        modelBaseEnDetail: "Beste standaard voor Engels; sneller en scherper dan meertalig Base",
        modelSmallEnDetail: "Hogere Engelse nauwkeurigheid; nog steeds sneller dan meertalig Small",
        modelMediumEnDetail: "Sterkste alleen-Engelse optie vóór grote meertalige modellen",
        modelTinyDetail: "Snelste meertalige optie; lichtere nauwkeurigheid",
        modelBaseDetail: "Gebalanceerde meertalige snelheid en nauwkeurigheid",
        modelSmallDetail: "Nauwkeurigere meertalige transcripten; trager dan Small Engels",
        modelMediumDetail: "Hogere meertalige nauwkeurigheid; vereist meer schijfruimte en geheugen",
        modelLargeTurboDetail: "Beste meertalige verhouding tussen snelheid en nauwkeurigheid op Apple Silicon",
        modelLargeDetail: "Gecomprimeerde large-v3 voor maximale meertalige nauwkeurigheid in een kleinere download",
        modelEnglishOnlyWarning: "Dit model begrijpt alleen Engels. Kies een meertalig model om in andere talen te dicteren.",
        modelUse: "Gebruiken",
        modelInUse: "In gebruik",
        modelDownloaded: "Gedownload",
        modelNotDownloaded: "Niet gedownload",
        downloadModel: "Downloaden",
        downloadingModel: "Downloaden…",
        prepareModel: "Laden en voorverwarmen",
        clearModels: "Gedownloade modellen verwijderen",
        modelsCleared: "Spraakmodellen verwijderd",
        modelReady: "Spraakmodel gereed",
        modelNeeded: "Download eerst een spraakmodel in de dicteerinstellingen",
        modelDownloading: "Spraakmodel downloaden…",
        modelLoading: "Spraakmodel laden…",
        modelStatusReady: "Model gereed op deze Mac",
        modelStatusMissing: "Model nog niet gedownload",
        prepareTimedOut: "Het laden van het spraakmodel duurde te lang. Probeer opnieuw of kies een kleiner model.",
        permissionsSection: "Bevoegdheden",
        micNeeded: "Microfoontoegang is vereist om te dicteren",
        listening: "Luisteren…",
        inserting: "Invoegen…",
        holdLonger: "Houd iets langer ingedrukt om te dicteren",
        cancelled: "Dicteren geannuleerd",
        privacyNote: "Audio wordt alleen op deze Mac verwerkt. Modellen worden op jouw verzoek via Hugging Face gedownload.",
        hudPreparingTitle: "Dicteren voorbereiden",
        hudPreparingSubtitle: "Spraakmodel op het apparaat laden",
        hudPreparingHint: "Annuleer als dit te lang duurt · Esc annuleert ook",
        hudListeningTitle: "Aan het dicteren",
        hudListeningSubtitle: "Spreek nu",
        hudListeningLiveSubtitle: "Live transcript",
        hudListeningHint: "Laat los om in te voegen · Esc om te annuleren",
        hudListeningHintToggle: "Druk nogmaals op de sneltoets om in te voegen · Esc om te annuleren",
        hudPreparingHintToggle: "Annuleer als dit te lang duurt · Esc annuleert ook",
        hudStop: "Stop",
        hudCancel: "Annuleer",
        hudProcessingTitle: "Transcriberen",
        hudProcessingSubtitle: "Je spraak omzetten in tekst",
        hudProcessingHint: "Bijna klaar. De tekst wordt in de actieve app geplakt",
        hudInsertingTitle: "Invoegen",
        hudInsertingSubtitle: "Plakken in de actieve app",
        hudInsertingHint: "Blijf in de app waar de tekst moet verschijnen",
        hudWaitingForSpeech: "Wachten op spraak…"
    )

    // Non-English locales reuse clear English until full translations land;
    // FeatureCatalogTests and locale coverage still require every case.
    static let ptBR = enUS
    static let tr = enUS
    static let ru = enUS
    static let es = enUS
    static let sk = enUS
    static let cs = enUS
    static let de = enUS
    static let fr = enUS
    static let it = enUS
    static let ja = enUS
    static let ko = enUS
    static let zhHans = enUS
    static let zhTW = enUS
    static let zhHK = enUS
    static let uk = enUS
    static let ca = enUS
}
