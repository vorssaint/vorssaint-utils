// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Apps Focus Blur does not follow: for each, the blur either stays where it
/// was or hides while that app is in front.
struct FocusBlurIgnoredAppsList: View {
    @ObservedObject private var l10n = L10n.shared
    @State private var rules: [String: FocusBlurAppRule] = Self.savedRules

    private var text: FocusBlurMoreStrings { FocusBlurMoreStrings.localized(l10n.language) }

    var body: some View {
        AppBundleList(title: text.ignoredTitle,
                      caption: text.ignoredCaption,
                      addTitle: text.addAppButton,
                      removeLabel: text.removeButton,
                      bundleIDs: Array(rules.keys),
                      reachesEveryApp: true,
                      onAdd: { bundleID in
                          var updated = rules
                          updated[bundleID] = .keepInPlace
                          save(updated)
                      },
                      onRemove: { bundleID in
                          var updated = rules
                          updated.removeValue(forKey: bundleID)
                          save(updated)
                      }) { bundleID in
            Picker(text.behaviorLabel, selection: binding(for: bundleID)) {
                Text(text.keepInPlace).tag(FocusBlurAppRule.keepInPlace)
                Text(text.hideBlur).tag(FocusBlurAppRule.hide)
            }
            .labelsHidden()
            .pickerStyle(.menu)
        }
    }

    private static var savedRules: [String: FocusBlurAppRule] {
        FocusBlurSupport.ignoredApps(
            from: UserDefaults.standard.dictionary(forKey: DefaultsKey.focusBlurIgnoredApps))
    }

    private func binding(for bundleID: String) -> Binding<FocusBlurAppRule> {
        Binding(
            get: { rules[bundleID] ?? .keepInPlace },
            set: { rule in
                var updated = rules
                updated[bundleID] = rule
                save(updated)
            }
        )
    }

    private func save(_ updated: [String: FocusBlurAppRule]) {
        UserDefaults.standard.set(FocusBlurSupport.storedValue(updated),
                                  forKey: DefaultsKey.focusBlurIgnoredApps)
        rules = updated
        FocusBlurManager.shared.syncWithPreferences()
    }
}
