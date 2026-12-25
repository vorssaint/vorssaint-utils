// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum CloudAIError: Error, Equatable, Sendable {
    case notConfigured
    case unsupportedProvider
    case invalidBaseURL
    case invalidModel
    case unauthorized(String?)
    case rateLimited(String?)
    case serverError(status: Int, message: String?)
    case responseTooLarge
    case invalidResponse
    case network(String)
    case cancelled
}

struct CloudAITextReply: Equatable, Sendable {
    let text: String
    let truncated: Bool
}

/// Stateless HTTP client for Cloud AI audio transcription and text generation.
/// Uses ephemeral cookie-free sessions, sets `Cache-Control: no-store`, rejects
/// HTTP redirects so API keys never leave the configured host, and enforces a
/// streaming byte limit while receiving response chunks.
struct CloudAIClient: Sendable {
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

    static let maximumResponseBytes = 2 * 1024 * 1024
    static let transcriptionTimeout: TimeInterval = 45
    static let textTimeout: TimeInterval = 25
    static let connectionTestTimeout: TimeInterval = 12
    static let anthropicVersion = "2023-06-01"

    static let shared = CloudAIClient()

    private let transport: Transport

    init(transport: @escaping Transport = CloudAIClient.liveTransport) {
        self.transport = transport
    }

    // MARK: - Streaming bounded transport

    /// Accumulates response chunks while enforcing `maximumBytes` before buffering
    /// an oversized payload, and rejects every HTTP redirect.
    final class BoundedResponseAccumulator: @unchecked Sendable {
        let maximumBytes: Int
        private(set) var data = Data()
        private(set) var exceededLimit = false

        init(maximumBytes: Int = CloudAIClient.maximumResponseBytes) {
            self.maximumBytes = max(1, maximumBytes)
        }

        func acceptExpectedLength(_ expected: Int64) -> Bool {
            if expected > Int64(maximumBytes) {
                exceededLimit = true
                return false
            }
            return true
        }

        func append(_ chunk: Data) -> Bool {
            guard !exceededLimit, data.count + chunk.count <= maximumBytes else {
                exceededLimit = true
                data.removeAll(keepingCapacity: false)
                return false
            }
            data.append(chunk)
            return true
        }
    }

    private final class BoundedStreamDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private let lock = NSLock()
        private let accumulator: BoundedResponseAccumulator
        private var httpResponse: HTTPURLResponse?
        private var continuation: CheckedContinuation<(Data, HTTPURLResponse), Error>?
        private var finished = false
        private weak var session: URLSession?

        init(maximumBytes: Int, continuation: CheckedContinuation<(Data, HTTPURLResponse), Error>) {
            self.accumulator = BoundedResponseAccumulator(maximumBytes: maximumBytes)
            self.continuation = continuation
        }

        func attach(session: URLSession) {
            lock.withLock { self.session = session }
        }

        private func finish(with result: Result<(Data, HTTPURLResponse), Error>) {
            let (cont, session) = lock.withLock { () -> (CheckedContinuation<(Data, HTTPURLResponse), Error>?, URLSession?) in
                guard !finished else { return (nil, nil) }
                finished = true
                let c = continuation
                continuation = nil
                let s = self.session
                self.session = nil
                return (c, s)
            }
            session?.invalidateAndCancel()
            cont?.resume(with: result)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask,
                        didReceive response: URLResponse,
                        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            guard let http = response as? HTTPURLResponse else {
                completionHandler(.cancel)
                finish(with: .failure(CloudAIError.invalidResponse))
                return
            }
            let allowed = lock.withLock { () -> Bool in
                self.httpResponse = http
                return accumulator.acceptExpectedLength(response.expectedContentLength)
            }
            if !allowed {
                completionHandler(.cancel)
                finish(with: .failure(CloudAIError.responseTooLarge))
                return
            }
            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
            let accepted = lock.withLock { accumulator.append(chunk) }
            if !accepted {
                dataTask.cancel()
                finish(with: .failure(CloudAIError.responseTooLarge))
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            let (exceeded, response, data) = lock.withLock {
                (accumulator.exceededLimit, httpResponse, accumulator.data)
            }
            if exceeded {
                finish(with: .failure(CloudAIError.responseTooLarge))
                return
            }
            if let error {
                if let urlError = error as? URLError, urlError.code == .cancelled {
                    finish(with: .failure(CloudAIError.cancelled))
                } else {
                    finish(with: .failure(CloudAIError.network(error.localizedDescription)))
                }
                return
            }
            guard let response else {
                finish(with: .failure(CloudAIError.invalidResponse))
                return
            }
            finish(with: .success((data, response)))
        }
    }

    static let liveTransport: Transport = { request in
        try await sendBounded(request, maximumBytes: maximumResponseBytes)
    }

    static func sendBounded(_ request: URLRequest, maximumBytes: Int = maximumResponseBytes) async throws -> (Data, HTTPURLResponse) {
        if Task.isCancelled { throw CloudAIError.cancelled }
        let box = TaskHandleBox()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let configuration = URLSessionConfiguration.ephemeral
                configuration.urlCache = nil
                configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
                configuration.httpCookieStorage = nil
                configuration.httpCookieAcceptPolicy = .never
                configuration.httpShouldSetCookies = false
                configuration.urlCredentialStorage = nil
                configuration.waitsForConnectivity = false
                configuration.timeoutIntervalForRequest = request.timeoutInterval
                configuration.timeoutIntervalForResource = request.timeoutInterval + 15

                let delegate = BoundedStreamDelegate(maximumBytes: maximumBytes, continuation: continuation)
                let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
                delegate.attach(session: session)
                let task = session.dataTask(with: request)
                if box.install(session: session, task: task) {
                    task.resume()
                } else {
                    session.invalidateAndCancel()
                }
            }
        } onCancel: {
            box.cancel()
        }
    }

    private final class TaskHandleBox: @unchecked Sendable {
        private let lock = NSLock()
        private var cancelled = false
        private var session: URLSession?
        private var task: URLSessionDataTask?

        func install(session: URLSession, task: URLSessionDataTask) -> Bool {
            lock.withLock {
                if cancelled { return false }
                self.session = session
                self.task = task
                return true
            }
        }

        func cancel() {
            let (session, task) = lock.withLock { () -> (URLSession?, URLSessionDataTask?) in
                cancelled = true
                defer { self.session = nil; self.task = nil }
                return (self.session, self.task)
            }
            task?.cancel()
            session?.invalidateAndCancel()
        }
    }

    // MARK: - Public operations

    func transcribeAudio(provider: CloudAIProvider,
                         baseURL: URL,
                         apiKey: String?,
                         model: String,
                         wavData: Data,
                         languageCodes: [String] = [],
                         languageNames: [String] = [],
                         hintTerms: [String] = []) async throws -> String {
        let request = try Self.buildTranscriptionRequest(
            provider: provider, baseURL: baseURL, apiKey: apiKey, model: model,
            wavData: wavData, languageCodes: languageCodes, languageNames: languageNames, hintTerms: hintTerms)
        let (data, response) = try await execute(request)
        guard (200..<300).contains(response.statusCode) else {
            throw Self.mapHTTPError(status: response.statusCode, data: data)
        }
        return try Self.parseTranscriptionResponse(provider: provider, data: data)
    }

    func generateText(provider: CloudAIProvider,
                      baseURL: URL,
                      apiKey: String?,
                      model: String,
                      system: String,
                      user: String,
                      maxTokens: Int,
                      stopSequences: [String] = []) async throws -> CloudAITextReply {
        let request = try Self.buildTextRequest(
            provider: provider, baseURL: baseURL, apiKey: apiKey, model: model,
            system: system, user: user, maxTokens: maxTokens, stopSequences: stopSequences)
        let (data, response) = try await execute(request)
        guard (200..<300).contains(response.statusCode) else {
            throw Self.mapHTTPError(status: response.statusCode, data: data)
        }
        return try Self.parseTextResponse(provider: provider, data: data)
    }

    func testConnection(provider: CloudAIProvider,
                        baseURL: URL,
                        apiKey: String?) async throws {
        let request = try Self.buildTestConnectionRequest(provider: provider, baseURL: baseURL, apiKey: apiKey)
        let (data, response) = try await execute(request)
        guard (200..<300).contains(response.statusCode) else {
            throw Self.mapHTTPError(status: response.statusCode, data: data)
        }
    }

    private func execute(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        if Task.isCancelled { throw CloudAIError.cancelled }
        do {
            let (data, response) = try await transport(request)
            if (300..<400).contains(response.statusCode) {
                throw CloudAIError.serverError(status: response.statusCode, message: "Redirect rejected")
            }
            return (data, response)
        } catch let error as CloudAIError {
            throw error
        } catch is CancellationError {
            throw CloudAIError.cancelled
        } catch let error as URLError where error.code == .cancelled {
            throw CloudAIError.cancelled
        } catch {
            throw CloudAIError.network(error.localizedDescription)
        }
    }

    // MARK: - Request builders

    static func buildTranscriptionRequest(provider: CloudAIProvider,
                                          baseURL: URL,
                                          apiKey: String?,
                                          model: String,
                                          wavData: Data,
                                          languageCodes: [String] = [],
                                          languageNames: [String] = [],
                                          hintTerms: [String] = [],
                                          boundary: String = "Vorssaint-\(UUID().uuidString)") throws -> URLRequest {
        guard provider.supportsSpeech else { throw CloudAIError.unsupportedProvider }
        guard CloudAIEndpoint.isValidModelIdentifier(model) else { throw CloudAIError.invalidModel }
        let explicitLanguage = languageCodes.count == 1 ? languageCodes[0] : nil

        switch provider {
        case .openAI, .groq, .custom:
            let url = baseURL.appendingPathComponent("audio/transcriptions")
            var request = URLRequest(url: url, timeoutInterval: transcriptionTimeout)
            request.httpMethod = "POST"
            applyCommonHeaders(to: &request, provider: provider, apiKey: apiKey)
            request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
            request.httpBody = multipartAudioBody(
                wav: wavData, model: model, language: explicitLanguage, hintTerms: hintTerms, boundary: boundary)
            return request

        case .gemini:
            let url = try geminiGenerateURL(baseURL: baseURL, model: model)
            var request = URLRequest(url: url, timeoutInterval: transcriptionTimeout)
            request.httpMethod = "POST"
            applyCommonHeaders(to: &request, provider: provider, apiKey: apiKey)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let prompt = geminiTranscriptionPrompt(languageNames: languageNames, hintTerms: hintTerms)
            let body: [String: Any] = [
                "contents": [[
                    "role": "user",
                    "parts": [
                        ["text": prompt],
                        ["inline_data": [
                            "mime_type": "audio/wav",
                            "data": wavData.base64EncodedString(),
                        ]],
                    ],
                ]],
                "generationConfig": [
                    "temperature": 0,
                ],
            ]
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            return request

        case .anthropic:
            throw CloudAIError.unsupportedProvider
        }
    }

    static func buildTextRequest(provider: CloudAIProvider,
                                 baseURL: URL,
                                 apiKey: String?,
                                 model: String,
                                 system: String,
                                 user: String,
                                 maxTokens: Int,
                                 stopSequences: [String] = []) throws -> URLRequest {
        guard CloudAIEndpoint.isValidModelIdentifier(model) else { throw CloudAIError.invalidModel }
        let clampedTokens = max(64, min(maxTokens, 4_096))

        switch provider {
        case .openAI, .groq, .custom:
            let url = baseURL.appendingPathComponent("chat/completions")
            var request = URLRequest(url: url, timeoutInterval: textTimeout)
            request.httpMethod = "POST"
            applyCommonHeaders(to: &request, provider: provider, apiKey: apiKey)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            var body: [String: Any] = [
                "model": model,
                "messages": [
                    ["role": "system", "content": system],
                    ["role": "user", "content": user],
                ],
                "temperature": 0,
            ]
            if provider == .openAI {
                body["max_completion_tokens"] = clampedTokens
            } else {
                body["max_tokens"] = clampedTokens
            }
            if !stopSequences.isEmpty {
                body["stop"] = stopSequences
            }
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            return request

        case .anthropic:
            let url = baseURL.appendingPathComponent("messages")
            var request = URLRequest(url: url, timeoutInterval: textTimeout)
            request.httpMethod = "POST"
            applyCommonHeaders(to: &request, provider: provider, apiKey: apiKey)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            var body: [String: Any] = [
                "model": model,
                "max_tokens": clampedTokens,
                "temperature": 0,
                "system": system,
                "messages": [
                    ["role": "user", "content": user],
                ],
            ]
            if !stopSequences.isEmpty {
                body["stop_sequences"] = stopSequences
            }
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            return request

        case .gemini:
            let url = try geminiGenerateURL(baseURL: baseURL, model: model)
            var request = URLRequest(url: url, timeoutInterval: textTimeout)
            request.httpMethod = "POST"
            applyCommonHeaders(to: &request, provider: provider, apiKey: apiKey)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            var config: [String: Any] = [
                "temperature": 0,
                "maxOutputTokens": clampedTokens,
            ]
            if !stopSequences.isEmpty {
                config["stopSequences"] = stopSequences
            }
            let body: [String: Any] = [
                "systemInstruction": [
                    "parts": [["text": system]],
                ],
                "contents": [[
                    "role": "user",
                    "parts": [["text": user]],
                ]],
                "generationConfig": config,
            ]
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            return request
        }
    }

    static func buildTestConnectionRequest(provider: CloudAIProvider,
                                           baseURL: URL,
                                           apiKey: String?) throws -> URLRequest {
        let url = baseURL.appendingPathComponent("models")
        var request = URLRequest(url: url, timeoutInterval: connectionTestTimeout)
        request.httpMethod = "GET"
        applyCommonHeaders(to: &request, provider: provider, apiKey: apiKey)
        return request
    }

    // MARK: - Response parsers

    static func parseTranscriptionResponse(provider: CloudAIProvider, data: Data) throws -> String {
        switch provider {
        case .openAI, .groq, .custom:
            if let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
               let text = json["text"] as? String {
                return text
            }
            if let plain = String(data: data, encoding: .utf8),
               !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               !plain.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{") {
                return plain
            }
            throw CloudAIError.invalidResponse

        case .gemini:
            return try parseGeminiText(data: data).text

        case .anthropic:
            throw CloudAIError.unsupportedProvider
        }
    }

    static func parseTextResponse(provider: CloudAIProvider, data: Data) throws -> CloudAITextReply {
        switch provider {
        case .openAI, .groq, .custom:
            guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let choices = json["choices"] as? [[String: Any]],
                  let first = choices.first,
                  let message = first["message"] as? [String: Any]
            else { throw CloudAIError.invalidResponse }
            let finish = first["finish_reason"] as? String
            let text: String
            if let content = message["content"] as? String {
                text = content
            } else if let parts = message["content"] as? [[String: Any]] {
                text = parts.compactMap { $0["text"] as? String }.joined()
            } else {
                throw CloudAIError.invalidResponse
            }
            return CloudAITextReply(text: text, truncated: finish == "length")

        case .anthropic:
            guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let blocks = json["content"] as? [[String: Any]]
            else { throw CloudAIError.invalidResponse }
            let text = blocks.compactMap { block -> String? in
                guard (block["type"] as? String) == "text" else { return nil }
                return block["text"] as? String
            }.joined()
            let stopReason = json["stop_reason"] as? String
            return CloudAITextReply(text: text, truncated: stopReason == "max_tokens")

        case .gemini:
            return try parseGeminiText(data: data)
        }
    }

    static func mapHTTPError(status: Int, data: Data) -> CloudAIError {
        let message = extractErrorMessage(from: data)
        switch status {
        case 401, 403:
            return .unauthorized(message)
        case 429:
            return .rateLimited(message)
        default:
            return .serverError(status: status, message: message)
        }
    }

    // MARK: - Helpers

    private static func applyCommonHeaders(to request: inout URLRequest, provider: CloudAIProvider, apiKey: String?) {
        let trimmed = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        request.setValue("Vorssaint", forHTTPHeaderField: "User-Agent")
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        switch provider {
        case .openAI, .groq, .custom:
            if !trimmed.isEmpty {
                request.setValue("Bearer \(trimmed)", forHTTPHeaderField: "Authorization")
            }
        case .anthropic:
            if !trimmed.isEmpty {
                request.setValue(trimmed, forHTTPHeaderField: "x-api-key")
            }
            request.setValue(anthropicVersion, forHTTPHeaderField: "anthropic-version")
        case .gemini:
            if !trimmed.isEmpty {
                request.setValue(trimmed, forHTTPHeaderField: "x-goog-api-key")
            }
        }
    }

    private static func geminiGenerateURL(baseURL: URL, model: String) throws -> URL {
        let clean = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard CloudAIEndpoint.isValidModelIdentifier(clean) else { throw CloudAIError.invalidModel }
        let suffix = clean.hasPrefix("models/") ? String(clean.dropFirst(7)) : clean
        guard !suffix.isEmpty, !suffix.contains("/") else { throw CloudAIError.invalidModel }
        return baseURL.appendingPathComponent("models").appendingPathComponent("\(suffix):generateContent")
    }

    private static func geminiTranscriptionPrompt(languageNames: [String], hintTerms: [String]) -> String {
        var lines = [
            "Transcribe the spoken audio verbatim.",
            "Return only the transcript text, with no timestamps, labels, quotes, commentary or translation.",
            "If there is no speech, return an empty string.",
        ]
        if languageNames.count == 1 {
            lines.append("The speaker is speaking \(languageNames[0]).")
        } else if languageNames.count > 1 {
            lines.append("The speaker may use one of these languages: \(languageNames.joined(separator: ", ")).")
        }
        if !hintTerms.isEmpty {
            let terms = hintTerms.prefix(60).joined(separator: ", ")
            lines.append("Prefer these exact spellings when heard: \(terms).")
        }
        return lines.joined(separator: "\n")
    }

    private static func multipartAudioBody(wav: Data, model: String, language: String?,
                                           hintTerms: [String], boundary: String) -> Data {
        var body = Data()
        func appendField(_ name: String, value: String) {
            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".utf8))
            body.append(Data("\(value)\r\n".utf8))
        }
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"file\"; filename=\"audio.wav\"\r\n".utf8))
        body.append(Data("Content-Type: audio/wav\r\n\r\n".utf8))
        body.append(wav)
        body.append(Data("\r\n".utf8))

        appendField("model", value: model)
        appendField("response_format", value: "json")
        if let language, !language.isEmpty {
            appendField("language", value: language)
        }
        if !hintTerms.isEmpty {
            let prompt = String(hintTerms.prefix(60).joined(separator: ", ").prefix(800))
            appendField("prompt", value: prompt)
        }
        body.append(Data("--\(boundary)--\r\n".utf8))
        return body
    }

    private static func parseGeminiText(data: Data) throws -> CloudAITextReply {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]]
        else { throw CloudAIError.invalidResponse }
        guard let first = candidates.first else {
            return CloudAITextReply(text: "", truncated: false)
        }
        let finishReason = first["finishReason"] as? String
        let parts = (first["content"] as? [String: Any])?["parts"] as? [[String: Any]] ?? []
        let text = parts.compactMap { part -> String? in
            if part["thought"] as? Bool == true { return nil }
            return part["text"] as? String
        }.joined()
        return CloudAITextReply(text: text, truncated: finishReason == "MAX_TOKENS")
    }

    private static func extractErrorMessage(from data: Data) -> String? {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        if let err = json["error"] as? [String: Any], let msg = err["message"] as? String {
            return String(msg.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        }
        if let msg = json["message"] as? String {
            return String(msg.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        }
        return nil
    }
}
