// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import EventKit
import SwiftUI

/// Per-calendar checkboxes for the menu bar calendar, grouped by account like
/// Calendar.app. Unchecked calendars stay out of the panel and menu bar title.
struct MenuBarCalendarSelection: View {
    @ObservedObject private var l10n = L10n.shared
    @State private var choices: [NotchCalendarChoice] = []
    @State private var excluded = MenuBarCalendarSupport.excludedCalendars()

    var body: some View {
        let groups = NotchCalendarSupport.grouped(choices)
        VStack(alignment: .leading, spacing: 6) {
            if !groups.isEmpty {
                Divider()
                Text(FeatureStrings.notchCalendar(l10n.language).calendars)
                    .font(.subheadline.weight(.medium))
                ForEach(groups, id: \.first?.sourceID) { group in
                    if let source = group.first?.source, !source.isEmpty {
                        Text(source)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.top, 4)
                    }
                    ForEach(group) { choice in
                        Toggle(isOn: shown(choice.id)) {
                            HStack(spacing: 6) {
                                Circle().fill(choice.color.color)
                                    .frame(width: 8, height: 8)
                                Text(choice.title).lineLimit(1)
                            }
                        }
                        .toggleStyle(.checkbox)
                        .accessibilityLabel(choice.title)
                    }
                }
            }
        }
        .task { await reload() }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)) { _ in
            Task { await reload() }
        }
    }

    private func reload() async {
        choices = await MenuBarCalendarService.shared.calendarChoices()
    }

    private func shown(_ identifier: String) -> Binding<Bool> {
        Binding(get: { !excluded.contains(identifier) }, set: { shown in
            MenuBarCalendarSupport.setCalendar(identifier, shown: shown)
            excluded = MenuBarCalendarSupport.excludedCalendars()
            MenuBarCalendarService.shared.syncWithPreferences()
        })
    }
}
