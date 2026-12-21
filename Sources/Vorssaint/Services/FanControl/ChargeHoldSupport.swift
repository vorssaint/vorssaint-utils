// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The native charge limit as PowerUIAgent stores it: `feature` is
/// MCLFeatureState (nil, 0 off, 1 on, 2 one-time full charge) and `limit` is
/// mclLimitValue. The app saves the user's own pair before holding and writes
/// it back unchanged afterwards, so turning the hold off never invents a value.
struct ChargeHoldSetting: Codable, Equatable {
    var feature: Int?
    var limit: Int?
}

struct ChargeHoldState: Codable, Equatable {
    var supported: Bool
    var setting: ChargeHoldSetting?
    var error: String?
}

enum ChargeHoldPolicy {
    /// PowerUI accepts targets from 20%; a full battery has nothing to hold.
    static let range = 20...99

    static func valid(_ setting: ChargeHoldSetting) -> Bool {
        if let feature = setting.feature, !(0...2).contains(feature) { return false }
        if let limit = setting.limit, !(1...100).contains(limit) { return false }
        return setting.feature != 1 || setting.limit != nil
    }

    static func holding(at charge: Int) -> ChargeHoldSetting {
        ChargeHoldSetting(feature: 1, limit: min(max(charge, range.lowerBound), range.upperBound))
    }

    static func isHolding(_ setting: ChargeHoldSetting?, at limit: Int?) -> Bool {
        guard let setting, let limit else { return false }
        return setting.feature == 1 && setting.limit == limit
    }

    static func encode<T: Encodable>(_ value: T) -> Data { (try? JSONEncoder().encode(value)) ?? Data() }
    static func decode<T: Decodable>(_ type: T.Type, _ data: Data) -> T? { try? JSONDecoder().decode(type, from: data) }
}
