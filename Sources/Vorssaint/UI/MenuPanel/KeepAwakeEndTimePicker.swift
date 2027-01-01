// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// The "Until…" chip beside the duration chips. It opens hour and minute
/// wheels (scroll, click a neighbour, or arrow keys) plus a field to type an
/// exact time, and starts the session from the popover. A switch at the top
/// turns the same wheels into a length ("For"), for a timer the presets do
/// not offer. While either session runs the chip shows its end time, and a
/// click stops it like any chip.
struct KeepAwakeEndTimePicker: View {
    enum Mode: Hashable { case duration, until }

    @ObservedObject private var l10n = L10n.shared
    @Binding var selection: Date
    /// The end of a running "until" or "for" session, shown on the highlighted chip.
    var activeEnd: Date?
    var onStop: () -> Void
    var onStartDuration: (Int) -> Void
    var onStart: () -> Void
    @State private var isPresented = false
    @State private var mode = Mode.until
    @State private var durationMinutes = 45

    /// A time with the widest hour, so the reserved width fits any end time.
    private static let widestTime = Calendar.current.date(bySettingHour: 22, minute: 22, second: 0, of: Date()) ?? Date()

    var body: some View {
        Button {
            if activeEnd != nil { onStop() } else { isPresented.toggle() }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "clock")
                // Both labels hold their width, so starting or stopping never
                // resizes the chip and moves the row between one and two lines.
                ZStack {
                    Text(l10n.s.keepAwakeUntilLabel + "…")
                        .opacity(activeEnd == nil ? 1 : 0)
                    Text(activeEnd ?? Self.widestTime, style: .time)
                        .opacity(activeEnd == nil ? 0 : 1)
                }
            }
        }
        .buttonStyle(KeepAwakeChipStyle(isSelected: activeEnd != nil))
        .accessibilityAddTraits(activeEnd != nil ? .isSelected : [])
        .fixedSize()
        .accessibilityLabel(l10n.s.keepAwakeUntilLabel)
        .accessibilityValue(activeEnd.map { $0.formatted(date: .omitted, time: .shortened) } ?? "")
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            editor
        }
    }

    private var editor: some View {
        VStack(spacing: 8) {
            HStack {
                Picker(l10n.s.keepAwakeUntilLabel, selection: $mode) {
                    Text(labels.duration).tag(Mode.duration)
                    Text(l10n.s.keepAwakeUntilLabel).tag(Mode.until)
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
                .labelsHidden()
                .fixedSize()
                Spacer(minLength: 6)
                if mode == .until {
                    DatePicker(l10n.s.keepAwakeUntilLabel, selection: $selection,
                               displayedComponents: .hourAndMinute)
                        .datePickerStyle(.field)
                        .controlSize(.small)
                        .labelsHidden()
                        .fixedSize()
                } else {
                    HStack(spacing: 3) {
                        TextField(labels.duration, value: typedDuration, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 44)
                            .labelsHidden()
                        Text(Self.minuteUnit(l10n.language))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .fixedSize()
                }
            }

            HStack(spacing: 4) {
                TimeDigitWheel(title: labels.hour, range: 24,
                               value: mode == .until ? part(.hour) : durationPart(hours: true))
                Text(":")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(.tertiary)
                TimeDigitWheel(title: labels.minute, range: 60,
                               value: mode == .until ? part(.minute) : durationPart(hours: false))
            }

            Divider()
            HStack {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    Text(endSummary(now: context.date))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(l10n.s.keepAwakeUntilStart) {
                    isPresented = false
                    if mode == .until {
                        onStart()
                    } else {
                        onStartDuration(KeepAwakeAutomationSupport.clampedCustomDuration(durationMinutes))
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .keyboardShortcut(.defaultAction)
                .disabled(mode == .duration && durationMinutes < 1)
            }
        }
        .padding(10)
        .frame(minWidth: 224)
    }

    /// Typing is clamped to what the wheels can show.
    private var typedDuration: Binding<Int> {
        Binding(
            get: { durationMinutes },
            set: { durationMinutes = KeepAwakeAutomationSupport.clampedCustomDuration($0) }
        )
    }

    /// The hour or minute wheel of the "For" length. Both wrap like the clock
    /// wheels, so 0:00 is reachable; Start stays off until it is a minute.
    private func durationPart(hours: Bool) -> Binding<Int> {
        Binding(
            get: { hours ? durationMinutes / 60 : durationMinutes % 60 },
            set: { value in
                durationMinutes = hours ? value * 60 + durationMinutes % 60
                    : durationMinutes / 60 * 60 + value
            }
        )
    }

    /// "min", localized by Foundation.
    private static func minuteUnit(_ language: AppLanguage) -> String {
        let formatter = MeasurementFormatter()
        formatter.locale = Locale(identifier: language.rawValue)
        formatter.unitStyle = .short
        return formatter.string(from: UnitDuration.minutes)
    }

    private func part(_ component: Calendar.Component) -> Binding<Int> {
        Binding(
            get: { Calendar.current.component(component, from: selection) },
            set: { value in
                // Edit on a neutral date: the session resolves the next
                // occurrence at activation, including a DST transition.
                var parts = Calendar.current.dateComponents([.hour, .minute], from: selection)
                parts.setValue(value, for: component)
                parts.year = 2001
                parts.month = 1
                parts.day = 15
                if let date = Calendar.current.date(from: parts) { selection = date }
            }
        )
    }

    private func endSummary(now: Date) -> String {
        let end = mode == .until
            ? KeepAwakeAutomationSupport.resolvedUntilDate(picked: selection, now: now)
            : now.addingTimeInterval(TimeInterval(max(1, durationMinutes)) * 60)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: l10n.language.rawValue)
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        formatter.doesRelativeDateFormatting = true
        // A length already says how long; the end time is what it adds.
        if mode == .duration {
            let time = end.formatted(Date.FormatStyle(date: .omitted, time: .shortened)
                .locale(formatter.locale))
            return "\(formatter.string(from: end)) · \(time)"
        }
        let left = DateComponentsFormatter()
        left.calendar = { var c = Calendar.current; c.locale = formatter.locale; return c }()
        left.unitsStyle = .abbreviated
        left.allowedUnits = [.hour, .minute]
        let remaining = left.string(from: max(60, end.timeIntervalSince(now))) ?? ""
        return "\(formatter.string(from: end)) · \(remaining)"
    }

    /// `duration` names the "For" side of the switch: a session that lasts a
    /// chosen length, beside "Until" a chosen time.
    private var labels: (hour: String, minute: String, duration: String) {
        switch l10n.language {
        case .enUS: return ("Hour (0–23)", "Minute", "For")
        case .nl: return ("Uur (0–23)", "Minuut", "Gedurende")
        case .ptBR: return ("Hora (0–23)", "Minuto", "Por")
        case .tr: return ("Saat (0–23)", "Dakika", "Süre boyunca")
        case .ru: return ("Час (0–23)", "Минута", "На время")
        case .es: return ("Hora (0–23)", "Minuto", "Durante")
        case .ca: return ("Hora (0–23)", "Minut", "Durant")
        case .sk: return ("Hodina (0–23)", "Minúta", "Na čas")
        case .cs: return ("Hodina (0–23)", "Minuta", "Na dobu")
        case .de: return ("Stunde (0–23)", "Minute", "Für")
        case .fr: return ("Heure (0–23)", "Minute", "Pendant")
        case .it: return ("Ora (0–23)", "Minuto", "Per")
        case .ja: return ("時 (0–23)", "分", "指定時間")
        case .ko: return ("시 (0–23)", "분", "지정 시간 동안")
        case .uk: return ("Година (0–23)", "Хвилина", "На час")
        case .zhHans: return ("小时 (0–23)", "分钟", "持续")
        case .zhTW, .zhHK: return ("小時 (0–23)", "分鐘", "持續")
        }
    }
}

/// One scrollable two-digit column: the current value with its neighbours
/// above and below. Scrolling, clicking a neighbour, or the arrow keys step
/// it, wrapping at the ends.
private struct TimeDigitWheel: View {
    let title: String
    let range: Int
    @Binding var value: Int
    @State private var hovering = false
    @State private var monitor: Any?
    @State private var accumulated: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            neighbour(-1)
            Text(String(format: "%02d", value))
                .font(.system(size: 26, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Color.accentColor)
                .frame(width: 52, height: 36)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.accentColor.opacity(hovering ? 0.2 : 0.13)))
            neighbour(1)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .focusable()
        .onKeyPress(.upArrow) { step(-1); return .handled }
        .onKeyPress(.downArrow) { step(1); return .handled }
        .onAppear(perform: installMonitor)
        .onDisappear {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityValue(String(format: "%02d", value))
        .accessibilityAdjustableAction { direction in
            step(direction == .increment ? 1 : -1)
        }
    }

    private func neighbour(_ offset: Int) -> some View {
        Text(String(format: "%02d", wrapped(value + offset)))
            .font(.system(size: 12))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .frame(width: 52, height: 20)
            .contentShape(Rectangle())
            .onTapGesture { step(offset) }
    }

    private func step(_ delta: Int) {
        value = wrapped(value + delta)
    }

    private func wrapped(_ n: Int) -> Int {
        (n % range + range) % range
    }

    private func installMonitor() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            guard hovering else { return event }
            // Momentum is ignored so a flick stops where the finger lifts.
            guard event.momentumPhase.isEmpty else { return nil }
            // Trackpads report fine deltas; a mouse wheel reports whole notches.
            let threshold: CGFloat = event.hasPreciseScrollingDeltas ? 8 : 1
            accumulated += event.scrollingDeltaY
            while abs(accumulated) >= threshold {
                // Content follows the finger, as in a scroll view: moving it up
                // brings the next (larger) value into the middle.
                step(accumulated < 0 ? 1 : -1)
                accumulated += accumulated < 0 ? threshold : -threshold
            }
            return nil
        }
    }
}
