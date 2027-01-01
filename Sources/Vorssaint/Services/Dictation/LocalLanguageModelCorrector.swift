// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Which corrector the Language model setting stands for.
enum DictationCorrectorChoice {
    static func corrector(for kind: DictationCorrectorKind) -> DictationTextCorrector {
        switch kind {
        case .appleIntelligence: return FoundationModelsCorrector.shared
        case .local: return LocalLanguageModelCorrector.shared
        case .cloud: return CloudLanguageModelCorrector.shared
        }
    }
}

/// Corrects the transcript with the downloaded model chosen in Settings, run by the
/// llama.cpp helper. Same instructions and guard as Apple Intelligence; on a timeout,
/// an error or a rejected answer the transcript is typed as it was recognized.
final class LocalLanguageModelCorrector: DictationTextCorrector, @unchecked Sendable {
    static let shared = LocalLanguageModelCorrector(runner: .shared)

    struct Context { var vocabulary: [DictationVocabularyEntry]; var guide: String; var modelID: String? }

    let runner: LocalLanguageModelRunner
    /// The dictionary, guide and chosen model, read when each correction starts.
    var contextProvider: () -> Context = {
        let preferences = DictationPreferences.load()
        return Context(vocabulary: preferences.vocabulary, guide: preferences.correctionGuide, modelID: preferences.correctorModelID)
    }
    var modelURLProvider: (String?) -> URL? = { LocalLanguageModelFiles.installedURL(forModelID: $0) }

    init(runner: LocalLanguageModelRunner) { self.runner = runner }

    /// Local models are slower than Apple's and the first request may still be loading one.
    /// Sized for a few words a second on a base Mac, and capped so insertion never waits long.
    static func timeout(for text: String, modelLoaded: Bool) -> TimeInterval {
        min(6 + Double(text.count) / 40, 45) + (modelLoaded ? 0 : 12)
    }

    func availability() -> DictationCorrectorAvailability {
        guard runner.helperURL != nil else { return .localRunnerMissing }
        return modelURLProvider(contextProvider().modelID) == nil ? .noLocalModel : .available
    }

    private func instructions(_ context: Context, language: DictationLanguage, appName: String?) -> String {
        DictationCorrectionPrompt.instructions(languageName: DictationCorrectionPrompt.languageName(for: language),
                                               appName: appName, vocabulary: context.vocabulary, guide: context.guide)
    }

    func prewarm(language: DictationLanguage, appName: String?) {
        let context = contextProvider()
        guard let model = modelURLProvider(context.modelID) else { return }
        runner.prewarm(model: model, system: instructions(context, language: language, appName: appName))
    }

    func correct(_ text: String, language: DictationLanguage, appName: String?) async throws -> String {
        let source = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty, source.count <= DictationCorrectionPrompt.maximumInputCharacters else { return text }
        if Task.isCancelled { throw DictationError.cancelled }
        let context = contextProvider()
        guard runner.helperURL != nil, let model = modelURLProvider(context.modelID) else { return text }
        let system = instructions(context, language: language, appName: appName)
        let prompt = DictationCorrectionPrompt.prompt(for: source)
        let maxTokens = DictationCorrectionPrompt.maximumResponseTokens(for: source)
        let runner = self.runner
        do {
            guard let reply = try await DictationDeadline.run(
                seconds: Self.timeout(for: source, modelLoaded: runner.hasLoaded(model)),
                operation: {
                    try await runner.generate(model: model, system: system, user: prompt, maxTokens: maxTokens,
                                              stop: [DictationCorrectionPrompt.closeTag])
                }) else { return text }
            // Cut off at the token limit: likely a runaway answer, and never a whole correction.
            guard reply.finish != "length" else { return text }
            return DictationCorrectionGuard.accept(original: source,
                                                   candidate: LocalLanguageModelProtocol.strippingThoughts(reply.text))
        } catch {
            if error is CancellationError || Task.isCancelled { throw DictationError.cancelled }
            return text
        }
    }
}
