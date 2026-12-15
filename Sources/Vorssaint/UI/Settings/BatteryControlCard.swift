// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct BatteryControlCard: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = BatteryControlService.shared
    @State private var selection: Int?

    private var strings: BatteryControlStrings { .forLanguage(l10n.language) }

    var body: some View {
        SettingsCard(title: l10n.s.batteryCharge) {
            if !service.authorized {
                Button(strings.authorize) { service.authorize() }
            } else if let snapshot = service.snapshot {
                if snapshot.supportedLimits.isEmpty {
                    Text(strings.unavailable).font(.caption).foregroundStyle(.secondary)
                } else {
                    chargeControls(snapshot)
                }
            } else if !service.failed {
                ProgressView().controlSize(.small)
            }
            if service.failed {
                Text(strings.applyFailed).font(.caption).foregroundStyle(.secondary)
            }
        }
        .task {
            while !Task.isCancelled {
                service.refresh()
                try? await Task.sleep(for: .seconds(4))
            }
        }
        .onChange(of: service.snapshot?.limit) { _, value in selection = value }
    }

    private func chargeControls(_ snapshot: BatteryControlSnapshot) -> some View {
        let choices = snapshot.supportedLimits
        let selected = selection.flatMap { choices.contains($0) ? $0 : nil }
            ?? snapshot.limit.flatMap { choices.contains($0) ? $0 : nil }
            ?? (choices.contains(80) ? 80 : choices[0])
        let binding = Binding(get: { selected }, set: { selection = $0 })
        return SettingsRow(symbol: "battery.75percent", title: strings.chargeLimit,
                           caption: snapshot.limit?.formatted(.percent.scale(1)) ?? strings.systemCharging) {
            Picker(strings.chargeLimit, selection: binding) {
                ForEach(choices, id: \.self) { limit in
                    Text(limit.formatted(.percent.scale(1))).tag(limit)
                }
            }
            .labelsHidden()
            .fixedSize()
            Button(strings.apply) { service.setLimit(selected) }
                .disabled(snapshot.limit == selected)
            if snapshot.limit != nil {
                Button(strings.systemCharging) { service.setLimit(nil) }
            }
        }
        .disabled(service.busy)
    }
}
