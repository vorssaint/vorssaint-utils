// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The calendar controls live inside General's Menu Bar card, not a page of
/// their own, so every menu bar option sits in one place.
struct MenuBarCalendarSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var calendar = MenuBarCalendarService.shared
    @AppStorage(DefaultsKey.menuBarCalendarStyle)
    private var styleRaw = MenuBarCalendarStyle.dateAndTime.rawValue
    @AppStorage(DefaultsKey.menuBarCalendarCustomFormat) private var customFormat = ""
    @AppStorage(DefaultsKey.menuBarCalendarShowsSeconds) private var showsSeconds = false
    @AppStorage(DefaultsKey.menuBarCalendarShowsNextEvent) private var showsNextEvent = true
    @AppStorage(DefaultsKey.menuBarCalendarShowsIcon) private var showsIcon = false
    @AppStorage(DefaultsKey.menuBarCalendarWeekNumbers) private var weekNumbers = false

    private var text: MenuBarCalendarStrings { FeatureStrings.menuBarCalendar(l10n.language) }
    private var calendarText: NotchCalendarStrings { FeatureStrings.notchCalendar(l10n.language) }
    private var style: MenuBarCalendarStyle { MenuBarCalendarStyle.sanitized(styleRaw) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(text.title)
                .font(.headline)
            Text(text.description)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                SettingsRouter.shared.request(
                    FeatureSettingsDestination(notch: .module(.calendar)))
            } label: {
                Label(text.islandCalendar, systemImage: "rectangle.topthird.inset.filled")
            }
            .help(text.islandCalendar)
            Picker(text.format, selection: $styleRaw) {
                ForEach(MenuBarCalendarStyle.allCases) { option in
                    Text(option.title(text)).tag(option.rawValue)
                }
            }
            if style == .custom {
                TextField(text.customFormat, text: $customFormat,
                          prompt: Text(MenuBarCalendarSupport.defaultCustomFormat))
                Text(text.formatHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Link("nsdateformatter.com",
                     destination: URL(string: "https://www.nsdateformatter.com")!)
                    .font(.caption)
            }
            Toggle(text.showSeconds, isOn: $showsSeconds)
                .disabled(style == .date || style == .weekdayDate)
            Toggle(text.showNextEvent, isOn: $showsNextEvent)
            Toggle(text.showIcon, isOn: $showsIcon)
            Toggle(text.weekNumbers, isOn: $weekNumbers)

            HStack {
                Text(text.preview)
                Spacer()
                HStack(spacing: 4) {
                    if showsIcon {
                        Image(systemName: "calendar")
                            .font(.system(size: 13, weight: .medium))
                    }
                    Text(preview)
                        .font(.system(size: MenuBarRenderer.statusFontSize(stacked: preview.contains("\n")),
                                      weight: .medium, design: .monospaced))
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.secondary.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 6))
            }

            Divider()
            Text(calendarText.title)
                .font(.headline)
            Text(calendarText.permission)
                .font(.caption)
                .foregroundStyle(.secondary)
            permissionActions
            if permissions.calendarAccess == .fullAccess {
                MenuBarCalendarSelection()
            }
        }
        .onAppear { calendar.syncWithPreferences() }
    }

    @ViewBuilder
    private var permissionActions: some View {
        switch permissions.calendarAccess {
        case .fullAccess:
            Label(calendarText.calendars, systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .denied, .restricted, .writeOnly:
            Button(calendarText.settings) { permissions.openCalendarSettings() }
        default:
            Button(calendarText.allow) { permissions.requestCalendar() }
                .disabled(permissions.requestingCalendar)
        }
        if permissions.requestingCalendar { ProgressView().controlSize(.small) }
        if permissions.calendarRequestFailed {
            Text(calendarText.requestFailed)
                .font(.caption)
                .foregroundStyle(.red)
        }
    }

    private var preview: String {
        MenuBarCalendarSupport.title(
            now: Date(), events: calendar.events, style: style,
            customFormat: customFormat, showsSeconds: showsSeconds,
            showsNextEvent: showsNextEvent,
            locale: l10n.language.formattingLocale(), untitled: calendarText.untitled)
    }
}
