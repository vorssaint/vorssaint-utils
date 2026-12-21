// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The calendar controls live inside General's Menu Bar card, not a page of
/// their own, so every menu bar option sits in one place. The clock comes
/// first, as one or two rows picked from live examples; the calendar the
/// click opens follows.
struct MenuBarCalendarSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var calendar = MenuBarCalendarService.shared
    @AppStorage(DefaultsKey.menuBarCalendarEnabled) private var enabled = false
    @AppStorage(DefaultsKey.menuBarCalendarTwoLines) private var twoLines = false
    @AppStorage(DefaultsKey.menuBarCalendarStyle)
    private var styleRaw = MenuBarCalendarSupport.defaultStyle.rawValue
    @AppStorage(DefaultsKey.menuBarCalendarCustomFormat) private var customFormat = ""
    @AppStorage(DefaultsKey.menuBarCalendarLine1Style)
    private var line1StyleRaw = MenuBarCalendarSupport.defaultLine1Style.rawValue
    @AppStorage(DefaultsKey.menuBarCalendarLine1CustomFormat) private var line1CustomFormat = ""
    @AppStorage(DefaultsKey.menuBarCalendarLine2Style)
    private var line2StyleRaw = MenuBarCalendarSupport.defaultLine2Style.rawValue
    @AppStorage(DefaultsKey.menuBarCalendarLine2CustomFormat) private var line2CustomFormat = ""
    @AppStorage(DefaultsKey.menuBarCalendarShowsSeconds) private var showsSeconds = false
    @AppStorage(DefaultsKey.menuBarCalendarShowsNextEvent) private var showsNextEvent = true
    @AppStorage(DefaultsKey.menuBarCalendarShowsIcon) private var showsIcon = false
    @AppStorage(DefaultsKey.menuBarCalendarIconStyle)
    private var iconStyleRaw = MenuBarCalendarIconStyle.plain.rawValue
    @AppStorage(DefaultsKey.menuBarCalendarAlignment)
    private var alignmentRaw = MenuBarCalendarAlignment.center.rawValue
    @AppStorage(DefaultsKey.menuBarCalendarWeekNumbers) private var weekNumbers = false

    /// The icon menu's value for no icon; the stored style is kept, so
    /// turning the icon back on restores it.
    private static let noIcon = "none"

    private var text: MenuBarCalendarStrings { FeatureStrings.menuBarCalendar(l10n.language) }
    private var calendarText: NotchCalendarStrings { FeatureStrings.notchCalendar(l10n.language) }
    private var locale: Locale { l10n.language.formattingLocale() }

    /// Read from the same values the controller reads, so the preview, the
    /// option states and the menu bar cannot disagree.
    private var format: MenuBarCalendarFormat {
        let single = MenuBarCalendarLine(
            style: Self.choice(styleRaw, in: MenuBarCalendarStyle.singleLineChoices,
                               fallback: MenuBarCalendarSupport.defaultStyle),
            customFormat: customFormat)
        guard twoLines else { return MenuBarCalendarFormat(lines: [single]) }
        return MenuBarCalendarFormat(lines: [
            MenuBarCalendarLine(
                style: Self.choice(line1StyleRaw, in: MenuBarCalendarStyle.rowChoices,
                                   fallback: MenuBarCalendarSupport.defaultLine1Style),
                customFormat: line1CustomFormat),
            MenuBarCalendarLine(
                style: Self.choice(line2StyleRaw, in: MenuBarCalendarStyle.rowChoices,
                                   fallback: MenuBarCalendarSupport.defaultLine2Style),
                customFormat: line2CustomFormat),
        ])
    }

    static func choice(_ raw: String, in choices: [MenuBarCalendarStyle],
                       fallback: MenuBarCalendarStyle) -> MenuBarCalendarStyle {
        let style = MenuBarCalendarStyle.sanitized(raw, fallback: fallback)
        return choices.contains(style) ? style : fallback
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(text.title)
                .font(.headline)
            Toggle(text.enable, isOn: $enabled)
                .onChange(of: enabled) { _, _ in
                    MenuBarCalendarController.shared.syncWithPreferences()
                }
            Text(text.description)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Text(text.preview)
                Spacer()
                preview
            }

            Picker(text.format, selection: $twoLines) {
                Text(text.oneLine).tag(false)
                Text(text.twoLine).tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            if twoLines {
                MenuBarCalendarLinePicker(
                    title: text.row1, choices: MenuBarCalendarStyle.rowChoices,
                    fallback: MenuBarCalendarSupport.defaultLine1Style,
                    styleRaw: $line1StyleRaw, customFormat: $line1CustomFormat,
                    showsSeconds: showsSeconds, locale: locale, text: text)
                MenuBarCalendarLinePicker(
                    title: text.row2, choices: MenuBarCalendarStyle.rowChoices,
                    fallback: MenuBarCalendarSupport.defaultLine2Style,
                    styleRaw: $line2StyleRaw, customFormat: $line2CustomFormat,
                    showsSeconds: showsSeconds, locale: locale, text: text)
                Picker(text.alignment, selection: $alignmentRaw) {
                    ForEach(MenuBarCalendarAlignment.allCases) { option in
                        Text(option.title(text)).tag(option.rawValue)
                    }
                }
                .fixedSize()
            } else {
                MenuBarCalendarLinePicker(
                    title: text.format, choices: MenuBarCalendarStyle.singleLineChoices,
                    fallback: MenuBarCalendarSupport.defaultStyle,
                    styleRaw: $styleRaw, customFormat: $customFormat,
                    showsSeconds: showsSeconds, locale: locale, text: text)
            }
            if format.lines.contains(where: { $0.style == .custom }) {
                Text(text.formatHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Link("nsdateformatter.com",
                     destination: URL(string: "https://www.nsdateformatter.com")!)
                    .font(.caption)
            }
            Toggle(text.showSeconds, isOn: $showsSeconds)
                .disabled(!MenuBarCalendarSupport.includesTime(format))
            Toggle(text.showNextEvent, isOn: $showsNextEvent)
                .disabled(format.lines.contains { $0.style == .nextEvent })
            Picker(text.iconStyle, selection: iconChoice) {
                Text(text.iconNone).tag(Self.noIcon)
                ForEach(MenuBarCalendarIconStyle.allCases) { option in
                    Text(option.title(text)).tag(option.rawValue)
                }
            }
            .fixedSize()

            Divider()
            Text(calendarText.title)
                .font(.headline)
            Toggle(text.weekNumbers, isOn: $weekNumbers)
            Text(calendarText.permission)
                .font(.caption)
                .foregroundStyle(.secondary)
            permissionActions
            if permissions.calendarAccess == .fullAccess {
                MenuBarCalendarSelection()
            }
            Button {
                SettingsRouter.shared.request(
                    FeatureSettingsDestination(notch: .module(.calendar)))
            } label: {
                Label(text.islandCalendar, systemImage: "rectangle.topthird.inset.filled")
            }
            .help(text.islandCalendar)
        }
        .onAppear {
            calendar.syncWithPreferences()
            MenuBarCalendarController.shared.syncWithPreferences()
        }
    }

    private var iconChoice: Binding<String> {
        Binding(
            get: { showsIcon ? MenuBarCalendarIconStyle.sanitized(iconStyleRaw).rawValue : Self.noIcon },
            set: { choice in
                if choice == Self.noIcon {
                    showsIcon = false
                } else {
                    iconStyleRaw = choice
                    showsIcon = true
                }
            })
    }

    /// Drawn by the menu bar's own renderer, so the preview is the item.
    private var preview: some View {
        let now = Date()
        let title = MenuBarCalendarSupport.title(
            now: now, events: calendar.events, format: format,
            showsSeconds: showsSeconds, showsNextEvent: showsNextEvent,
            locale: locale, untitled: calendarText.untitled)
        let shown = title.isEmpty ? text.title : title
        let icon = showsIcon ? MenuBarCalendarIcon.image(
            style: MenuBarCalendarIconStyle.sanitized(iconStyleRaw), now: now, locale: locale) : nil
        let image = MenuBarCalendarStatusRenderer.image(
            title: shown,
            font: MenuBarCalendarController.font(stacked: shown.contains("\n")),
            alignment: MenuBarCalendarAlignment.sanitized(alignmentRaw), icon: icon)
        return Image(nsImage: image)
            .renderingMode(.template)
            .foregroundStyle(.primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
            .accessibilityLabel(shown.replacingOccurrences(of: "\n", with: " "))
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
}

/// One row of the clock. Each choice is shown as it would read now, so the
/// menu needs no names to learn; custom reveals a pattern field.
private struct MenuBarCalendarLinePicker: View {
    let title: String
    let choices: [MenuBarCalendarStyle]
    let fallback: MenuBarCalendarStyle
    @Binding var styleRaw: String
    @Binding var customFormat: String
    let showsSeconds: Bool
    let locale: Locale
    let text: MenuBarCalendarStrings

    var body: some View {
        let style = MenuBarCalendarSettings.choice(styleRaw, in: choices, fallback: fallback)
        VStack(alignment: .leading, spacing: 6) {
            Picker(title, selection: Binding(get: { style.rawValue },
                                             set: { styleRaw = $0 })) {
                ForEach(choices) { choice in
                    Text(label(choice)).tag(choice.rawValue)
                }
            }
            .fixedSize()
            if style == .custom {
                TextField(text.customFormat, text: $customFormat,
                          prompt: Text(MenuBarCalendarSupport.defaultCustomFormat))
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 260)
            }
        }
    }

    private func label(_ choice: MenuBarCalendarStyle) -> String {
        switch choice {
        case .nextEvent: return text.nextEvent
        case .custom: return text.custom + "…"
        default:
            return MenuBarCalendarSupport.lineText(
                MenuBarCalendarLine(style: choice), now: Date(),
                showsSeconds: showsSeconds, locale: locale)
        }
    }
}
