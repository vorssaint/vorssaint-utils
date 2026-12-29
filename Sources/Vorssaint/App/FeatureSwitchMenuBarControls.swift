// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

/// Every feature that is one plain switch, generated from the feature catalog
/// the way the Command Bar does it, so a feature added tomorrow can be pinned
/// without touching this file.
struct FeatureSwitchMenuBarControls: MenuBarControlProvider {
    /// The control for a feature's own switch; nil when it has none or several,
    /// or when a tool or a panel tab already stands for the feature.
    static func id(for feature: AppFeature) -> String? {
        guard feature.soleSwitchKey != nil, ToolMenuBarControls.id(for: feature) == nil,
              !PanelSectionID.allCases.contains(where: { $0.featureGate == [feature] }) else { return nil }
        return "toggle.\(feature.rawValue)"
    }

    var controls: [MenuBarControl] {
        AppFeature.allCases.compactMap { feature in
            Self.id(for: feature).map {
                MenuBarControl(id: $0, feature: feature, kind: .toggle, symbolName: feature.symbolName,
                               group: .featureSwitch)
            }
        }
    }

    func title(of control: MenuBarControl) -> String {
        let language = L10n.shared.language
        return control.feature.hubTitle(L10n.shared.s, hub: FeatureStrings.hub(language), language: language)
    }

    func makeBinding(for control: MenuBarControl) -> MenuBarControlBinding {
        let feature = control.feature
        let key = feature.soleSwitchKey ?? ""
        let defaults = UserDefaults.standard
        let permissions = Permissions.shared
        let switched = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .map { _ in defaults.bool(forKey: key) }
            .removeDuplicates()
            .map { _ in }
        let changes = Publishers.Merge3(switched,
                                        permissions.$accessibilityScope.map { _ in },
                                        permissions.$screenRecording.map { _ in })
        return MenuBarControlBinding(
            changes: changes.eraseToAnyPublisher(),
            state: {
                let isOn = defaults.bool(forKey: key)
                return MenuBarControlState(value: isOn ? .on : .off,
                                           symbolName: feature.symbolName,
                                           isDimmed: !isOn,
                                           problem: Self.missingPermission(for: feature)?.problem)
            },
            perform: {
                defaults.set(!defaults.bool(forKey: key), forKey: key)
                FeatureRuntime.shared.sync([feature])
            },
            commands: {
                guard let missing = Self.missingPermission(for: feature) else { return [] }
                return [MenuBarControlCommand(title: L10n.shared.s.permissionOpenSettings, run: missing.open)]
            })
    }

    /// A switch can be on while macOS withholds what the feature needs. Reads
    /// the grants the app already tracks; nothing is checked again here.
    private static func missingPermission(for feature: AppFeature) -> (problem: String, open: () -> Void)? {
        let s = L10n.shared.s
        let permissions = Permissions.shared
        if !permissions.accessibility,
           AppFeature.activeFeatures(using: .accessibility).contains(feature) {
            return ("\(s.permissionRequired): \(s.permissionAccessibility)",
                    { permissions.openAccessibilitySettings() })
        }
        if !permissions.screenRecording,
           AppFeature.activeFeatures(using: .screenRecording).contains(feature) {
            return ("\(s.permissionRequired): \(s.permissionScreenRecording)",
                    { permissions.openScreenRecordingSettings() })
        }
        return nil
    }
}

extension MenuBarControlCatalog {
    static let shared = MenuBarControlCatalog(providers: [
        KeepAwakeMenuBarControl(), QuickToggleMenuBarControls(), PanelSectionMenuBarControls(),
        ToolMenuBarControls(), FeatureSwitchMenuBarControls(),
    ])
}
