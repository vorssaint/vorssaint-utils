// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// PowerUI advertises a restricted set of limits. On supported machines the
/// system's top-off hold can pause at a lower level while AC stays connected.
/// The helper journals the original values before installing the overlay.
struct BatteryChargeHold: Codable {
    let original: Data
    let target: Int
    let prior: Int?

    private static let domain = "com.apple.smartcharging.topoffprotection" as CFString
    private static let limitKey = "mclLimitValue"
    private static let keys = ["checkpoint", "currentState", "MCLTempDisabledUntilDate",
                               limitKey, "MCLFeatureState", "isEngaged", "isManuallyChargeLimited"]

    var valid: Bool {
        (50...99).contains(target) && (prior.map { (50...99).contains($0) } ?? true)
            && savedValues != nil
    }

    private var savedValues: [String: Any]? {
        guard let saved = try? PropertyListSerialization.propertyList(from: original, format: nil)
                as? [String: Any], Set(saved.keys).isSubset(of: Self.keys) else { return nil }
        return saved
    }

    private static func read() -> [String: Any]? {
        guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) else {
            return nil
        }
        return CFPreferencesCopyMultiple(keys as CFArray, domain, kCFPreferencesCurrentUser,
                                         kCFPreferencesAnyHost) as? [String: Any]
    }

    static func prepare(target: Int, replacing previous: Self?) -> Self? {
        guard (50...99).contains(target), let current = read() else { return nil }
        if let previous {
            guard current[limitKey] as? Int == previous.target else { return nil }
            return Self(original: previous.original, target: target, prior: previous.target)
        }
        guard let data = try? PropertyListSerialization.data(fromPropertyList: current,
                                                             format: .binary, options: 0),
              data.count <= 65_536 else { return nil }
        return Self(original: data, target: target, prior: nil)
    }

    var isApplied: Bool { Self.read()?[Self.limitKey] as? Int == target }

    func install() -> Bool {
        guard valid else { return false }
        return Self.replace(with: [Self.limitKey: target, "MCLFeatureState": 1,
                                   "isEngaged": 1, "isManuallyChargeLimited": 1])
    }

    func restore() -> Bool {
        guard let savedValues, let current = Self.read() else { return false }
        if NSDictionary(dictionary: current).isEqual(to: savedValues) { return true }
        // A different limit belongs to a more recent user/system choice.
        let observed = current[Self.limitKey] as? Int
        guard observed == target || (prior != nil && observed == prior) else { return true }
        return Self.replace(with: savedValues)
    }

    private static func replace(with values: [String: Any]) -> Bool {
        let remove = keys.filter { values[$0] == nil }
        CFPreferencesSetMultiple(values as CFDictionary, remove as CFArray, domain,
                                 kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard let actual = read(), NSDictionary(dictionary: actual).isEqual(to: values) else { return false }
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName("com.apple.smartcharging.defaultschanged" as CFString), nil, nil, true)
        return true
    }
}
