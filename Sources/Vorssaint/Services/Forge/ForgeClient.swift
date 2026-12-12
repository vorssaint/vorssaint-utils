// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Reads one host's accounts. Each provider has one, and nothing outside it
/// knows how its host is asked: a new host is a new client.
protocol ForgeClient {
    /// Who a credential belongs to: the check a sign-in passes before it is kept.
    func profile(host: String, token: String) async throws -> ForgeProfile
    /// Everything the page shows for one account.
    func fetch(_ account: ForgeAccount, token: String, options: ForgeFetchOptions) async throws -> ForgeAccountData
    /// What all time adds to a reading: the account's contributions before
    /// the regular reading's year, and its commits by the week since its
    /// first one. Costlier than a reading, so asked for far less often.
    func history(_ account: ForgeAccount, token: String, options: ForgeFetchOptions) async throws -> ForgeHistory
    func markRead(_ notification: ForgeNotification, account: ForgeAccount, token: String) async throws
    /// Every notification updated before `before`, the way the host's own
    /// "mark all as read" does, so one that arrives meanwhile stays unread.
    func markAllRead(account: ForgeAccount, token: String, before: Date) async throws
}

enum ForgeClients {
    static func client(for provider: ForgeProvider, transport: ForgeTransport = ForgeURLSessionTransport.shared) -> ForgeClient {
        switch provider {
        case .github: return GitHubForgeClient(transport: transport)
        }
    }
}

struct ForgeHTTPResponse {
    let status: Int
    /// Lowercased names.
    let headers: [String: String]
    let body: Data

    func header(_ name: String) -> String? { headers[name.lowercased()] }
}

/// Sends a request and hands back what came back, whatever its status.
/// Tests answer with a double; the app uses `ForgeURLSessionTransport`.
protocol ForgeTransport {
    func send(_ request: URLRequest) async throws -> ForgeHTTPResponse
}

/// Requests without cookies or a cache, bounded in time and size, that
/// follow no redirect off their own host: a credential never travels to
/// another one.
final class ForgeURLSessionTransport: NSObject, ForgeTransport, URLSessionTaskDelegate {
    static let shared = ForgeURLSessionTransport()
    static let maximumSize = 16 * 1024 * 1024

    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 45
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }()

    func send(_ request: URLRequest) async throws -> ForgeHTTPResponse {
        var request = request
        request.setValue("Vorssaint/\(AppInfo.version)", forHTTPHeaderField: "User-Agent")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw ForgeFailure.unreachable
        }
        guard let http = response as? HTTPURLResponse else { throw ForgeFailure.unreadable }
        guard data.count <= Self.maximumSize else { throw ForgeFailure.unreadable }
        var headers: [String: String] = [:]
        for (key, value) in http.allHeaderFields {
            if let key = key as? String, let value = value as? String { headers[key.lowercased()] = value }
        }
        return ForgeHTTPResponse(status: http.statusCode, headers: headers, body: data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        let sameHost = request.url?.scheme == "https" && request.url?.host == task.originalRequest?.url?.host
        completionHandler(sameHost ? request : nil)
    }
}

enum ForgeHTTP {
    /// What a status that is not a success means for the account.
    static func failure(_ response: ForgeHTTPResponse, now: Date = Date()) -> ForgeFailure? {
        switch response.status {
        case 200..<300, 304: return nil
        case 401: return .signedOut
        case 403, 429:
            // A spent allowance says so in its headers; any other refusal is
            // missing access, which a new sign-in grants.
            if let retry = response.header("retry-after").flatMap(TimeInterval.init) {
                return .rateLimited(until: now.addingTimeInterval(retry))
            }
            if response.header("x-ratelimit-remaining") == "0" {
                let reset = response.header("x-ratelimit-reset").flatMap(TimeInterval.init)
                return .rateLimited(until: reset.map { Date(timeIntervalSince1970: $0) })
            }
            return response.status == 429 ? .rateLimited(until: nil) : .signedOut
        case 500...: return .server(status: response.status)
        default: return .unreadable
        }
    }

    static func checked(_ response: ForgeHTTPResponse) throws -> ForgeHTTPResponse {
        if let failure = failure(response) { throw failure }
        return response
    }

    /// A form body, as OAuth token endpoints take.
    static func form(_ fields: [(String, String)]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return Data(fields.map { key, value in
            key + "=" + (value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")
        }.joined(separator: "&").utf8)
    }
}

/// Dates as hosts write them, with or without fractions of a second.
enum ForgeDate {
    static func parse(_ text: String?) -> Date? {
        guard let text else { return nil }
        let plain = ISO8601DateFormatter()
        if let date = plain.date(from: text) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: text)
    }

    static func string(_ date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }

    /// A day for a search qualifier, in UTC as hosts read one.
    static func searchDay(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
