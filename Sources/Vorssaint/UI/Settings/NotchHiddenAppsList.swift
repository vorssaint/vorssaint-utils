// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct NotchHiddenAppsList: View {
    @ObservedObject private var l10n = L10n.shared
    @State private var rules: [String: NotchHiddenAppRule] = NotchHiddenApps.saved()

    private var text: NotchHiddenAppsStrings {
        FeatureStrings.notchHiddenApps(l10n.language)
    }

    var body: some View {
        AppBundleList(title: text.listTitle,
                      caption: text.caption,
                      addTitle: text.addButton,
                      removeLabel: text.removeButton,
                      bundleIDs: Array(rules.keys),
                      reachesEveryApp: true,
                      acceptsExecutables: true,
                      onAdd: { identity in
                          var updated = rules
                          updated[identity] = updated[identity] ?? .fullScreen
                          save(updated)
                      },
                      onRemove: { identity in
                          var updated = rules
                          updated.removeValue(forKey: identity)
                          save(updated)
                      }) { identity in
            Picker(text.ruleLabel, selection: binding(for: identity)) {
                Text(text.inFullScreen).tag(NotchHiddenAppRule.fullScreen)
                Text(text.always).tag(NotchHiddenAppRule.always)
            }
            .labelsHidden()
            .pickerStyle(.menu)
        }
    }

    private func binding(for identity: String) -> Binding<NotchHiddenAppRule> {
        Binding(
            get: { rules[identity] ?? .fullScreen },
            set: { rule in
                var updated = rules
                updated[identity] = rule
                save(updated)
            }
        )
    }

    /// The island picks the change up from the defaults notification.
    private func save(_ updated: [String: NotchHiddenAppRule]) {
        let stored = NotchHiddenApps.storedValue(updated)
        UserDefaults.standard.set(stored, forKey: DefaultsKey.notchHiddenApps)
        rules = NotchHiddenApps.rules(storedValue: stored)
    }
}
