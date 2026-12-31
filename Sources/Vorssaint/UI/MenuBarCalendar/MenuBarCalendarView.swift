// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import EventKit
import SwiftUI

/// The click-open panel: month grid, selected-day agenda, and a way back to
/// Calendar.app. Native light and dark colors, unlike the island's white UI.
struct MenuBarCalendarView: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var calendar = MenuBarCalendarService.shared
    @AppStorage(DefaultsKey.menuBarCalendarWeekNumbers) private var weekNumbers = false

    @State private var focus = Date()
    @State private var selectedDay = Date()
    /// The agenda's natural height, measured, so the panel grows to fit the
    /// day and scrolls only when the screen cannot hold it.
    @State private var agendaHeight: CGFloat = 0
    /// The event whose card shows over the panel, the agenda rows' frames
    /// to place it by, and the pending show while the pointer settles.
    @State private var hoverCard: NotchCalendarEvent?
    @State private var rowFrames: [String: CGRect] = [:]
    @State private var hoverCardHeight: CGFloat = 0
    @State private var hoverTask: Task<Void, Never>?

    private var text: MenuBarCalendarStrings { FeatureStrings.menuBarCalendar(l10n.language) }
    private var calendarText: NotchCalendarStrings { FeatureStrings.notchCalendar(l10n.language) }

    var body: some View {
        Group {
            if permissions.calendarAccess == .fullAccess {
                calendarBody
            } else {
                permissionCard
            }
        }
        .frame(width: 350)
        .environment(\.locale, l10n.language.formattingLocale())
        .onAppear {
            focus = Date()
            selectedDay = Date()
            calendar.load(month: focus)
        }
        .onChange(of: focus) { _, month in
            calendar.load(month: month)
        }
    }

    /// What the screen leaves for the agenda once the grid, the headers and
    /// the footer are drawn; the popover hangs from the menu bar.
    private var agendaLimit: CGFloat {
        let screen = NSScreen.main?.visibleFrame.height ?? 800
        return max(120, screen - 48 - Self.chromeHeight)
    }

    /// Header, weekdays, a six-week grid, the agenda title and the footer.
    private static let chromeHeight: CGFloat = 455

    private var calendarBody: some View {
        VStack(spacing: 0) {
            header
            weekdayHeader
            monthGrid
            Divider()
            agenda
            Divider()
            footer
        }
        .coordinateSpace(name: Self.panelSpace)
        .onPreferenceChange(AgendaRowFramesKey.self) { rowFrames = $0 }
        .overlay(alignment: .topLeading) { hoverCardOverlay }
        .onChange(of: selectedDay) { _, _ in hideHoverCard() }
    }

    private static let panelSpace = "menuBarCalendarPanel"

    /// Drawn inside the panel, above the hovered row, rather than in a
    /// window of its own: a second popover over a transient one flickers as
    /// hover moves between them and can close the panel early.
    @ViewBuilder
    private var hoverCardOverlay: some View {
        if let event = hoverCard, let row = rowFrames[event.id] {
            MenuBarCalendarEventCard(event: event, time: timeText(event),
                                     untitled: calendarText.untitled)
                .frame(width: 322)
                .background {
                    GeometryReader { proxy in
                        Color.clear.preference(key: HoverCardHeightKey.self,
                                               value: proxy.size.height)
                    }
                }
                .onPreferenceChange(HoverCardHeightKey.self) { hoverCardHeight = $0 }
                .offset(x: 14, y: max(8, row.minY - hoverCardHeight - 6))
                .allowsHitTesting(false)
                .transition(.opacity)
                .accessibilityHidden(true)
        }
    }

    /// The card waits for the pointer to settle, then follows it from row
    /// to row at once while it is up.
    private func hover(_ event: NotchCalendarEvent, inside: Bool) {
        hoverTask?.cancel()
        guard inside else {
            if hoverCard?.id == event.id { hideHoverCard() }
            return
        }
        if hoverCard != nil {
            hoverCard = event
            return
        }
        hoverTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.12)) { hoverCard = event }
        }
    }

    private func hideHoverCard() {
        hoverTask?.cancel()
        withAnimation(.easeOut(duration: 0.1)) { hoverCard = nil }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button { shiftMonth(-1) } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(.plain)
            .help(calendarText.previousMonth)

            Text(focus.formatted(.dateTime.month(.wide).year()
                                    .locale(l10n.language.formattingLocale())))
                .font(.headline)
                .frame(maxWidth: .infinity)

            Button { shiftMonth(1) } label: {
                Image(systemName: "chevron.right")
            }
            .buttonStyle(.plain)
            .help(calendarText.nextMonth)

            Button { selectToday() } label: {
                Image(systemName: "circle.circle")
            }
            .buttonStyle(.plain)
            .help(calendarText.today)

            Button { openSettings() } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.plain)
            .help(text.title)
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private var weekdayHeader: some View {
        HStack(spacing: 0) {
            if weekNumbers {
                Text("")
                    .frame(width: 22)
            }
            ForEach(weekdaySymbols, id: \.self) { symbol in
                Text(symbol)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 4)
    }

    private var monthGrid: some View {
        let days = NotchCalendarSupport.monthDays(containing: focus)
        return VStack(spacing: 4) {
            ForEach(0..<6, id: \.self) { row in
                HStack(spacing: 4) {
                    if weekNumbers, days.count == 42 {
                        Text(String(NotchCalendarSupport.weekNumber(of: days[row * 7])))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .frame(width: 22)
                    }
                    ForEach(0..<7, id: \.self) { column in
                        let index = row * 7 + column
                        if index < days.count {
                            dayCell(days[index])
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
    }

    private func dayCell(_ day: Date) -> some View {
        let events = NotchCalendarSupport.events(calendar.events, on: day)
        return Button { select(day) } label: {
            MenuBarCalendarDayCell(
                day: day, focus: focus, selected: selectedDay, now: Date(),
                colors: events.filter { !$0.allDay }.prefix(3).map(\.color),
                allDayColors: events.filter(\.allDay).prefix(2).map(\.color))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
        .accessibilityValue(events.isEmpty ? "" : calendarText.hasEvents)
    }

    private var agenda: some View {
        let events = NotchCalendarSupport.events(calendar.events, on: selectedDay)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(dayTitle)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if calendar.loading { ProgressView().controlSize(.small) }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)

            if events.isEmpty {
                Text(calendarText.emptyDay)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            } else {
                ScrollView {
                    VStack(spacing: 1) {
                        ForEach(events) { event in
                            eventRow(event)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                    .background {
                        GeometryReader { proxy in
                            Color.clear.preference(key: AgendaHeightKey.self,
                                                   value: proxy.size.height)
                        }
                    }
                }
                .frame(height: min(agendaHeight, agendaLimit))
                .scrollIndicators(agendaHeight > agendaLimit ? .automatic : .never)
                .onPreferenceChange(AgendaHeightKey.self) { agendaHeight = $0 }
            }
        }
    }

    /// One line per event, as a menu bar glance needs: calendar color,
    /// start time and title. The full time range, the calendar and the
    /// location are in the tooltip; a click opens the event in Calendar.
    private func eventRow(_ event: NotchCalendarEvent) -> some View {
        Button { openCalendar(showing: event) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(event.color.color)
                    .frame(width: 8, height: 8)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 0.5 }
                Text(event.allDay ? calendarText.allDay : startText(event))
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                Text(event.title.isEmpty ? calendarText.untitled : event.title)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .contentShape(Rectangle())
            .modifier(AgendaRowHover())
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: AgendaRowFramesKey.self,
                        value: [event.id: proxy.frame(in: .named(Self.panelSpace))])
                }
            }
        }
        .buttonStyle(.plain)
        .onHover { hover(event, inside: $0) }
        .accessibilityHint(eventDetail(event))
    }

    private func eventDetail(_ event: NotchCalendarEvent) -> String {
        var lines = [event.title.isEmpty ? calendarText.untitled : event.title,
                     timeText(event), event.calendar]
        if !event.location.isEmpty { lines.append(event.location) }
        lines.append(calendarText.openCalendar)
        return lines.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if let next = NotchCalendarSupport.next(calendar.events, now: Date()) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(calendarText.next)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(next.title.isEmpty ? calendarText.untitled : next.title)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                    Text(NotchCalendarSupport.tileStartText(
                        next.start, now: Date(),
                        locale: l10n.language.formattingLocale()))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text(calendarText.empty)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(calendarText.openCalendar) { openCalendar() }
                .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var permissionCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "calendar")
                .font(.system(size: 34))
                .foregroundStyle(.secondary)
            Text(text.title).font(.headline)
            Text(permissionCopy)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if permissions.calendarAccess == .denied || permissions.calendarAccess == .restricted
                || permissions.calendarAccess == .writeOnly {
                Button(calendarText.settings) { permissions.openCalendarSettings() }
            } else {
                Button(calendarText.allow) { permissions.requestCalendar() }
                    .disabled(permissions.requestingCalendar)
            }
            if permissions.requestingCalendar { ProgressView().controlSize(.small) }
            if permissions.calendarRequestFailed {
                Text(calendarText.requestFailed)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }
            Button(calendarText.openCalendar) { openCalendar() }
                .buttonStyle(.link)
        }
        .padding(24)
    }

    private var permissionCopy: String {
        switch permissions.calendarAccess {
        case .denied, .restricted, .writeOnly: return calendarText.denied
        default: return calendarText.permission
        }
    }

    private var weekdaySymbols: [String] {
        let formatter = DateFormatter()
        formatter.locale = l10n.language.formattingLocale()
        let symbols = formatter.shortWeekdaySymbols ?? Calendar.current.shortWeekdaySymbols
        let offset = max(0, Calendar.current.firstWeekday - 1)
        return Array(symbols[offset...] + symbols[..<offset])
    }

    private var dayTitle: String {
        if Calendar.current.isDateInToday(selectedDay) { return calendarText.today }
        return selectedDay.formatted(.dateTime.weekday(.wide).month(.wide).day()
                                        .locale(l10n.language.formattingLocale()))
    }

    private func startText(_ event: NotchCalendarEvent) -> String {
        event.start.formatted(.dateTime.hour().minute()
                                .locale(l10n.language.formattingLocale()))
    }

    private func timeText(_ event: NotchCalendarEvent) -> String {
        guard !event.allDay else { return calendarText.allDay }
        let locale = l10n.language.formattingLocale()
        let start = event.start.formatted(.dateTime.hour().minute().locale(locale))
        let end = event.end.formatted(.dateTime.hour().minute().locale(locale))
        return "\(start)–\(end)"
    }

    private func shiftMonth(_ delta: Int) {
        guard let start = Calendar.current.dateInterval(of: .month, for: focus)?.start,
              let month = Calendar.current.date(byAdding: .month, value: delta, to: start) else {
            return
        }
        focus = month
        selectedDay = month
    }

    private func selectToday() {
        let now = Date()
        focus = now
        selectedDay = now
    }

    private func select(_ day: Date) {
        selectedDay = day
        if !Calendar.current.isDate(day, equalTo: focus, toGranularity: .month) {
            focus = day
        }
    }

    private func openSettings() {
        SettingsRouter.shared.request(FeatureSettingsDestination(
            .general, sectionAnchor: .menuBarCalendar))
        (NSApp.delegate as? AppDelegate)?.openSettingsWindow()
    }

    private func openCalendar(showing event: NotchCalendarEvent? = nil) {
        guard let application = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: "com.apple.iCal") else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        if let url = event.flatMap({ NotchCalendarSupport.eventURL($0) }) {
            NSWorkspace.shared.open([url], withApplicationAt: application,
                                    configuration: configuration)
        } else {
            NSWorkspace.shared.openApplication(at: application, configuration: configuration)
        }
    }
}

/// Rows sit close together, as in a menu, so the one under the pointer is
/// highlighted to show which event a click opens.
private struct AgendaRowHover: ViewModifier {
    @State private var hovered = false

    func body(content: Content) -> some View {
        content
            .background(Color.primary.opacity(hovered ? 0.08 : 0),
                        in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .onHover { hovered = $0 }
    }
}

/// The hovered event's detail: calendar color, title, time range, calendar
/// and location, on the panel's own material.
private struct MenuBarCalendarEventCard: View {
    let event: NotchCalendarEvent
    let time: String
    let untitled: String

    /// The color bar is drawn behind the text column so it takes the
    /// column's height: a bare shape is flexible and would stretch the card
    /// to the whole height the panel's overlay offers.
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(event.title.isEmpty ? untitled : event.title)
                .font(.callout.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(3)
            Label(time, systemImage: "clock")
            if !event.calendar.isEmpty {
                Label(event.calendar, systemImage: "calendar")
                    .lineLimit(1)
            }
            if !event.location.isEmpty {
                Label(event.location, systemImage: "mappin.and.ellipse")
                    .lineLimit(2)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 14)
        .background(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(event.color.color)
                .frame(width: 4)
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.25), radius: 10, y: 3)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct AgendaRowFramesKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

private struct HoverCardHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct AgendaHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct MenuBarCalendarDayCell: View {
    let day: Date
    let focus: Date
    let selected: Date
    let now: Date
    let colors: [NotchCalendarColor]
    /// All-day events draw as bars under the dots, the convention of
    /// Calendar and Fantastical, so a trip or a birthday reads apart from
    /// a timed meeting at a glance.
    let allDayColors: [NotchCalendarColor]

    private var isToday: Bool { Calendar.current.isDate(day, inSameDayAs: now) }
    private var isSelected: Bool { Calendar.current.isDate(day, inSameDayAs: selected) }
    private var isInMonth: Bool { Calendar.current.isDate(day, equalTo: focus, toGranularity: .month) }

    /// A tile per day of the month, so the grid reads at a glance; days of
    /// the neighbouring months stay bare and dimmed. Dots sit under the
    /// number inside the tile, and turn white on the selected day's fill.
    var body: some View {
        VStack(spacing: 3) {
            Text(day, format: .dateTime.day())
                .font(.system(size: 13, weight: isToday || isSelected ? .bold : .medium))
                .monospacedDigit()
                .foregroundStyle(isSelected ? Color.white
                                 : (isInMonth ? Color.primary : Color.secondary.opacity(0.7)))
            HStack(spacing: 2.5) {
                ForEach(Array(colors.enumerated()), id: \.offset) { _, color in
                    Circle()
                        .fill(isSelected ? Color.white : color.color)
                        .frame(width: 5, height: 5)
                }
            }
            .frame(height: 5)
            VStack(spacing: 1.5) {
                ForEach(Array(allDayColors.enumerated()), id: \.offset) { _, color in
                    RoundedRectangle(cornerRadius: 1, style: .continuous)
                        .fill(isSelected ? Color.white : color.color)
                        .frame(height: 2)
                }
            }
            .padding(.horizontal, 6)
            .frame(height: 5.5, alignment: .top)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 42)
        .background {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isSelected ? Color.accentColor
                      : (isInMonth ? Color.primary.opacity(0.06) : Color.clear))
        }
        .overlay {
            if isToday && !isSelected {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: 1.5)
            }
        }
        .contentShape(Rectangle())
    }
}
