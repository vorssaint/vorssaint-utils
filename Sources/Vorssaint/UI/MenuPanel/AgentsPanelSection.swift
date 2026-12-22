// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The AI agents cards in the menu panel, for people who do not use the
/// island. The cards hardcode white text over translucent white surfaces, so
/// they sit on a black plate in a forced dark appearance.
struct AgentsPanelSection: View {
    let width: CGFloat
    var collapsible = true
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.notchAgentsPeriod) private var period = AgentPeriod.today.rawValue
    @AppStorage(DefaultsKey.notchAgentsCardOrder) private var cardOrder = ""
    @AppStorage(DefaultsKey.notchAgentsHiddenCards) private var hiddenCards = ""

    private var text: NotchAgentStrings { FeatureStrings.notchAgents(l10n.language) }

    private var showsPeriodPicker: Bool {
        _ = (cardOrder, hiddenCards)
        return NotchAgentSupport.cards().contains(where: \.followsPeriod)
    }

    private var cardWidth: CGFloat { max(0, width - 20) }

    var body: some View {
        PanelSection(.agents, title: text.title, collapsible: collapsible) {
            VStack(alignment: .leading, spacing: 10) {
                if showsPeriodPicker {
                    Picker(text.period(AgentPeriod(rawValue: period) ?? .today), selection: $period) {
                        ForEach(AgentPeriod.allCases) { option in
                            Text(text.period(option)).tag(option.rawValue)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                }
                NotchAgentsView(size: CGSize(width: cardWidth, height: 0), embeddedInPanel: true)
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.black)
            )
            .environment(\.colorScheme, .dark)
            .onAppear { AgentUsageService.shared.syncWithPreferences() }
        }
    }
}
