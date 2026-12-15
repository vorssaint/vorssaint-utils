// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

/// What the Dictation settings page shows and does, driven through fakes of
/// the services behind it.
enum DictationSettingsTests {
    static func run(_ suite: TestSuite) {
        appleStatus(suite)
        modelRows(suite)
        language(suite)
        options(suite)
        strings(suite)
        MainActor.assumeIsolated { viewModel(suite) }
    }

    // MARK: Fixtures

    static func descriptor(_ id: String, size: Int64 = 100_000_000, memory: Int64 = 300_000_000,
                           multilingual: Bool = true, quantization: WhisperQuantization = .none,
                           speed: Int, accuracy: Int) -> WhisperModelDescriptor {
        WhisperModelDescriptor(id: id, displayName: id.capitalized, fileName: "ggml-\(id).bin",
                               downloadURL: URL(string: "https://example.invalid/ggml-\(id).bin")!,
                               sizeBytes: size, sha256: String(repeating: "0", count: 64),
                               requiredMemoryBytes: memory, isMultilingual: multilingual,
                               quantization: quantization, speedRank: speed, accuracyRank: accuracy)
    }

    static let catalog = [
        descriptor("tiny", speed: 1, accuracy: 10),
        descriptor("base.en", multilingual: false, speed: 2, accuracy: 9),
        descriptor("turbo-q5", quantization: .q5_0, speed: 5, accuracy: 4),
        descriptor("large", size: 3_000_000_000, memory: 3_900_000_000, speed: 10, accuracy: 1),
    ]

    // MARK: Apple engine

    static func appleStatus(_ suite: TestSuite) {
        typealias S = DictationSettingsSupport
        suite.expect(S.appleStatus(availability: nil, activity: .idle, usesLegacyRecognizer: false) == .checking,
                     "the Apple status reads as checking until the engine answers")
        suite.expect(S.appleStatus(availability: .available, activity: .idle, usesLegacyRecognizer: true)
                        == .ready(legacy: true)
                     && S.appleStatus(availability: .available, activity: .idle, usesLegacyRecognizer: false)
                        == .ready(legacy: false),
                     "a ready engine says whether it is the older recognizer")
        suite.expect(S.appleStatus(availability: .needsInstall(estimatedBytes: 5), activity: .installing(progress: 0.4),
                                   usesLegacyRecognizer: false) == .installing(progress: 0.4)
                     && S.appleStatus(availability: nil, activity: .installing(progress: 7),
                                      usesLegacyRecognizer: false) == .installing(progress: 1),
                     "the app's own install shows its live, clamped progress first")
        suite.expect(S.appleStatus(availability: .needsInstall(estimatedBytes: 5), activity: .failed,
                                   usesLegacyRecognizer: false) == .failed
                     && S.appleStatus(availability: .available, activity: .failed,
                                      usesLegacyRecognizer: false) == .ready(legacy: false),
                     "a failed install shows until the model turns out ready after all")
        suite.expect(S.appleStatus(availability: .unsupported(.assetsUnavailable), activity: .idle,
                                   usesLegacyRecognizer: false) == .unsupported(.assetsUnavailable)
                     && S.appleStatus(availability: .installing(progress: 0.5), activity: .idle,
                                      usesLegacyRecognizer: false) == .installing(progress: 0.5),
                     "unsupported and system-driven installs pass through")
        suite.expect(DictationAppleStatus.needsInstall(estimatedBytes: nil).showsInstallButton
                     && DictationAppleStatus.failed.showsInstallButton
                     && !DictationAppleStatus.ready(legacy: true).showsInstallButton
                     && !DictationAppleStatus.unsupported(.onDeviceRecognitionUnavailable).showsInstallButton
                     && !DictationAppleStatus.installing(progress: 0.1).showsInstallButton,
                     "Install is offered only while the model is missing or its install failed")

        let english = DictationStrings.enUS
        let sized = S.appleInstallTitle(.needsInstall(estimatedBytes: 250_000_000), strings: english)
        suite.expect(sized.contains(S.fileSizeText(250_000_000)) && sized != english.appleInstallButton
                     && S.appleInstallTitle(.needsInstall(estimatedBytes: nil), strings: english)
                        == english.appleInstallButton
                     && S.appleInstallTitle(.failed, strings: english) == english.appleInstallButton,
                     "the install button names the download size when it is known")
        suite.expect(S.appleStatusText(.installing(progress: 0.42), strings: english, language: .enUS).contains("42"),
                     "installing shows a percentage")

        let reasons: [DictationUnsupportedReason] = [
            .operatingSystemTooOld(minimumMajorVersion: 26), .onDeviceRecognitionUnavailable,
            .languageNotSupported("it-IT"), .noModelSelected, .modelMissing, .architectureNotSupported,
            .insufficientMemory, .assetsUnavailable,
        ]
        for language in AppLanguage.allCases {
            let strings = FeatureStrings.dictation(language)
            let texts = reasons.map { S.unsupportedText($0, strings: strings, language: language) }
            suite.expect(Set(texts).count == reasons.count && texts.allSatisfy { !$0.isEmpty && !$0.contains("%") },
                         "every unsupported reason has its own filled-in explanation in \(language)")
            suite.expect(texts[0].contains("26"), "the macOS requirement names the version in \(language)")
        }
        suite.expect(S.unsupportedText(.languageNotSupported("it-IT"), strings: english, language: .enUS)
                        .contains("Italian"),
                     "an unsupported language is named, not shown as a code")

        suite.expect(S.showsSpeechPermission(engine: .apple, status: .notDetermined)
                     && !S.showsSpeechPermission(engine: .apple, status: .notRequired)
                     && !S.showsSpeechPermission(engine: .whisper, status: .denied),
                     "Speech Recognition is asked for only by Apple's older recognizer")
    }

    // MARK: Whisper models

    static func modelRows(_ suite: TestSuite) {
        typealias S = DictationSettingsSupport
        let english = DictationStrings.enUS
        suite.expect(S.meterLevel(rank: 1, worstRank: 10) == 5 && S.meterLevel(rank: 10, worstRank: 10) == 1
                     && S.meterLevel(rank: 5, worstRank: 10) == 3 && S.meterLevel(rank: 99, worstRank: 10) == 1
                     && S.meterLevel(rank: 1, worstRank: 1) == 5,
                     "ranks become five-step meters with the best rank full")

        let statuses: [String: DictationModelInstallStatus] = [
            "tiny": .installed,
            "base.en": .downloading(progress: 0.5),
            "turbo-q5": .failed(.network),
        ]
        let compatibilities: [String: WhisperModelCompatibility] = [
            "tiny": .compatible,
            "base.en": .recommended,
            "turbo-q5": .slow(.limitedProcessor),
            "large": .incompatible(.insufficientMemory(requiredBytes: 3_900_000_000, physicalBytes: 8_589_934_592)),
        ]
        let rows = S.modelRows(catalog: catalog, statuses: statuses, compatibilities: compatibilities,
                               selectedID: "tiny", strings: english, language: .enUS)
        let byID = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        suite.expect(rows.map(\.id) == catalog.map(\.id), "model rows keep the catalog's order")
        suite.expect(byID["tiny"]?.isSelected == true && byID["tiny"]?.canDownload == false
                     && byID["tiny"]?.badge == .works && byID["tiny"]?.speedLevel == 5,
                     "the installed, selected model is in use and not offered again")
        suite.expect(byID["base.en"]?.badge == .recommended && byID["base.en"]?.canDownload == false
                     && byID["base.en"]?.languagesText == english.modelEnglishOnly
                     && byID["base.en"]?.isSelected == false,
                     "a model downloading is busy and an English-only one says so")
        suite.expect(byID["turbo-q5"]?.badge == .slow && byID["turbo-q5"]?.canDownload == true
                     && byID["turbo-q5"]?.isCompressed == true
                     && byID["turbo-q5"]?.reasonText == english.reasonLimitedProcessor,
                     "a slow model after a failed download can be downloaded again, with its reason")
        let large = byID["large"]
        suite.expect(large?.badge == .incompatible && large?.canDownload == false
                     && large?.accuracyLevel == 5 && large?.speedLevel == 1
                     && large?.reasonText?.contains(S.fileSizeText(3_900_000_000)) == true
                     && large?.reasonText?.contains(S.memorySizeText(8_589_934_592)) == true,
                     "a model this Mac cannot run is not offered and says how much memory it needs")
        suite.expect(large?.sizeText.contains(S.fileSizeText(3_000_000_000)) == true
                     && large?.memoryText.contains(S.fileSizeText(3_900_000_000)) == true,
                     "each row shows its size on disk and the memory it needs")
        let stale = S.modelRows(catalog: catalog, statuses: [:], compatibilities: [:], selectedID: "tiny",
                                strings: english, language: .enUS)
        suite.expect(stale.allSatisfy { !$0.isSelected && $0.canDownload && $0.badge == .works },
                     "a selection whose file is gone is not shown in use, and unknown verdicts do not block")

        suite.expect(S.whisperPrompt(selectedID: nil, statuses: [:]) == .downloadOne
                     && S.whisperPrompt(selectedID: nil, statuses: ["tiny": .installed]) == .chooseOne
                     && S.whisperPrompt(selectedID: "large", statuses: ["tiny": .installed]) == .selectedMissing
                     && S.whisperPrompt(selectedID: "tiny", statuses: ["tiny": .installed]) == .none
                     && S.whisperPrompt(selectedID: nil, statuses: ["tiny": .downloading(progress: 0.2)])
                        == .downloadOne,
                     "the Whisper section asks for a model until one is downloaded and in use")
        suite.expect(S.whisperPromptText(.none, strings: english) == nil
                     && S.whisperPromptText(.downloadOne, strings: english) == english.modelsEmptyHint
                     && S.whisperPromptText(.chooseOne, strings: english) == english.modelsNoneSelectedHint
                     && S.whisperPromptText(.selectedMissing, strings: english) == english.unsupportedModelMissing,
                     "each Whisper prompt has its own words")

        let failures: [DictationModelDownloadFailure] = [
            .insufficientDiskSpace(requiredBytes: 2_000_000_000, availableBytes: 1_000_000_000),
            .verificationFailed, .network, .storage,
        ]
        let failureTexts = failures.map { S.downloadFailureText($0, strings: english) }
        suite.expect(Set(failureTexts).count == failures.count
                     && failureTexts[0].contains(S.fileSizeText(2_000_000_000))
                     && failureTexts[0].contains(S.fileSizeText(1_000_000_000)),
                     "each download failure explains itself, a full disk with both sizes")
        suite.expect(S.badge(for: nil) == .works && S.badge(for: .recommended) == .recommended
                     && S.compatibilityReason(.compatible) == nil
                     && S.compatibilityReason(.incompatible(.unsupportedArchitecture)) == .unsupportedArchitecture,
                     "verdicts map to badges and reasons")
        suite.expect(DictationModelInstallStatus.verifying.isBusy
                     && !DictationModelInstallStatus.failed(.network).isBusy,
                     "only a download or its check counts as busy")
    }

    // MARK: Language

    static func language(_ suite: TestSuite) {
        typealias S = DictationSettingsSupport
        let english = DictationStrings.enUS
        let whisper = S.languageOptions(engine: .whisper, appleLocaleIdentifiers: ["it-IT"], current: .automatic,
                                        strings: english, language: .enUS)
        suite.expect(whisper.first?.id == "auto" && whisper.first?.title == english.languageAutomatic
                     && whisper.count == S.whisperLanguageCodes.count + 1
                     && Set(whisper.map(\.id)).count == whisper.count,
                     "Whisper offers Automatic and every language it knows, once each")
        let titles = whisper.dropFirst().map(\.title)
        suite.expect(titles == titles.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                     && titles.contains("English") && titles.contains("Italian"),
                     "languages are listed by name, alphabetically")
        let apple = S.languageOptions(engine: .apple, appleLocaleIdentifiers: ["it-IT", "en-US", "en-GB"],
                                      current: DictationLanguage(identifier: "fr-CA"),
                                      strings: english, language: .enUS)
        suite.expect(apple.map(\.id).sorted() == ["auto", "en", "fr-CA", "it"],
                     "Apple's engine lists only the languages it has, plus the saved choice")
        let appleUnknown = S.languageOptions(engine: .apple, appleLocaleIdentifiers: [], current: .automatic,
                                             strings: english, language: .enUS)
        suite.expect(appleUnknown.count == whisper.count,
                     "until Apple's locales are known, every language is listed")
        suite.expect(S.languageName("it", language: .it) == "Italiano"
                     && S.languageName("fr", language: .fr) == "Français",
                     "language names follow the app's language and start with a capital")

        let englishModel = catalog[1]
        let multilingual = catalog[0]
        suite.expect(S.languageNoteShowsEnglishOnly(engine: .whisper, selectedModel: englishModel,
                                                    language: DictationLanguage(identifier: "it"))
                     && S.languageNoteShowsEnglishOnly(engine: .whisper, selectedModel: englishModel, language: .automatic)
                     && !S.languageNoteShowsEnglishOnly(engine: .whisper, selectedModel: englishModel,
                                                        language: DictationLanguage(identifier: "en-GB"))
                     && !S.languageNoteShowsEnglishOnly(engine: .whisper, selectedModel: multilingual,
                                                        language: DictationLanguage(identifier: "it"))
                     && !S.languageNoteShowsEnglishOnly(engine: .apple, selectedModel: englishModel,
                                                        language: DictationLanguage(identifier: "it")),
                     "an English-only Whisper model warns whenever the language may not be English")
    }

    // MARK: Correction and recording length

    static func options(_ suite: TestSuite) {
        typealias S = DictationSettingsSupport
        let unavailable: [DictationCorrectorAvailability] = [
            .appleIntelligenceDisabled, .deviceNotEligible, .modelNotReady, .unsupportedOS, .unknown,
        ]
        for language in AppLanguage.allCases {
            let strings = FeatureStrings.dictation(language)
            let texts = unavailable.compactMap { S.correctorExplanation($0, strings: strings) }
            suite.expect(S.correctorExplanation(.available, strings: strings) == nil
                         && texts.count == unavailable.count && Set(texts).count == texts.count,
                         "correction is greyed with its own reason whenever it cannot run (\(language))")
        }

        let range = DictationPreferences.maxRecordingSecondsRange
        let defaults = S.maxDurationOptions(current: DictationPreferences.defaultMaxRecordingSeconds)
        suite.expect(defaults == S.maxDurationChoices
                     && defaults.contains(DictationPreferences.defaultMaxRecordingSeconds)
                     && defaults.allSatisfy { range.contains($0) },
                     "the recording limits offered are valid and include the default")
        suite.expect(S.maxDurationOptions(current: 90).contains(90)
                     && S.maxDurationOptions(current: 100_000).last == range.upperBound
                     && S.maxDurationOptions(current: 1).first == range.lowerBound
                     && S.maxDurationOptions(current: 0) == S.maxDurationChoices,
                     "a saved limit stays listed, clamped to the allowed range")
        for (stored, used) in [(100_000, range.upperBound), (1, range.lowerBound), (0, 120), (-5, 120), (90, 90)] {
            let shown = S.selectedMaxDuration(stored: stored)
            let preferences = DictationPreferences.load(boolFor: { _ in false }, stringFor: { _ in nil },
                                                        integerFor: { _ in stored })
            suite.expect(shown == used && Int(preferences.maxRecordingDuration) == shown
                         && S.maxDurationOptions(current: stored).contains(shown),
                         "a stored limit of \(stored) shows as the \(used) seconds dictations use")
        }
        let short = S.durationText(seconds: 30, language: .enUS)
        let long = S.durationText(seconds: 120, language: .enUS)
        suite.expect(short.contains("30") && long.contains("2") && short != long
                     && S.durationText(seconds: 120, language: .it) != long,
                     "recording limits read as durations in the app's language")
        suite.expect(S.percentText(0.425, language: .enUS).contains("42")
                     && S.percentText(.nan, language: .enUS).contains("0")
                     && S.percentText(3, language: .enUS).contains("100"),
                     "percentages are clamped and whole")
    }

    // MARK: Strings

    static func strings(_ suite: TestSuite) {
        let english = DictationStrings.enUS
        let englishValues = values(english)
        let formats: [(String, (DictationStrings) -> String, Int)] = [
            ("appleInstallSizeFormat", \.appleInstallSizeFormat, 1),
            ("appleInstallingFormat", \.appleInstallingFormat, 1),
            ("needsMacOSFormat", \.needsMacOSFormat, 1),
            ("unsupportedLanguageFormat", \.unsupportedLanguageFormat, 1),
            ("modelSizeFormat", \.modelSizeFormat, 1),
            ("modelMemoryFormat", \.modelMemoryFormat, 1),
            ("downloadingFormat", \.downloadingFormat, 1),
            ("deleteConfirmTitleFormat", \.deleteConfirmTitleFormat, 1),
            ("reasonInsufficientMemoryFormat", \.reasonInsufficientMemoryFormat, 2),
            ("reasonLimitedMemoryFormat", \.reasonLimitedMemoryFormat, 2),
            ("reasonDiskSpaceFormat", \.reasonDiskSpaceFormat, 2),
        ]
        for language in AppLanguage.allCases {
            let strings = FeatureStrings.dictation(language)
            let all = values(strings)
            suite.expect(all.count == englishValues.count && all.allSatisfy { !$0.value.isEmpty },
                         "every dictation string is filled in for \(language)")
            suite.expect(all.values.allSatisfy { !$0.contains("\u{2014}") && !$0.contains("...") },
                         "dictation strings use no em dash and the ellipsis character in \(language)")
            for (name, format, count) in formats {
                let text = format(strings)
                let arguments = ["⟦A⟧", "⟦B⟧"].prefix(count).map { $0 as CVarArg }
                let filled = String(format: text, arguments: Array(arguments))
                suite.expect(TestFormat.parse(text)?.arguments.count == count
                             && ["⟦A⟧", "⟦B⟧"].prefix(count).allSatisfy { filled.contains($0) },
                             "\(name) takes \(count) value(s) in \(language)")
            }
            if language != .enUS {
                let translated = ["engineAppleCaption", "engineWhisperCaption", "appleLegacyCaption",
                                  "modelsEmptyHint", "correctionCaption", "permissionsCaption",
                                  "languageEnglishOnlyNote", "deleteConfirmMessage"]
                suite.expect(translated.allSatisfy { all[$0] != englishValues[$0] },
                             "dictation settings are translated for \(language)")
            }
            suite.expect(strings.correctionToggle.contains("Apple") && strings.engineWhisper.contains("Whisper"),
                         "product names stay recognizable in \(language)")
        }
    }

    private static func values(_ strings: DictationStrings) -> [String: String] {
        var result: [String: String] = [:]
        for child in Mirror(reflecting: strings).children {
            if let label = child.label, let value = child.value as? String { result[label] = value }
        }
        return result
    }

    // MARK: View model

    @MainActor
    static func viewModel(_ suite: TestSuite) {
        let store = FakeModelStore(catalog: catalog)
        let apple = FakeAppleSpeech()
        let corrector = FakeCorrector()
        let model = DictationSettingsModel(models: store, appleSpeech: apple, corrector: corrector)
        var changes = 0
        let watcher = model.objectWillChange.sink { _ in changes += 1 }
        defer { watcher.cancel() }

        suite.expect(model.appleStatus == .checking && model.correctorAvailability == .unknown,
                     "before refreshing, the page shows Apple's model as checking")
        model.refresh(language: DictationLanguage(identifier: "it"))
        suite.expect(store.refreshes == 1 && model.correctorAvailability == .modelNotReady
                     && model.speechPermission == .notDetermined,
                     "refreshing rereads the store, the corrector and the permission")
        spin(until: { model.appleAvailability != nil })
        suite.expect(model.appleAvailability == .needsInstall(estimatedBytes: 42)
                     && apple.askedLanguages.last == DictationLanguage(identifier: "it")
                     && model.appleLocaleIdentifiers == ["en-US", "it-IT"],
                     "the Apple engine is asked about the chosen language and its locales")

        let before = changes
        store.objectWillChange.send()
        suite.expect(changes == before + 1, "a store change redraws the page")

        apple.installActivity = .installing(progress: 0.3)
        apple.objectWillChange.send()
        suite.expect(model.appleStatus == .installing(progress: 0.3),
                     "the app's install progress shows as soon as it is published")
        spin(until: { false }, for: 0.1)
        apple.availabilityAnswer = .available
        apple.installActivity = .idle
        apple.objectWillChange.send()
        spin(until: { model.appleAvailability == .available })
        suite.expect(model.appleStatus == .ready(legacy: false),
                     "the end of an install asks the engine again")

        model.installAppleModel()
        model.cancelAppleInstall()
        suite.expect(apple.installs == 1 && apple.cancels == 1, "install and cancel reach the engine")

        model.download("large")
        model.cancelDownload("large")
        model.select("tiny")
        model.delete("tiny")
        suite.expect(store.calls == ["download large", "cancel large", "select tiny", "delete tiny"],
                     "model actions reach the store")

        store.statuses["tiny"] = .installed
        store.selectedModelID = "tiny"
        suite.expect(model.whisperPrompt == .none && model.selectedModel?.id == "tiny"
                     && model.modelRows(language: .automatic, strings: .enUS, appLanguage: .enUS)
                        .first { $0.id == "tiny" }?.isSelected == true,
                     "rows and prompts read the store's current state")

        model.requestSpeechPermission()
        spin(until: { model.speechPermission == .authorized })
        suite.expect(apple.permissionRequests == 1 && model.speechPermission == .authorized,
                     "asking for Speech Recognition rereads its state")

        // Quick language changes never show another language's status.
        let quick = FakeAppleSpeech()
        quick.answers = ["it": .available, "fr": .unsupported(.languageNotSupported("fr")),
                         "de": .needsInstall(estimatedBytes: 7)]
        quick.slowLanguages = ["fr"]
        let switching = DictationSettingsModel(models: nil, appleSpeech: quick, corrector: nil)
        switching.refreshApple(language: DictationLanguage(identifier: "it"))
        spin(until: { switching.appleAvailability == .available })
        switching.refreshApple(language: DictationLanguage(identifier: "fr"))
        suite.expect(switching.appleAvailability == nil && switching.appleStatus == .checking,
                     "a new language shows the check under way, not the previous language's status")
        switching.refreshApple(language: DictationLanguage(identifier: "de"))
        spin(until: { switching.appleAvailability != nil })
        spin(until: { false }, for: 0.4)
        suite.expect(switching.appleAvailability == .needsInstall(estimatedBytes: 7),
                     "the last language chosen wins over a slower answer for the one before")
        switching.refreshApple(language: DictationLanguage(identifier: "de"))
        suite.expect(switching.appleAvailability == .needsInstall(estimatedBytes: 7),
                     "checking the same language again keeps its status shown")

        let empty = DictationSettingsModel(models: nil, appleSpeech: nil, corrector: nil)
        empty.refresh(language: .automatic)
        suite.expect(empty.appleStatus == .checking && empty.whisperPrompt == .downloadOne
                     && empty.modelRows(language: .automatic, strings: .enUS, appLanguage: .enUS).isEmpty
                     && empty.correctorAvailability == .unknown && empty.speechPermission == .notRequired,
                     "without services the page draws with nothing to list")
    }

    @MainActor
    private static func spin(until condition: () -> Bool, for seconds: TimeInterval = 2) {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition() && Date() < deadline {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
    }
}

// MARK: - Fakes

@MainActor
private final class FakeModelStore: DictationModelListing {
    let objectWillChange = ObservableObjectPublisher()
    let catalog: [WhisperModelDescriptor]
    var selectedModelID: String?
    var statuses: [String: DictationModelInstallStatus] = [:]
    var refreshes = 0
    var calls: [String] = []

    init(catalog: [WhisperModelDescriptor]) {
        self.catalog = catalog
    }

    func installStatus(for id: String) -> DictationModelInstallStatus { statuses[id] ?? .notInstalled }
    func compatibilities(language: DictationLanguage) -> [String: WhisperModelCompatibility] { [:] }
    func refresh() { refreshes += 1 }
    func select(_ id: String?) { calls.append("select \(id ?? "none")") }
    func startDownload(_ id: String) { calls.append("download \(id)") }
    func cancelDownload(_ id: String) { calls.append("cancel \(id)") }
    func delete(_ id: String) { calls.append("delete \(id)") }
}

@MainActor
private final class FakeAppleSpeech: DictationAppleSpeechStatusProviding {
    let objectWillChange = ObservableObjectPublisher()
    var installActivity: DictationAppleInstallActivity = .idle
    let usesLegacyRecognizer = false
    var availabilityAnswer: DictationEngineAvailability = .needsInstall(estimatedBytes: 42)
    /// Answers by language identifier, before `availabilityAnswer`.
    var answers: [String: DictationEngineAvailability] = [:]
    /// Languages whose answer takes a while.
    var slowLanguages: Set<String> = []
    var permission: DictationSpeechPermissionStatus = .notDetermined
    var askedLanguages: [DictationLanguage] = []
    var installs = 0
    var cancels = 0
    var permissionRequests = 0

    func availability(for language: DictationLanguage) async -> DictationEngineAvailability {
        askedLanguages.append(language)
        let identifier = language.identifier ?? ""
        if slowLanguages.contains(identifier) { try? await Task.sleep(nanoseconds: 300_000_000) }
        return answers[identifier] ?? availabilityAnswer
    }

    func supportedLocaleIdentifiers() async -> [String] { ["en-US", "it-IT"] }
    func startInstall() { installs += 1 }
    func cancelInstall() { cancels += 1 }
    func speechPermission() -> DictationSpeechPermissionStatus { permission }

    func requestSpeechPermission() async -> Bool {
        permissionRequests += 1
        permission = .authorized
        return true
    }
}

private final class FakeCorrector: DictationTextCorrector {
    func availability() -> DictationCorrectorAvailability { .modelNotReady }
    func correct(_ text: String, language: DictationLanguage, appName: String?) async throws -> String { text }
}
