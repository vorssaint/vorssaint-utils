// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// The reminder across one display. Look settings are read live, so a change
/// in Settings shows on an open preview right away.
struct MeetingReminderView: View {
    let showsCard: Bool

    @ObservedObject private var service = MeetingReminderService.shared
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.meetingReminderBackground) private var backgroundRaw = MeetingReminderBackground.blur.rawValue
    @AppStorage(DefaultsKey.meetingReminderColor) private var colorText = "#101418"
    @AppStorage(DefaultsKey.meetingReminderSecondColor) private var secondColorText = "#3A2A6B"
    @AppStorage(DefaultsKey.meetingReminderOpacity) private var opacity = 0.85
    @AppStorage(DefaultsKey.meetingReminderFont) private var fontRaw = MeetingReminderFont.rounded.rawValue
    @AppStorage(DefaultsKey.meetingReminderShowLocation) private var showsLocation = true
    @AppStorage(DefaultsKey.meetingReminderShowOrganizer) private var showsOrganizer = true
    @AppStorage(DefaultsKey.meetingReminderShowAttendees) private var showsAttendees = true
    @AppStorage(DefaultsKey.meetingReminderShowNotes) private var showsNotes = true

    private var text: MeetingReminderStrings { FeatureStrings.meetingReminder(l10n.language) }
    private var primary: ColorValue { ColorValue(text: colorText) ?? ColorValue(red: 0.06, green: 0.08, blue: 0.1) }
    private var second: ColorValue { ColorValue(text: secondColorText) ?? ColorValue(red: 0.23, green: 0.16, blue: 0.42) }

    var body: some View {
        ZStack {
            backdrop
            if showsCard, let meeting = service.shown.first {
                content(meeting, others: Array(service.shown.dropFirst()))
                .foregroundStyle(foreground)
                .fontDesign(fontDesign)
                .environment(\.colorScheme, isLight ? .light : .dark)
                .transition(.scale(scale: 0.96).combined(with: .opacity))
            }
        }
        .ignoresSafeArea()
    }

    // MARK: Backdrop

    @ViewBuilder private var backdrop: some View {
        switch MeetingReminderBackground.sanitized(backgroundRaw) {
        case .blur:
            ZStack {
                ReminderBlur()
                primary.swiftUIColor.opacity(opacity * 0.6)
            }
        case .solid:
            primary.swiftUIColor.opacity(opacity)
        case .gradient:
            LinearGradient(colors: [primary.swiftUIColor, second.swiftUIColor],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .opacity(opacity)
        case .calendar:
            let tint = service.shown.first?.color.color ?? second.swiftUIColor
            ZStack {
                ReminderBlur()
                LinearGradient(colors: [tint, primary.swiftUIColor], startPoint: .top, endPoint: .bottom)
                    .opacity(opacity)
            }
        }
    }

    /// Light backgrounds get dark text. The calendar backdrop runs from the
    /// calendar's color to the primary one, so the card in its middle reads
    /// against the blend of the two; every other backdrop is the primary color.
    private var isLight: Bool {
        guard MeetingReminderBackground.sanitized(backgroundRaw) == .calendar,
              let tint = service.shown.first?.color else {
            return MeetingReminderSupport.prefersDarkText(red: primary.red, green: primary.green, blue: primary.blue)
        }
        return MeetingReminderSupport.prefersDarkText(red: (tint.red + primary.red) / 2,
                                                      green: (tint.green + primary.green) / 2,
                                                      blue: (tint.blue + primary.blue) / 2)
    }

    private var foreground: Color { isLight ? .black : .white }

    private var fontDesign: Font.Design {
        switch MeetingReminderFont.sanitized(fontRaw) {
        case .standard: return .default
        case .rounded: return .rounded
        case .serif: return .serif
        case .monospaced: return .monospaced
        }
    }

    // MARK: Content

    private func content(_ meeting: MeetingReminderEvent, others: [MeetingReminderEvent]) -> some View {
        VStack(spacing: 20) {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 16) {
                    // What and when on the left, the countdown on the right.
                    HStack(alignment: .top, spacing: 24) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Circle().fill(meeting.color.color).frame(width: 10, height: 10)
                                if !meeting.calendar.isEmpty {
                                    Text(meeting.calendar).font(.headline).opacity(0.8)
                                }
                            }
                            Text(meeting.title.isEmpty ? " " : meeting.title)
                                .font(.system(size: 36, weight: .bold))
                                .lineLimit(3)
                            Text(timeRange(meeting)).font(.title3).opacity(0.75)
                        }
                        Spacer(minLength: 0)
                        // Only the countdown redraws every second.
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            countdown(meeting, now: context.date)
                        }
                        .fixedSize()
                    }
                    details(meeting)
                }
                .padding(32)
                .frame(maxWidth: .infinity, alignment: .leading)
                // The actions run edge to edge in a band of their own.
                actions(meeting)
                    .padding(.horizontal, 32)
                    .padding(.vertical, 16)
                    .background(foreground.opacity(0.05))
                    .overlay(alignment: .top) { foreground.opacity(0.1).frame(height: 1) }
            }
            .frame(maxWidth: 640)
            .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(foreground.opacity(0.08)))
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(foreground.opacity(0.12)))
            alsoNow(others)
        }
        .padding(60)
    }

    /// "Starts in" over large digits, right-aligned; once the meeting
    /// starts, the words alone.
    /// Digits keep a fixed width so they do not jitter.
    @ViewBuilder private func countdown(_ meeting: MeetingReminderEvent, now: Date) -> some View {
        let seconds = meeting.start.timeIntervalSince(now)
        VStack(alignment: .trailing, spacing: 0) {
            if seconds > 0.5 {
                Text(text.startsIn).font(.headline).opacity(0.7)
                Text(MeetingReminderSupport.countdownText(until: meeting.start, now: now))
                    .font(.system(size: 72, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
            } else {
                Text(seconds > -60 ? text.startingNow
                     : String(format: text.startedAgoFormat,
                              MeetingReminderSupport.countdownText(until: now, now: meeting.start)))
                    .font(.system(size: 32, weight: .semibold))
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
            }
        }
    }

    @ViewBuilder private func details(_ meeting: MeetingReminderEvent) -> some View {
        let rows = detailRows(meeting)
        let notes = showsNotes ? MeetingReminderSupport.notesPreview(meeting.notes) : ""
        if !rows.isEmpty || !notes.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                if !rows.isEmpty {
                    // One row of chips when they fit, stacked when they do not.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { chips(rows) }
                        VStack(alignment: .leading, spacing: 8) { chips(rows) }
                    }
                }
                if !notes.isEmpty {
                    Text(notes).font(.body).opacity(0.7).lineLimit(3)
                }
            }
        }
    }

    private func chips(_ rows: [(String, String)]) -> some View {
        ForEach(rows, id: \.0) { symbol, value in
            Label(value, systemImage: symbol)
                .font(.body)
                .lineLimit(1)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(Capsule().fill(foreground.opacity(0.08)))
                .overlay(Capsule().strokeBorder(foreground.opacity(0.1)))
        }
    }

    private func detailRows(_ meeting: MeetingReminderEvent) -> [(String, String)] {
        var rows: [(String, String)] = []
        let location = meeting.location.trimmingCharacters(in: .whitespacesAndNewlines)
        // A location that is only the call link already shows as the Join button.
        if showsLocation, !location.isEmpty, meeting.link.map({ !location.contains($0.url.absoluteString) }) ?? true {
            rows.append(("mappin.and.ellipse", location))
        }
        if showsOrganizer, !meeting.organizer.isEmpty {
            rows.append(("person.crop.circle", String(format: text.organizerFormat, meeting.organizer)))
        }
        if showsAttendees, meeting.attendeeCount > 0 {
            rows.append(("person.2", String(format: text.attendeesFormat, meeting.attendeeCount)))
        }
        return rows
    }

    /// Snooze, Dismiss and Open in Calendar on the left; Join alone on the
    /// right, the only one on glass tinted with the system accent color. The
    /// app icon keeps its own colors.
    private func actions(_ meeting: MeetingReminderEvent) -> some View {
        HStack(alignment: .center, spacing: 18) {
            Menu {
                ForEach(MeetingReminderSupport.snoozePresets, id: \.self) { minutes in
                    Button(String(format: text.snoozeMinutesFormat, minutes)) {
                        service.snooze(meeting, minutes: minutes)
                    }
                }
                if meeting.start > Date() {
                    Button(text.snoozeUntilStart) { service.snooze(meeting, minutes: nil) }
                }
            } label: {
                Text(text.snooze)
            }
            // The button style draws the label in the row's font.
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .opacity(0.85)
            Button(text.dismiss) { service.dismiss(meeting) }
                .buttonStyle(.plain)
                .opacity(0.85)
            Button { service.openInCalendar(meeting) } label: { Image(systemName: "calendar") }
                .buttonStyle(.plain)
                .opacity(0.85)
                .accessibilityLabel(text.openInCalendar)
            Spacer(minLength: 12)
            if let link = meeting.link {
                Button { service.join(meeting) } label: {
                    HStack(spacing: 10) {
                        ServiceIcon(link: link, size: 24)
                        Text(String(format: text.joinWithFormat, link.service))
                    }
                    .font(.title3.weight(.semibold))
                    .padding(.horizontal, 20).padding(.vertical, 10)
                    .background(AccentGlass())
                }
                .buttonStyle(.plain)
            }
        }
        .font(.title3)
    }

    /// Other meetings due now, as chips under the card.
    @ViewBuilder private func alsoNow(_ others: [MeetingReminderEvent]) -> some View {
        if !others.isEmpty {
            HStack(spacing: 10) {
                Text(text.alsoNow).font(.headline).opacity(0.7)
                ForEach(others) { other in
                    HStack(spacing: 8) {
                        Circle().fill(other.color.color).frame(width: 8, height: 8)
                        Text(other.title).lineLimit(1)
                        if let link = other.link {
                            Button { service.join(other) } label: {
                                HStack(spacing: 4) { ServiceIcon(link: link, size: 16); Text(text.join) }
                            }
                            .buttonStyle(.plain)
                        }
                        Button { service.dismiss(other) } label: { Image(systemName: "xmark") }
                            .buttonStyle(.plain)
                            .accessibilityLabel(text.dismiss)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Capsule().fill(foreground.opacity(0.1)))
                }
            }
            .font(.callout)
        }
    }

    // MARK: Text

    private func timeRange(_ meeting: MeetingReminderEvent) -> String {
        let formatter = DateIntervalFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        formatter.locale = l10n.language.formattingLocale()
        return formatter.string(from: meeting.start, to: meeting.end)
    }
}

/// Liquid Glass tinted with the accent color where macOS has it; a tinted
/// material elsewhere.
private struct AccentGlass: View {
    var body: some View {
#if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            Capsule().fill(Color.clear)
                .glassEffect(.regular.tint(Color.accentColor.opacity(0.2)).interactive(), in: Capsule())
        } else {
            fallback
        }
#else
        fallback
#endif
    }

    private var fallback: some View {
        Capsule().fill(.ultraThinMaterial)
            .overlay(Capsule().fill(Color.accentColor.opacity(0.15)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.25)))
    }
}

/// The call service's own Mac app icon, read from the installed app, so Join
/// looks like the app it opens. Without the app there is no icon.
private struct ServiceIcon: View {
    let link: MeetingLink
    let size: CGFloat

    private static var cache: [String: NSImage] = [:]

    var body: some View {
        if let image = Self.icon(for: link) {
            Image(nsImage: image).resizable().interpolation(.high).frame(width: size, height: size)
        }
    }

    private static func icon(for link: MeetingLink) -> NSImage? {
        let key = link.service
        if let cached = cache[key] { return cached }
        let workspace = NSWorkspace.shared
        guard let app = link.apps.lazy.compactMap({ workspace.urlForApplication(withBundleIdentifier: $0) }).first
        else { return nil }
        let image = workspace.icon(forFile: app.path)
        cache[key] = image
        return image
    }
}

private struct ReminderBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .fullScreenUI
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

extension ColorValue {
    var swiftUIColor: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha) }
}
