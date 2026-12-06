// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Global privacy boundary triggered from the first onboarding screen or
/// Settings. Refusing telemetry blocks diagnostics, tool analytics, and
/// automatic background update or pricing checks non-destructively while
/// preserving every independent feature preference, explicit user-requested
/// lookup, and local on-device history.
enum TelemetryPolicy {
    static func isRefused(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: DefaultsKey.telemetryRefused)
    }

    /// Automatic update checks never run before first-run onboarding completes,
    /// so nothing contacts external servers before the person sees the first
    /// screen and can refuse all telemetry.
    static func shouldStartAutomaticUpdateChecksAtLaunch(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: DefaultsKey.hasOnboarded) && !isRefused(in: defaults)
    }

    static func allowsAutomaticUpdateChecks(in defaults: UserDefaults = .standard) -> Bool {
        !isRefused(in: defaults)
    }

    static func allowsBackgroundDataCollection(in defaults: UserDefaults = .standard) -> Bool {
        !isRefused(in: defaults)
    }

    /// Purely local on-device Command Bar ranking never leaves the Mac and is
    /// managed independently from telemetry refusal (with its own Clear History
    /// control in Command Bar settings).
    static func allowsUsageLearning(in defaults: UserDefaults = .standard) -> Bool {
        true
    }

    static func allowsFeedbackDiagnostics(in defaults: UserDefaults = .standard) -> Bool {
        !isRefused(in: defaults)
    }

    static func allowsHomebrewAnalytics(in defaults: UserDefaults = .standard) -> Bool {
        !isRefused(in: defaults)
    }

    /// Explicit opt-in lookups (such as online lyrics or browser cover search)
    /// default to off and remain controlled by their own independent toggles.
    static func allowsOnlineMetadataLookups(in defaults: UserDefaults = .standard) -> Bool {
        true
    }

    static func allowsRemotePriceUpdates(in defaults: UserDefaults = .standard) -> Bool {
        !isRefused(in: defaults)
    }

    /// Persists telemetry refusal non-destructively without overwriting
    /// independent preferences or deleting local history.
    static func applyRefusal(to defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: DefaultsKey.telemetryRefused)
    }

    /// Updates the refusal preference non-destructively so turning refusal
    /// back off restores the user’s independent preferences untouched.
    static func setRefused(_ refused: Bool, in defaults: UserDefaults = .standard) {
        if refused {
            applyRefusal(to: defaults)
        } else {
            defaults.set(false, forKey: DefaultsKey.telemetryRefused)
        }
    }

    static func brewEnvironment(_ base: [String: String],
                                in defaults: UserDefaults = .standard) -> [String: String] {
        brewEnvironment(base, refused: isRefused(in: defaults))
    }

    static func brewEnvironment(_ base: [String: String], refused: Bool) -> [String: String] {
        guard refused else { return base }
        var environment = base
        environment["HOMEBREW_NO_ANALYTICS"] = "1"
        environment["DO_NOT_TRACK"] = "1"
        return environment
    }

    static func codexEnvironment(_ base: [String: String],
                                 in defaults: UserDefaults = .standard) -> [String: String] {
        codexEnvironment(base, refused: isRefused(in: defaults))
    }

    static func codexEnvironment(_ base: [String: String], refused: Bool) -> [String: String] {
        guard refused else { return base }
        var environment = base
        environment["DO_NOT_TRACK"] = "1"
        environment["DISABLE_TELEMETRY"] = "1"
        return environment
    }

    static func claudeEnvironment(_ base: [String: String],
                                  in defaults: UserDefaults = .standard) -> [String: String] {
        claudeEnvironment(base, refused: isRefused(in: defaults))
    }

    static func claudeEnvironment(_ base: [String: String], refused: Bool) -> [String: String] {
        guard refused else { return base }
        var environment = base
        environment["DISABLE_TELEMETRY"] = "1"
        environment["DISABLE_ERROR_REPORTING"] = "1"
        environment["CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC"] = "1"
        environment["DO_NOT_TRACK"] = "1"
        return environment
    }
}
