// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

extension DictationSettingsModel {
    /// The app's services behind the Dictation settings page: the Whisper
    /// model store, Apple's speech engine and the correction pass. Kept out
    /// of the test build, which has none of them.
    static func live() -> DictationSettingsModel {
        DictationSettingsModel(models: WhisperModelStore.shared,
                               appleSpeech: AppleSpeechEngine.shared,
                               corrector: FoundationModelsCorrector.shared)
    }
}

extension WhisperModelStore: DictationModelListing {
    func installStatus(for id: String) -> DictationModelInstallStatus {
        switch state(for: id) {
        case .notInstalled: return .notInstalled
        case .downloading(let progress): return .downloading(progress: progress.fraction)
        case .verifying: return .verifying
        case .installed: return .installed
        case .failed(let error): return .failed(Self.downloadFailure(error))
        }
    }

    func startDownload(_ id: String) {
        download(id)
    }

    /// A store error in the terms Settings explains.
    static func downloadFailure(_ error: WhisperModelStoreError) -> DictationModelDownloadFailure {
        switch error {
        case .insufficientDiskSpace(let required, let available):
            return .insufficientDiskSpace(requiredBytes: required, availableBytes: available)
        case .sizeMismatch, .checksumMismatch, .unexpectedSize:
            return .verificationFailed
        case .httpStatus, .downloadFailed:
            return .network
        case .storageUnavailable, .fileOperationFailed, .unknownModel:
            return .storage
        }
    }
}

extension AppleSpeechEngine: DictationAppleSpeechStatusProviding {
    var installActivity: DictationAppleInstallActivity {
        switch installState {
        case .idle: return .idle
        case .installing(let progress): return .installing(progress: progress)
        case .failed: return .failed
        }
    }

    /// The older recognizer serves the chosen language: always before macOS
    /// 26, and on macOS 26 for a language neither newer model has.
    var usesLegacyRecognizer: Bool {
        if let route = Self.knownRoute(for: languageProvider()) {
            return route.backend == .speechRecognizer
        }
        if #available(macOS 26.0, *) { return false }
        return true
    }

    func supportedLocaleIdentifiers() async -> [String] {
        await Self.supportedLocaleIdentifiers()
    }

    /// `.notRequired` unless the older recognizer serves the chosen language.
    func speechPermission() -> DictationSpeechPermissionStatus {
        guard usesLegacyRecognizer else { return .notRequired }
        switch Self.speechAuthorization() {
        case .authorized: return .authorized
        case .denied: return .denied
        case .notDetermined: return .notDetermined
        }
    }

    func requestSpeechPermission() async -> Bool {
        await Self.requestSpeechAuthorization()
    }
}
