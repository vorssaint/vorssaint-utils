// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import Security

/// What an account signs in with. Kept whole in the Keychain, so a host
/// whose tokens expire can keep the refresh token beside the access token.
struct ForgeCredential: Codable, Equatable {
    var accessToken: String
    var refreshToken: String?
    var expires: Date?
    var scopes: [String] = []

    /// A minute's margin, so a request never leaves with a token about to lapse.
    func isExpired(at now: Date) -> Bool {
        expires.map { $0.timeIntervalSince(now) < 60 } ?? false
    }
}

/// Where credentials live. The app's is the Keychain; tests keep theirs in memory.
protocol ForgeSecretStore: AnyObject {
    func read(_ account: String) -> Data?
    @discardableResult func write(_ data: Data, for account: String) -> Bool
    func delete(_ account: String)
}

/// Generic passwords in the login Keychain, one per account, under the
/// app's own service name so the Developer build keeps its own.
final class ForgeKeychain: ForgeSecretStore {
    static let shared = ForgeKeychain()
    private let service: String

    init(service: String = (Bundle.main.bundleIdentifier ?? "com.vorssaint.utils") + ".git-accounts") {
        self.service = service
    }

    private func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    func read(_ account: String) -> Data? {
        var query = query(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    @discardableResult
    func write(_ data: Data, for account: String) -> Bool {
        let update = SecItemUpdate(query(account) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecSuccess { return true }
        guard update == errSecItemNotFound else { return false }
        var item = query(account)
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        item[kSecAttrLabel as String] = "Vorssaint Git account"
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    func delete(_ account: String) {
        SecItemDelete(query(account) as CFDictionary)
    }
}

final class ForgeMemorySecretStore: ForgeSecretStore {
    private(set) var items: [String: Data] = [:]
    func read(_ account: String) -> Data? { items[account] }
    @discardableResult func write(_ data: Data, for account: String) -> Bool { items[account] = data; return true }
    func delete(_ account: String) { items[account] = nil }
}

enum ForgeCredentials {
    static func read(_ accountID: String, store: ForgeSecretStore) -> ForgeCredential? {
        store.read(accountID).flatMap { try? JSONDecoder().decode(ForgeCredential.self, from: $0) }
    }

    @discardableResult
    static func save(_ credential: ForgeCredential, for accountID: String, store: ForgeSecretStore) -> Bool {
        guard let data = try? JSONEncoder().encode(credential) else { return false }
        return store.write(data, for: accountID)
    }
}

/// Borrows the sign-in of a host's command-line tool, as `gh auth token`
/// prints it. Nothing is copied: the tool is asked again on each refresh.
enum ForgeCLIToken {
    /// Where the tool is installed by its own installer, Homebrew and the
    /// usual package managers, then along the app's PATH.
    static func executable(_ cli: ForgeCLI, home: URL = FileManager.default.homeDirectoryForCurrentUser,
                           searchPath: String? = ProcessInfo.processInfo.environment["PATH"]) -> URL? {
        var folders = ["/opt/homebrew/bin", "/usr/local/bin", home.appending(path: ".local/bin").path,
                       "/opt/local/bin", home.appending(path: "bin").path]
        folders += (searchPath ?? "").split(separator: ":").map(String.init).filter { $0.hasPrefix("/") }
        var seen = Set<String>()
        return folders.filter { seen.insert($0).inserted }
            .map { URL(fileURLWithPath: $0, isDirectory: true).appending(path: cli.executable) }
            .first { url in
                var directory: ObjCBool = false
                return FileManager.default.fileExists(atPath: url.path, isDirectory: &directory) && !directory.boolValue
                    && FileManager.default.isExecutableFile(atPath: url.path)
            }
    }

    /// The token the tool keeps for `host`; a failure says whether the tool
    /// is missing or signed out. Runs a process: never on the main thread.
    static func token(_ cli: ForgeCLI, host: String) -> Result<String, ForgeFailure> {
        guard let executable = executable(cli) else { return .failure(.cliMissing) }
        let result = Shell.run(executable.path, cli.tokenArguments(host), timeout: 10, maxOutputBytes: 64 * 1024)
        let token = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard result.status == 0, plausible(token) else { return .failure(.missingCredential) }
        return .success(token)
    }

    /// One line of token characters: anything else is a message, not a token.
    static func plausible(_ token: String) -> Bool {
        !token.isEmpty && token.count < 1024
            && token.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || "_-.".unicodeScalars.contains($0) }
    }
}

/// The OAuth device authorization grant (RFC 8628): the host gives a short
/// code, the person approves it in their browser, and the app asks until
/// the token is ready. GitHub and GitLab both offer it, so one flow serves
/// every host that does.
struct ForgeDeviceFlow {
    struct Authorization: Equatable {
        let deviceCode: String
        let userCode: String
        let verification: URL
        let expires: Date
        var interval: TimeInterval
    }

    enum Poll: Equatable {
        case pending
        /// The host asks for longer between polls.
        case slowDown
        case granted(ForgeCredential)
    }

    let endpoints: ForgeDeviceEndpoints
    let clientID: String
    let scopes: [String]
    let transport: ForgeTransport

    func start(now: Date = Date()) async throws -> Authorization {
        var request = formRequest(endpoints.authorization)
        request.httpBody = ForgeHTTP.form([("client_id", clientID), ("scope", scopes.joined(separator: " "))])
        let response = try await transport.send(request)
        let body = (try? JSONSerialization.jsonObject(with: response.body)) as? [String: Any] ?? [:]
        if let error = body["error"] as? String { throw Self.failure(error) }
        _ = try ForgeHTTP.checked(response)
        guard let device = body["device_code"] as? String, let user = body["user_code"] as? String else {
            throw ForgeFailure.unreadable
        }
        // GitLab names a page that already carries the code; GitHub only the page.
        let page = (body["verification_uri_complete"] as? String) ?? (body["verification_uri"] as? String)
        let expiresIn = (body["expires_in"] as? NSNumber)?.doubleValue ?? 900
        let interval = (body["interval"] as? NSNumber)?.doubleValue ?? 5
        return Authorization(deviceCode: device, userCode: user,
                             verification: page.flatMap(URL.init(string:)) ?? endpoints.verification,
                             expires: now.addingTimeInterval(expiresIn), interval: max(1, interval))
    }

    func poll(_ authorization: Authorization, now: Date = Date()) async throws -> Poll {
        var request = formRequest(endpoints.token)
        request.httpBody = ForgeHTTP.form([("client_id", clientID), ("device_code", authorization.deviceCode),
                                           ("grant_type", "urn:ietf:params:oauth:grant-type:device_code")])
        return try await tokenResponse(request, now: now)
    }

    /// A new access token for one that expired, where the host issues
    /// refresh tokens.
    func refresh(_ credential: ForgeCredential, now: Date = Date()) async throws -> ForgeCredential {
        guard let refreshToken = credential.refreshToken else { throw ForgeFailure.signedOut }
        var request = formRequest(endpoints.token)
        request.httpBody = ForgeHTTP.form([("client_id", clientID), ("refresh_token", refreshToken),
                                           ("grant_type", "refresh_token")])
        guard case .granted(var renewed) = try await tokenResponse(request, now: now) else { throw ForgeFailure.signedOut }
        if renewed.refreshToken == nil { renewed.refreshToken = refreshToken }
        return renewed
    }

    private func tokenResponse(_ request: URLRequest, now: Date) async throws -> Poll {
        let response = try await transport.send(request)
        let body = (try? JSONSerialization.jsonObject(with: response.body)) as? [String: Any] ?? [:]
        if let error = body["error"] as? String {
            switch error {
            case "authorization_pending": return .pending
            case "slow_down": return .slowDown
            default: throw Self.failure(error)
            }
        }
        _ = try ForgeHTTP.checked(response)
        guard let token = body["access_token"] as? String, ForgeCLIToken.plausible(token) else {
            throw ForgeFailure.unreadable
        }
        let expires = (body["expires_in"] as? NSNumber).map { now.addingTimeInterval($0.doubleValue) }
        let scopes = ((body["scope"] as? String) ?? "").split(whereSeparator: { $0 == "," || $0 == " " }).map(String.init)
        return .granted(ForgeCredential(accessToken: token, refreshToken: body["refresh_token"] as? String,
                                        expires: expires, scopes: scopes))
    }

    private func formRequest(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        return request
    }

    static func failure(_ error: String) -> ForgeFailure {
        switch error {
        case "access_denied": return .denied
        case "expired_token", "token_expired": return .expired
        case "incorrect_client_credentials", "invalid_client", "unauthorized_client", "device_flow_disabled":
            return .noClientID
        default: return .unreadable
        }
    }
}
