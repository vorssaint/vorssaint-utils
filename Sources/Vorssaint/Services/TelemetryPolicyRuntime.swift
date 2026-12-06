// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Applies telemetry refusal to live app services non-destructively so
/// background update/analytics tasks pause immediately without overwriting
/// independent preferences or deleting local history.
enum TelemetryPolicyRuntime {
    @MainActor
    static func refuseAll() {
        TelemetryPolicy.applyRefusal(to: .standard)
        UpdateService.shared.stopAutomaticChecks()
        AppUpdatesService.shared.syncWithPreferences()
        HomebrewManager.shared.clearAnalyticsOnTelemetryRefusal()
    }

    @MainActor
    static func setRefused(_ refused: Bool) {
        if refused {
            refuseAll()
        } else {
            TelemetryPolicy.setRefused(false, in: .standard)
            AppUpdatesService.shared.syncWithPreferences()
            if TelemetryPolicy.shouldStartAutomaticUpdateChecksAtLaunch() {
                UpdateService.shared.startAutomaticChecks()
            }
        }
    }
}
