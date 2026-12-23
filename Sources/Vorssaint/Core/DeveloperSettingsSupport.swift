// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Decisions behind the Developer section of the Advanced page, which exists
/// only in the local "Vorssaint (Developer)" build.
enum DeveloperSettingsSupport {
    static func isVisible(isDeveloperBuild: Bool) -> Bool {
        isDeveloperBuild
    }

    /// A build detail as shown in a row and in the report: a dash when the
    /// bundle does not carry it (e.g. no stamped commit).
    static func value(_ detail: String?) -> String {
        guard let detail, !detail.isEmpty else { return "-" }
        return detail
    }

    /// The plain text the Copy button puts on the pasteboard for issue reports.
    /// Labels stay in English so a report reads the same from every locale.
    static func buildReport(version: String, commit: String?,
                            bundle: String?, preferences: String?) -> String {
        """
        Version: \(value(version))
        Commit: \(value(commit))
        Bundle: \(value(bundle))
        Preferences: \(value(preferences))
        """
    }
}
