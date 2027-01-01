// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The Developer section of the Advanced page: who sees it, and the build
/// report its Copy button puts on the pasteboard.
enum DeveloperSettingsTests {
    static func run(_ suite: TestSuite) {
        suite.expect(!DeveloperSettingsSupport.isVisible(isDeveloperBuild: false),
                     "the official app never shows the Developer section")
        suite.expect(DeveloperSettingsSupport.isVisible(isDeveloperBuild: true),
                     "a Developer build shows the Developer section")

        let full = DeveloperSettingsSupport.buildReport(
            version: "3.4.8", commit: "ed2ebba-dirty · 2026-06-15 21:30",
            bundle: "com.vorssaint.utils.dev", preferences: "com.vorssaint.utils.dev")
        suite.expect(full == """
            Version: 3.4.8
            Commit: ed2ebba-dirty · 2026-06-15 21:30
            Bundle: com.vorssaint.utils.dev
            Preferences: com.vorssaint.utils.dev
            """, "the build report is four plain labelled lines: got \(full)")

        let bare = DeveloperSettingsSupport.buildReport(
            version: "dev", commit: nil, bundle: nil, preferences: "")
        suite.expect(bare == "Version: dev\nCommit: -\nBundle: -\nPreferences: -",
                     "missing build details read as a dash, never an empty value: got \(bare)")

        for language in AppLanguage.allCases {
            let text = FeatureStrings.developerSettings(language)
            let labels = [text.title, text.commit, text.bundle, text.preferences,
                          text.betaToggle, text.betaFootnote]
            suite.expect(labels.allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                         && Set(labels).count == labels.count,
                         "every Developer section label is present and distinct (\(language.rawValue))")
        }
        let english = FeatureStrings.developerSettings(.enUS)
        for language in AppLanguage.allCases where language != .enUS {
            let text = FeatureStrings.developerSettings(language)
            suite.expect(text.betaToggle != english.betaToggle && text.betaFootnote != english.betaFootnote,
                         "the beta badge switch is translated (\(language.rawValue))")
        }
    }
}
