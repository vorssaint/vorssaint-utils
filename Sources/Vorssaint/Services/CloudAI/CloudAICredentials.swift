// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation
import Security

enum CloudAICredentialError: Error, Equatable, Sendable {
    case emptyKey
    case keychainFailure(OSStatus)
}

protocol CloudAICredentialStoring: Sendable {
    func apiKey(for provider: CloudAIProvider) -> String?
    func setAPIKey(_ key: String, for provider: CloudAIProvider) throws
    func removeAPIKey(for provider: CloudAIProvider) throws
    func removeAllAPIKeys() throws
    func configuredProviders() -> Set<CloudAIProvider>
}

/// Stores Cloud AI API keys in the macOS login Keychain, scoped to this app's
/// bundle identifier so Developer and Release builds stay isolated. Keys never
/// enter UserDefaults or settings backups, and are removed on full uninstall.
final class KeychainCloudAICredentialStore: CloudAICredentialStoring, @unchecked Sendable {
    static let serviceSuffix = "cloud-ai"
    static let legacyServiceSuffix = "dictation.cloud"

    let service: String

    init(service: String = KeychainCloudAICredentialStore.defaultService) {
        self.service = service
    }

    static func serviceName(bundleID: String) -> String {
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = trimmed.isEmpty ? "com.vorssaint.utils" : trimmed
        return "\(prefix).\(serviceSuffix)"
    }

    static var defaultService: String {
        serviceName(bundleID: Bundle.main.bundleIdentifier ?? "com.vorssaint.utils")
    }

    /// Removes every Cloud AI Keychain item created by this app during a full uninstall.
    static func removeAllForUninstall(bundleID: String) {
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = trimmed.isEmpty ? "com.vorssaint.utils" : trimmed
        for suffix in [serviceSuffix, legacyServiceSuffix] {
            let query: [CFString: Any] = [
                kSecClass: kSecClassGenericPassword,
                kSecAttrService: "\(prefix).\(suffix)",
                kSecAttrSynchronizable: kCFBooleanFalse as Any,
            ]
            _ = SecItemDelete(query as CFDictionary)
        }
    }

    func apiKey(for provider: CloudAIProvider) -> String? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: provider.rawValue,
            kSecAttrSynchronizable: kCFBooleanFalse as Any,
            kSecReturnData: kCFBooleanTrue as Any,
            kSecMatchLimit: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data,
              let key = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty else { return nil }
        return key
    }

    func setAPIKey(_ key: String, for provider: CloudAIProvider) throws {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else {
            throw CloudAICredentialError.emptyKey
        }
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: provider.rawValue,
            kSecAttrSynchronizable: kCFBooleanFalse as Any,
        ]
        let attributesToUpdate: [CFString: Any] = [
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let updateStatus = SecItemUpdate(query as CFDictionary, attributesToUpdate as CFDictionary)
        if updateStatus == errSecSuccess { return }
        guard updateStatus == errSecItemNotFound else {
            throw CloudAICredentialError.keychainFailure(updateStatus)
        }
        var addQuery = query
        addQuery[kSecValueData] = data
        addQuery[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        addQuery[kSecAttrLabel] = "Vorssaint Cloud AI (\(provider.brandName ?? provider.rawValue))"
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw CloudAICredentialError.keychainFailure(addStatus)
        }
    }

    func removeAPIKey(for provider: CloudAIProvider) throws {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: provider.rawValue,
            kSecAttrSynchronizable: kCFBooleanFalse as Any,
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw CloudAICredentialError.keychainFailure(status)
        }
    }

    func removeAllAPIKeys() throws {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrSynchronizable: kCFBooleanFalse as Any,
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw CloudAICredentialError.keychainFailure(status)
        }
    }

    /// Queries Keychain item metadata only (`kSecReturnAttributes`), avoiding secret reads
    /// and unnecessary Keychain prompts when rendering Settings status badges.
    func configuredProviders() -> Set<CloudAIProvider> {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrSynchronizable: kCFBooleanFalse as Any,
            kSecReturnAttributes: kCFBooleanTrue as Any,
            kSecMatchLimit: kSecMatchLimitAll,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let items = result as? [[CFString: Any]] else { return [] }
        var providers: Set<CloudAIProvider> = []
        for item in items {
            if let raw = item[kSecAttrAccount] as? String, let provider = CloudAIProvider(rawValue: raw) {
                providers.insert(provider)
            }
        }
        return providers
    }
}

/// Thread-safe, actor-independent cache over Cloud AI credentials so services
/// can check availability synchronously and avoid repeated Keychain IPC on every
/// request while still clearing keys immediately on removal or refresh.
final class CloudAICredentialCache: @unchecked Sendable {
    static let shared = CloudAICredentialCache(credentials: KeychainCloudAICredentialStore())

    let credentials: any CloudAICredentialStoring
    private let lock = NSLock()
    private var cachedConfigured: Set<CloudAIProvider>
    private var cachedKeys: [CloudAIProvider: String] = [:]

    init(credentials: any CloudAICredentialStoring) {
        self.credentials = credentials
        self.cachedConfigured = credentials.configuredProviders()
    }

    @discardableResult
    func refresh() -> Set<CloudAIProvider> {
        let current = credentials.configuredProviders()
        lock.withLock {
            cachedConfigured = current
            cachedKeys = cachedKeys.filter { current.contains($0.key) }
        }
        return current
    }

    @discardableResult
    func saveAPIKey(_ key: String, for provider: CloudAIProvider) throws -> Set<CloudAIProvider> {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        try credentials.setAPIKey(trimmed, for: provider)
        return lock.withLock {
            cachedConfigured.insert(provider)
            cachedKeys[provider] = trimmed
            return cachedConfigured
        }
    }

    @discardableResult
    func removeAPIKey(for provider: CloudAIProvider) throws -> Set<CloudAIProvider> {
        try credentials.removeAPIKey(for: provider)
        return lock.withLock {
            cachedConfigured.remove(provider)
            cachedKeys.removeValue(forKey: provider)
            return cachedConfigured
        }
    }

    func removeAllAPIKeys() throws {
        try credentials.removeAllAPIKeys()
        lock.withLock {
            cachedConfigured.removeAll()
            cachedKeys.removeAll()
        }
    }

    var configuredProviders: Set<CloudAIProvider> {
        lock.withLock { cachedConfigured }
    }

    func hasAPIKey(for provider: CloudAIProvider) -> Bool {
        lock.withLock { cachedConfigured.contains(provider) }
    }

    func apiKey(for provider: CloudAIProvider) -> String? {
        if let cached = lock.withLock({ cachedKeys[provider] }) {
            return cached
        }
        guard let loaded = credentials.apiKey(for: provider) else {
            lock.withLock {
                cachedConfigured.remove(provider)
                cachedKeys.removeValue(forKey: provider)
            }
            return nil
        }
        lock.withLock {
            cachedConfigured.insert(provider)
            cachedKeys[provider] = loaded
        }
        return loaded
    }
}

/// Observable facade around Cloud AI API keys for SwiftUI Settings views.
@MainActor
final class CloudAIStore: ObservableObject {
    static let shared = CloudAIStore(cache: .shared)

    let cache: CloudAICredentialCache
    @Published private(set) var configuredProviders: Set<CloudAIProvider>

    init(cache: CloudAICredentialCache) {
        self.cache = cache
        self.configuredProviders = cache.configuredProviders
    }

    convenience init(credentials: any CloudAICredentialStoring) {
        self.init(cache: CloudAICredentialCache(credentials: credentials))
    }

    func refresh() {
        let current = cache.refresh()
        if configuredProviders != current {
            configuredProviders = current
        }
    }

    func saveAPIKey(_ key: String, for provider: CloudAIProvider) throws {
        configuredProviders = try cache.saveAPIKey(key, for: provider)
    }

    func removeAPIKey(for provider: CloudAIProvider) throws {
        configuredProviders = try cache.removeAPIKey(for: provider)
    }

    func removeAllAPIKeys() throws {
        try cache.removeAllAPIKeys()
        configuredProviders = []
    }

    nonisolated func hasAPIKey(for provider: CloudAIProvider) -> Bool {
        cache.hasAPIKey(for: provider)
    }

    nonisolated func apiKey(for provider: CloudAIProvider) -> String? {
        cache.apiKey(for: provider)
    }
}
