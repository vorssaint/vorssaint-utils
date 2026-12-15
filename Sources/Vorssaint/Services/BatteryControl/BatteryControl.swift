// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum BatteryControlRequest: Codable, Sendable {
    case status
    case setLimit(Int?)
}

struct BatteryControlSnapshot: Codable, Sendable {
    var supportedLimits: [Int] = []
    var limit: Int?
    var failed = false
}

enum BatteryControlPolicy {
    static func shouldRestore(current: Int, original: Int, expected: Int, prior: Int?) -> Bool {
        current != original && (current == expected || current == prior)
    }

    static func holdCharge(at percent: Int, limit: Int, wasHolding: Bool) -> Bool {
        percent >= limit || (wasHolding && percent > limit - 2)
    }
}
