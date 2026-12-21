// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import Security

/// Saved logins in the login Keychain, one generic password item each. The
/// item's secret is the password; its generic attribute holds the rest as
/// JSON. Listing reads attributes only, so the passwords themselves are read
/// one at a time and only after the person unlocked the vault. Nothing goes
/// over the network and nothing is written anywhere else.
final class PasswordVault: ObservableObject {
    static let shared = PasswordVault()

    enum Failure: Error, Equatable {
        case keychain(OSStatus)
        case malformed
        case tooLong
    }

    @Published private(set) var entries: [PasswordVaultEntry] = []
    @Published private(set) var lastError: Failure?

    /// Separate for the Developer build, so the two never share logins.
    static var service: String { (Bundle.main.bundleIdentifier ?? "com.vorssaint.utils") + ".passwords" }

    /// Authenticator keys sit in their own items, so reading a password
    /// never reads the key and the other way round.
    static var codeService: String { service + ".codes" }

    private init() {}

    // MARK: - Queries, kept pure for tests

    static func baseQuery(service: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service]
    }

    static func itemQuery(id: UUID, service: String) -> [String: Any] {
        var query = baseQuery(service: service)
        query[kSecAttrAccount as String] = id.uuidString
        return query
    }

    static func attributes(for entry: PasswordVaultEntry) throws -> [String: Any] {
        let metadata = try JSONEncoder().encode(entry)
        return [kSecAttrLabel as String: entry.title,
                kSecAttrGeneric as String: metadata,
                kSecAttrDescription as String: "Vorssaint password"]
    }

    static func entry(fromAttributes attributes: [String: Any]) -> PasswordVaultEntry? {
        guard let data = attributes[kSecAttrGeneric as String] as? Data,
              let entry = try? JSONDecoder().decode(PasswordVaultEntry.self, from: data),
              entry.id.uuidString == attributes[kSecAttrAccount as String] as? String else { return nil }
        return entry
    }

    // MARK: - Reading

    func reload() {
        var query = Self.baseQuery(service: Self.service)
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        query[kSecReturnAttributes as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            let items = result as? [[String: Any]] ?? []
            entries = PasswordVaultOrdering.sorted(items.compactMap(Self.entry(fromAttributes:)))
            lastError = nil
        case errSecItemNotFound:
            entries = []
            lastError = nil
        default:
            lastError = .keychain(status)
        }
    }

    /// The secret itself. Callers unlock first; the Keychain may still ask
    /// on its own when the item was written by another build.
    func password(for id: UUID) -> String? {
        secret(for: id, service: Self.service)
    }

    /// The login's one-time code. Same rule as the password: unlock first.
    func oneTimeCode(for id: UUID) -> OneTimeCode? {
        secret(for: id, service: Self.codeService).flatMap(OneTimeCode.parse)
    }

    private func secret(for id: UUID, service: String) -> String? {
        var query = Self.itemQuery(id: id, service: service)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    // MARK: - Writing

    /// A nil `password` or `codeKey` keeps what is stored; an empty
    /// `codeKey` removes the authenticator key.
    @discardableResult
    func save(_ entry: PasswordVaultEntry, password: String?, codeKey: String? = nil) -> Bool {
        var entry = entry.normalized
        entry.modified = Date()
        guard !entry.title.isEmpty else { lastError = .malformed; return false }
        if let password, password.utf8.count > PasswordVaultEntry.maximumPasswordLength {
            lastError = .tooLong
            return false
        }
        let codeKey = codeKey?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let codeKey, !codeKey.isEmpty, OneTimeCode.parse(codeKey) == nil {
            lastError = .malformed
            return false
        }
        if let codeKey { entry.hasCode = codeKey.isEmpty ? nil : true }
        // The key goes in first, so a login never claims one it does not have.
        if let codeKey, !codeKey.isEmpty {
            let status = store(Data(codeKey.utf8), id: entry.id, service: Self.codeService,
                               attributes: [kSecAttrLabel as String: entry.title,
                                            kSecAttrDescription as String: "Vorssaint authenticator key"])
            guard status == errSecSuccess else { lastError = .keychain(status); return false }
        }
        do {
            var attributes = try Self.attributes(for: entry)
            let query = Self.itemQuery(id: entry.id, service: Self.service)
            if let password { attributes[kSecValueData as String] = Data(password.utf8) }
            var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
            if status == errSecItemNotFound {
                var item = query.merging(attributes) { _, new in new }
                if item[kSecValueData as String] == nil { item[kSecValueData as String] = Data() }
                status = SecItemAdd(item as CFDictionary, nil)
            }
            guard status == errSecSuccess else {
                // A login that was never added leaves no key behind.
                if SecItemCopyMatching(query as CFDictionary, nil) == errSecItemNotFound {
                    SecItemDelete(Self.itemQuery(id: entry.id, service: Self.codeService) as CFDictionary)
                }
                lastError = .keychain(status)
                return false
            }
            if codeKey?.isEmpty == true {
                SecItemDelete(Self.itemQuery(id: entry.id, service: Self.codeService) as CFDictionary)
            }
        } catch {
            lastError = .malformed
            return false
        }
        reload()
        return true
    }

    private func store(_ data: Data, id: UUID, service: String, attributes: [String: Any]) -> OSStatus {
        let query = Self.itemQuery(id: id, service: service)
        let values = attributes.merging([kSecValueData as String: data]) { _, new in new }
        let status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        guard status == errSecItemNotFound else { return status }
        return SecItemAdd(query.merging(values) { _, new in new } as CFDictionary, nil)
    }

    @discardableResult
    func delete(_ id: UUID) -> Bool {
        let codeStatus = SecItemDelete(Self.itemQuery(id: id, service: Self.codeService) as CFDictionary)
        guard codeStatus == errSecSuccess || codeStatus == errSecItemNotFound else {
            lastError = .keychain(codeStatus)
            return false
        }
        let status = SecItemDelete(Self.itemQuery(id: id, service: Self.service) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            lastError = .keychain(status)
            return false
        }
        reload()
        return true
    }
}
