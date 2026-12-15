// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The Dictation settings page. Skeleton only: the master switch and the
/// shortcut, wired the way every other page does it. Engine choice, models,
/// language, correction, activation mode and sounds join it here.
struct DictationSettingsView: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var controller = DictationController.shared

    @AppStorage(DefaultsKey.dictationEnabled) private var enabled = false

    private var strings: DictationStrings { FeatureStrings.dictation(l10n.language) }

    var body: some View {
        Form {
            Section {
                Text(strings.pageCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle(strings.enableTitle, isOn: $enabled)
                    .onChange(of: enabled) { _, _ in
                        controller.syncWithPreferences()
                    }
                ShortcutPreferenceRow(role: .dictation, isEnabled: enabled) {
                    controller.syncWithPreferences()
                }
                if enabled, controller.shortcutRegistrationFailed {
                    Text(l10n.s.shortcutUnavailable)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
        .formStyle(.grouped)
    }
}
