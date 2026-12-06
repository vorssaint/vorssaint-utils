// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import Security

/// Keychain stores the destination and key together. Preferences contain only a random reference.
struct LiteLLMGateway: Codable {
    let name: String
    let endpoint: URL
    let key: String

    static func endpoint(base: String) -> URL? {
        guard let parts = URLComponents(string: base.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil, let scheme = parts.scheme?.lowercased(),
              scheme == "https" || (scheme == "http" && ["127.0.0.1", "localhost", "[::1]"].contains(host.lowercased())),
              let url = parts.url else { return nil }
        return url.appendingPathComponent("key/info")
    }

    private static func query(_ id: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "com.vorssaint.utils") + ".litellm",
         kSecAttrAccount as String: id]
    }

    func save() throws -> String {
        let id = UUID().uuidString
        var item = Self.query(id)
        item[kSecValueData as String] = try JSONEncoder().encode(self)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        return id
    }

    static func remove(_ id: String) throws {
        guard UUID(uuidString: id) != nil else { return }
        let status = SecItemDelete(query(id) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    private static func load(_ id: String) throws -> Self {
        var item = query(id)
        item[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(item as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
        return try JSONDecoder().decode(Self.self, from: data)
    }

    /// Keep a virtual key on its configured host, even if a reverse proxy redirects.
    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    func fetch() async throws -> LiteLLMBudget {
        var request = URLRequest(url: endpoint)
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 20
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        var data = Data()
        for try await byte in bytes {
            guard data.count < LiteLLMBudget.maximumBytes else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        guard let budget = LiteLLMBudget.decode(data, now: Date()) else { throw URLError(.cannotParseResponse) }
        return budget
    }

    static func reading(_ id: String) async throws -> (String, LiteLLMBudget) {
        let gateway = try load(id)
        return (gateway.name, try await gateway.fetch())
    }
}

/// One configured gateway per Mac. Only a successful reading is shared between card appearances.
struct LiteLLMBudgetCache {
    @MainActor static var shared = Self()
    static let interval: TimeInterval = 60
    private var configuration: String?
    private var value: (String, LiteLLMBudget)?

    mutating func store(_ reading: (String, LiteLLMBudget), for configuration: String) {
        self.configuration = configuration
        value = reading
    }

    func fresh(for configuration: String, at now: Date) -> (String, LiteLLMBudget)? {
        guard configuration == self.configuration, let value,
              value.1.observed <= now, Self.nextCheck(value.1) > now else { return nil }
        return value
    }

    static func nextCheck(_ reading: LiteLLMBudget) -> Date {
        let expiry = reading.observed.addingTimeInterval(interval)
        return min(expiry, reading.reset ?? expiry)
    }
}
