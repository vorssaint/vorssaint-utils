// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The apps Dynamic Island stays away from (issue #4715): stored rules,
/// matching a running app, the hiding decision, strings and backups.
enum NotchHiddenAppsTests {
    static func run(_ suite: TestSuite) {
        storageChecks(suite)
        matchingChecks(suite)
        decisionChecks(suite)
        stringChecks(suite)
        backupChecks(suite)
    }

    private static let javaPath = "/Library/Java/Games/jdk/bin/java"

    private static func storageChecks(_ suite: TestSuite) {
        let rules = NotchHiddenApps.rules(storedValue: [
            " com.example.game ": "fullScreen",
            "com.example.editor": "always",
            "com.example.unknown": "sometimes",
            "com.example.number": 3,
            "   ": "always",
            "\(javaPath) ": "always",
        ])
        suite.expect(rules == ["com.example.game": .fullScreen, "com.example.editor": .always, "\(javaPath) ": .always],
                     "stored rules trim identifiers, keep a path's spelling and drop unknown or malformed entries")
        suite.expect(NotchHiddenApps.rules(storedValue: nil).isEmpty, "a missing list hides for no app")
        let stored = NotchHiddenApps.storedValue(["com.example.game": .fullScreen, javaPath: .always])
        suite.expect(stored == ["com.example.game": "fullScreen", javaPath: "always"]
                     && NotchHiddenApps.rules(storedValue: stored) == ["com.example.game": .fullScreen, javaPath: .always],
                     "rules survive a round trip through defaults")
        suite.expect((Defaults.registeredDefaults[DefaultsKey.notchHiddenApps] as? [String: String])?.isEmpty == true,
                     "no app is listed by default")
    }

    private static func matchingChecks(_ suite: TestSuite) {
        let rules: [String: NotchHiddenAppRule] = ["com.example.game": .fullScreen]
        suite.expect(NotchHiddenApps.rule(bundleID: "com.example.game", executablePath: nil, rules: rules) == .fullScreen
                     && NotchHiddenApps.rule(bundleID: "com.example.editor", executablePath: nil, rules: rules) == nil
                     && NotchHiddenApps.rule(bundleID: nil, executablePath: nil, rules: rules) == nil,
                     "a running app matches by its bundle identifier")
        var pathRead = false
        _ = NotchHiddenApps.rule(bundleID: "com.example.editor",
                                 executablePath: { pathRead = true; return javaPath }(), rules: rules)
        suite.expect(!pathRead, "an app's executable path is read only while the list names a path")
        let java: [String: NotchHiddenAppRule] = [javaPath: .always]
        suite.expect(NotchHiddenApps.rule(bundleID: "net.java.openjdk.java", executablePath: javaPath, rules: java) == .always
                     && NotchHiddenApps.rule(bundleID: nil, executablePath: javaPath, rules: java) == .always
                     && NotchHiddenApps.rule(bundleID: nil, executablePath: "/Library/Java/Other/bin/java", rules: java) == nil,
                     "a program listed by path matches by that path, even when it reports a bundle identifier")
        let both: [String: NotchHiddenAppRule] = ["net.java.openjdk.java": .fullScreen, javaPath: .always]
        suite.expect(NotchHiddenApps.rule(bundleID: "net.java.openjdk.java", executablePath: javaPath, rules: both) == .always,
                     "an entry for a program's path wins over one for its shared identifier")
        suite.expect(NotchHiddenApps.rule(bundleID: "com.example.game", executablePath: nil, rules: [:]) == nil,
                     "an empty list matches nothing")
    }

    private static func decisionChecks(_ suite: TestSuite) {
        for fullscreen in [false, true] {
            for frontmost in [false, true] {
                suite.expect(!NotchHiddenApps.hides(rule: nil, displayFullscreen: fullscreen, ownerIsFrontmost: frontmost),
                             "an unlisted app never hides the island (full screen \(fullscreen), frontmost \(frontmost))")
                suite.expect(NotchHiddenApps.hides(rule: .fullScreen, displayFullscreen: fullscreen,
                                                   ownerIsFrontmost: frontmost) == fullscreen,
                             "an app listed for full screen hides only in full screen (frontmost \(frontmost))")
                suite.expect(NotchHiddenApps.hides(rule: .always, displayFullscreen: fullscreen,
                                                   ownerIsFrontmost: frontmost) == (fullscreen || frontmost),
                             "an app listed to always hide hides in full screen or while frontmost")
            }
        }
    }

    private static func stringChecks(_ suite: TestSuite) {
        for language in AppLanguage.allCases {
            let text = FeatureStrings.notchHiddenApps(language)
            let fields = [text.listTitle, text.addButton, text.removeButton, text.ruleLabel,
                          text.inFullScreen, text.always, text.caption]
            suite.expect(fields.allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty },
                         "every hidden-apps string is written for \(language.rawValue)")
            suite.expect(text.inFullScreen != text.always,
                         "the two hiding choices read differently for \(language.rawValue)")
            suite.expect(language == .enUS || text.listTitle != FeatureStrings.notchHiddenApps(.enUS).listTitle,
                         "the list title is translated for \(language.rawValue)")
        }
    }

    private static func backupChecks(_ suite: TestSuite) {
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.notchHiddenApps),
                     "the hidden-apps list is part of settings backup")
        let local: [String: Any] = ["com.example.game": "fullScreen", javaPath: "always"]
        let exported = SettingsBackupSupport.portableSettings([DefaultsKey.notchHiddenApps: local])
        suite.expect(exported[DefaultsKey.notchHiddenApps] as? [String: String] == ["com.example.game": "fullScreen"],
                     "a backup carries listed apps but leaves out this Mac's program paths")
        let imported = SettingsBackupSupport.sanitizedSettings(from: [
            SettingsBackupSupport.formatVersionKey: SettingsBackupSupport.formatVersion,
            SettingsBackupSupport.settingsKey: [DefaultsKey.notchHiddenApps: local],
        ]) ?? [:]
        suite.expect(imported[DefaultsKey.notchHiddenApps] as? [String: String] == ["com.example.game": "fullScreen"],
                     "an imported file cannot add program paths to the list")
        let forged = SettingsBackupSupport.sanitizedSettings(from: [
            SettingsBackupSupport.formatVersionKey: SettingsBackupSupport.formatVersion,
            SettingsBackupSupport.settingsKey: [DefaultsKey.notchHiddenApps: ["com.example.game"]],
        ]) ?? [:]
        suite.expect(forged[DefaultsKey.notchHiddenApps] == nil, "a list of the wrong shape is not imported")
        let carried = SettingsBackupSupport.notchHiddenAppEntries(in: local, paths: true)
        suite.expect(carried.keys.sorted() == [javaPath], "only this Mac's program paths are carried across an import")
        let restored = SettingsBackupSupport.restoredNotchHiddenApps(
            restored: ["com.example.editor": "always"], carried: carried)
        suite.expect(restored as? [String: String] == ["com.example.editor": "always", javaPath: "always"],
                     "an import keeps this Mac's program paths beside the restored apps")
        let sameName = SettingsBackupSupport.restoredNotchHiddenApps(
            restored: [javaPath: "fullScreen"], carried: [javaPath: "always"])
        suite.expect(sameName as? [String: String] == [javaPath: "fullScreen"],
                     "an entry the backup names keeps the backup's rule")
    }
}
