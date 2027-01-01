// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import notify

/// Reads and writes the native charge limit the root PowerUIAgent enforces.
/// macOS 27's public setter stops at 80%, while the agent's own preference
/// takes any target, so the helper writes it and asks the agent to reload.
/// Only the macOS 27 schema has been checked; other versions report unsupported.
enum ChargeHoldStore {
    private static let domain = "com.apple.smartcharging.topoffprotection" as CFString
    private static let featureKey = "MCLFeatureState" as CFString
    private static let limitKey = "mclLimitValue" as CFString
    private static let queue = DispatchQueue(label: "com.vorssaint.fan-control.charge-hold")

    static var supported: Bool {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 27 && geteuid() == 0
    }

    static func status() -> ChargeHoldState {
        queue.sync { read() }
    }

    static func write(_ setting: ChargeHoldSetting) -> ChargeHoldState {
        queue.sync {
            guard supported else { return ChargeHoldState(supported: false, setting: nil, error: "unsupported") }
            guard ChargeHoldPolicy.valid(setting) else { return failure("invalid") }
            guard case .some = read().setting else { return failure("unrecognized") }
            // PowerUI changes its own defaults when applying a limit. Move its
            // charge token first, then put back the exact requested pair (even
            // absent keys). A preferences reload alone can wait for a battery update.
            guard applyNativeLimit(setting) else { return failure("applyFailed") }
            CFPreferencesSetValue(featureKey, setting.feature.map { $0 as CFNumber }, domain,
                                  kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            CFPreferencesSetValue(limitKey, setting.limit.map { $0 as CFNumber }, domain,
                                  kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost),
                  notify_post("com.apple.smartcharging.defaultschanged") == NOTIFY_STATUS_OK else {
                return failure("writeFailed")
            }
            let after = read()
            return after.setting == setting ? after : failure("readbackMismatch")
        }
    }

    private static func read() -> ChargeHoldState {
        guard supported else { return ChargeHoldState(supported: false, setting: nil, error: "unsupported") }
        guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) else {
            return failure("readFailed")
        }
        let feature = CFPreferencesCopyValue(featureKey, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        let limit = CFPreferencesCopyValue(limitKey, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        // Refuse to guess when the agent stores something this schema doesn't describe.
        func integer(_ value: CFPropertyList?) -> Int?? {
            guard let value else { return .some(nil) }
            guard let number = value as? NSNumber, number.doubleValue == Double(number.intValue) else { return nil }
            return .some(number.intValue)
        }
        guard let featureValue = integer(feature), let limitValue = integer(limit) else { return failure("unrecognized") }
        let setting = ChargeHoldSetting(feature: featureValue, limit: limitValue)
        guard ChargeHoldPolicy.valid(setting) else { return failure("unrecognized") }
        return ChargeHoldState(supported: true, setting: setting, error: nil)
    }

    // Accessed only on queue. Keep the framework loaded for the lifetime of its client.
    private static let client: NSObject? = {
        typealias Create = @convention(c) (AnyObject, Selector, NSString) -> Unmanaged<AnyObject>?
        let initialize = NSSelectorFromString("initWithClientName:")
        guard dlopen("/System/Library/PrivateFrameworks/PowerUI.framework/PowerUI", RTLD_LAZY) != nil,
              let type = NSClassFromString("PowerUISmartChargeClient") as? NSObject.Type,
              type.instancesRespond(to: initialize),
              let object = type.perform(NSSelectorFromString("alloc"))?.takeUnretainedValue() as? NSObject
        else { return nil }
        let create = unsafeBitCast(object.method(for: initialize), to: Create.self)
        return create(object, initialize, "Vorssaint")?.takeRetainedValue() as? NSObject
    }()

    private static func applyNativeLimit(_ setting: ChargeHoldSetting) -> Bool {
        guard let client else { return false }
        var error: NSError?
        if setting.feature == 1, let limit = setting.limit, (80...99).contains(limit) {
            typealias SetLimit = @convention(c) (AnyObject, Selector, UInt8, AutoreleasingUnsafeMutablePointer<NSError?>) -> Bool
            let selector = NSSelectorFromString("setMCLLimit:error:")
            guard client.responds(to: selector) else { return false }
            let setLimit = unsafeBitCast(client.method(for: selector), to: SetLimit.self)
            return setLimit(client, selector, UInt8(limit), &error) && error == nil
        }

        // Below 80 the native setter refuses the target. Enable MCL first,
        // then let the agent reload the exact target from its preferences.
        let action: String
        switch setting.feature {
        case 1: action = "enableMCL:"
        case 2: action = "temporarilyDisableMCL:"
        default: action = "disableMCL:"
        }
        let selector = NSSelectorFromString(action)
        typealias Toggle = @convention(c) (AnyObject, Selector, AutoreleasingUnsafeMutablePointer<NSError?>) -> Bool
        guard client.responds(to: selector) else { return false }
        let toggle = unsafeBitCast(client.method(for: selector), to: Toggle.self)
        return toggle(client, selector, &error) && error == nil
    }

    private static func failure(_ error: String) -> ChargeHoldState {
        ChargeHoldState(supported: true, setting: nil, error: error)
    }
}
