// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum DictationCloudTests {
    static func run(_ suite: TestSuite) {
        providersAndEndpoints(suite)
        preferencesAndBackup(suite)
        requestBuildersAndParsers(suite)
        streamingAccumulator(suite)
        MainActor.assumeIsolated { cloudStore(suite) }
        cloudEngineAndCorrector(suite)
        localizationContracts(suite)
    }

    // MARK: - Providers & endpoint validation

    private static func providersAndEndpoints(_ suite: TestSuite) {
        suite.expect(CloudAIProvider.openAI.supportsSpeech
                     && !CloudAIProvider.anthropic.supportsSpeech
                     && CloudAIProvider.gemini.supportsSpeech
                     && CloudAIProvider.groq.supportsSpeech
                     && CloudAIProvider.custom.supportsSpeech
                     && CloudAIProvider.allCases.allSatisfy(\.supportsText),
                     "Anthropic is text-only while OpenAI, Gemini, Groq and custom support both speech and text")

        suite.expect(CloudAIProvider.sanitizedSpeech("anthropic") == .openAI
                     && CloudAIProvider.sanitizedSpeech("groq") == .groq
                     && CloudAIProvider.sanitizedSpeech("unknown") == .openAI
                     && CloudAIProvider.sanitized("anthropic", default: .openAI) == .anthropic
                     && CloudAIProvider.resolvedSpeechModel("", for: .openAI) == "gpt-4o-mini-transcribe"
                     && CloudAIProvider.resolvedSpeechModel("whisper-1", for: .openAI) == "whisper-1"
                     && CloudAIProvider.resolvedSpeechModel("anything", for: .anthropic) == nil
                     && CloudAIProvider.resolvedTextModel("", for: .anthropic) == "claude-haiku-4-5"
                     && CloudAIProvider.resolvedTextModel("claude-sonnet-4-6", for: .anthropic) == "claude-sonnet-4-6",
                     "cloud provider sanitization and model resolution fall back cleanly to curated defaults")

        suite.expect(CloudAIEndpoint.validatedCustomBaseURL("https://openrouter.ai/api/v1/")?.absoluteString == "https://openrouter.ai/api/v1"
                     && CloudAIEndpoint.validatedCustomBaseURL("http://localhost:11434/v1")?.absoluteString == "http://localhost:11434/v1"
                     && CloudAIEndpoint.validatedCustomBaseURL("http://127.0.0.1:8080/v1/")?.absoluteString == "http://127.0.0.1:8080/v1"
                     && CloudAIEndpoint.validatedCustomBaseURL("http://example.com/v1") == nil
                     && CloudAIEndpoint.validatedCustomBaseURL("https://user:pass@example.com/v1") == nil
                     && CloudAIEndpoint.validatedCustomBaseURL("https://example.com/v1?key=1") == nil
                     && CloudAIEndpoint.validatedCustomBaseURL("ftp://example.com/v1") == nil
                     && CloudAIEndpoint.validatedCustomBaseURL("") == nil,
                     "custom base URL validation enforces HTTPS for remote hosts and allows HTTP only on loopback")

        suite.expect(!CloudAIEndpoint.requiresAPIKey(for: .custom, customBaseURL: "http://localhost:8000/v1")
                     && CloudAIEndpoint.isConfigured(provider: .custom, hasAPIKey: false, customBaseURL: "http://localhost:8000/v1")
                     && CloudAIEndpoint.requiresAPIKey(for: .custom, customBaseURL: "https://api.mistral.ai/v1")
                     && !CloudAIEndpoint.isConfigured(provider: .custom, hasAPIKey: false, customBaseURL: "https://api.mistral.ai/v1")
                     && CloudAIEndpoint.isConfigured(provider: .custom, hasAPIKey: true, customBaseURL: "https://api.mistral.ai/v1")
                     && !CloudAIEndpoint.isConfigured(provider: .anthropic, hasAPIKey: false, customBaseURL: nil)
                     && CloudAIEndpoint.isConfigured(provider: .anthropic, hasAPIKey: true, customBaseURL: nil),
                     "loopback custom endpoints work without a key while remote providers require an API key")

        suite.expect(CloudAIEndpoint.isValidModelIdentifier("gpt-4o-mini-transcribe")
                     && CloudAIEndpoint.isValidModelIdentifier("qwen/qwen3-32b")
                     && !CloudAIEndpoint.isValidModelIdentifier("")
                     && !CloudAIEndpoint.isValidModelIdentifier("../secret")
                     && !CloudAIEndpoint.isValidModelIdentifier("model?key=1")
                     && !CloudAIEndpoint.isValidModelIdentifier("model with space"),
                     "model identifiers reject path traversal, query characters and whitespace")

        suite.expect(KeychainCloudAICredentialStore.serviceName(bundleID: "") == "com.vorssaint.utils.cloud-ai"
                     && KeychainCloudAICredentialStore.serviceName(bundleID: "com.vorssaint.utils") == "com.vorssaint.utils.cloud-ai"
                     && KeychainCloudAICredentialStore.serviceName(bundleID: "com.vorssaint.utils.dev") == "com.vorssaint.utils.dev.cloud-ai",
                     "Keychain service names match Vorssaint's bundle ID and isolate Developer from Release")
    }

    // MARK: - Preferences & Settings backup

    private static func preferencesAndBackup(_ suite: TestSuite) {
        let reg = Defaults.registeredDefaults
        suite.expect(reg[DefaultsKey.dictationCloudSpeechProvider] as? String == "openAI"
                     && reg[DefaultsKey.dictationCloudSpeechModel] as? String == ""
                     && reg[DefaultsKey.dictationCloudCorrectorProvider] as? String == "anthropic"
                     && reg[DefaultsKey.dictationCloudCorrectorModel] as? String == ""
                     && reg[DefaultsKey.dictationCloudCustomBaseURL] as? String == "",
                     "cloud dictation defaults register OpenAI for speech and Anthropic for correction")

        let exportKeys = SettingsBackupSupport.exportKeys()
        suite.expect(exportKeys.contains(DefaultsKey.dictationCloudSpeechProvider)
                     && exportKeys.contains(DefaultsKey.dictationCloudSpeechModel)
                     && exportKeys.contains(DefaultsKey.dictationCloudCorrectorProvider)
                     && exportKeys.contains(DefaultsKey.dictationCloudCorrectorModel)
                     && !exportKeys.contains(DefaultsKey.dictationCloudCustomBaseURL)
                     && SettingsBackupSupport.machineStateKeys.contains(DefaultsKey.dictationCloudCustomBaseURL),
                     "cloud provider/model choices back up while custom base URL stays machine-local and no API keys exist in defaults")

        let prefs = DictationPreferences.load(
            boolFor: { _ in true },
            stringFor: { key in
                switch key {
                case DefaultsKey.dictationEngine: return "cloud"
                case DefaultsKey.dictationCorrector: return "cloud"
                case DefaultsKey.dictationCloudSpeechProvider: return "groq"
                case DefaultsKey.dictationCloudSpeechModel: return "whisper-large-v3"
                case DefaultsKey.dictationCloudCorrectorProvider: return "anthropic"
                case DefaultsKey.dictationCloudCorrectorModel: return "claude-sonnet-4-6"
                case DefaultsKey.dictationCloudCustomBaseURL: return "  https://api.example.com/v1  "
                default: return nil
                }
            })
        suite.expect(prefs.engine == .cloud
                     && prefs.corrector == .cloud
                     && prefs.cloudSpeechProvider == .groq
                     && prefs.cloudSpeechModel == "whisper-large-v3"
                     && prefs.cloudCorrectorProvider == .anthropic
                     && prefs.cloudCorrectorModel == "claude-sonnet-4-6"
                     && prefs.cloudCustomBaseURL == "https://api.example.com/v1",
                     "DictationPreferences loads cloud engine, corrector, models and trimmed base URL")
    }

    // MARK: - Request builders & response parsers

    private static func requestBuildersAndParsers(_ suite: TestSuite) {
        let wav = DictationWAVEncoder.encode(samples: [0.1, -0.2, 0.3, -0.1], sampleRate: 16_000)

        // OpenAI STT multipart request + JSON parsing
        do {
            let req = try CloudAIClient.buildTranscriptionRequest(
                provider: .openAI,
                baseURL: URL(string: "https://api.openai.com/v1")!,
                apiKey: "sk-test-123",
                model: "gpt-4o-mini-transcribe",
                wavData: wav,
                languageCodes: ["en"],
                languageNames: ["English"],
                hintTerms: ["Vorssaint"],
                boundary: "BOUNDARY")
            let bodyText = String(decoding: req.httpBody ?? Data(), as: UTF8.self)
            let parsed = try CloudAIClient.parseTranscriptionResponse(
                provider: .openAI,
                data: Data("{\"text\":\"Hello Vorssaint\"}".utf8))
            suite.expect(req.url?.absoluteString == "https://api.openai.com/v1/audio/transcriptions"
                         && req.httpMethod == "POST"
                         && req.value(forHTTPHeaderField: "Authorization") == "Bearer sk-test-123"
                         && req.value(forHTTPHeaderField: "Cache-Control") == "no-store"
                         && req.value(forHTTPHeaderField: "Content-Type") == "multipart/form-data; boundary=BOUNDARY"
                         && bodyText.contains("name=\"model\"\r\n\r\ngpt-4o-mini-transcribe")
                         && bodyText.contains("name=\"language\"\r\n\r\nen")
                         && bodyText.contains("name=\"prompt\"\r\n\r\nVorssaint")
                         && bodyText.contains("RIFF")
                         && parsed == "Hello Vorssaint",
                         "OpenAI transcription sends multipart WAV with Bearer auth, no-store cache header, language and dictionary prompt")
        } catch {
            suite.expect(false, "OpenAI transcription builder threw: \(error)")
        }

        // Anthropic Messages request + parsing (and STT rejection)
        do {
            let req = try CloudAIClient.buildTextRequest(
                provider: .anthropic,
                baseURL: URL(string: "https://api.anthropic.com/v1")!,
                apiKey: "sk-ant-test",
                model: "claude-haiku-4-5",
                system: "Fix punctuation",
                user: "<transcript>\nhello world\n</transcript>",
                maxTokens: 256,
                stopSequences: [DictationCorrectionPrompt.closeTag])
            let json = (try? JSONSerialization.jsonObject(with: req.httpBody ?? Data())) as? [String: Any]
            let reply = try CloudAIClient.parseTextResponse(
                provider: .anthropic,
                data: Data("{\"content\":[{\"type\":\"text\",\"text\":\"Hello, world.\"}],\"stop_reason\":\"end_turn\"}".utf8))
            let truncated = try CloudAIClient.parseTextResponse(
                provider: .anthropic,
                data: Data("{\"content\":[{\"type\":\"text\",\"text\":\"Hello\"}],\"stop_reason\":\"max_tokens\"}".utf8))
            var sttRejected = false
            do {
                _ = try CloudAIClient.buildTranscriptionRequest(
                    provider: .anthropic, baseURL: URL(string: "https://api.anthropic.com/v1")!,
                    apiKey: "sk-ant-test", model: "claude-haiku-4-5", wavData: wav)
            } catch let err as CloudAIError where err == .unsupportedProvider {
                sttRejected = true
            }
            suite.expect(req.url?.absoluteString == "https://api.anthropic.com/v1/messages"
                         && req.value(forHTTPHeaderField: "x-api-key") == "sk-ant-test"
                         && req.value(forHTTPHeaderField: "anthropic-version") == CloudAIClient.anthropicVersion
                         && req.value(forHTTPHeaderField: "Cache-Control") == "no-store"
                         && json?["model"] as? String == "claude-haiku-4-5"
                         && json?["system"] as? String == "Fix punctuation"
                         && reply == CloudAITextReply(text: "Hello, world.", truncated: false)
                         && truncated.truncated
                         && sttRejected,
                         "Anthropic uses Messages API headers/body, detects max_tokens truncation and rejects audio STT")
        } catch {
            suite.expect(false, "Anthropic builder threw: \(error)")
        }

        // Gemini audio transcription & text generation (uses x-goog-api-key header, skips thought parts)
        do {
            let sttReq = try CloudAIClient.buildTranscriptionRequest(
                provider: .gemini,
                baseURL: URL(string: "https://generativelanguage.googleapis.com/v1beta")!,
                apiKey: "AIza-test",
                model: "gemini-2.5-flash-lite",
                wavData: wav,
                languageCodes: ["es"],
                languageNames: ["Spanish"],
                hintTerms: ["Vorssaint"])
            let sttJSON = (try? JSONSerialization.jsonObject(with: sttReq.httpBody ?? Data())) as? [String: Any]
            let parts = ((sttJSON?["contents"] as? [[String: Any]])?.first?["parts"] as? [[String: Any]]) ?? []
            let inline = parts.compactMap { $0["inline_data"] as? [String: Any] }.first
            let geminiData = Data("""
            {"candidates":[{"content":{"parts":[{"text":"internal","thought":true},{"text":"Hola Vorssaint"}]},"finishReason":"STOP"}]}
            """.utf8)
            let parsedSTT = try CloudAIClient.parseTranscriptionResponse(provider: .gemini, data: geminiData)
            let parsedCorr = try CloudAIClient.parseTextResponse(provider: .gemini, data: geminiData)
            suite.expect(sttReq.url?.absoluteString == "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash-lite:generateContent"
                         && sttReq.url?.query == nil
                         && sttReq.value(forHTTPHeaderField: "x-goog-api-key") == "AIza-test"
                         && sttReq.value(forHTTPHeaderField: "Cache-Control") == "no-store"
                         && inline?["mime_type"] as? String == "audio/wav"
                         && !(inline?["data"] as? String ?? "").isEmpty
                         && parsedSTT == "Hola Vorssaint"
                         && parsedCorr == CloudAITextReply(text: "Hola Vorssaint", truncated: false),
                         "Gemini authenticates via header (not URL query), sends inline WAV audio and strips thought parts")
        } catch {
            suite.expect(false, "Gemini builder threw: \(error)")
        }

        // OpenAI / Groq text request + reasoning model handling + error mapping
        do {
            let openAIReq = try CloudAIClient.buildTextRequest(
                provider: .openAI, baseURL: URL(string: "https://api.openai.com/v1")!,
                apiKey: "sk-openai", model: "gpt-4.1-mini", system: "sys", user: "usr",
                maxTokens: 200, stopSequences: ["</transcript>"])
            let openAIBody = (try? JSONSerialization.jsonObject(with: openAIReq.httpBody ?? Data())) as? [String: Any]
            let reasoningReq = try CloudAIClient.buildTextRequest(
                provider: .openAI, baseURL: URL(string: "https://api.openai.com/v1")!,
                apiKey: "sk-openai", model: "gpt-5-nano", system: "sys", user: "usr",
                maxTokens: 200, stopSequences: ["</transcript>"])
            let reasoningBody = (try? JSONSerialization.jsonObject(with: reasoningReq.httpBody ?? Data())) as? [String: Any]
            let groqReq = try CloudAIClient.buildTextRequest(
                provider: .groq, baseURL: URL(string: "https://api.groq.com/openai/v1")!,
                apiKey: "gsk-groq", model: "llama-3.3-70b-versatile", system: "sys", user: "usr", maxTokens: 200)
            let groqBody = (try? JSONSerialization.jsonObject(with: groqReq.httpBody ?? Data())) as? [String: Any]
            let parsed = try CloudAIClient.parseTextResponse(
                provider: .groq,
                data: Data("{\"choices\":[{\"message\":{\"content\":\"Clean text.\"},\"finish_reason\":\"stop\"}]}".utf8))
            let err401 = CloudAIClient.mapHTTPError(status: 401, data: Data("{\"error\":{\"message\":\"Bad key\"}}".utf8))
            let err429 = CloudAIClient.mapHTTPError(status: 429, data: Data("{\"error\":{\"message\":\"Slow down\"}}".utf8))
            let err500 = CloudAIClient.mapHTTPError(status: 500, data: Data())
            suite.expect(openAIBody?["max_completion_tokens"] as? Int == 200
                         && openAIBody?["temperature"] as? Int == 0
                         && openAIBody?["stop"] as? [String] == ["</transcript>"]
                         && reasoningBody?["max_completion_tokens"] as? Int == 200
                         && reasoningBody?["temperature"] == nil
                         && reasoningBody?["stop"] == nil
                         && CloudAIClient.isOpenAIReasoningModel("o3-mini")
                         && CloudAIClient.isOpenAIReasoningModel("gpt-5")
                         && !CloudAIClient.isOpenAIReasoningModel("gpt-4.1-mini")
                         && groqBody?["max_tokens"] as? Int == 200
                         && parsed == CloudAITextReply(text: "Clean text.", truncated: false)
                         && err401 == .unauthorized("Bad key")
                         && err429 == .rateLimited("Slow down")
                         && err500 == .serverError(status: 500, message: nil),
                         "OpenAI uses max_completion_tokens, omits temperature/stop for reasoning models, Groq uses max_tokens, and HTTP errors map cleanly")
        } catch {
            suite.expect(false, "OpenAI/Groq builder threw: \(error)")
        }
    }

    // MARK: - Streaming byte-cap enforcement

    private static func streamingAccumulator(_ suite: TestSuite) {
        let headerCap = CloudAIClient.BoundedResponseAccumulator(maximumBytes: 100)
        suite.expect(headerCap.acceptExpectedLength(-1)
                     && headerCap.acceptExpectedLength(100)
                     && !headerCap.acceptExpectedLength(101)
                     && headerCap.exceededLimit,
                     "streaming accumulator rejects oversized Content-Length before receiving body")

        let chunkCap = CloudAIClient.BoundedResponseAccumulator(maximumBytes: 10)
        suite.expect(chunkCap.append(Data(repeating: 1, count: 6))
                     && chunkCap.append(Data(repeating: 2, count: 4))
                     && chunkCap.data.count == 10
                     && !chunkCap.append(Data([3]))
                     && chunkCap.exceededLimit
                     && chunkCap.data.isEmpty,
                     "streaming accumulator aborts and drops buffer mid-stream when chunks exceed the byte cap")
    }

    // MARK: - In-memory credential store facade

    private final class MemoryCredentialStore: CloudAICredentialStoring, @unchecked Sendable {
        private let lock = NSLock()
        private var keys: [CloudAIProvider: String] = [:]
        private var readCount = 0

        var reads: Int { lock.withLock { readCount } }

        func apiKey(for provider: CloudAIProvider) -> String? {
            lock.withLock {
                readCount += 1
                return keys[provider]
            }
        }

        func setAPIKey(_ key: String, for provider: CloudAIProvider) throws {
            let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { throw CloudAICredentialError.emptyKey }
            lock.withLock { keys[provider] = trimmed }
        }

        func removeAPIKey(for provider: CloudAIProvider) throws {
            lock.withLock { keys[provider] = nil }
        }

        func removeAllAPIKeys() throws {
            lock.withLock { keys.removeAll() }
        }

        func configuredProviders() -> Set<CloudAIProvider> {
            lock.withLock { Set(keys.keys) }
        }
    }

    @MainActor
    private static func cloudStore(_ suite: TestSuite) {
        let memory = MemoryCredentialStore()
        try? memory.setAPIKey("sk-preloaded", for: .gemini)
        let store = CloudAIStore(credentials: memory)
        suite.expect(store.configuredProviders == [.gemini]
                     && store.hasAPIKey(for: .gemini)
                     && memory.reads == 0
                     && store.apiKey(for: .gemini) == "sk-preloaded"
                     && store.apiKey(for: .gemini) == "sk-preloaded"
                     && memory.reads == 1,
                     "cloud store checks availability without reading secrets and caches loaded keys in memory")
        try? store.saveAPIKey("  sk-ant-123  ", for: .anthropic)
        try? store.saveAPIKey("sk-openai-456", for: .openAI)
        suite.expect(store.configuredProviders == [.gemini, .anthropic, .openAI]
                     && store.hasAPIKey(for: .anthropic)
                     && store.apiKey(for: .anthropic) == "sk-ant-123"
                     && memory.reads == 1,
                     "saving trims the API key and populates both availability and in-memory key caches")
        try? memory.removeAPIKey(for: .gemini)
        store.refresh()
        suite.expect(!store.hasAPIKey(for: .gemini) && store.apiKey(for: .gemini) == nil,
                     "refresh evicts keys removed externally from Keychain")
        try? store.removeAPIKey(for: .anthropic)
        suite.expect(store.configuredProviders == [.openAI]
                     && !store.hasAPIKey(for: .anthropic)
                     && store.apiKey(for: .anthropic) == nil,
                     "removing an API key clears that provider only")
        try? store.removeAllAPIKeys()
        suite.expect(store.configuredProviders.isEmpty && !store.hasAPIKey(for: .openAI),
                     "removeAllAPIKeys clears every stored provider key")
    }

    // MARK: - CloudSpeechEngine & CloudLanguageModelCorrector

    private static func cloudEngineAndCorrector(_ suite: TestSuite) {
        let audio = DictationAudio(samples: Array(repeating: 0.25, count: 1_600), sampleRate: 16_000)
        var prefs = DictationPreferences.load(boolFor: { _ in false }, stringFor: { _ in nil })
        prefs.engine = .cloud
        prefs.corrector = .cloud
        prefs.cloudSpeechProvider = .openAI
        prefs.cloudCorrectorProvider = .anthropic
        let snapshot = prefs

        let unconfiguredEngine = CloudSpeechEngine(
            client: CloudAIClient { _ in throw CloudAIError.network("should not call") },
            preferencesProvider: { snapshot },
            hasAPIKeyProvider: { _ in false },
            apiKeyProvider: { _ in nil })
        let unconfiguredCorrector = CloudLanguageModelCorrector(
            client: CloudAIClient { _ in throw CloudAIError.network("should not call") },
            preferencesProvider: { snapshot },
            hasAPIKeyProvider: { _ in false },
            apiKeyProvider: { _ in nil })
        suite.expect(unconfiguredEngine.knownAvailability() == .unsupported(.cloudNotConfigured)
                     && unconfiguredCorrector.availability() == .cloudNotConfigured,
                     "cloud engine and corrector report cloudNotConfigured when no API key is saved")

        let okResponse: @Sendable (URL, String) -> (Data, HTTPURLResponse) = { url, body in
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (Data(body.utf8), response)
        }
        let sttEngine = CloudSpeechEngine(
            client: CloudAIClient { req in
                okResponse(req.url!, "{\"text\":\"um meet on friday wait no thursday\"}")
            },
            preferencesProvider: { snapshot },
            hasAPIKeyProvider: { $0 == .openAI },
            apiKeyProvider: { $0 == .openAI ? "sk-openai" : nil })

        let claudeCorrector = CloudLanguageModelCorrector(
            client: CloudAIClient { req in
                okResponse(req.url!, "{\"content\":[{\"type\":\"text\",\"text\":\"Meet on Thursday.\"}],\"stop_reason\":\"end_turn\"}")
            },
            preferencesProvider: { snapshot },
            hasAPIKeyProvider: { $0 == .anthropic },
            apiKeyProvider: { $0 == .anthropic ? "sk-ant" : nil })

        let authFailEngine = CloudSpeechEngine(
            client: CloudAIClient { req in
                let response = HTTPURLResponse(url: req.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
                return (Data("{\"error\":{\"message\":\"Invalid key\"}}".utf8), response)
            },
            preferencesProvider: { snapshot },
            hasAPIKeyProvider: { _ in true },
            apiKeyProvider: { _ in "bad" })

        let failingCorrector = CloudLanguageModelCorrector(
            client: CloudAIClient { req in
                let response = HTTPURLResponse(url: req.url!, statusCode: 503, httpVersion: nil, headerFields: nil)!
                return (Data(), response)
            },
            preferencesProvider: { snapshot },
            hasAPIKeyProvider: { _ in true },
            apiKeyProvider: { _ in "sk-ant" })

        let redirectClient = CloudAIClient { req in
            let response = HTTPURLResponse(url: req.url!, statusCode: 302, httpVersion: nil, headerFields: ["Location": "https://evil.example"])!
            return (Data(), response)
        }

        let sem = DispatchSemaphore(value: 0)
        final class Results: @unchecked Sendable {
            var transcribed = ""
            var corrected = ""
            var authError: DictationError?
            var fallbackText = ""
            var redirectBlocked = false
        }
        let results = Results()
        Task {
            results.transcribed = (try? await sttEngine.transcribe(audio, languages: [DictationLanguage(identifier: "en")]).text) ?? ""
            results.corrected = (try? await claudeCorrector.correct(
                "um meet on friday wait no thursday",
                language: DictationLanguage(identifier: "en"),
                appName: "Notes")) ?? ""
            do {
                _ = try await authFailEngine.transcribe(audio, languages: [])
            } catch let error as DictationError {
                results.authError = error
            } catch {}
            results.fallbackText = (try? await failingCorrector.correct(
                "keep original text", language: .automatic, appName: nil)) ?? ""
            do {
                try await redirectClient.testConnection(
                    provider: .openAI, baseURL: URL(string: "https://api.openai.com/v1")!, apiKey: "sk-test")
            } catch let error as CloudAIError {
                if case .serverError(status: 302, _) = error { results.redirectBlocked = true }
            } catch {}
            sem.signal()
        }
        sem.wait()

        suite.expect(sttEngine.knownAvailability() == .available
                     && claudeCorrector.availability() == .available
                     && results.transcribed == "um meet on friday wait no thursday"
                     && results.corrected == "Meet on Thursday."
                     && results.authError == .cloudAuthenticationFailed
                     && results.fallbackText == "keep original text"
                     && results.redirectBlocked,
                     "cloud engine transcribes, Claude corrector cleans text, auth errors surface, corrector falls back on failure and redirects are rejected")
    }

    // MARK: - Localization contracts

    private static func localizationContracts(_ suite: TestSuite) {
        let base = FeatureStrings.dictationCloud(.enUS)
        for lang in AppLanguage.allCases {
            let strings = FeatureStrings.dictationCloud(lang)
            LocalizationTests.check(strings, against: base, name: "DictationCloudStrings/\(lang.rawValue)", suite: suite)
            let vals = Mirror(reflecting: strings).children.compactMap { $0.value as? String }
            suite.expect(vals.allSatisfy { !$0.contains("...") },
                         "DictationCloudStrings uses ellipsis character in \(lang.rawValue)")
            suite.expect(DictationSettingsSupport.liveTranscriptionNote(engine: .cloud, selectedModel: nil,
                                                                        strings: FeatureStrings.dictation(lang),
                                                                        cloud: strings) == strings.liveCloudUnsupported
                         && DictationSettingsSupport.correctorExplanation(.cloudNotConfigured,
                                                                          strings: FeatureStrings.dictation(lang),
                                                                          cloud: strings) == strings.configurePrompt,
                         "settings support surfaces localized cloud notices in \(lang.rawValue)")
        }
    }
}
