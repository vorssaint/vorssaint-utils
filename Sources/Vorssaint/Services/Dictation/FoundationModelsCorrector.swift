// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// The correction pass, run by Apple's on-device language model
/// (FoundationModels, macOS 26 and newer with Apple Intelligence on).
///
/// It fixes spelling, punctuation, capitalization and misheard words, and
/// nothing else. Every answer goes through `DictationCorrectionGuard`; an
/// answer that does not look like a corrected copy, a guardrail or context
/// error, an unsupported language, or a model slower than
/// `DictationCorrectionPrompt.timeout(for:)` all
/// leave the transcript as it was. Only cancellation throws. Nothing leaves
/// the Mac.
final class FoundationModelsCorrector: DictationTextCorrector, @unchecked Sendable {
    static let shared = FoundationModelsCorrector()

    private let lock = NSLock()
    /// A session prepared by `prewarm`, with the instructions it was made for.
    private var prewarmed: (instructions: String, session: AnyObject)?

    init() {}

    func availability() -> DictationCorrectorAvailability {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            return Self.correctorAvailability(Self.makeModel().availability)
        }
        #endif
        return .unsupportedOS
    }

    /// Loads the model ahead of a correction, for instance when recording
    /// starts, so the pass after it answers sooner. Optional and cheap to
    /// skip.
    func prewarm(language: DictationLanguage, appName: String? = nil) {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *), availability() == .available {
            let instructions = DictationCorrectionPrompt.instructions(
                languageName: DictationCorrectionPrompt.languageName(for: language), appName: appName)
            let session = LanguageModelSession(model: Self.makeModel(), instructions: instructions)
            session.prewarm()
            lock.withLock { prewarmed = (instructions, session) }
        }
        #endif
    }

    func correct(_ text: String, language: DictationLanguage) async throws -> String {
        try await correct(text, language: language, appName: nil)
    }

    /// `appName` is the app the text will be typed into, which helps the
    /// model pick the likely word ("commit" in a terminal).
    func correct(_ text: String, language: DictationLanguage, appName: String?) async throws -> String {
        let source = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty, source.count <= DictationCorrectionPrompt.maximumInputCharacters else { return text }
        if Task.isCancelled { throw DictationError.cancelled }
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            return try await correctWithModel(source, original: text, language: language, appName: appName)
        }
        #endif
        return text
    }

    #if canImport(FoundationModels)
    @available(macOS 26.0, *)
    private func correctWithModel(_ source: String, original: String, language: DictationLanguage,
                                  appName: String?) async throws -> String {
        let model = Self.makeModel()
        guard Self.correctorAvailability(model.availability) == .available else { return original }
        if !language.isAutomatic, !model.supportsLocale(language.resolvedLocale()) { return original }

        let instructions = DictationCorrectionPrompt.instructions(
            languageName: DictationCorrectionPrompt.languageName(for: language), appName: appName)
        let session = takePrewarmedSession(matching: instructions)
            ?? LanguageModelSession(model: model, instructions: instructions)
        let prompt = DictationCorrectionPrompt.prompt(for: source)
        // Greedy sampling: the most likely token every time, the lowest
        // temperature there is, so the same transcript gets the same fix.
        let options = GenerationOptions(sampling: .greedy,
                                        maximumResponseTokens: DictationCorrectionPrompt.maximumResponseTokens(for: source))
        do {
            let answer = try await DictationDeadline.run(seconds: DictationCorrectionPrompt.timeout(for: source)) {
                try await session.respond(to: prompt, options: options).content
            }
            guard let answer else { return original }
            return DictationCorrectionGuard.accept(original: source, candidate: answer)
        } catch {
            if error is CancellationError || Task.isCancelled { throw DictationError.cancelled }
            // Guardrails, the context window, an unsupported language, missing
            // assets, rate limits: the raw transcript is still good text.
            return original
        }
    }

    @available(macOS 26.0, *)
    private func takePrewarmedSession(matching instructions: String) -> LanguageModelSession? {
        lock.withLock {
            defer { prewarmed = nil }
            guard let prewarmed, prewarmed.instructions == instructions else { return nil }
            return prewarmed.session as? LanguageModelSession
        }
    }

    /// The general model with the guardrails meant for transforming the
    /// user's own text, which dictated content is.
    @available(macOS 26.0, *)
    private static func makeModel() -> SystemLanguageModel {
        SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations)
    }

    @available(macOS 26.0, *)
    private static func correctorAvailability(_ availability: SystemLanguageModel.Availability)
        -> DictationCorrectorAvailability {
        switch availability {
        case .available:
            return .available
        case .unavailable(let reason):
            switch reason {
            case .appleIntelligenceNotEnabled: return .appleIntelligenceDisabled
            case .deviceNotEligible: return .deviceNotEligible
            case .modelNotReady: return .modelNotReady
            @unknown default: return .unknown
            }
        }
    }
    #endif
}
