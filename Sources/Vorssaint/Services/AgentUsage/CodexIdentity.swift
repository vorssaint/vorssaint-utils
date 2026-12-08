// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Who is signed in to the usual Codex home, read from the claims of the
/// sign-in's identity token. Only the address and the account's id are taken
/// and kept in memory: the token itself is neither stored nor sent anywhere.
struct CodexIdentity: Equatable {
    let account: String?
    let email: String?

    /// What tells one login from another: the account's id, or else its address.
    var key: String? { account ?? email }

    /// `$CODEX_HOME`, or `~/.codex`.
    static func authURL(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                        environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        let base = environment["CODEX_HOME"].flatMap { $0.hasPrefix("/") ? URL(fileURLWithPath: $0, isDirectory: true) : nil }
            ?? home.appendingPathComponent(".codex", isDirectory: true)
        return base.appendingPathComponent("auth.json")
    }

    /// Nil when there is no readable sign-in, such as one kept in the Keychain or an API key.
    static func read(at url: URL) -> CodexIdentity? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              (attributes[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(),
              let size = (attributes[.size] as? NSNumber)?.intValue, size > 0, size <= 256 * 1024,
              let data = try? Data(contentsOf: url) else { return nil }
        return decode(data)
    }

    static func decode(_ data: Data) -> CodexIdentity? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tokens = object["tokens"] as? [String: Any],
              let token = tokens["id_token"] as? String else { return nil }
        let parts = token.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var payload = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
        guard let bytes = Data(base64Encoded: payload),
              let claims = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any] else { return nil }
        let email = (claims["email"] as? String).flatMap { $0.isEmpty || $0.count > 200 ? nil : $0 }
        let auth = claims["https://api.openai.com/auth"] as? [String: Any]
        let account = (auth?["chatgpt_account_id"] as? String).flatMap { $0.isEmpty || $0.count > 100 ? nil : $0 }
        guard email != nil || account != nil else { return nil }
        return CodexIdentity(account: account, email: email)
    }
}
