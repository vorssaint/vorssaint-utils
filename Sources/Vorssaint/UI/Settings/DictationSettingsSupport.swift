// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

// MARK: - Apple speech status protocol & view model

@MainActor
protocol DictationAppleSpeechStatusProviding: AnyObject {
    var objectWillChange: ObservableObjectPublisher { get }
    var installState: AppleSpeechEngine.InstallState { get }
    var usesLegacyRecognizer: Bool { get }
    func availability(for language: DictationLanguage) async -> DictationEngineAvailability
    func supportedLocaleIdentifiers() async -> [String]
    func startInstall()
    func cancelInstall()
    func speechPermission() -> DictationAuthorization?
    func requestSpeechPermission() async -> Bool
}

extension AppleSpeechEngine: DictationAppleSpeechStatusProviding {
    var usesLegacyRecognizer: Bool {
        if let route = Self.knownRoute(for: languageProvider()) { return route.backend == .speechRecognizer }
        return !Self.supportsAnalyzerAPI
    }
    func supportedLocaleIdentifiers() async -> [String] { await Self.supportedLocaleIdentifiers() }
    func speechPermission() -> DictationAuthorization? { usesLegacyRecognizer ? Self.speechAuthorization() : nil }
    func requestSpeechPermission() async -> Bool { await Self.requestSpeechAuthorization() }
}

@MainActor
final class DictationSettingsModel: ObservableObject {
    let models: WhisperModelStore?
    let appleSpeech: (any DictationAppleSpeechStatusProviding)?
    let corrector: (any DictationTextCorrector)?

    @Published private(set) var appleAvailability: DictationEngineAvailability?
    @Published private(set) var appleLocaleIdentifiers: [String] = []
    @Published private(set) var speechPermission: DictationAuthorization?
    @Published private(set) var correctorAvailability: DictationCorrectorAvailability = .unknown

    private var cancellables: Set<AnyCancellable> = []
    private var appleTask: Task<Void, Never>?
    private var appleLanguage: DictationLanguage = .automatic
    private var lastAppleState: AppleSpeechEngine.InstallState = .idle

    init(models: WhisperModelStore?, appleSpeech: (any DictationAppleSpeechStatusProviding)?, corrector: (any DictationTextCorrector)?) {
        self.models = models; self.appleSpeech = appleSpeech; self.corrector = corrector
        models?.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        appleSpeech?.objectWillChange.sink { [weak self] _ in
            guard let self else { return }
            self.objectWillChange.send()
            Task { @MainActor [weak self] in self?.appleStateChanged() }
        }.store(in: &cancellables)
        lastAppleState = appleSpeech?.installState ?? .idle
    }

    func refresh(language: DictationLanguage) {
        models?.refresh()
        correctorAvailability = corrector?.availability() ?? .unknown
        speechPermission = appleSpeech?.speechPermission()
        refreshApple(language: language)
    }

    func refreshApple(language: DictationLanguage) {
        if language != appleLanguage { appleAvailability = nil }
        appleLanguage = language; appleTask?.cancel()
        guard let appleSpeech else { appleAvailability = nil; appleLocaleIdentifiers = []; return }
        let loadLocales = appleLocaleIdentifiers.isEmpty
        appleTask = Task { [weak self] in
            let avail = await appleSpeech.availability(for: language)
            let locales = loadLocales ? await appleSpeech.supportedLocaleIdentifiers() : nil
            guard !Task.isCancelled, let self else { return }
            self.appleAvailability = avail
            if let locales { self.appleLocaleIdentifiers = locales }
            self.speechPermission = appleSpeech.speechPermission()
        }
    }

    private func appleStateChanged() {
        guard let cur = appleSpeech?.installState else { return }
        let prev = lastAppleState; lastAppleState = cur
        if case (.installing, .installing) = (prev, cur) { return }
        if prev != cur { refreshApple(language: appleLanguage) }
    }

    var appleStatus: DictationAppleStatus {
        DictationSettingsSupport.appleStatus(
            availability: appleAvailability, installState: appleSpeech?.installState ?? .idle,
            usesLegacyRecognizer: appleSpeech?.usesLegacyRecognizer ?? false)
    }

    var whisperPrompt: DictationWhisperPrompt {
        guard let models else { return .downloadOne }
        return DictationSettingsSupport.whisperPrompt(selectedID: models.selectedModelID, installedIDs: models.installedModelIDs)
    }

    func requestSpeechPermission() {
        guard let appleSpeech else { return }
        Task { [weak self] in _ = await appleSpeech.requestSpeechPermission(); self?.speechPermission = appleSpeech.speechPermission() }
    }
}

// MARK: - Presentation & pure decisions

enum DictationAppleStatus: Equatable, Sendable {
    case checking, ready(legacy: Bool), needsInstall(estimatedBytes: Int64?), installing(progress: Double), failed
    case unsupported(DictationUnsupportedReason)

    var showsInstallButton: Bool {
        if case .needsInstall = self { return true }
        return self == .failed
    }
}

enum DictationWhisperPrompt: Equatable, Sendable { case none, downloadOne, chooseOne, selectedMissing }

enum WhisperModelSort: String, CaseIterable, Equatable, Sendable {
    case recommended, size, accuracy, speed
}

struct DictationLanguageOption: Identifiable, Hashable { let id: String; let title: String }

enum DictationSettingsSupport {
    static let whisperLanguageCodes = [
        "af", "am", "ar", "as", "az", "ba", "be", "bg", "bn", "bo", "br", "bs", "ca", "cs", "cy",
        "da", "de", "el", "en", "es", "et", "eu", "fa", "fi", "fo", "fr", "gl", "gu", "ha", "haw",
        "he", "hi", "hr", "ht", "hu", "hy", "id", "is", "it", "ja", "ka", "kk", "km", "kn", "ko",
        "la", "lb", "ln", "lo", "lt", "lv", "mg", "mi", "mk", "ml", "mn", "mr", "ms", "mt", "my",
        "ne", "nl", "nn", "no", "oc", "pa", "pl", "ps", "pt", "ro", "ru", "sa", "sd", "si", "sk",
        "sl", "sn", "so", "sq", "sr", "su", "sv", "sw", "ta", "te", "tg", "th", "tk", "tl", "tr",
        "tt", "uk", "ur", "uz", "vi", "yi", "yo", "yue", "zh",
    ]

    static func appleStatus(availability: DictationEngineAvailability?, installState: AppleSpeechEngine.InstallState,
                            usesLegacyRecognizer: Bool) -> DictationAppleStatus {
        if case .installing(let p) = installState { return .installing(progress: clampedFraction(p)) }
        guard let availability else { return .checking }
        switch availability {
        case .available: return .ready(legacy: usesLegacyRecognizer)
        case .needsInstall(let bytes):
            if case .failed = installState { return .failed }
            return .needsInstall(estimatedBytes: bytes)
        case .installing(let p): return .installing(progress: clampedFraction(p))
        case .unsupported(let r): return .unsupported(r)
        }
    }

    static func appleStatusText(_ status: DictationAppleStatus, strings: DictationStrings, language: AppLanguage) -> String {
        switch status {
        case .checking: return strings.appleModelChecking
        case .ready: return strings.appleModelReady
        case .needsInstall: return strings.appleModelNeedsInstall
        case .installing(let p): return String(format: strings.appleInstallingFormat, percentText(p, language: language))
        case .failed: return strings.appleInstallFailed
        case .unsupported(let r): return unsupportedText(r, strings: strings, language: language)
        }
    }

    static func appleInstallTitle(_ status: DictationAppleStatus, strings: DictationStrings) -> String {
        if case .needsInstall(let bytes?) = status, bytes > 0 { return String(format: strings.appleInstallSizeFormat, fileSizeText(bytes)) }
        return strings.appleInstallButton
    }

    static func unsupportedText(_ reason: DictationUnsupportedReason, strings: DictationStrings, language: AppLanguage) -> String {
        switch reason {
        case .operatingSystemTooOld(let major): return String(format: strings.needsMacOSFormat, String(major))
        case .onDeviceRecognitionUnavailable: return strings.unsupportedOnDevice
        case .languageNotSupported(let id): return String(format: strings.unsupportedLanguageFormat, languageName(id, language: language))
        case .noModelSelected: return strings.unsupportedNoModel
        case .modelMissing: return strings.unsupportedModelMissing
        case .architectureNotSupported: return strings.unsupportedProcessor
        case .insufficientMemory: return strings.unsupportedMemory
        case .assetsUnavailable: return strings.unsupportedAssets
        case .cloudNotConfigured: return FeatureStrings.dictationCloud(language).errorNotConfigured
        }
    }

    static func compatibilityBadgeText(_ compat: WhisperModelCompatibility?, strings: DictationStrings) -> String {
        switch compat {
        case .recommended: return strings.badgeRecommended
        case .slow: return strings.badgeSlow
        case .incompatible: return strings.badgeIncompatible
        case .compatible, nil: return strings.badgeWorks
        }
    }

    static func compatibilityReasonText(_ compat: WhisperModelCompatibility?, strings: DictationStrings, language: AppLanguage) -> String? {
        guard case .slow(let reason)? = compat ?? nil else {
            guard case .incompatible(let reason)? = compat else { return nil }
            return reasonText(reason, strings: strings, language: language)
        }
        return reasonText(reason, strings: strings, language: language)
    }

    private static func reasonText(_ reason: WhisperModelCompatibilityReason, strings: DictationStrings, language: AppLanguage) -> String {
        switch reason {
        case .insufficientMemory(let req, let phys): return String(format: strings.reasonInsufficientMemoryFormat, fileSizeText(req), memorySizeText(phys))
        case .limitedMemory(let req, let phys): return String(format: strings.reasonLimitedMemoryFormat, fileSizeText(req), memorySizeText(phys))
        case .insufficientDiskSpace(let req, let avail): return String(format: strings.reasonDiskSpaceFormat, fileSizeText(req), fileSizeText(avail))
        case .unsupportedArchitecture: return strings.unsupportedProcessor
        case .operatingSystemTooOld(let major): return String(format: strings.needsMacOSFormat, String(major))
        case .limitedProcessor: return strings.reasonLimitedProcessor
        }
    }

    static func storeErrorText(_ error: WhisperModelStoreError, strings: DictationStrings) -> String {
        switch error {
        case .insufficientDiskSpace(let req, let avail): return String(format: strings.reasonDiskSpaceFormat, fileSizeText(req), fileSizeText(avail))
        case .sizeMismatch, .checksumMismatch, .unexpectedSize: return strings.downloadVerificationFailed
        case .httpStatus, .downloadFailed: return strings.downloadFailed
        case .storageUnavailable, .fileOperationFailed, .unknownModel: return strings.downloadStorageFailed
        }
    }

    static func whisperPrompt(selectedID: String?, installedIDs: Set<String>) -> DictationWhisperPrompt {
        if let selectedID { return installedIDs.contains(selectedID) ? .none : .selectedMissing }
        return installedIDs.isEmpty ? .downloadOne : .chooseOne
    }

    static func whisperPromptText(_ prompt: DictationWhisperPrompt, strings: DictationStrings) -> String? {
        switch prompt {
        case .none: return nil; case .downloadOne: return strings.modelsEmptyHint
        case .chooseOne: return strings.modelsNoneSelectedHint; case .selectedMissing: return strings.unsupportedModelMissing
        }
    }

    /// Every language the engine offers plus any already selected, by name. No selection means Automatic.
    static func languageOptions(engine: DictationEngineKind, appleLocaleIdentifiers: [String],
                                selected: [DictationLanguage], language: AppLanguage) -> [DictationLanguageOption] {
        var ids = (engine == .apple && !appleLocaleIdentifiers.isEmpty)
            ? Set(appleLocaleIdentifiers.compactMap { DictationLanguage(identifier: $0).languageCode }).sorted()
            : WhisperModelCatalog.languageIdentities()
        for saved in selected.compactMap(\.identifier) where !ids.contains(saved) { ids.append(saved) }
        return ids.map { DictationLanguageOption(id: $0, title: languageName($0, language: language)) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// Selection order is kept: the first is the primary language.
    static func toggling(_ option: DictationLanguage, in selected: [DictationLanguage]) -> [DictationLanguage] {
        selected.contains(option) ? selected.filter { $0 != option } : selected + [option]
    }

    /// The destination is the final row index, including when moving down the list.
    static func movingLanguage(_ choice: DictationLanguage, to index: Int,
                               in selected: [DictationLanguage]) -> [DictationLanguage] {
        guard let source = selected.firstIndex(of: choice) else { return selected }
        var result = selected
        result.remove(at: source)
        result.insert(choice, at: min(max(index, 0), result.count))
        return result
    }

    static func languagesText(_ languages: [DictationLanguage], language: AppLanguage) -> String {
        let names = languages.compactMap(\.identifier).map { languageName($0, language: language) }
        let formatter = ListFormatter()
        formatter.locale = language.formattingLocale()
        return formatter.string(from: names) ?? names.joined(separator: ", ")
    }

    static func languageName(_ id: String, language: AppLanguage) -> String {
        let locale = language.formattingLocale()
        let name = locale.localizedString(forIdentifier: id)
            ?? DictationLanguage(identifier: id).languageCode.flatMap { locale.localizedString(forLanguageCode: $0) } ?? id
        guard let first = name.first else { return id }
        return String(first).uppercased(with: locale) + name.dropFirst()
    }

    /// Why live transcription is off for this engine and model, or nil when it works.
    static func liveTranscriptionNote(engine: DictationEngineKind, selectedModel: WhisperModelDescriptor?,
                                      strings: DictationStrings,
                                      cloud: DictationCloudStrings = .enUS) -> String? {
        if engine == .cloud { return cloud.liveCloudUnsupported }
        guard engine == .whisper else { return nil }
        guard let selectedModel else { return strings.liveNeedsModel }
        return selectedModel.supportsStreaming ? nil : String(format: strings.liveUnsupportedFormat, selectedModel.displayName)
    }

    /// Whether a model matches the search: its name, id, family, summary, or any language it understands.
    static func modelMatches(_ model: WhisperModelDescriptor, benchmark: WhisperBenchmark? = nil,
                             query: String, language: AppLanguage) -> Bool {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return true }
        let fields = [model.displayName, model.id, model.family, model.summary]
            + [WhisperModelCatalog.vendor(of: model).brandName].compactMap { $0 }
            + model.languages
            + model.languages.map { languageName($0, language: language) }
        return fields.contains { $0.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    /// Orders catalog languages with the user's configured dictation languages and preferred system
    /// locales first, then the rest alphabetically by localized name.
    static func orderCatalogLanguages(_ supported: [String],
                                      dictationLanguages: [DictationLanguage],
                                      preferredIdentifiers: [String] = Locale.preferredLanguages,
                                      language: AppLanguage) -> [String] {
        let available = Set(supported)
        var ordered: [String] = []
        var seen = Set<String>()
        let prioritized = dictationLanguages.compactMap(WhisperModelCatalog.languageIdentity)
            + preferredIdentifiers.map(WhisperModelCatalog.languageIdentity)
        for code in prioritized where available.contains(code) && seen.insert(code).inserted {
            ordered.append(code)
        }
        let remaining = available.subtracting(seen).sorted {
            languageName($0, language: language).localizedStandardCompare(languageName($1, language: language)) == .orderedAscending
        }
        return ordered + remaining
    }

    /// The language used to rank models when sorting by accuracy.
    static func accuracyLanguage(filterLanguages: [String], dictationLanguages: [DictationLanguage]) -> String {
        filterLanguages.first ?? dictationLanguages.compactMap(WhisperModelCatalog.languageIdentity).first ?? "en"
    }

    static func includingActiveModel(_ matches: [WhisperModelDescriptor],
                                     active: WhisperModelDescriptor?) -> [WhisperModelDescriptor] {
        guard let active, !matches.contains(where: { $0.id == active.id }) else { return matches }
        return [active] + matches
    }

    /// Filters and sorts the speech catalog, matching T3 Code's `filterSpeechModels`.
    static func filterAndSortModels(_ models: [WhisperModelDescriptor],
                                    search: String,
                                    filterLanguages: [String],
                                    vendor: DictationModelVendor? = nil,
                                    downloadedOnly: Bool,
                                    sort: WhisperModelSort,
                                    accuracyLanguage: String,
                                    selectedID: String?,
                                    state: (String) -> WhisperModelInstallState,
                                    compatibilities: [String: WhisperModelCompatibility],
                                    benchmark: (WhisperModelDescriptor) -> WhisperBenchmark?,
                                    appLanguage: AppLanguage) -> [WhisperModelDescriptor] {
        let rankingLanguages = filterLanguages.map { DictationLanguage(identifier: $0) }
        let recommended = WhisperModelCatalog.ordered(
            models, languages: rankingLanguages, compatibilities: compatibilities, benchmark: benchmark)
        let ranks = Dictionary(uniqueKeysWithValues: recommended.enumerated().map { ($0.element.id, $0.offset) })

        func stateRank(_ model: WhisperModelDescriptor) -> Int {
            let installState = state(model.id)
            if installState == .installed && selectedID == model.id { return 0 }
            if installState == .installed { return 1 }
            if installState.isBusy { return 2 }
            return 3
        }

        let filtered = models.filter { model in
            filterLanguages.allSatisfy(model.languages.contains)
                && (vendor == nil || WhisperModelCatalog.vendor(of: model) == vendor)
                && (!downloadedOnly || state(model.id) == .installed)
                && modelMatches(model, benchmark: benchmark(model), query: search, language: appLanguage)
        }

        return filtered.sorted { left, right in
            let leftRank = ranks[left.id] ?? recommended.count
            let rightRank = ranks[right.id] ?? recommended.count
            let leftState = stateRank(left)
            let rightState = stateRank(right)
            switch sort {
            case .recommended:
                if leftState != rightState { return leftState < rightState }
                return leftRank < rightRank
            case .size:
                if left.sizeBytes != right.sizeBytes { return left.sizeBytes < right.sizeBytes }
                if leftState != rightState { return leftState < rightState }
                return leftRank < rightRank
            case .accuracy:
                let leftErr = benchmark(left)?.errorPercent[accuracyLanguage] ?? .infinity
                let rightErr = benchmark(right)?.errorPercent[accuracyLanguage] ?? .infinity
                if leftErr != rightErr { return leftErr < rightErr }
                if leftState != rightState { return leftState < rightState }
                return leftRank < rightRank
            case .speed:
                let leftSec = benchmark(left)?.secondsPer30s ?? .infinity
                let rightSec = benchmark(right)?.secondsPer30s ?? .infinity
                if leftSec != rightSec { return leftSec < rightSec }
                if leftState != rightState { return leftState < rightState }
                return leftRank < rightRank
            }
        }
    }

    // MARK: Vendors

    static func vendorName(_ vendor: DictationModelVendor, strings: DictationStrings) -> String {
        vendor.brandName ?? strings.modelVendorCommunity
    }

    /// The companies behind `vendors` for the company filter, each with how many models it made:
    /// alphabetical, community last.
    static func vendorChoices(_ vendors: [DictationModelVendor],
                              strings: DictationStrings) -> [(vendor: DictationModelVendor, count: Int)] {
        let counts = vendors.reduce(into: [DictationModelVendor: Int]()) { $0[$1, default: 0] += 1 }
        return counts.map { (vendor: $0.key, count: $0.value) }.sorted { left, right in
            if (left.vendor == .community) != (right.vendor == .community) { return right.vendor == .community }
            return vendorName(left.vendor, strings: strings)
                .localizedStandardCompare(vendorName(right.vendor, strings: strings)) == .orderedAscending
        }
    }

    /// For a model that can't understand every selected language: which ones it misses.
    static func unsupportedLanguagesText(_ model: WhisperModelDescriptor, languages: [DictationLanguage],
                                         strings: DictationStrings, language: AppLanguage) -> String? {
        let missing = languages.filter { !WhisperModelCatalog.supports(model, [$0]) }
        guard !missing.isEmpty else { return nil }
        return String(format: strings.reasonEnglishOnlyFormat, languagesText(missing, language: language))
    }

    static func languageNoteShowsEnglishOnly(engine: DictationEngineKind, selectedModel: WhisperModelDescriptor?, languages: [DictationLanguage]) -> Bool {
        guard engine == .whisper, let selectedModel else { return false }
        if languages.isEmpty { return !selectedModel.isMultilingual }
        return !WhisperModelCatalog.supports(selectedModel, languages)
    }

    static func correctorExplanation(_ availability: DictationCorrectorAvailability,
                                     strings: DictationStrings,
                                     cloud: DictationCloudStrings = .enUS) -> String? {
        switch availability {
        case .available: return nil
        case .appleIntelligenceDisabled: return strings.correctorIntelligenceOff
        case .deviceNotEligible: return strings.correctorNotEligible
        case .modelNotReady: return strings.correctorNotReady
        case .unsupportedOS: return strings.correctorOldMacOS
        case .unknown: return strings.correctorUnknown
        case .noLocalModel: return strings.correctorLocalChooseModel
        case .localRunnerMissing: return strings.correctorLocalHelperMissing
        case .cloudNotConfigured: return cloud.configurePrompt
        }
    }

    static func cloudProviderName(_ provider: CloudAIProvider, strings: DictationCloudStrings) -> String {
        provider.brandName ?? strings.customProviderName
    }

    static func cloudErrorText(_ error: CloudAIError, strings: DictationCloudStrings) -> String {
        switch error {
        case .notConfigured, .unsupportedProvider, .invalidModel:
            return strings.errorNotConfigured
        case .invalidBaseURL:
            return strings.errorInvalidBaseURL
        case .unauthorized:
            return strings.errorAuthFailed
        case .rateLimited:
            return strings.errorRateLimited
        case .serverError(_, let message?):
            return message.isEmpty ? strings.errorRequestFailed : message
        case .serverError, .responseTooLarge, .invalidResponse, .network, .cancelled:
            return strings.errorRequestFailed
        }
    }

    static func clampedFraction(_ value: Double) -> Double { value.isFinite ? min(1, max(0, value)) : 0 }
    static func percentText(_ fraction: Double, language: AppLanguage) -> String {
        clampedFraction(fraction).formatted(.percent.precision(.fractionLength(0)).locale(language.formattingLocale()))
    }
    /// "About 2 min left": the largest whole unit, in the app's language.
    static func remainingText(_ seconds: TimeInterval, strings: DictationStrings, language: AppLanguage) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .abbreviated; formatter.maximumUnitCount = 1
        formatter.allowedUnits = [.hour, .minute, .second]
        var calendar = Calendar.current; calendar.locale = language.formattingLocale(); formatter.calendar = calendar
        return String(format: strings.downloadRemainingFormat, formatter.string(from: max(seconds.rounded(), 1)) ?? "")
    }

    /// "3 minutes", in the app's language, or "Don't keep".
    static func keepLoadedText(_ option: DictationKeepLoaded, language: AppLanguage) -> String {
        if option == .never { return FeatureStrings.dictation(language).keepLoadedNever }
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full; formatter.allowedUnits = [.minute]
        var calendar = Calendar.current; calendar.locale = language.formattingLocale(); formatter.calendar = calendar
        return formatter.string(from: option.seconds) ?? option.rawValue
    }

    static func fileSizeText(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file) }
    static func memorySizeText(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .memory) }
}
