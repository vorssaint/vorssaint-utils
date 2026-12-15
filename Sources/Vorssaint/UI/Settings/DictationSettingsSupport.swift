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
        if #available(macOS 26.0, *) { return false }
        return true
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

struct DictationLanguageOption: Identifiable, Hashable { let id: String; let title: String }

enum DictationSettingsSupport {
    static let meterSteps = 5
    static let maxDurationChoices = [30, 60, 120, 300, 600]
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

    static func compatibilityReasonText(_ compat: WhisperModelCompatibility?, strings: DictationStrings) -> String? {
        guard case .slow(let reason)? = compat ?? nil else {
            guard case .incompatible(let reason)? = compat else { return nil }
            return reasonText(reason, strings: strings)
        }
        return reasonText(reason, strings: strings)
    }

    private static func reasonText(_ reason: WhisperModelCompatibilityReason, strings: DictationStrings) -> String {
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

    static func meterLevel(rank: Int, worstRank: Int) -> Int {
        guard worstRank > 1 else { return meterSteps }
        return meterSteps - Int((Double(min(max(rank, 1), worstRank) - 1) / Double(worstRank - 1) * Double(meterSteps - 1)).rounded())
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

    static func languageOptions(engine: DictationEngineKind, appleLocaleIdentifiers: [String],
                                current: DictationLanguage, strings: DictationStrings, language: AppLanguage) -> [DictationLanguageOption] {
        var ids = (engine == .apple && !appleLocaleIdentifiers.isEmpty)
            ? Set(appleLocaleIdentifiers.compactMap { DictationLanguage(identifier: $0).languageCode }).sorted()
            : whisperLanguageCodes
        if let saved = current.identifier, !ids.contains(saved) { ids.append(saved) }
        let named = ids.map { DictationLanguageOption(id: $0, title: languageName($0, language: language)) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        return [DictationLanguageOption(id: DictationLanguage.automaticStorageValue, title: strings.languageAutomatic)] + named
    }

    static func languageName(_ id: String, language: AppLanguage) -> String {
        let locale = language.formattingLocale()
        let name = locale.localizedString(forIdentifier: id)
            ?? DictationLanguage(identifier: id).languageCode.flatMap { locale.localizedString(forLanguageCode: $0) } ?? id
        guard let first = name.first else { return id }
        return String(first).uppercased(with: locale) + name.dropFirst()
    }

    static func languageNoteShowsEnglishOnly(engine: DictationEngineKind, selectedModel: WhisperModelDescriptor?, language: DictationLanguage) -> Bool {
        engine == .whisper && selectedModel?.isMultilingual == false && language.languageCode != "en"
    }

    static func correctorExplanation(_ availability: DictationCorrectorAvailability, strings: DictationStrings) -> String? {
        switch availability {
        case .available: return nil
        case .appleIntelligenceDisabled: return strings.correctorIntelligenceOff
        case .deviceNotEligible: return strings.correctorNotEligible
        case .modelNotReady: return strings.correctorNotReady
        case .unsupportedOS: return strings.correctorOldMacOS
        case .unknown: return strings.correctorUnknown
        }
    }

    static func maxDurationOptions(current: Int) -> [Int] {
        Set(maxDurationChoices + [DictationPreferences.sanitizedMaxRecordingSeconds(current)]).sorted()
    }

    private static let durationLock = NSLock()
    private static var durationFormatters: [String: DateComponentsFormatter] = [:]

    static func durationText(seconds: Int, language: AppLanguage) -> String {
        let key = "\(language.rawValue)-\(seconds >= 60)"
        return durationLock.withLock {
            let f = durationFormatters[key] ?? {
                let fmt = DateComponentsFormatter()
                var cal = Calendar(identifier: .gregorian); cal.locale = language.formattingLocale()
                fmt.calendar = cal; fmt.unitsStyle = .full; fmt.allowedUnits = seconds >= 60 ? [.minute, .second] : [.second]
                durationFormatters[key] = fmt; return fmt
            }()
            return f.string(from: TimeInterval(seconds)) ?? "\(seconds) s"
        }
    }

    static func clampedFraction(_ value: Double) -> Double { value.isFinite ? min(1, max(0, value)) : 0 }
    static func percentText(_ fraction: Double, language: AppLanguage) -> String {
        clampedFraction(fraction).formatted(.percent.precision(.fractionLength(0)).locale(language.formattingLocale()))
    }
    static func fileSizeText(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file) }
    static func memorySizeText(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .memory) }
}
