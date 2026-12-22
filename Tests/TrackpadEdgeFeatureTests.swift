// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// How trackpad edges sit in the catalog, the settings file and every language.
enum TrackpadEdgeFeatureTests {
    static func run(_ suite: TestSuite) {
        let feature = AppFeature.trackpadEdges
        suite.expect(feature.enabledKeys == [DefaultsKey.trackpadEdgesEnabled]
                     && feature.permissions == [.accessibility]
                     && feature.group == .mouseKeyboard
                     && feature.energyProfile == .mouse
                     && feature.settingsDestination.sectionAnchor == .trackpadEdges
                     && FeatureVisibilitySupport.features(for: .mouse).contains(feature),
                     "trackpad edges is an Accessibility feature with its own card on the Mouse page")
        suite.expect(AppFeature.availabilityDefaults[feature.availabilityKey] as? Bool == false
                     && Defaults.registeredDefaults[DefaultsKey.trackpadEdgesEnabled] as? Bool == false,
                     "it ships uninstalled and off")
        suite.expect(SettingsBackupSupport.exportKeys().isSuperset(of: [
            feature.availabilityKey, DefaultsKey.trackpadEdgesEnabled,
            DefaultsKey.trackpadEdgesSettings, DefaultsKey.panelControlTrackpadEdges,
        ]), "a backup carries every choice")
        commandsStayOnThisMac(suite)

        for language in AppLanguage.allCases {
            let text = FeatureStrings.trackpadEdges(language)
            let values = Mirror(reflecting: text).children.compactMap { $0.value as? String }
            suite.expect(!values.isEmpty && values.allSatisfy {
                !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }, "every trackpad edges text is translated (\(language.rawValue))")
            suite.expect(text.reachBottom(percent: 75).contains("75") && text.reachBottom(percent: 75).contains("%"),
                         "the share of the edge reads as a percentage (\(language.rawValue))")
            suite.expect(Set(TrackpadSection.allCases.map(text.name(of:))).count == TrackpadSection.allCases.count,
                         "each section has a name of its own (\(language.rawValue))")
        }

        for path in ["App/AppDelegate.swift", "Services/SelfUninstall.swift",
                     "Services/CleaningMode/CleaningModeManager.swift"] {
            let source = (try? String(contentsOfFile: "Sources/Vorssaint/\(path)", encoding: .utf8)) ?? ""
            suite.expect(source.contains("TrackpadEdgeService.shared.suspend()"),
                         "\(path) lets go of the trackpad and gives the pointer back")
        }

        let actions = (try? String(
            contentsOfFile: "Sources/Vorssaint/Services/TrackpadEdges/TrackpadEdgeActions.swift",
            encoding: .utf8)) ?? ""
        suite.expect(actions.contains("com.apple.exposelauncher")
                     && !actions.contains("Mission Control.app/Contents/MacOS"),
                     "Mission Control and Show Desktop go through the system, which kills a direct launch")
    }

    /// A command runs with the user's rights, so a settings file never brings
    /// one in or takes one along. Runs the production export and restore.
    private static func commandsStayOnThisMac(_ suite: TestSuite) {
        typealias Backup = SettingsFileTests.Backup
        let key = DefaultsKey.trackpadEdgesSettings
        let domain = "vorss.tests.trackpad-edges.\(UUID().uuidString)"
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).plist")
        guard let defaults = UserDefaults(suiteName: domain) else {
            suite.expect(false, "can create a preferences fixture for trackpad edges")
            return
        }
        defer {
            defaults.removePersistentDomain(forName: domain)
            try? FileManager.default.removeItem(at: file)
        }
        func settings(_ command: String?) -> TrackpadEdgeSettings {
            var settings = TrackpadEdgeSettings()
            settings.leading = .keyboardLight
            settings.sections = [
                TrackpadSection.topLeft.rawValue: TrackpadSectionAction(kind: .timer, payload: "9"),
                TrackpadSection.bottomLeft.rawValue: command.map {
                    TrackpadSectionAction(kind: .command, payload: $0)
                } ?? TrackpadSectionAction(kind: .mute),
            ]
            return settings
        }
        func current() -> TrackpadEdgeSettings { .decode(defaults.data(forKey: key)) }
        func incoming(_ value: TrackpadEdgeSettings) -> [String: Any] {
            SettingsBackupSupport.sanitizedSettings(from: [
                SettingsBackupSupport.formatVersionKey: 1,
                SettingsBackupSupport.settingsKey: [key: value.encoded() ?? Data()],
            ]) ?? [:]
        }

        defaults.set(settings("say mine").encoded(), forKey: key)
        suite.expect(Backup.write(to: file, from: defaults), "can export trackpad edges")
        let exported = (try? Data(contentsOf: file))
            .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] }
            .flatMap { $0[SettingsBackupSupport.settingsKey] as? [String: Any] }
        let shared = TrackpadEdgeSettings.decode(exported?[key] as? Data)
        suite.expect(shared.action(for: .bottomLeft) == TrackpadSectionAction(kind: .command)
                     && shared.action(for: .topLeft).minutes == 9 && shared.leading == .keyboardLight,
                     "an exported file leaves the command out and keeps every other choice")

        Backup.apply(settings: Backup.readSettings(at: file) ?? [:], in: defaults)
        suite.expect(current() == settings("say mine"), "restoring your own backup keeps your command")

        Backup.apply(settings: incoming(settings("say theirs")), in: defaults)
        suite.expect(current().action(for: .bottomLeft).payload == "say mine",
                     "a command in someone else's file never replaces yours")

        defaults.set(settings(nil).encoded(), forKey: key)
        Backup.apply(settings: incoming(settings("say theirs")), in: defaults)
        suite.expect(current().action(for: .bottomLeft) == TrackpadSectionAction(kind: .command)
                     && !current().action(for: .bottomLeft).isRunnable
                     && current().action(for: .topLeft).minutes == 9,
                     "a command in someone else's file is not installed, and its section waits for one")

        let plain = settings(nil).encoded() ?? Data()
        suite.expect(incoming(settings(nil))[key] as? Data != nil
                     && TrackpadEdgeSettings.withoutCommands(plain) == plain,
                     "settings without a command pass through untouched")
        suite.expect(SettingsBackupSupport.matchesPortableValue(
            Data(#"{"reach":1,"layout":"top"}"#.utf8), local: Data(#"{"layout":"top","reach":1}"#.utf8), key: key),
                     "the same settings saved in another order are not a change")
    }
}
