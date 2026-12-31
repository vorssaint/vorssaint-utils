// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

enum BuiltInAutoOffTests {
    static func run(_ suite: TestSuite) {
        let desk = "7:8:10", projector = "7:9:11"
        func decide(rules: Set<String> = [desk], externals: Set<String> = [desk], kept: Set<String> = [],
                    active: Bool = true, ruleOff: Bool = false, mirroring: Bool = false,
                    lidClosed: Bool? = false) -> BrightnessSupport.BuiltInAutoOffAction {
            BrightnessSupport.builtInAutoOff(rules: rules, activeExternals: externals, kept: kept,
                                             builtInActive: active, switchedOffByRule: ruleOff,
                                             mirroring: mirroring, lidClosed: lidClosed)
        }
        suite.expect(decide() == .turnOff, "a chosen monitor turns the built-in display off")
        suite.expect(decide(externals: [projector]) == .none,
                     "a monitor without the rule leaves the built-in display alone")
        suite.expect(decide(rules: []) == .none, "no rule, no change")
        suite.expect(decide(active: false) == .none, "an already dark built-in display needs nothing")
        suite.expect(decide(kept: [desk]) == .none,
                     "a monitor someone chose to keep the built-in on with stays overridden")
        suite.expect(decide(externals: [desk, projector], kept: [projector]) == .turnOff,
                     "keeping one monitor's rule does not cancel another's")
        suite.expect(decide(mirroring: true) == .none, "a mirror set is never broken up")
        suite.expect(decide(lidClosed: true) == .none, "a closed lid is left to macOS")
        suite.expect(decide(lidClosed: nil) == .turnOff, "an unknown lid state does not block the rule")
        suite.expect(decide(externals: [], active: false, ruleOff: true) == .turnOn,
                     "unplugging the monitor brings back the display the rule turned off")
        suite.expect(decide(externals: [projector], active: false, ruleOff: true) == .turnOn,
                     "another monitor staying connected does not keep the built-in dark")
        suite.expect(decide(externals: [], active: false, ruleOff: false) == .none,
                     "a built-in display a person turned off stays off")
        suite.expect(decide(externals: [desk], active: false, ruleOff: true) == .none,
                     "the display stays off while its monitor is still connected")
    }
}
