// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The shipping app wires the service to the real permission state and the
/// suppression backend here, so the core service file stays free of any
/// dependency on `Permissions` and can be compiled into the test target
/// unchanged.
///
extension ProtectionIndicatorService {
    static let shared = ProtectionIndicatorService(
        backend: AXProtectionIndicatorBackend(
            clientID: Bundle.main.bundleIdentifier ?? "com.vorssaint.utils"),
        markerURL: ProtectionIndicatorService.defaultMarkerURL,
        defaults: .standard,
        bundleID: Bundle.main.bundleIdentifier ?? "com.vorssaint.utils",
        supportsScopedAccess: { Permissions.supportsScopedAccess },
        hasGrant: { Permissions.shared.accessibilityScope.isGranted })
}

/// App-only entry point used by the uninstall teardown, which copies its
/// `resetTCC()` body into a test host that supplies a no-op double.
enum ProtectionIndicatorRestore {
    static func run() {
        ProtectionIndicatorService.shared.restore()
    }
}
