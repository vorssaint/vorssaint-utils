// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Cloud AI providers available to opt-in features such as Dictation.
enum CloudAIProvider: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case openAI
    case anthropic
    case gemini
    case groq
    case custom

    var id: String { rawValue }

    static let defaultSpeech: Self = .openAI
    static let defaultText: Self = .anthropic

    static var speechProviders: [Self] { allCases.filter(\.supportsSpeech) }

    /// Anthropic's Messages API does not accept audio; the other providers support speech transcription.
    var supportsSpeech: Bool {
        switch self {
        case .openAI, .gemini, .groq, .custom: return true
        case .anthropic: return false
        }
    }

    var supportsText: Bool { true }

    /// Brand name as written by the vendor; nil for `.custom`, which is localized.
    var brandName: String? {
        switch self {
        case .openAI: return "OpenAI"
        case .anthropic: return "Anthropic (Claude)"
        case .gemini: return "Google Gemini"
        case .groq: return "Groq"
        case .custom: return nil
        }
    }

    /// Fixed HTTPS base URL for built-in providers; nil for `.custom` (configured by the user).
    var defaultBaseURLString: String? {
        switch self {
        case .openAI: return "https://api.openai.com/v1"
        case .anthropic: return "https://api.anthropic.com/v1"
        case .gemini: return "https://generativelanguage.googleapis.com/v1beta"
        case .groq: return "https://api.groq.com/openai/v1"
        case .custom: return nil
        }
    }

    var apiKeyPlaceholder: String {
        switch self {
        case .openAI: return "sk-…"
        case .anthropic: return "sk-ant-…"
        case .gemini: return "AIza…"
        case .groq: return "gsk_…"
        case .custom: return "sk-…"
        }
    }

    /// Curated speech-to-text model presets, recommended first.
    var speechModels: [String] {
        switch self {
        case .openAI: return ["gpt-4o-mini-transcribe", "gpt-4o-transcribe", "whisper-1"]
        case .anthropic: return []
        case .gemini: return ["gemini-2.5-flash-lite", "gemini-2.5-flash"]
        case .groq: return ["whisper-large-v3-turbo", "whisper-large-v3"]
        case .custom: return ["whisper-1"]
        }
    }

    /// Curated text model presets, fast and economical first.
    var textModels: [String] {
        switch self {
        case .openAI: return ["gpt-4.1-mini", "gpt-4.1-nano", "gpt-4o-mini", "gpt-4.1"]
        case .anthropic: return ["claude-haiku-4-5", "claude-sonnet-4-5", "claude-sonnet-4-6"]
        case .gemini: return ["gemini-2.5-flash-lite", "gemini-2.5-flash"]
        case .groq: return ["llama-3.3-70b-versatile", "llama-3.1-8b-instant", "qwen/qwen3-32b"]
        case .custom: return ["gpt-4.1-mini"]
        }
    }

    var defaultSpeechModel: String? { speechModels.first }
    var defaultTextModel: String { textModels[0] }

    static func sanitized(_ raw: String?, default fallback: Self) -> Self {
        Self(rawValue: raw ?? "") ?? fallback
    }

    static func sanitizedSpeech(_ raw: String?) -> Self {
        let candidate = sanitized(raw, default: .defaultSpeech)
        return candidate.supportsSpeech ? candidate : .defaultSpeech
    }

    static func resolvedSpeechModel(_ configured: String?, for provider: Self) -> String? {
        guard provider.supportsSpeech else { return nil }
        let trimmed = configured?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? provider.defaultSpeechModel : trimmed
    }

    static func resolvedTextModel(_ configured: String?, for provider: Self) -> String {
        let trimmed = configured?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? provider.defaultTextModel : trimmed
    }
}

/// Validates Cloud AI base URLs, model identifiers and configuration readiness.
enum CloudAIEndpoint {
    static func isLoopbackHost(_ host: String) -> Bool {
        let lower = host.lowercased()
        return lower == "localhost" || lower == "127.0.0.1" || lower == "::1" || lower == "[::1]"
    }

    /// Validates a user-supplied OpenAI-compatible base URL.
    /// Remote hosts require HTTPS; plain HTTP is permitted only for loopback addresses
    /// (such as a local Ollama, vLLM or Whisper server on the same Mac).
    static func validatedCustomBaseURL(_ raw: String?) -> URL? {
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else { return nil }
        guard var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil
        else { return nil }
        guard scheme == "https" || (scheme == "http" && isLoopbackHost(host)) else { return nil }
        while components.path.hasSuffix("/") {
            components.path.removeLast()
        }
        return components.url
    }

    static func baseURL(for provider: CloudAIProvider, customBaseURL: String?) -> URL? {
        if let fixed = provider.defaultBaseURLString {
            return URL(string: fixed)
        }
        return validatedCustomBaseURL(customBaseURL)
    }

    static func requiresAPIKey(for provider: CloudAIProvider, customBaseURL: String?) -> Bool {
        guard provider == .custom,
              let url = validatedCustomBaseURL(customBaseURL),
              let host = url.host else { return true }
        return !isLoopbackHost(host)
    }

    static func isConfigured(provider: CloudAIProvider,
                             hasAPIKey: Bool,
                             customBaseURL: String?) -> Bool {
        guard baseURL(for: provider, customBaseURL: customBaseURL) != nil else { return false }
        if requiresAPIKey(for: provider, customBaseURL: customBaseURL) {
            return hasAPIKey
        }
        return true
    }

    /// Ensures a model identifier is safe to place in a URL path segment or JSON payload.
    static func isValidModelIdentifier(_ model: String) -> Bool {
        let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 200 else { return false }
        guard !trimmed.contains(".."), !trimmed.contains("?"), !trimmed.contains("#"),
              !trimmed.hasPrefix("/") else { return false }
        return !trimmed.unicodeScalars.contains {
            CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0)
        }
    }
}
