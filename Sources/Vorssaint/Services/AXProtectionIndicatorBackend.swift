// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import Darwin

/// The shipping suppression backend for the macOS 27.3 "System & App Protection
/// Override" indicator.
///
/// macOS owns the indicator in two places:
///
/// - The Live Activity, one flag per client. `/usr/lib/libAccessibility.dylib`
///   exposes the private entry points `_AXAPIUsageSetLiveActivityHiddenForClient`
///   and `_AXAPIUsageLiveActivityHiddenForClient`. The flag is persisted in
///   `com.apple.universalaccess` under `APIUsageLiveActivityHiddenClients`.
/// - The fallback menu-bar status item, drawn from AXVisualSupportAgent's
///   `NSStatusItem VisibleCC Item-0` preference. The status item reads whichever
///   host scope it finds, so the preference is cleared in both the per-host and
///   the any-host domain.
///
/// The backend captures both surfaces before the first write and puts them back
/// exactly on restore, deleting keys that did not exist. No permission is
/// changed and nothing is written to a domain other than the two macOS owns.
struct AXProtectionIndicatorBackend: ProtectionIndicatorBackend {
    typealias GetHiddenFn = @convention(c) (CFString) -> Bool
    typealias SetHiddenFn = @convention(c) (CFString, Bool) -> Bool

    /// The private entry points, injectable so tests can run against a domain of
    /// their own without touching the real accessibility state.
    struct Symbols {
        var getHidden: GetHiddenFn?
        var setHidden: SetHiddenFn?

        static let live: Symbols = {
            let handle = dlopen("/usr/lib/libAccessibility.dylib", RTLD_LAZY)
            func symbol<T>(_ name: String, as type: T.Type) -> T? {
                guard let handle, let raw = dlsym(handle, name) else { return nil }
                return unsafeBitCast(raw, to: T.self)
            }
            return Symbols(getHidden: symbol("_AXAPIUsageLiveActivityHiddenForClient", as: GetHiddenFn.self),
                           setHidden: symbol("_AXAPIUsageSetLiveActivityHiddenForClient", as: SetHiddenFn.self))
        }()
    }

    let clientID: String
    let symbols: Symbols
    /// The domain and key holding the fallback icon's visibility.
    let statusItemDomain: String
    let statusItemKey: String

    init(clientID: String,
         symbols: Symbols = .live,
         statusItemDomain: String = "com.apple.accessibility.AXVisualSupportAgent",
         statusItemKey: String = "NSStatusItem VisibleCC Item-0") {
        self.clientID = clientID
        self.symbols = symbols
        self.statusItemDomain = statusItemDomain
        self.statusItemKey = statusItemKey
    }

    var isAvailable: Bool {
        symbols.getHidden != nil && symbols.setHidden != nil
    }

    func currentState() -> ProtectionIndicatorOrigin {
        ProtectionIndicatorOrigin(
            liveActivityHidden: symbols.getHidden?(clientID as CFString) ?? false,
            fallbackIconPreference: readVisibility(host: kCFPreferencesCurrentHost),
            fallbackIconPreferenceAnyHost: readVisibility(host: kCFPreferencesAnyHost),
            fallbackIconAnyHostCaptured: true)
    }

    func apply(bundleID: String) -> Bool {
        guard let setHidden = symbols.setHidden else { return false }
        // Captured so a partial failure can be rolled back to what the Mac had.
        let origin = currentState()
        guard setHidden(bundleID as CFString, true) else { return false }
        let currentOK = writeVisibility(false, host: kCFPreferencesCurrentHost)
        let anyOK = writeVisibility(false, host: kCFPreferencesAnyHost)
        guard currentOK && anyOK else {
            _ = setHidden(bundleID as CFString, origin.liveActivityHidden)
            _ = writeVisibility(origin.fallbackIconPreference, host: kCFPreferencesCurrentHost)
            if origin.fallbackIconAnyHostCaptured {
                _ = writeVisibility(origin.fallbackIconPreferenceAnyHost, host: kCFPreferencesAnyHost)
            }
            return false
        }
        return true
    }

    func restore(to origin: ProtectionIndicatorOrigin, bundleID: String) -> Bool {
        var restored = true
        if let setHidden = symbols.setHidden {
            if !setHidden(bundleID as CFString, origin.liveActivityHidden) { restored = false }
        }
        if !writeVisibility(origin.fallbackIconPreference, host: kCFPreferencesCurrentHost) { restored = false }
        if origin.fallbackIconAnyHostCaptured,
           !writeVisibility(origin.fallbackIconPreferenceAnyHost, host: kCFPreferencesAnyHost) {
            restored = false
        }
        return restored
    }

    // MARK: - Fallback icon preference

    /// The visibility key in one host scope. `nil` means the key does not exist,
    /// which is the normal state on a Mac that has never shown the fallback icon.
    func readVisibility(host: CFString) -> Bool? {
        let domain = statusItemDomain as CFString
        _ = CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, host)
        let raw = CFPreferencesCopyValue(statusItemKey as CFString, domain,
                                         kCFPreferencesCurrentUser, host)
        return raw as? Bool
    }

    /// Write the visibility key, or delete it when `value` is nil so a key that
    /// never existed is not left behind as `false`.
    @discardableResult
    func writeVisibility(_ value: Bool?, host: CFString) -> Bool {
        let domain = statusItemDomain as CFString
        CFPreferencesSetValue(statusItemKey as CFString, value as CFPropertyList?,
                              domain, kCFPreferencesCurrentUser, host)
        return CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, host)
    }
}
