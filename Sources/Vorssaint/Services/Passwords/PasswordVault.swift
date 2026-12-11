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
        var query = Self.itemQuery(id: id, service: Self.service)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    // MARK: - Writing

    @discardableResult
    func save(_ entry: PasswordVaultEntry, password: String?) -> Bool {
        var entry = entry.normalized
        entry.modified = Date()
        guard !entry.title.isEmpty else { lastError = .malformed; return false }
        if let password, password.utf8.count > PasswordVaultEntry.maximumPasswordLength {
            lastError = .tooLong
            return false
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
            guard status == errSecSuccess else { lastError = .keychain(status); return false }
        } catch {
            lastError = .malformed
            return false
        }
        reload()
        return true
    }

    @discardableResult
    func delete(_ id: UUID) -> Bool {
        let status = SecItemDelete(Self.itemQuery(id: id, service: Self.service) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            lastError = .keychain(status)
            return false
        }
        reload()
        return true
    }
}
