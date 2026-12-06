// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// A gateway's account-wide reading, independent of Claude OAuth and local token estimates.
struct ClaudeGatewayBudget: Equatable {
    let spend: Double
    let cap: Double?
    let reset: Date?
    let observed: Date

    private struct Response: Decodable {
        let spend: Double
        let max_budget: Double?
        let budget_reset_at: String?
    }

    static func decode(_ data: Data, now: Date) -> Self? {
        guard data.count <= 16_384, let value = try? JSONDecoder().decode(Response.self, from: data),
              value.spend.isFinite, value.spend >= 0,
              value.max_budget.map({ $0.isFinite && $0 >= 0 }) ?? true else { return nil }
        let reset = value.budget_reset_at.flatMap(AgentTimestamp.parse)
        guard value.budget_reset_at == nil || reset.map({ $0 > now }) == true else { return nil }
        return Self(spend: value.spend, cap: value.max_budget, reset: reset, observed: now)
    }

    /// The fixed helper is installed locally. No executable path or shell command comes from a profile.
    static func read(home: URL, cancellation: BoundedProcessCancellation) -> Self? {
        let path = home.appending(path: "Library/Application Support/VorssaintGateway/read-budget").path
        let result = BoundedProcessRunner.run(path, [], timeout: 25, maxOutputBytes: 16_385, cancellation: cancellation)
        guard result.status == 0, !result.timedOut, !cancellation.isCancelled else { return nil }
        return decode(result.output, now: Date())
    }
}
