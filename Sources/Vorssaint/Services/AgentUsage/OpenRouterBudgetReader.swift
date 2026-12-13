// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Account metadata stays separate from the transcript-derived API value.
struct OpenRouterBudgetReading: Equatable {
    enum Scope: String, Decodable { case keyLimit = "key_limit", member, workspace, organization }
    let scope: Scope?
    let spentUSD: Decimal?
    let limitUSD: Decimal?
    let remainingUSD: Decimal?
    let resetsAt: Date?
    let observedAt: Date

    var usedFraction: Double? {
        guard let spentUSD, let limitUSD, limitUSD > 0 else { return nil }
        return min(1, max(0, NSDecimalNumber(decimal: spentUSD / limitUSD).doubleValue))
    }

    func isStale(at now: Date) -> Bool {
        now.timeIntervalSince(observedAt) >= 600 || resetsAt.map { $0 <= now } == true
    }
}

enum OpenRouterBudgetError: Error, Equatable {
    case invalidKey, managementKey, unavailable, invalidResponse, storage
    case rateLimited(TimeInterval)
}

/// GET /key works with an ordinary inference key. GET /credits requires a
/// management key and is intentionally outside this feature's scope.
enum OpenRouterBudgetReader {
    static let endpoint = URL(string: "https://openrouter.ai/api/v1/key")!
    static let maximumBytes = 65_536

    private struct Envelope: Decodable {
        struct Payload: Decodable {
            struct Budget: Decodable {
                let scope: String?
                let limit_usd: Decimal
                let spend_usd: Decimal
                let remaining_usd: Decimal
                let resets_at: String?
            }
            let effective_budget: Budget?
            let is_management_key: Bool?
            let is_provisioning_key: Bool?
            let limit: Decimal?
            let limit_remaining: Decimal?
            let limit_reset: String?
            let usage: Decimal?
            let usage_daily: Decimal?
            let usage_weekly: Decimal?
            let usage_monthly: Decimal?
            let include_byok_in_limit: Bool?
            let byok_usage: Decimal?
            let byok_usage_daily: Decimal?
            let byok_usage_weekly: Decimal?
            let byok_usage_monthly: Decimal?
        }
        let data: Payload
    }

    static func decode(_ data: Data, observedAt: Date = Date()) throws -> OpenRouterBudgetReading {
        guard data.count <= maximumBytes else { throw OpenRouterBudgetError.invalidResponse }
        let payload: Envelope.Payload
        do { payload = try JSONDecoder().decode(Envelope.self, from: data).data }
        catch { throw OpenRouterBudgetError.invalidResponse }
        guard payload.is_management_key != true, payload.is_provisioning_key != true else {
            throw OpenRouterBudgetError.managementKey
        }
        if let budget = payload.effective_budget {
            guard valid(budget.limit_usd), valid(budget.spend_usd), valid(budget.remaining_usd, negative: true) else {
                throw OpenRouterBudgetError.invalidResponse
            }
            let reset: Date?
            if let raw = budget.resets_at {
                reset = AgentTimestamp.parse(raw)
                guard reset != nil else { throw OpenRouterBudgetError.invalidResponse }
            } else { reset = nil }
            return OpenRouterBudgetReading(scope: budget.scope.flatMap(OpenRouterBudgetReading.Scope.init(rawValue:)),
                spentUSD: budget.spend_usd, limitUSD: budget.limit_usd, remainingUSD: budget.remaining_usd,
                resetsAt: reset, observedAt: observedAt)
        }

        // Older replies expose only a key limit. A reported remaining amount
        // binds to that limit; lifetime usage does not bind to a rolling cap.
        let spent: Decimal?
        if let limit = payload.limit, let remaining = payload.limit_remaining {
            guard valid(limit), valid(remaining, negative: true), remaining <= limit else {
                throw OpenRouterBudgetError.invalidResponse
            }
            spent = limit - remaining
        } else {
            let usage: Decimal?, byok: Decimal?
            switch payload.limit_reset {
            case "daily": usage = payload.usage_daily; byok = payload.byok_usage_daily
            case "weekly": usage = payload.usage_weekly; byok = payload.byok_usage_weekly
            case "monthly": usage = payload.usage_monthly; byok = payload.byok_usage_monthly
            case nil: usage = payload.usage; byok = payload.byok_usage
            default: usage = nil; byok = nil
            }
            guard usage.map({ valid($0) }) ?? true else { throw OpenRouterBudgetError.invalidResponse }
            if payload.include_byok_in_limit == true {
                guard byok.map({ valid($0) }) ?? true else { throw OpenRouterBudgetError.invalidResponse }
                spent = usage.flatMap { amount in byok.map { amount + $0 } }
            } else { spent = usage }
        }
        guard payload.limit != nil || spent != nil,
              payload.limit.map({ valid($0) }) ?? true,
              spent.map({ valid($0) }) ?? true else { throw OpenRouterBudgetError.invalidResponse }
        let remaining = payload.limit.flatMap { limit in payload.limit_remaining ?? spent.map { limit - $0 } }
        return OpenRouterBudgetReading(scope: .keyLimit, spentUSD: spent, limitUSD: payload.limit,
                                       remainingUSD: remaining, resetsAt: nil, observedAt: observedAt)
    }

    private static func valid(_ amount: Decimal, negative: Bool = false) -> Bool {
        !amount.isNaN && NSDecimalNumber(decimal: amount).doubleValue.isFinite && (negative || amount >= 0)
    }

    static func normalizedKey(_ raw: String) -> String? {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, key.utf8.count <= 4096,
              key.unicodeScalars.allSatisfy({ (33...126).contains($0.value) }) else { return nil }
        return key
    }

    static func fetch(key: String, configuration: URLSessionConfiguration = .ephemeral) async throws -> OpenRouterBudgetReading {
        try Task.checkCancellation()
        guard let key = normalizedKey(key) else { throw OpenRouterBudgetError.invalidKey }
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForResource = 15
        let session = URLSession(configuration: configuration, delegate: RedirectRefusal(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse else { throw OpenRouterBudgetError.unavailable }
            switch http.statusCode {
            case 200: break
            case 401, 403: throw OpenRouterBudgetError.invalidKey
            case 429:
                let seconds = http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 300
                throw OpenRouterBudgetError.rateLimited(seconds.isFinite ? min(3600, max(60, seconds)) : 300)
            default: throw OpenRouterBudgetError.unavailable
            }
            guard response.expectedContentLength <= maximumBytes else { throw OpenRouterBudgetError.invalidResponse }
            var data = Data()
            for try await byte in bytes {
                try Task.checkCancellation()
                guard data.count < maximumBytes else { throw OpenRouterBudgetError.invalidResponse }
                data.append(byte)
            }
            return try decode(data)
        } catch is CancellationError { throw CancellationError() }
        catch let error as OpenRouterBudgetError { throw error }
        catch { throw OpenRouterBudgetError.unavailable }
    }

    private final class RedirectRefusal: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
}
