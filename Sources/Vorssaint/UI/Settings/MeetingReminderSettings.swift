// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import EventKit
import SwiftUI

struct MeetingReminderSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var permissions = Permissions.shared
    @AppStorage(DefaultsKey.meetingReminderEnabled) private var enabled = false
    @AppStorage(DefaultsKey.meetingReminderLeadMinutes) private var leadMinutes = MeetingReminderSupport.defaultLeadMinutes
    @AppStorage(DefaultsKey.meetingReminderJoinLinkOnly) private var joinLinkOnly = false
    @AppStorage(DefaultsKey.meetingReminderIncludePending) private var includePending = false
    @AppStorage(DefaultsKey.meetingReminderKeyboard) private var keyboard = false
    @AppStorage(DefaultsKey.meetingReminderSound) private var sound = true
    @AppStorage(DefaultsKey.meetingReminderReloadCalendar) private var reloadCalendar = false
    @State private var automation: Permissions.AutomationStatus?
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

    var body: some View {
        Form {
            Section(text.title) {
                Text(styled(text.caption)).font(.caption).foregroundStyle(.secondary)
                Toggle(text.enableToggle, isOn: $enabled)
                    .onChange(of: enabled) { _, on in
                        if on, permissions.calendarAccess == .notDetermined { permissions.requestCalendar() }
                        MeetingReminderService.shared.syncWithPreferences()
                    }
            }

            Section(text.permissionsTitle) {
                permissionRow(text.calendarPermission, explanation: text.permissionNeeded,
                              allowed: permissions.calendarAccess == .fullAccess,
                              canAsk: (permissions.calendarAccess == .notDetermined || permissions.calendarAccess == .writeOnly)
                                  && !permissions.requestingCalendar,
                              ask: { permissions.requestCalendar() },
                              openSettings: { permissions.openCalendarSettings() })
                if reloadCalendar {
                    permissionRow(text.automationPermission, explanation: text.automationExplanation,
                                  allowed: automation == .granted,
                                  known: automation != .notDeterminable && automation != nil,
                                  canAsk: enabled && automation != .denied,
                                  ask: askAutomation,
                                  openSettings: { permissions.openAutomationSettings() })
                }
            }

            Section(text.timingTitle) {
                Picker(text.leadLabel, selection: leadBinding) {
                    ForEach(MeetingReminderSupport.leadPresets, id: \.self) { minutes in
                        Text(String(format: text.leadMinutesFormat, minutes)).tag(minutes)
                    }
                }
                .pickerStyle(.segmented)
                Toggle(text.joinLinkOnlyToggle, isOn: resyncing($joinLinkOnly))
                Toggle(isOn: resyncing($includePending)) {
                    Text(text.includePendingToggle)
                    Text(text.includePendingCaption)
                }
                Toggle(isOn: $keyboard) {
                    Text(text.keyboardToggle)
                    Text(styled(text.keyboardCaption))
                }
                Toggle(text.soundToggle, isOn: $sound)
            }

            Section(text.syncTitle) {
                Toggle(isOn: $reloadCalendar) {
                    Text(text.reloadToggle)
                    Text(text.reloadCaption)
                }
                .onChange(of: reloadCalendar) { _, on in
                    MeetingReminderService.shared.syncWithPreferences()
                    if on, enabled { askAutomation() }
                }
                LabeledContent {
                    Button(text.openCalendar) {
                        if let url = NSWorkspace.shared.urlForApplication(
                            withBundleIdentifier: MeetingReminderCalendarReload.bundleID) {
                            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                        }
                    }
                } label: {
                    Text(text.syncIntervalLabel)
                    Text(styled([text.syncHint,
                                 "1. " + text.guideStepSettings,
                                 "2. " + text.guideStepAccount,
                                 "3. " + text.guideStepInterval].joined(separator: "\n")))
                }
            }

            Section(text.appearanceTitle) {
                HStack {
                    Text(text.presetLabel)
                    Spacer()
                    ForEach(MeetingReminderAppearance.Preset.allCases, id: \.self) { preset in
                        Button(presetName(preset)) { preset.appearance.write() }
                    }
                }
                Picker(text.backgroundLabel, selection: $backgroundRaw) {
                    Text(text.backgroundBlur).tag(MeetingReminderBackground.blur.rawValue)
                    Text(text.backgroundSolid).tag(MeetingReminderBackground.solid.rawValue)
                    Text(text.backgroundGradient).tag(MeetingReminderBackground.gradient.rawValue)
                    Text(text.backgroundCalendar).tag(MeetingReminderBackground.calendar.rawValue)
                }
                ColorPicker(text.colorLabel, selection: colorBinding($colorText), supportsOpacity: false)
                if MeetingReminderBackground.sanitized(backgroundRaw) == .gradient {
                    ColorPicker(text.secondColorLabel, selection: colorBinding($secondColorText), supportsOpacity: false)
                }
                HStack {
                    Text(text.opacityLabel)
                    Slider(value: $opacity, in: MeetingReminderAppearance.opacityRange)
                    Text("\(Int((opacity * 100).rounded()))%").monospacedDigit().frame(width: 44, alignment: .trailing)
                }
                Picker(text.fontLabel, selection: $fontRaw) {
                    Text(text.fontDefault).tag(MeetingReminderFont.standard.rawValue)
                    Text(text.fontRounded).tag(MeetingReminderFont.rounded.rawValue)
                    Text(text.fontSerif).tag(MeetingReminderFont.serif.rawValue)
                    Text(text.fontMonospaced).tag(MeetingReminderFont.monospaced.rawValue)
                }
            }

            Section(text.fieldsTitle) {
                Toggle(text.fieldLocation, isOn: $showsLocation)
                Toggle(text.fieldOrganizer, isOn: $showsOrganizer)
                Toggle(text.fieldAttendees, isOn: $showsAttendees)
                Toggle(text.fieldNotes, isOn: $showsNotes)
            }

            Section {
                Button(text.preview) { MeetingReminderService.shared.preview() }
                Text(styled(text.previewCaption)).font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: readAutomation)
        // Consent given in System Settings shows up on return.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            readAutomation()
        }
    }

    /// Captions mark control names and keys in **bold**; line breaks are kept.
    private func styled(_ string: String) -> AttributedString {
        (try? AttributedString(markdown: string,
                               options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(string)
    }

    /// `known` is false when macOS cannot answer yet, as for Automation while
    /// Calendar is not running.
    private func permissionRow(_ name: String, explanation: String, allowed: Bool, known: Bool = true,
                               canAsk: Bool, ask: @escaping () -> Void,
                               openSettings: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: allowed ? "checkmark.circle.fill" : known ? "exclamationmark.circle" : "questionmark.circle")
                    .foregroundStyle(allowed ? .green : known ? .orange : .secondary)
                Text(name)
                Spacer()
                Text(allowed ? text.permissionAllowed : known ? text.permissionMissing : text.permissionUnknown)
                    .foregroundStyle(.secondary)
                if !allowed {
                    if canAsk { Button(text.allow, action: ask) }
                    Button(text.openSettings, action: openSettings)
                }
            }
            Text(explanation).font(.caption).foregroundStyle(.secondary)
        }
    }

    /// The first reload asks for consent; the answer is read once it returns.
    private func askAutomation() {
        MeetingReminderCalendarReload.run(askAgain: true, completion: readAutomation)
    }

    /// Calendar must be running for macOS to answer; otherwise the row
    /// reads as not allowed until the next reload has run.
    private func readAutomation() {
        DispatchQueue.global(qos: .userInitiated).async {
            let status = Permissions.automationStatus(for: .calendar)
            DispatchQueue.main.async { automation = status }
        }
    }

    private var leadBinding: Binding<Int> {
        Binding {
            MeetingReminderSupport.leadPresets.contains(leadMinutes) ? leadMinutes : MeetingReminderSupport.defaultLeadMinutes
        } set: { minutes in
            leadMinutes = minutes
            MeetingReminderService.shared.syncWithPreferences()
        }
    }

    private func resyncing(_ binding: Binding<Bool>) -> Binding<Bool> {
        Binding {
            binding.wrappedValue
        } set: { value in
            binding.wrappedValue = value
            MeetingReminderService.shared.syncWithPreferences()
        }
    }

    private func colorBinding(_ storage: Binding<String>) -> Binding<Color> {
        Binding {
            (ColorValue(text: storage.wrappedValue) ?? ColorValue(red: 0, green: 0, blue: 0)).swiftUIColor
        } set: { color in
            guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
            storage.wrappedValue = ColorValue.string(red: rgb.redComponent, green: rgb.greenComponent,
                                                     blue: rgb.blueComponent, format: .hex)
        }
    }

    private func presetName(_ preset: MeetingReminderAppearance.Preset) -> String {
        switch preset {
        case .calm: return text.presetCalm
        case .bold: return text.presetBold
        case .minimal: return text.presetMinimal
        }
    }
}
