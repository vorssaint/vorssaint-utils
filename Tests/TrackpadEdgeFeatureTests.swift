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
}
