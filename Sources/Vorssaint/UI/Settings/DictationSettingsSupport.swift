// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

// What the Dictation settings page needs from the services behind it, and
// every decision about what it shows. The page talks to the Whisper model
// store, Apple's speech engine and the correction pass only through the two
// protocols and the contract's `DictationTextCorrector` below, so it builds
// and is tested without them. Nothing here imports SwiftUI.

// MARK: - Service inputs

/// Where one Whisper model stands on this Mac, as Settings shows it.
enum DictationModelInstallStatus: Equatable, Sendable {
    case notInstalled
    /// 0...1.
    case downloading(progress: Double)
    /// Downloaded; the file is being checked against the catalog.
    case verifying
    case installed
    /// The last attempt failed and the model is not installed.
    case failed(DictationModelDownloadFailure)

    var isBusy: Bool {
        switch self {
        case .downloading, .verifying: return true
        case .notInstalled, .installed, .failed: return false
        }
    }
}

/// Why a model download ended without a model, in the terms Settings explains.
enum DictationModelDownloadFailure: Equatable, Sendable {
    case insufficientDiskSpace(requiredBytes: Int64, availableBytes: Int64)
    /// The file arrived but is not the published one (size or checksum).
    case verificationFailed
    /// The connection or the server failed.
    case network
    /// The models folder could not be written.
    case storage
}

/// The Whisper model store as Settings uses it.
@MainActor
protocol DictationModelListing: AnyObject {
    /// Fires before any value below changes.
    var objectWillChange: ObservableObjectPublisher { get }
    /// Every downloadable model, in display order.
    var catalog: [WhisperModelDescriptor] { get }
    /// The model Dictation uses, nil when none is selected.
    var selectedModelID: String? { get }
    func installStatus(for id: String) -> DictationModelInstallStatus
    /// Every catalog model's verdict for this Mac, keyed by id, with the
    /// suggested one marked `.recommended`.
    func compatibilities(language: DictationLanguage) -> [String: WhisperModelCompatibility]
    /// Rescans the models on disk and measures the Mac again.
    func refresh()
    func select(_ id: String?)
    func startDownload(_ id: String)
    func cancelDownload(_ id: String)
    func delete(_ id: String)
}

/// The app's own install of Apple's speech model, which `availability` does
/// not report on its own: progress and failure of the download it started.
enum DictationAppleInstallActivity: Equatable, Sendable {
    case idle
    /// 0...1.
    case installing(progress: Double)
    case failed
}

/// The Speech Recognition permission, which only Apple's older recognizer
/// (macOS 14 to 25) asks for.
enum DictationSpeechPermissionStatus: Equatable, Sendable {
    case authorized
    case denied
    case notDetermined
    /// The recognizer this Mac uses does not need it.
    case notRequired
}

/// Apple's speech engine as Settings uses it.
@MainActor
protocol DictationAppleSpeechStatusProviding: AnyObject {
    /// Fires before `installActivity` changes.
    var objectWillChange: ObservableObjectPublisher { get }
    var installActivity: DictationAppleInstallActivity { get }
    /// True on macOS 14 to 25, where the older on-device recognizer runs and
    /// there is no model to install.
    var usesLegacyRecognizer: Bool { get }
    func availability(for language: DictationLanguage) async -> DictationEngineAvailability
    /// Every locale this Mac can transcribe on device.
    func supportedLocaleIdentifiers() async -> [String]
    func startInstall()
    func cancelInstall()
    func speechPermission() -> DictationSpeechPermissionStatus
    /// Asks for Speech Recognition when undecided; true when it may be used.
    func requestSpeechPermission() async -> Bool
}

// MARK: - Presentation values

/// The Apple engine's state as one line of status.
enum DictationAppleStatus: Equatable, Sendable {
    case checking
    /// `legacy` on macOS 14 to 25, where nothing is installed.
    case ready(legacy: Bool)
    case needsInstall(estimatedBytes: Int64?)
    case installing(progress: Double)
    case failed
    case unsupported(DictationUnsupportedReason)

    var showsInstallButton: Bool {
        switch self {
        case .needsInstall, .failed: return true
        default: return false
        }
    }
}

/// The verdict badge beside a model.
enum DictationModelBadge: Equatable, Sendable {
    case recommended, works, slow, incompatible
}

/// What the Whisper section says above the model list.
enum DictationWhisperPrompt: Equatable, Sendable {
    /// A model is selected and on disk.
    case none
    /// Nothing is downloaded yet.
    case downloadOne
    /// Models are downloaded but none is in use.
    case chooseOne
    /// The selected model is not on disk any more.
    case selectedMissing
}

/// One model row, ready to draw.
struct DictationModelRow: Identifiable, Equatable {
    let id: String
    let name: String
    let sizeText: String
    let memoryText: String
    let languagesText: String
    let isCompressed: Bool
    /// 1...5, more is faster.
    let speedLevel: Int
    /// 1...5, more is more accurate.
    let accuracyLevel: Int
    let badge: DictationModelBadge
    /// Why the model is slow or cannot run, nil otherwise.
    let reasonText: String?
    let status: DictationModelInstallStatus
    let isSelected: Bool
    /// Downloading is offered: not on disk, not busy, and it runs here.
    let canDownload: Bool
}

/// One choice in the language menu.
struct DictationLanguageOption: Identifiable, Hashable {
    /// `DictationLanguage.storageValue`.
    let id: String
    let title: String
}

// MARK: - Decisions

enum DictationSettingsSupport {
    /// The meters' resolution.
    static let meterSteps = 5

    /// Recording limits offered in the menu, in seconds.
    static let maxDurationChoices = [30, 60, 120, 300, 600]

    /// Languages Whisper transcribes (whisper.cpp's list, by ISO code), for
    /// the language menu. Javanese is left out: Whisper names it "jw", which
    /// is no ISO code a recognizer or `Locale` knows.
    static let whisperLanguageCodes = [
        "af", "am", "ar", "as", "az", "ba", "be", "bg", "bn", "bo", "br", "bs", "ca", "cs", "cy",
        "da", "de", "el", "en", "es", "et", "eu", "fa", "fi", "fo", "fr", "gl", "gu", "ha", "haw",
        "he", "hi", "hr", "ht", "hu", "hy", "id", "is", "it", "ja", "ka", "kk", "km", "kn", "ko",
        "la", "lb", "ln", "lo", "lt", "lv", "mg", "mi", "mk", "ml", "mn", "mr", "ms", "mt", "my",
        "ne", "nl", "nn", "no", "oc", "pa", "pl", "ps", "pt", "ro", "ru", "sa", "sd", "si", "sk",
        "sl", "sn", "so", "sq", "sr", "su", "sv", "sw", "ta", "te", "tg", "th", "tk", "tl", "tr",
        "tt", "uk", "ur", "uz", "vi", "yi", "yo", "yue", "zh",
    ]

    // MARK: Apple engine

    /// Folds the engine's availability and the app's own install into one
    /// status. An install the app is running wins, since its progress is
    /// live; a failed install shows until the model is ready after all.
    static func appleStatus(availability: DictationEngineAvailability?,
                            activity: DictationAppleInstallActivity,
                            usesLegacyRecognizer: Bool) -> DictationAppleStatus {
        if case .installing(let progress) = activity {
            return .installing(progress: clampedFraction(progress))
        }
        guard let availability else { return .checking }
        switch availability {
        case .available:
            return .ready(legacy: usesLegacyRecognizer)
        case .needsInstall(let bytes):
            return activity == .failed ? .failed : .needsInstall(estimatedBytes: bytes)
        case .installing(let progress):
            return .installing(progress: clampedFraction(progress))
        case .unsupported(let reason):
            return .unsupported(reason)
        }
    }

    static func appleStatusText(_ status: DictationAppleStatus, strings: DictationStrings,
                                language: AppLanguage) -> String {
        switch status {
        case .checking: return strings.appleModelChecking
        case .ready: return strings.appleModelReady
        case .needsInstall: return strings.appleModelNeedsInstall
        case .installing(let progress):
            return String(format: strings.appleInstallingFormat, percentText(progress, language: language))
        case .failed: return strings.appleInstallFailed
        case .unsupported(let reason):
            return unsupportedText(reason, strings: strings, language: language)
        }
    }

    /// The install button's title, with the download size when known.
    static func appleInstallTitle(_ status: DictationAppleStatus, strings: DictationStrings) -> String {
        if case .needsInstall(let bytes?) = status, bytes > 0 {
            return String(format: strings.appleInstallSizeFormat, fileSizeText(bytes))
        }
        return strings.appleInstallButton
    }

    static func unsupportedText(_ reason: DictationUnsupportedReason, strings: DictationStrings,
                                language: AppLanguage) -> String {
        switch reason {
        case .operatingSystemTooOld(let major):
            return String(format: strings.needsMacOSFormat, String(major))
        case .onDeviceRecognitionUnavailable: return strings.unsupportedOnDevice
        case .languageNotSupported(let identifier):
            return String(format: strings.unsupportedLanguageFormat,
                          languageName(identifier, language: language))
        case .noModelSelected: return strings.unsupportedNoModel
        case .modelMissing: return strings.unsupportedModelMissing
        case .architectureNotSupported: return strings.unsupportedProcessor
        case .insufficientMemory: return strings.unsupportedMemory
        case .assetsUnavailable: return strings.unsupportedAssets
        }
    }

    /// Speech Recognition is asked for only where the Apple engine runs the
    /// older recognizer that needs it.
    static func showsSpeechPermission(engine: DictationEngineKind,
                                      status: DictationSpeechPermissionStatus) -> Bool {
        engine == .apple && status != .notRequired
    }

    // MARK: Whisper models

    static func badge(for compatibility: WhisperModelCompatibility?) -> DictationModelBadge {
        switch compatibility {
        case .recommended: return .recommended
        case .slow: return .slow
        case .incompatible: return .incompatible
        case .compatible, nil: return .works
        }
    }

    static func badgeText(_ badge: DictationModelBadge, strings: DictationStrings) -> String {
        switch badge {
        case .recommended: return strings.badgeRecommended
        case .works: return strings.badgeWorks
        case .slow: return strings.badgeSlow
        case .incompatible: return strings.badgeIncompatible
        }
    }

    static func compatibilityReasonText(_ reason: WhisperModelCompatibilityReason,
                                        strings: DictationStrings, language: AppLanguage) -> String {
        switch reason {
        case .insufficientMemory(let required, let physical):
            return String(format: strings.reasonInsufficientMemoryFormat,
                          fileSizeText(required), memorySizeText(physical))
        case .limitedMemory(let required, let physical):
            return String(format: strings.reasonLimitedMemoryFormat,
                          fileSizeText(required), memorySizeText(physical))
        case .insufficientDiskSpace(let required, let available):
            return String(format: strings.reasonDiskSpaceFormat,
                          fileSizeText(required), fileSizeText(available))
        case .unsupportedArchitecture:
            return strings.unsupportedProcessor
        case .operatingSystemTooOld(let major):
            return String(format: strings.needsMacOSFormat, String(major))
        case .limitedProcessor:
            return strings.reasonLimitedProcessor
        }
    }

    static func compatibilityReason(_ compatibility: WhisperModelCompatibility?) -> WhisperModelCompatibilityReason? {
        switch compatibility {
        case .slow(let reason), .incompatible(let reason): return reason
        case .recommended, .compatible, nil: return nil
        }
    }

    /// A rank where 1 is best, as a meter level where `meterSteps` is best.
    static func meterLevel(rank: Int, worstRank: Int) -> Int {
        guard worstRank > 1 else { return meterSteps }
        let clamped = min(max(rank, 1), worstRank)
        let position = Double(clamped - 1) / Double(worstRank - 1)
        return meterSteps - Int((position * Double(meterSteps - 1)).rounded())
    }

    static func modelRows(catalog: [WhisperModelDescriptor],
                          statuses: [String: DictationModelInstallStatus],
                          compatibilities: [String: WhisperModelCompatibility],
                          selectedID: String?,
                          strings: DictationStrings,
                          language: AppLanguage) -> [DictationModelRow] {
        let worstSpeed = catalog.map(\.speedRank).max() ?? 1
        let worstAccuracy = catalog.map(\.accuracyRank).max() ?? 1
        return catalog.map { model in
            let status = statuses[model.id] ?? .notInstalled
            let compatibility = compatibilities[model.id]
            let canRun = compatibility?.canRun ?? true
            let onDisk = status == .installed
            return DictationModelRow(
                id: model.id,
                name: model.displayName,
                sizeText: String(format: strings.modelSizeFormat, fileSizeText(model.sizeBytes)),
                memoryText: String(format: strings.modelMemoryFormat, fileSizeText(model.requiredMemoryBytes)),
                languagesText: model.isMultilingual ? strings.modelMultilingual : strings.modelEnglishOnly,
                isCompressed: model.quantization != .none,
                speedLevel: meterLevel(rank: model.speedRank, worstRank: worstSpeed),
                accuracyLevel: meterLevel(rank: model.accuracyRank, worstRank: worstAccuracy),
                badge: badge(for: compatibility),
                reasonText: compatibilityReason(compatibility).map {
                    compatibilityReasonText($0, strings: strings, language: language)
                },
                status: status,
                isSelected: onDisk && selectedID == model.id,
                canDownload: !onDisk && !status.isBusy && canRun)
        }
    }

    static func downloadFailureText(_ failure: DictationModelDownloadFailure,
                                    strings: DictationStrings) -> String {
        switch failure {
        case .insufficientDiskSpace(let required, let available):
            return String(format: strings.reasonDiskSpaceFormat, fileSizeText(required), fileSizeText(available))
        case .verificationFailed: return strings.downloadVerificationFailed
        case .network: return strings.downloadFailed
        case .storage: return strings.downloadStorageFailed
        }
    }

    static func whisperPrompt(selectedID: String?,
                              statuses: [String: DictationModelInstallStatus]) -> DictationWhisperPrompt {
        let installed = Set(statuses.filter { $0.value == .installed }.keys)
        if let selectedID {
            return installed.contains(selectedID) ? .none : .selectedMissing
        }
        return installed.isEmpty ? .downloadOne : .chooseOne
    }

    static func whisperPromptText(_ prompt: DictationWhisperPrompt, strings: DictationStrings) -> String? {
        switch prompt {
        case .none: return nil
        case .downloadOne: return strings.modelsEmptyHint
        case .chooseOne: return strings.modelsNoneSelectedHint
        case .selectedMissing: return strings.unsupportedModelMissing
        }
    }

    // MARK: Language

    /// The language menu: Automatic, then languages by name in the app's
    /// language. With Apple's engine and its locales known, only languages it
    /// can transcribe here are listed. The saved choice is always kept, so
    /// the menu never shows a blank selection.
    static func languageOptions(engine: DictationEngineKind,
                                appleLocaleIdentifiers: [String],
                                current: DictationLanguage,
                                strings: DictationStrings,
                                language: AppLanguage) -> [DictationLanguageOption] {
        var codes = whisperLanguageCodes
        if engine == .apple, !appleLocaleIdentifiers.isEmpty {
            let appleCodes = Set(appleLocaleIdentifiers.compactMap { DictationLanguage(identifier: $0).languageCode })
            codes = appleCodes.sorted()
        }
        var identifiers = codes
        if let saved = current.identifier, !identifiers.contains(saved) {
            identifiers.append(saved)
        }
        let named = identifiers
            .map { DictationLanguageOption(id: $0, title: languageName($0, language: language)) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        return [DictationLanguageOption(id: DictationLanguage.automaticStorageValue,
                                        title: strings.languageAutomatic)] + named
    }

    /// A language's name in the app's language, capitalized as a menu item.
    static func languageName(_ identifier: String, language: AppLanguage) -> String {
        let locale = language.formattingLocale()
        let name = locale.localizedString(forIdentifier: identifier)
            ?? DictationLanguage(identifier: identifier).languageCode.flatMap {
                locale.localizedString(forLanguageCode: $0)
            }
            ?? identifier
        guard let first = name.first else { return identifier }
        return String(first).uppercased(with: locale) + name.dropFirst()
    }

    /// The note under the language menu, if any: an English-only Whisper
    /// model with another language chosen.
    static func languageNoteShowsEnglishOnly(engine: DictationEngineKind,
                                             selectedModel: WhisperModelDescriptor?,
                                             language: DictationLanguage) -> Bool {
        guard engine == .whisper, let selectedModel, !selectedModel.isMultilingual else { return false }
        return language.languageCode != "en"
    }

    // MARK: Correction

    /// Why the correction switch is off and greyed, nil when it can be used.
    static func correctorExplanation(_ availability: DictationCorrectorAvailability,
                                     strings: DictationStrings) -> String? {
        switch availability {
        case .available: return nil
        case .appleIntelligenceDisabled: return strings.correctorIntelligenceOff
        case .deviceNotEligible: return strings.correctorNotEligible
        case .modelNotReady: return strings.correctorNotReady
        case .unsupportedOS: return strings.correctorOldMacOS
        case .unknown: return strings.correctorUnknown
        }
    }

    // MARK: Recording length

    /// The menu's choices, with a saved value the menu does not list kept in
    /// place (after clamping it to the allowed range).
    static func maxDurationOptions(current: Int) -> [Int] {
        Set(maxDurationChoices + [selectedMaxDuration(stored: current)]).sorted()
    }

    /// The limit the menu shows as chosen: the one dictations actually use,
    /// which `maxDurationOptions` always lists.
    static func selectedMaxDuration(stored: Int) -> Int {
        DictationPreferences.sanitizedMaxRecordingSeconds(stored)
    }

    static func durationText(seconds: Int, language: AppLanguage) -> String {
        let formatter = DateComponentsFormatter()
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = language.formattingLocale()
        formatter.calendar = calendar
        formatter.unitsStyle = .full
        formatter.allowedUnits = seconds >= 60 ? [.minute, .second] : [.second]
        return formatter.string(from: TimeInterval(seconds)) ?? "\(seconds) s"
    }

    // MARK: Numbers

    static func clampedFraction(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(1, max(0, value))
    }

    static func percentText(_ fraction: Double, language: AppLanguage) -> String {
        clampedFraction(fraction).formatted(
            .percent.precision(.fractionLength(0)).locale(language.formattingLocale()))
    }

    /// A download or file size, in the decimal units Finder uses.
    static func fileSizeText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file)
    }

    /// Installed memory, in the binary units "About This Mac" uses.
    static func memorySizeText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .memory)
    }
}
