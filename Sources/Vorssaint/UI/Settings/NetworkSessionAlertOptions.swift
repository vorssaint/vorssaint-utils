// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// What the session-ending alert does, as the options half of its label in
/// Settings: when to warn before the end, and whether to turn Wi-Fi off and on
/// once the network says the session is over.
struct NetworkSessionAlertOptions: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.monitorAlertNetSessionLeads) private var storedLeads = CaptivePortalAlertSupport.defaultLeads
    @AppStorage(DefaultsKey.monitorAlertNetSessionReconnect) private var reconnect = false

    private var text: NetworkSessionAlertStrings { FeatureStrings.networkSessionAlert(l10n.language) }

    /// The warning times in the app's language, for the label's summary.
    static func summary(storedLeads: String?, language: AppLanguage) -> String {
        let text = FeatureStrings.networkSessionAlert(language)
        let leads = CaptivePortalAlertSupport.leads(from: storedLeads)
        guard !leads.isEmpty else { return text.leadsNone }
        return leads.map { CaptivePortalAlertSupport.leadText(minutes: $0, locale: language.formattingLocale()) }
            .joined(separator: ", ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text.leadsHeading).font(.subheadline.weight(.medium))
            ForEach(CaptivePortalAlertSupport.leadChoices, id: \.self) { minutes in
                MonitorTokenOption(
                    symbol: "bell",
                    title: CaptivePortalAlertSupport.leadText(minutes: minutes, locale: l10n.language.formattingLocale()),
                    isOn: binding(for: minutes))
            }
            Divider()
            MonitorTokenOption(symbol: "arrow.triangle.2.circlepath", title: text.reconnectOption, isOn: $reconnect)
            Text(text.reconnectCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(text.caption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func binding(for minutes: Int) -> Binding<Bool> {
        Binding(
            get: { CaptivePortalAlertSupport.leads(from: storedLeads).contains(minutes) },
            set: { isOn in
                var chosen = Set(CaptivePortalAlertSupport.leads(from: storedLeads))
                if isOn { chosen.insert(minutes) } else { chosen.remove(minutes) }
                storedLeads = CaptivePortalAlertSupport.stored(Array(chosen))
            })
    }
}
