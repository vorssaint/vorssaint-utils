// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct MenuBarTraySettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var tray = MenuBarTrayController.shared
    @AppStorage(DefaultsKey.menuBarTrayEnabled) private var enabled = false
    private var text: MenuBarTrayStrings { FeatureStrings.menuBarTray(l10n.language) }

    var body: some View {
        SettingsCard {
            SettingsRow(symbol: AppFeature.menuBarTray.symbolName, title: text.title, caption: text.summary) {
                Toggle(text.title, isOn: $enabled)
                    .labelsHidden().toggleStyle(.switch)
                    .onChange(of: enabled) { _, _ in tray.syncWithPreferences() }
            }
            if enabled {
                Divider()
                HStack(spacing: 14) {
                    Text(text.drag).font(.body).foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button(action: tray.toggle) {
                        Label(tray.collapsed ? text.expand : text.collapse,
                              systemImage: tray.collapsed ? "tray.full.fill" : "tray")
                    }
                    .fixedSize().controlSize(.large)
                }
            }
        }
    }
}
