// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The system-wide light and dark switch, read and written through the
/// WindowServer the same way System Settings does. The private calls are
/// resolved once and guarded: without them the caller reports the failure
/// instead of crashing.
enum SystemAppearance {
    typealias Get = @convention(c) () -> Bool
    typealias Set = @convention(c) (Bool) -> Void

    static var isDark: Bool? {
        theme?.get()
    }

    /// Returns false when the WindowServer symbols are unavailable.
    @discardableResult
    static func setDark(_ dark: Bool) -> Bool {
        guard let theme else { return false }
        theme.set(dark)
        return true
    }

    private static let theme: (get: Get, set: Set)? = {
        let path = "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"
        guard let handle = dlopen(path, RTLD_LAZY),
              let getSymbol = dlsym(handle, "SLSGetAppearanceThemeLegacy"),
              let setSymbol = dlsym(handle, "SLSSetAppearanceThemeLegacy") else { return nil }
        return (unsafeBitCast(getSymbol, to: Get.self),
                unsafeBitCast(setSymbol, to: Set.self))
    }()
}
