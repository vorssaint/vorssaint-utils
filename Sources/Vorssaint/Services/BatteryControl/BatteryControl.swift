// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum BatteryControlRequest: Codable, Sendable {
    case status
    case setLimit(Int?)
    case setHeatProtection(Bool)
    case configureHeat(BatteryHeatThresholds)
    case setTopUp(Bool)
    case startDischarge(target: Int)
    case stopDischarge
}

struct BatteryControlSnapshot: Codable, Sendable {
    var supportedLimits: [Int] = []
    var limit: Int?
    var failed = false
    var supportsHeatProtection = false
    var heatUsesBattery = false
    var heatEnabled = false
    var heatState: BatteryHeatState = .idle
    var supportsDischarge = false
    var dischargeActive = false
    var dischargeTarget: Int?
    var topUpActive = false
    var canTopUp = false
    var thresholds = BatteryHeatThresholds.standard
    var percent: Int?
    var temperature: Double?
}

struct BatteryHeatThresholds: Codable, Equatable, Sendable {
    let pause: Int
    let resume: Int

    static let standard = Self(pause: 38, resume: 35)
    static let presets = [Self(pause: 32, resume: 29), Self(pause: 33, resume: 30),
                          Self(pause: 35, resume: 32)]

    var isValid: Bool { (20...60).contains(pause) && resume >= 10 && resume < pause }
}

enum BatteryHeatState: String, Codable, Sendable {
    case idle, holding, reserve
}

enum BatteryControlPolicy {
    static let lowerLimits = Array(stride(from: 50, to: 80, by: 5))

    static func supportedLimits(native: [Int], supportsHold: Bool) -> [Int] {
        guard supportsHold, native.min() == 80 else { return native }
        return lowerLimits + native
    }

    /// An explicit discharge owns the adapter. Ordinary charge limiting
    /// follows a falling level down to the ceiling without asking for a drain.
    static func holdTarget(limit: Int, percent: Int, previous: Int?) -> Int {
        max(limit, min(percent, previous ?? 99))
    }

    static let dischargeTimeout: TimeInterval = 2 * 60 * 60

    static func canDischarge(to target: Int, percent: Int?, physicallyPluggedIn: Bool,
                             heatState: BatteryHeatState, remaining: TimeInterval) -> Bool {
        guard (50..<100).contains(target), let percent, (target + 1...100).contains(percent) else {
            return false
        }
        return physicallyPluggedIn && heatState != .holding && remaining > 0
    }

    static func topUpAllowed(percent: Int?, connected: Bool, discharging: Bool) -> Bool {
        guard let percent, (0..<100).contains(percent) else { return false }
        return connected && !discharging
    }

    static func heatProtection(previous: BatteryHeatState, temperature: Double?, percent: Int,
                               connected: Bool, thresholds: BatteryHeatThresholds = .standard) -> BatteryHeatState {
        guard connected, let temperature, (1...100).contains(temperature),
              thresholds.isValid, temperature > Double(thresholds.resume) else { return .idle }
        if previous == .reserve { return .reserve }
        guard previous == .holding || temperature >= Double(thresholds.pause) else { return .idle }
        return percent <= 35 ? .reserve : .holding
    }

    static func shouldRestore(current: Int, original: Int, expected: Int, prior: Int?) -> Bool {
        current != original && (current == expected || current == prior)
    }

    static func holdCharge(at percent: Int, limit: Int, wasHolding: Bool) -> Bool {
        limit < 100 && (percent >= limit || (wasHolding && percent > limit - 2))
    }
}
