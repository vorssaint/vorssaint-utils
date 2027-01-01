// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Cloud speech-to-text engine backed by the shared `CloudAIClient` (OpenAI,
/// Google Gemini, Groq or a custom OpenAI-compatible transcription endpoint).
/// Audio stays in memory and is uploaded as 16 kHz mono WAV only when the user
/// explicitly selects Cloud AI.
final class CloudSpeechEngine: DictationEngine, @unchecked Sendable {
    static let shared = CloudSpeechEngine()

    let kind: DictationEngineKind = .cloud

    private let client: CloudAIClient
    private let preferencesProvider: @Sendable () -> DictationPreferences
    private let hasAPIKeyProvider: @Sendable (CloudAIProvider) -> Bool
    private let apiKeyProvider: @Sendable (CloudAIProvider) -> String?

    init(client: CloudAIClient = .shared,
         preferencesProvider: @escaping @Sendable () -> DictationPreferences = { DictationPreferences.load() },
         hasAPIKeyProvider: @escaping @Sendable (CloudAIProvider) -> Bool = { CloudAICredentialCache.shared.hasAPIKey(for: $0) },
         apiKeyProvider: @escaping @Sendable (CloudAIProvider) -> String? = { CloudAICredentialCache.shared.apiKey(for: $0) }) {
        self.client = client
        self.preferencesProvider = preferencesProvider
        self.hasAPIKeyProvider = hasAPIKeyProvider
        self.apiKeyProvider = apiKeyProvider
    }

    func knownAvailability() -> DictationEngineAvailability? {
        let prefs = preferencesProvider()
        let provider = prefs.cloudSpeechProvider
        guard provider.supportsSpeech,
              let model = CloudAIProvider.resolvedSpeechModel(prefs.cloudSpeechModel, for: provider),
              CloudAIEndpoint.isValidModelIdentifier(model),
              CloudAIEndpoint.isConfigured(
                provider: provider,
                hasAPIKey: hasAPIKeyProvider(provider),
                customBaseURL: prefs.cloudCustomBaseURL)
        else {
            return .unsupported(.cloudNotConfigured)
        }
        return .available
    }

    func availability() async -> DictationEngineAvailability {
        knownAvailability() ?? .unsupported(.cloudNotConfigured)
    }

    func prepare() async throws {
        if case .unsupported(.cloudNotConfigured) = knownAvailability() {
            throw DictationError.cloudNotConfigured
        }
    }

    func unload() {}

    func transcribe(_ audio: DictationAudio, language: DictationLanguage) async throws -> String {
        let languages = language.isAutomatic ? [] : [language]
        return try await transcribe(audio, languages: languages).text
    }

    func transcribe(_ audio: DictationAudio, languages: [DictationLanguage]) async throws -> (text: String, language: DictationLanguage) {
        if Task.isCancelled { throw DictationError.cancelled }
        let prefs = preferencesProvider()
        let provider = prefs.cloudSpeechProvider
        guard provider.supportsSpeech,
              let baseURL = CloudAIEndpoint.baseURL(for: provider, customBaseURL: prefs.cloudCustomBaseURL),
              let model = CloudAIProvider.resolvedSpeechModel(prefs.cloudSpeechModel, for: provider),
              CloudAIEndpoint.isValidModelIdentifier(model)
        else {
            throw DictationError.cloudNotConfigured
        }
        let apiKey = apiKeyProvider(provider)
        if CloudAIEndpoint.requiresAPIKey(for: provider, customBaseURL: prefs.cloudCustomBaseURL),
           apiKey?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false {
            throw DictationError.cloudNotConfigured
        }
        let wav = DictationWAVEncoder.encode(samples: audio.samples, sampleRate: audio.sampleRate)
        let languageCodes = languages.compactMap(\.languageCode)
        let languageNames = languages.compactMap(DictationCorrectionPrompt.languageName(for:))
        let hintTerms = DictationVocabulary.hintTerms(prefs.vocabulary)
        do {
            let text = try await client.transcribeAudio(
                provider: provider,
                baseURL: baseURL,
                apiKey: apiKey,
                model: model,
                wavData: wav,
                languageCodes: languageCodes,
                languageNames: languageNames,
                hintTerms: hintTerms)
            let resolvedLanguage = languages.count == 1 ? languages[0] : .automatic
            return (text, resolvedLanguage)
        } catch let error as CloudAIError {
            throw Self.mapError(error)
        } catch is CancellationError {
            throw DictationError.cancelled
        } catch {
            throw DictationError.cloudRequestFailed
        }
    }

    static func mapError(_ error: CloudAIError) -> DictationError {
        switch error {
        case .notConfigured, .unsupportedProvider, .invalidBaseURL, .invalidModel:
            return .cloudNotConfigured
        case .unauthorized:
            return .cloudAuthenticationFailed
        case .rateLimited:
            return .cloudRateLimited
        case .serverError, .responseTooLarge, .invalidResponse, .network:
            return .cloudRequestFailed
        case .cancelled:
            return .cancelled
        }
    }
}
