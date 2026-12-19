// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The calendar controls live inside General's Menu Bar card, not a page of
/// their own, so every menu bar option sits in one place.
struct MenuBarCalendarSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var calendar = MenuBarCalendarService.shared
    @AppStorage(DefaultsKey.menuBarCalendarEnabled) private var enabled = false
    @AppStorage(DefaultsKey.menuBarCalendarStyle)
    private var styleRaw = MenuBarCalendarStyle.dateAndTime.rawValue
    @AppStorage(DefaultsKey.menuBarCalendarCustomFormat) private var customFormat = ""
    @AppStorage(DefaultsKey.menuBarCalendarShowsSeconds) private var showsSeconds = false
    @AppStorage(DefaultsKey.menuBarCalendarShowsNextEvent) private var showsNextEvent = true
    @AppStorage(DefaultsKey.menuBarCalendarShowsIcon) private var showsIcon = false
    @AppStorage(DefaultsKey.menuBarCalendarIconStyle)
    private var iconStyleRaw = MenuBarCalendarIconStyle.plain.rawValue
    @AppStorage(DefaultsKey.menuBarCalendarAlignment)
    private var alignmentRaw = MenuBarCalendarAlignment.center.rawValue
    @AppStorage(DefaultsKey.menuBarCalendarRow1Order)
    private var row1Order = MenuBarCalendarSupport.defaultRowOrderRaw
    @AppStorage(DefaultsKey.menuBarCalendarRow1Items)
    private var row1Items = MenuBarCalendarSupport.defaultRow1ItemsRaw
    @AppStorage(DefaultsKey.menuBarCalendarRow2Order)
    private var row2Order = MenuBarCalendarSupport.defaultRowOrderRaw
    @AppStorage(DefaultsKey.menuBarCalendarRow2Items)
    private var row2Items = MenuBarCalendarSupport.defaultRow2ItemsRaw
    @AppStorage(DefaultsKey.menuBarCalendarTwoLines) private var twoLines = false
    @AppStorage(DefaultsKey.menuBarCalendarWeekNumbers) private var weekNumbers = false

    private var text: MenuBarCalendarStrings { FeatureStrings.menuBarCalendar(l10n.language) }
    private var calendarText: NotchCalendarStrings { FeatureStrings.notchCalendar(l10n.language) }
    private var style: MenuBarCalendarStyle { MenuBarCalendarStyle.sanitized(styleRaw) }
    private var iconStyle: MenuBarCalendarIconStyle {
        MenuBarCalendarIconStyle.sanitized(iconStyleRaw)
    }
    private var alignment: MenuBarCalendarAlignment {
        MenuBarCalendarAlignment.sanitized(alignmentRaw)
    }
    private var previewAlignment: TextAlignment {
        switch alignment {
        case .left: return .leading
        case .center: return .center
        case .right: return .trailing
        }
    }
    private var layout: MenuBarCalendarLayout {
        MenuBarCalendarSupport.layout(
            row1Order: row1Order, row1Items: row1Items,
            row2Order: row2Order, row2Items: row2Items, twoLines: twoLines)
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
            if style == .layout {
                VStack(alignment: .leading, spacing: 8) {
                    Text(text.row1)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    MenuBarCalendarRowEditor(text: text, orderRaw: $row1Order,
                                             itemsRaw: $row1Items)
                    Toggle(text.twoLine, isOn: $twoLines)
                    if twoLines {
                        Text(text.row2)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        MenuBarCalendarRowEditor(text: text, orderRaw: $row2Order,
                                                 itemsRaw: $row2Items)
                    }
                    Text(FeatureStrings.notchEditor(l10n.language).reorderHint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if style == .custom {
                TextField(text.customFormat, text: $customFormat,
                          prompt: Text(MenuBarCalendarSupport.defaultCustomFormat))
                Text(text.formatHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Link("nsdateformatter.com",
                     destination: URL(string: "https://www.nsdateformatter.com")!)
                    .font(.caption)
            }
            if showsMultilineAlignment {
                Picker(text.alignment, selection: $alignmentRaw) {
                    ForEach(MenuBarCalendarAlignment.allCases) { option in
                        Text(option.title(text)).tag(option.rawValue)
                    }
                }
            }
            Toggle(text.showSeconds, isOn: $showsSeconds)
                .disabled(secondsUnavailable)
            if style != .layout {
                Toggle(text.showNextEvent, isOn: $showsNextEvent)
            }
            Toggle(text.showIcon, isOn: $showsIcon)
            if showsIcon {
                Picker(text.iconStyle, selection: $iconStyleRaw) {
                    ForEach(MenuBarCalendarIconStyle.allCases) { option in
                        Text(option.title(text)).tag(option.rawValue)
                    }
                }
            }
            Toggle(text.weekNumbers, isOn: $weekNumbers)

            HStack {
                Text(text.preview)
                Spacer()
                HStack(spacing: 4) {
                    if showsIcon, let icon = MenuBarCalendarIcon.image(
                        style: iconStyle, now: Date(), locale: l10n.language.formattingLocale()) {
                        Image(nsImage: icon)
                            .renderingMode(.template)
                            .foregroundStyle(.primary)
                    }
                    Text(preview)
                        .font(.system(
                            size: MenuBarRenderer.statusFontSize(stacked: preview.contains("\n")),
                            weight: preview.contains("\n") ? .semibold : .medium)
                            .monospacedDigit())
                        .multilineTextAlignment(previewAlignment)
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
        .onAppear {
            calendar.syncWithPreferences()
            MenuBarCalendarController.shared.syncWithPreferences()
        }
    }

    private var showsMultilineAlignment: Bool {
        style == .twoLine || (style == .layout && twoLines)
    }

    private var secondsUnavailable: Bool {
        switch style {
        case .date, .weekdayDate:
            return true
        case .layout:
            return !layout.rows.flatMap { $0 }.contains(.time)
        default:
            return false
        }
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
        let title = MenuBarCalendarSupport.title(
            now: Date(), events: calendar.events, style: style,
            customFormat: customFormat, showsSeconds: showsSeconds,
            showsNextEvent: showsNextEvent,
            locale: l10n.language.formattingLocale(), untitled: calendarText.untitled,
            layout: layout)
        return title.isEmpty ? text.title : title
    }
}

/// One line of the custom layout: drag a component to place it, tick the
/// checkmark to put it in the line. Hidden components keep their slot.
private struct MenuBarCalendarRowEditor: View {
    @ObservedObject private var l10n = L10n.shared
    let text: MenuBarCalendarStrings
    @Binding var orderRaw: String
    @Binding var itemsRaw: String
    @State private var dragging: MenuBarCalendarComponent?

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
    ]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(MenuBarCalendarSupport.orderedComponents(orderRaw)) { component in
                PanelReorderableItem(
                    item: component,
                    order: Binding(
                        get: { MenuBarCalendarSupport.orderedComponents(orderRaw) },
                        set: { orderRaw = MenuBarCalendarSupport.joinedRow($0) }),
                    dragging: $dragging) {
                        MonitorToken(
                            symbol: component.symbol,
                            title: component.title(text),
                            included: Binding(
                                get: { MenuBarCalendarSupport.rowContains(component, in: itemsRaw) },
                                set: {
                                    itemsRaw = MenuBarCalendarSupport.toggledComponent(
                                        component, shown: $0, in: itemsRaw)
                                }))
                            .accessibilityAction(named: FeatureStrings.clipboard(l10n.language).moveUp) {
                                move(component, by: -1)
                            }
                            .accessibilityAction(named: FeatureStrings.clipboard(l10n.language).moveDown) {
                                move(component, by: 1)
                            }
                    }
            }
        }
        .monitorTokenGroup()
    }

    private func move(_ component: MenuBarCalendarComponent, by offset: Int) {
        var order = MenuBarCalendarSupport.orderedComponents(orderRaw)
        guard let index = order.firstIndex(of: component),
              order.indices.contains(index + offset) else { return }
        order.swapAt(index, index + offset)
        orderRaw = MenuBarCalendarSupport.joinedRow(order)
    }
}

extension MenuBarCalendarComponent: PanelOrderItem {}
