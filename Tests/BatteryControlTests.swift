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
        let thermal: (BatteryHeatState, Double?, Int, Bool) -> BatteryHeatState = {
            BatteryControlPolicy.heatProtection(previous: $0, temperature: $1, percent: $2, connected: $3)
        }
        suite.expect(thermal(.idle, 38, 85, true) == .holding, "enter thermal hold when hot on AC")
        suite.expect(thermal(.holding, 36, 85, true) == .holding, "maintain heat hysteresis")
        suite.expect(thermal(.holding, 35, 85, true) == .idle, "restore power after cooling")
        suite.expect(thermal(.holding, nil, 85, true) == .idle, "release when the sensor is lost")
        suite.expect(thermal(.holding, .nan, 85, true) == .idle, "reject corrupt temperature")
        suite.expect(thermal(.holding, 42, 35, true) == .reserve, "restore power at the battery floor")
        suite.expect(thermal(.reserve, 42, 38, true) == .reserve, "avoid cycling while hot after low-battery release")
        suite.expect(thermal(.holding, 42, 85, false) == .idle, "release on unplug")
        let discharge: (Int, Int?, Bool, BatteryHeatState, TimeInterval) -> Bool = BatteryControlPolicy.canDischarge
        suite.expect(discharge(80, 92, true, .idle, 400), "allow a bounded discharge on AC")
        suite.expect(!discharge(80, 80, true, .idle, 400), "stop at the configured target")
        suite.expect(!discharge(80, nil, true, .idle, 400), "restore power if capacity goes missing")
        suite.expect(!discharge(80, 92, false, .idle, 400), "restore power when AC is removed")
        suite.expect(!discharge(80, 92, true, .holding, 400), "give the heat policy precedence")
        suite.expect(!discharge(80, 92, true, .idle, 0), "restore power at the deadline")
        suite.expect(!discharge(49, 92, true, .idle, 400), "reject a discharge below the reserve")
        suite.expect(!discharge(80, 101, true, .idle, 400), "reject invalid capacity")
        suite.expect(!BatteryControlPolicy.holdCharge(at: 100, limit: 100, wasHolding: false), "100% allows ordinary charging")
        for preset in BatteryHeatThresholds.presets + [.standard] {
            suite.expect(preset.isValid, "valid heat preset")
            suite.expect(BatteryControlPolicy.heatProtection(previous: .idle, temperature: Double(preset.pause),
                         percent: 80, connected: true, thresholds: preset) == .holding, "pause at selected temperature")
            suite.expect(BatteryControlPolicy.heatProtection(previous: .holding, temperature: Double(preset.resume),
                         percent: 80, connected: true, thresholds: preset) == .idle, "resume at selected temperature")
        }
        suite.expect(!BatteryHeatThresholds(pause: 35, resume: 35).isValid, "reject a zero temperature gap")
        suite.expect(!BatteryHeatThresholds(pause: 61, resume: 32).isValid, "reject an excessive pause threshold")
        suite.expect(!BatteryHeatThresholds(pause: 32, resume: 9).isValid, "reject an invalid resume threshold")
        let topUp = BatteryControlPolicy.topUpAllowed
        suite.expect(topUp(72, true, false), "allow Top-Up while attached")
        suite.expect(!topUp(100, true, false), "end Top-Up at full charge")
        suite.expect(!topUp(nil, true, false), "end Top-Up if telemetry disappears")
        suite.expect(!topUp(72, false, false), "end Top-Up on unplug")
        suite.expect(!topUp(72, true, true), "exclude simultaneous discharge")
        suite.expect(SettingsBackupSupport.exportKeys().isSuperset(of: [
            DefaultsKey.panelShowBatteryControl, DefaultsKey.batteryHeatThresholds
        ]), "the panel preference and heat thresholds participate in backup")
        suite.expect(!SettingsBackupSupport.exportKeys().contains(DefaultsKey.batteryControlHelperRequested),
                     "restoring preferences cannot approve the helper")
        for language in AppLanguage.allCases {
            let panel = BatteryPanelStrings.forLanguage(language)
            let labels = [panel.topUp, panel.stopTopUp, panel.strict, panel.balanced, panel.relaxed,
                          panel.custom, panel.pause, panel.resume]
            suite.expect(labels.allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty },
                         "the battery panel has complete labels for \(language.rawValue)")
        }
        let appleLimits = [80, 85, 90, 95, 100]
        let extended = BatteryControlPolicy.supportedLimits(native: appleLimits, supportsHold: true)
        suite.expect(extended == Array(stride(from: 50, through: 100, by: 5)),
                     "a native 80% floor gains supported lower holds down to 50%")
        suite.expect(BatteryControlPolicy.supportedLimits(native: appleLimits, supportsHold: false) == appleLimits,
                     "native-only machines keep their advertised limits")
        suite.expect(BatteryControlPolicy.supportedLimits(native: [], supportsHold: true).isEmpty,
                     "a hold alone cannot supply a native backstop")
        suite.expect(BatteryControlPolicy.supportedLimits(native: [70, 80, 100], supportsHold: true) == [70, 80, 100],
                     "a different native range stays intact")
        for lower in BatteryControlPolicy.lowerLimits {
            suite.expect(BatteryControlPolicy.holdTarget(limit: lower, percent: 40, previous: nil) == lower,
                         "charge to the lower target from below")
            suite.expect(BatteryControlPolicy.holdTarget(limit: lower, percent: 88, previous: nil) == 88,
                         "lowering a ceiling does not request discharge")
            suite.expect(BatteryControlPolicy.holdTarget(limit: lower, percent: 78, previous: 88) == 78,
                         "follow a naturally falling level down to the target")
            suite.expect(BatteryControlPolicy.holdTarget(limit: lower, percent: lower - 2, previous: 78) == lower,
                         "stop following at the requested ceiling")
        }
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
