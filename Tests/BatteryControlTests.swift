// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum BatteryControlTests {
    static func run(_ suite: TestSuite) {
        suite.expect(BatteryControlPolicy.holdCharge(at: 80, limit: 80, wasHolding: false), "hold at the limit")
        suite.expect(BatteryControlPolicy.holdCharge(at: 79, limit: 80, wasHolding: true), "hold in the buffer")
        suite.expect(!BatteryControlPolicy.holdCharge(at: 79, limit: 80, wasHolding: false), "do not enter hold in the buffer")
        suite.expect(!BatteryControlPolicy.holdCharge(at: 78, limit: 80, wasHolding: true), "resume below the buffer")
        suite.expect(BatteryControlPolicy.shouldRestore(current: 80, original: 100, expected: 90, prior: 80),
                     "restore a previous owned value after an interrupted write")
        suite.expect(!BatteryControlPolicy.shouldRestore(current: 85, original: 100, expected: 90, prior: 80),
                     "preserve a charge limit changed outside Vorssaint")
        suite.expect(!BatteryControlPolicy.shouldRestore(current: 100, original: 100, expected: 90, prior: nil),
                     "skip a write when the original setting is already in place")
        let request = BatteryControlRequest.setLimit(nil)
        let wire = try? JSONEncoder().encode(request)
        let decoded = wire.flatMap { try? JSONDecoder().decode(BatteryControlRequest.self, from: $0) }
        if case .setLimit(nil)? = decoded {
            suite.expect(true, "release survives XPC encoding")
        } else {
            suite.expect(false, "release survives XPC encoding")
        }
    }
}
