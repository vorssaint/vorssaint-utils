// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct CheatSheetSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var permissions = Permissions.shared

    @AppStorage(DefaultsKey.cheatSheetEnabled) private var enabled = false
    @AppStorage(DefaultsKey.cheatSheetTrigger) private var trigger = CheatSheetTrigger.standard.rawValue
    @AppStorage(DefaultsKey.cheatSheetDelayMs) private var delay = CheatSheetSupport.defaultDelayMilliseconds

    private var strings: CheatSheetStrings { FeatureStrings.cheatSheet(l10n.language) }

    var body: some View {
        Form {
            Section {
                Toggle(strings.name, isOn: $enabled)
                    .onChange(of: enabled) { _, _ in CheatSheetService.shared.syncWithPreferences() }
                Text(strings.caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Picker(strings.trigger, selection: $trigger) {
                    ForEach(CheatSheetTrigger.allCases) { Text($0.label).tag($0.rawValue) }
                }
                Slider(value: $delay, in: CheatSheetSupport.delayRange, step: 50) {
                    Text(strings.delay)
                } minimumValueLabel: {
                    Text("200 ms").font(.caption2)
                } maximumValueLabel: {
                    Text("2 s").font(.caption2)
                }
                Text("\(Int(delay.rounded())) ms")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .disabled(!enabled)

            if enabled && !permissions.accessibility {
                Section { PermissionRow(kind: .accessibility) }
            }
        }
        .formStyle(.grouped)
        .onAppear { CheatSheetService.shared.syncWithPreferences() }
    }
}
