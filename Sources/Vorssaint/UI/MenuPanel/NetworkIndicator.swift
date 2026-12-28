// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct NetworkIndicator: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = NetworkReachability.shared
    @ObservedObject private var panelFocus = MenuPanelFocus.shared
    @Environment(\.notchPresentation) private var inNotch
    @AppStorage(DefaultsKey.networkConnectionIndicator) private var enabled = false
    @State private var id = UUID()

    var body: some View {
        if enabled && AppFeature.monitorNetwork.isAvailable {
            let strings = FeatureStrings.networkIndicator(l10n.language)
            let status = service.status ?? .checking
            HStack(spacing: 6) {
                Circle()
                    .fill(Color(nsColor: NetworkTint.dot(status)))
                    .frame(width: 7, height: 7)
                    .accessibilityHidden(true)
                Text(strings.label(for: status))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .help(strings.caption)
            // The main popover keeps its content mounted when closed.
            .onChange(of: inNotch || panelFocus.popoverIsVisible, initial: true) { _, visible in
                service.setPanel(id, visible: visible)
            }
            .onDisappear { service.setPanel(id, visible: false) }
        }
    }
}
