// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct KeepAwakeBatteryLimitPicker: View {
    @ObservedObject private var l10n = L10n.shared
    @Binding var selection: Int

    var body: some View {
        Picker(l10n.s.batteryDisableBelow, selection: $selection) {
            ForEach(Defaults.allowedBatteryLimits, id: \.self) { percent in
                Text(percent == 0 ? l10n.s.batteryNever : "\(percent)%").tag(percent)
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
    }
}
