// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import LocalAuthentication
import Security

protocol OpenRouterBudgetCredentialStore {
    func load() throws -> String?
    func save(_ key: String) throws
    func delete() throws
}

struct OpenRouterBudgetKeychain: OpenRouterBudgetCredentialStore {
    private static var serviceName: String {
#if VORSSAINT_DEVELOPMENT
        let fallback = "com.vorssaint.utils.dev"
#else
        let fallback = "com.vorssaint.utils"
#endif
        return (Bundle.main.bundleIdentifier ?? fallback) + ".openrouter-budget"
    }
    var service = OpenRouterBudgetKeychain.serviceName
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: "api-key",
         kSecAttrSynchronizable as String: false]
    }

    func load() throws -> String? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        let context = LAContext()
        context.interactionNotAllowed = true
        request[kSecUseAuthenticationContext as String] = context
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data,
              let key = String(data: data, encoding: .utf8) else { throw OpenRouterBudgetError.storage }
        return key
    }

    func save(_ key: String) throws {
        let values: [String: Any] = [kSecValueData as String: Data(key.utf8)]
        var status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            var item = query.merging(values) { _, new in new }
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw OpenRouterBudgetError.storage }
    }

    func delete() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw OpenRouterBudgetError.storage }
    }
}
