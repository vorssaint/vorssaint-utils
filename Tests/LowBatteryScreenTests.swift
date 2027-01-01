// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Walks the low battery screen's production policy through whole discharges:
/// when it dims, when it blocks, what a dismissal or a hold buys, and what
/// the charger resets. No window or battery is opened.
enum LowBatteryScreenTests {
    private typealias Reading = LowBatteryScreenReading

    private static func battery(_ percent: Int, minutes: Int? = nil) -> Reading {
        Reading(percent: percent, onBattery: true, minutesLeft: minutes)
    }

    private static func charger(_ percent: Int) -> Reading {
        Reading(percent: percent, onBattery: false, minutesLeft: nil)
    }

    static func run(_ suite: TestSuite) {
        suite.run("LowBatteryScreen") {
            stages(suite)
            dismissals(suite)
            levels(suite)
        }
    }

    private static func stages(_ suite: TestSuite) {
        var policy = LowBatteryScreenPolicy()
        suite.expect(policy.stage(for: battery(11)) == .none, "above the warning level nothing shows")
        suite.expect(policy.stage(for: battery(10)) == .warning, "the warning level itself dims the screen")
        suite.expect(policy.stage(for: battery(6)) == .warning, "between the levels the warning stays")
        suite.expect(policy.stage(for: battery(5)) == .block, "the block level itself blocks")
        suite.expect(policy.stage(for: battery(1)) == .block, "the block holds down to the last percent")
        suite.expect(policy.stage(for: charger(1)) == .none, "the charger clears the block at any level")
        suite.expect(policy.stage(for: charger(8)) == .none, "the charger clears the warning")

        var custom = LowBatteryScreenPolicy()
        custom.warnAt = 20
        custom.blockAt = 8
        suite.expect(custom.stage(for: battery(20)) == .warning && custom.stage(for: battery(8)) == .block,
                     "custom levels move both stages")
    }

    private static func dismissals(_ suite: TestSuite) {
        var policy = LowBatteryScreenPolicy()
        _ = policy.stage(for: battery(9))
        policy.dismiss(.warning, at: 9)
        suite.expect(policy.stage(for: battery(9)) == .none && policy.stage(for: battery(7)) == .none,
                     "a dismissed warning stays away for the rest of the discharge")
        suite.expect(policy.stage(for: battery(5)) == .block, "a dismissed warning does not dismiss the block")

        policy.dismiss(.block, at: 5)
        suite.expect(policy.stage(for: battery(5)) == .none, "holding Esc keeps the block away at that percent")
        suite.expect(policy.stage(for: battery(4)) == .block, "the block returns at the next percent")
        policy.dismiss(.block, at: 4)
        suite.expect(policy.stage(for: battery(4)) == .none && policy.stage(for: battery(3)) == .block,
                     "each hold buys exactly one percent")

        _ = policy.stage(for: charger(3))
        suite.expect(policy.stage(for: battery(9)) == .warning,
                     "unplugging after a charge starts over, with the warning back")

        var recharged = LowBatteryScreenPolicy()
        _ = recharged.stage(for: battery(10))
        recharged.dismiss(.warning, at: 10)
        suite.expect(recharged.stage(for: battery(12)) == .none && recharged.stage(for: battery(10)) == .warning,
                     "climbing back above the warning level re-arms it")

        var untouched = LowBatteryScreenPolicy()
        untouched.dismiss(.none, at: 50)
        suite.expect(untouched.stage(for: battery(10)) == .warning, "dismissing nothing changes nothing")
    }

    private static func levels(_ suite: TestSuite) {
        let defaults = LowBatteryScreenPolicy.sanitized(warn: 10, block: 5)
        suite.expect(defaults == (10, 5), "valid levels pass through")
        let unset = LowBatteryScreenPolicy.sanitized(warn: 0, block: 0)
        suite.expect(unset == (LowBatteryScreenPolicy.defaultWarnPercent, LowBatteryScreenPolicy.defaultBlockPercent),
                     "missing or out-of-range levels fall back to the defaults")
        let inverted = LowBatteryScreenPolicy.sanitized(warn: 6, block: 12)
        suite.expect(inverted == (12, 12), "the warning never sits below the block")
        let tooHigh = LowBatteryScreenPolicy.sanitized(warn: 90, block: 40)
        suite.expect(tooHigh == (LowBatteryScreenPolicy.defaultWarnPercent, LowBatteryScreenPolicy.defaultBlockPercent),
                     "levels above their ranges fall back")
        suite.expect(LowBatteryScreenPolicy.warnRange.contains(LowBatteryScreenPolicy.defaultWarnPercent)
                     && LowBatteryScreenPolicy.blockRange.contains(LowBatteryScreenPolicy.defaultBlockPercent),
                     "the defaults sit inside their ranges")

        for language in AppLanguage.allCases {
            let strings = LowBatteryScreenStrings.localized(language)
            suite.expect(String(format: strings.percentLeftFormat, 7).contains("7"),
                         "the percent reaches the spoken label in \(language.rawValue)")
            suite.expect(String(format: strings.timeLeftFormat, "12").contains("12"),
                         "the duration reaches the time left in \(language.rawValue)")
        }
    }
}
