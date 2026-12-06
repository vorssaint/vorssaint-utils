// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// A LiteLLM gateway budget reading, independent of Claude OAuth and local token estimates.
struct LiteLLMBudget: Equatable {
    static let maximumBytes = 256 * 1024
    let spend: Double
    let cap: Double?
    let reset: Date?
    let observed: Date

    private struct Response: Decodable {
        let spend: Double
        let max_budget: Double?
        let budget_reset_at: String?
    }

    /// https://docs.litellm.ai/docs/proxy/virtual_keys#spend-tracking
    private struct KeyInfo: Decodable {
        let info: Response
    }

    static func decode(_ data: Data, now: Date) -> Self? {
        guard data.count <= maximumBytes, let value = try? JSONDecoder().decode(KeyInfo.self, from: data).info,
              value.spend.isFinite, value.spend >= 0,
              value.max_budget.map({ $0.isFinite && $0 >= 0 }) ?? true else { return nil }
        let reset = value.budget_reset_at.flatMap(AgentTimestamp.parse)
        guard value.budget_reset_at == nil || reset.map({ $0 > now }) == true else { return nil }
        return Self(spend: value.spend, cap: value.max_budget, reset: reset, observed: now)
    }
}
