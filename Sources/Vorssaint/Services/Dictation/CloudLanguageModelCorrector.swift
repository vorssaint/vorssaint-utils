// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Corrects the dictated transcript using the shared `CloudAIClient`
/// (Anthropic Claude, OpenAI, Google Gemini, Groq or a custom OpenAI-compatible server).
/// Uses the same instructions and safety guard as Apple Intelligence and local models;
/// on a timeout, network error or rejected answer the raw transcript is kept as-is.
final class CloudLanguageModelCorrector: DictationTextCorrector, @unchecked Sendable {
    static let shared = CloudLanguageModelCorrector()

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

    func availability() -> DictationCorrectorAvailability {
        let prefs = preferencesProvider()
        let provider = prefs.cloudCorrectorProvider
        let model = CloudAIProvider.resolvedTextModel(prefs.cloudCorrectorModel, for: provider)
        guard CloudAIEndpoint.isValidModelIdentifier(model),
              CloudAIEndpoint.isConfigured(
                provider: provider,
                hasAPIKey: hasAPIKeyProvider(provider),
                customBaseURL: prefs.cloudCustomBaseURL)
        else {
            return .cloudNotConfigured
        }
        return .available
    }

    func correct(_ text: String, language: DictationLanguage, appName: String?) async throws -> String {
        let source = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty, source.count <= DictationCorrectionPrompt.maximumInputCharacters else { return text }
        if Task.isCancelled { throw DictationError.cancelled }

        let prefs = preferencesProvider()
        let provider = prefs.cloudCorrectorProvider
        let model = CloudAIProvider.resolvedTextModel(prefs.cloudCorrectorModel, for: provider)
        guard CloudAIEndpoint.isValidModelIdentifier(model),
              let baseURL = CloudAIEndpoint.baseURL(for: provider, customBaseURL: prefs.cloudCustomBaseURL)
        else { return text }

        let apiKey = apiKeyProvider(provider)
        if CloudAIEndpoint.requiresAPIKey(for: provider, customBaseURL: prefs.cloudCustomBaseURL),
           apiKey?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false {
            return text
        }

        let system = DictationCorrectionPrompt.instructions(
            languageName: DictationCorrectionPrompt.languageName(for: language),
            appName: appName,
            vocabulary: prefs.vocabulary,
            guide: prefs.correctionGuide)
        let prompt = DictationCorrectionPrompt.prompt(for: source)
        let maxTokens = DictationCorrectionPrompt.maximumResponseTokens(for: source)
        let client = self.client

        do {
            guard let reply = try await DictationDeadline.run(
                seconds: CloudAIClient.textTimeout,
                operation: {
                    try await client.generateText(
                        provider: provider,
                        baseURL: baseURL,
                        apiKey: apiKey,
                        model: model,
                        system: system,
                        user: prompt,
                        maxTokens: maxTokens,
                        stopSequences: [DictationCorrectionPrompt.closeTag])
                }) else { return text }
            guard !reply.truncated else { return text }
            let cleaned = LocalLanguageModelProtocol.strippingThoughts(reply.text)
            return DictationCorrectionGuard.accept(original: source, candidate: cleaned)
        } catch {
            if error is CancellationError || Task.isCancelled { throw DictationError.cancelled }
            if let cloudError = error as? CloudAIError, cloudError == .cancelled {
                throw DictationError.cancelled
            }
            return text
        }
    }
}
