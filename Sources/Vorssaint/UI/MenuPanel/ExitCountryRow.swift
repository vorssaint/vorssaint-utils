// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct ExitCountryRow: View {
    @ObservedObject private var service = ExitCountryService.shared
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.networkExitCountry) private var enabled = false
    @ObservedObject private var focus = MenuPanelFocus.shared
    @Environment(\.notchPresentation) private var inNotch
    @State private var id = UUID()

    var body: some View {
        if enabled && AppFeature.monitorNetwork.isAvailable {
            let strings = ExitCountryStrings.localized(l10n.language)
            HStack(spacing: 6) {
                Text(strings.title)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 2)
                switch service.state {
                case .known(let country):
                    Text(country.flag).font(.system(size: 15)).accessibilityHidden(true)
                    Text(country.name(in: l10n.language))
                        .fontWeight(.medium)
                        .multilineTextAlignment(.trailing)
                        .lineLimit(2)
                case .idle, .checking:
                    Text(l10n.s.networkMeasuring).foregroundStyle(.secondary)
                case .unavailable:
                    Text(strings.unknown).foregroundStyle(.secondary)
                }
                Button(action: service.refresh) {
                    Image(systemName: "arrow.clockwise").frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .disabled(service.state == .checking || service.state == .idle)
                .help(strings.refresh)
                .accessibilityLabel(strings.refresh)
            }
            .font(.system(size: 11))
            // Closing the ordinary popover retains its SwiftUI hierarchy.
            .onChange(of: inNotch || focus.popoverIsVisible, initial: true) { _, shown in
                service.setPanel(id, visible: shown)
            }
            .onDisappear { service.setPanel(id, visible: false) }
        }
    }
}
