// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import Security

/// The API key lives in the Keychain, never in preferences: preferences are
/// backed up and exported, a key must not travel with them.
///
/// Each key is stored for the origin of the endpoint it was entered for.
/// Switching to another provider finds no key until one is entered for it,
/// so a token is never sent to a server it was not given for.
enum AIBarKeychain {
    private static let service = "Vorssaint AIBar"
    /// The single shared item earlier builds kept. It is never read: nothing
    /// records which provider it was entered for.
    private static let sharedAccount = "api-key"

    /// The Keychain account for an endpoint, or nil when it has no origin.
    static func account(for endpoint: String) -> String? {
        AIBarEndpoint.origin(endpoint).map { "\(sharedAccount) \($0)" }
    }

    private static func base(account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func read(for endpoint: String) -> String? {
        guard let account = account(for: endpoint) else { return nil }
        var query = base(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func write(_ key: String, for endpoint: String) -> Bool {
        guard let account = account(for: endpoint) else { return false }
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        SecItemDelete(base(account: account) as CFDictionary)
        guard !trimmed.isEmpty else { return true }
        var item = base(account: account)
        item[kSecValueData as String] = Data(trimmed.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    /// Removes the shared key earlier builds stored for every endpoint alike.
    static func discardSharedKey() {
        SecItemDelete(base(account: sharedAccount) as CFDictionary)
    }
}

/// The Keychain as the settings field's store.
struct AIBarKeychainStore: AIBarKeyStoring {
    func read(for endpoint: String) -> String? { AIBarKeychain.read(for: endpoint) }
    @discardableResult func write(_ key: String, for endpoint: String) -> Bool {
        AIBarKeychain.write(key, for: endpoint)
    }
    func discardSharedKey() { AIBarKeychain.discardSharedKey() }
}

/// A client for any `/chat/completions` endpoint that speaks the OpenAI
/// shape: Ollama, LM Studio, OpenAI, OpenRouter and the like. It sends the
/// prompt it is given and nothing else, holds no connection between requests
/// and keeps no history.
enum AIBarClient {
    enum Failure: Error, Equatable {
        case notConfigured
        case insecureEndpoint
        case network(String)
        case status(Int)
        /// The server answered with a redirect, which is never followed.
        /// The status, and where the server pointed, when that is a usable address.
        case redirected(Int, String?)
        case malformed
    }

    /// Refuses every redirect. The privacy level, the transport check and
    /// the key were all chosen for the configured address; following a
    /// redirect would resend the prompt and the key to another origin, or
    /// over plain http, without any of them applied again. Same-origin
    /// redirects are refused too: an endpoint has no need to move.
    final class RedirectRefusal: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.waitsForConnectivity = false
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        return URLSession(configuration: configuration, delegate: RedirectRefusal(), delegateQueue: nil)
    }()

    static func requestBody(model: String, system: String, user: String) -> Data? {
        let body: [String: Any] = [
            "model": model,
            "messages": [["role": "system", "content": system], ["role": "user", "content": user]],
            "temperature": 0,
            "stream": false,
            "max_tokens": 600
        ]
        return try? JSONSerialization.data(withJSONObject: body)
    }

    static func reply(from data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = object["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else { return nil }
        return content
    }

    static func modelNames(from data: Data) -> [String] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = object["data"] as? [[String: Any]] else { return [] }
        return models.compactMap { $0["id"] as? String }.sorted()
    }

    private static func request(_ url: URL, method: String, body: Data?, key: String?) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        if let key, !key.isEmpty { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        return request
    }

    /// Where a refused redirect pointed, for the message that asks the person
    /// to update the address: an absolute http(s) address without credentials,
    /// query or fragment, and short enough for one line. The server chose it,
    /// so nothing else of it is shown.
    static func redirectTarget(location: String?, from base: URL?) -> String? {
        guard let location = location?.trimmingCharacters(in: .whitespacesAndNewlines), !location.isEmpty,
              let resolved = URL(string: location, relativeTo: base)?.absoluteURL,
              var parts = URLComponents(url: resolved, resolvingAgainstBaseURL: true),
              let scheme = parts.scheme?.lowercased(), scheme == "http" || scheme == "https",
              parts.host?.isEmpty == false else { return nil }
        parts.user = nil
        parts.password = nil
        parts.query = nil
        parts.fragment = nil
        guard let text = parts.string else { return nil }
        return text.count <= 120 ? text : String(text.prefix(119)) + "…"
    }

    private static func send(_ request: URLRequest) async throws -> Data {
        do {
            let (data, response) = try await session.data(for: request)
            // A refused redirect ends the task with the redirect response itself.
            if let status = (response as? HTTPURLResponse)?.statusCode, (300..<400).contains(status) {
                let location = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Location")
                throw Failure.redirected(status, redirectTarget(location: location, from: request.url))
            }
            if let status = (response as? HTTPURLResponse)?.statusCode, !(200..<300).contains(status) {
                throw Failure.status(status)
            }
            return data
        } catch let failure as Failure {
            throw failure
        } catch {
            throw Failure.network((error as NSError).localizedDescription)
        }
    }

    static func complete(endpoint: String, model: String, key: String?, system: String, user: String) async throws -> String {
        guard !model.trimmingCharacters(in: .whitespaces).isEmpty else { throw Failure.notConfigured }
        guard AIBarEndpoint.isTransportAcceptable(endpoint),
              let url = AIBarEndpoint.chatCompletionsURL(endpoint) else { throw Failure.insecureEndpoint }
        guard let body = requestBody(model: model, system: system, user: user) else { throw Failure.malformed }
        let data = try await send(request(url, method: "POST", body: body, key: key))
        guard let text = reply(from: data) else { throw Failure.malformed }
        return text
    }

    static func listModels(endpoint: String, key: String?) async throws -> [String] {
        guard AIBarEndpoint.isTransportAcceptable(endpoint),
              let chat = AIBarEndpoint.chatCompletionsURL(endpoint),
              let url = URL(string: chat.absoluteString.replacingOccurrences(of: "/chat/completions", with: "/models"))
        else { throw Failure.insecureEndpoint }
        return modelNames(from: try await send(request(url, method: "GET", body: nil, key: key)))
    }
}
