// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Claude Code's own cumulative figures. The daily series and session logs
/// overlap these totals and must never be added to them.
struct ClaudeAllTimeUsage: Equatable, Sendable {
    let input, output, cacheRead, cacheWrite, total: Int64
    let firstSessionDate: Date?

    private struct Cache: Decodable {
        let modelUsage: [String: Model]
        let firstSessionDate: String?
    }

    private struct Model: Decodable {
        let inputTokens, outputTokens, cacheReadInputTokens, cacheCreationInputTokens: Int64?
    }

    static func decode(_ data: Data) -> Self? {
        guard let cache = try? JSONDecoder().decode(Cache.self, from: data),
              !cache.modelUsage.isEmpty else { return nil }
        var input: Int64 = 0, output: Int64 = 0, reads: Int64 = 0, writes: Int64 = 0, total: Int64 = 0
        for model in cache.modelUsage.values {
            let counts = [model.inputTokens, model.outputTokens, model.cacheReadInputTokens,
                          model.cacheCreationInputTokens].compactMap { $0 }
            guard !counts.isEmpty else { return nil }
            // Once the running total fits, each nonnegative subtotal fits too.
            for count in counts {
                guard count >= 0, count <= Int64.max - total else { return nil }
                total += count
            }
            input += model.inputTokens ?? 0
            output += model.outputTokens ?? 0
            reads += model.cacheReadInputTokens ?? 0
            writes += model.cacheCreationInputTokens ?? 0
        }
        return Self(input: input, output: output, cacheRead: reads, cacheWrite: writes, total: total,
                    firstSessionDate: cache.firstSessionDate.flatMap(sessionDate))
    }

    private static func sessionDate(_ text: String) -> Date? {
        guard text.utf8.count <= 64 else { return nil }
        guard text.utf8.count == 10 else { return AgentTimestamp.parse(text) }
        // A calendar day without a time zone should stay on that local day.
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: text)
    }
}
