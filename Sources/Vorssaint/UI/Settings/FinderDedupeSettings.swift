// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct FinderDedupeSettings: View {
    @ObservedObject private var service = FinderDedupeService.shared
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.finderDedupeEnabled) private var enabled = false
    @AppStorage(DefaultsKey.finderDedupeAutomatic) private var automatic = false
    @AppStorage(DefaultsKey.finderDedupeShowHUD) private var showHUD = true

    var body: some View {
        let text = FeatureStrings.finderDedupe(l10n.language)
        Section {
            Toggle(text.title, isOn: $enabled)
                .onChange(of: enabled) { _, _ in service.syncWithPreferences() }
            Text(text.caption)
                .font(.caption).foregroundStyle(.secondary)
            if enabled {
                ShortcutPreferenceRow(role: .finderDedupe, label: l10n.s.shelfHotkeyLabel) {
                    service.syncWithPreferences()
                }
                if service.registrationFailed {
                    Text(l10n.s.shortcutUnavailable).foregroundStyle(.orange)
                }
                Toggle(text.automatic, isOn: $automatic)
                    .onChange(of: automatic) { _, _ in service.syncWithPreferences() }
                Toggle(l10n.s.cutPasteShowHUD, isOn: $showHUD)
            }
        }
    }
}
