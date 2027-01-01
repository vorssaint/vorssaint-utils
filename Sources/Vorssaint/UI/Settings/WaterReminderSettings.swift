// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct WaterReminderSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = WaterReminderService.shared
    @AppStorage(DefaultsKey.notchWaterEnabled) private var enabled = false
    @AppStorage(DefaultsKey.notchWaterMinutes) private var minutes = 30
    @AppStorage(DefaultsKey.notchWaterSkipFullscreen) private var skipFullscreen = true
    @AppStorage(DefaultsKey.notchWaterQuietHours) private var quietHours = false
    @AppStorage(DefaultsKey.notchWaterSkipMicrophone) private var skipMicrophone = false
    @AppStorage(DefaultsKey.notchWaterSound) private var sound = false
    @AppStorage(DefaultsKey.notchWaterTone) private var toneName = WaterReminderTone.sip.rawValue

    private func toneControls(_ text: WaterReminderStrings) -> some View {
        let choices = service.tones
        let selection = Binding(get: { WaterReminderTone.selected(toneName, among: choices) },
                                set: { toneName = $0.rawValue })
        return HStack(spacing: 8) {
            Picker(text.sound, selection: selection) {
                ForEach(choices, id: \.self) { tone in
                    Text(text.name(for: tone)).tag(tone)
                }
            }
            .labelsHidden()
            .frame(maxWidth: .infinity)
            Button {
                service.listen(to: selection.wrappedValue)
            } label: {
                Image(systemName: "play.fill").frame(width: 18, height: 16)
            }
            .help(text.listen)
            .accessibilityLabel(text.listen)
        }
    }

    @ViewBuilder private func snoozeButtons(_ text: WaterReminderStrings) -> some View {
        Button(text.snooze) { service.snooze(hours: 1) }
        Button(text.snoozeLong) { service.snooze(hours: 3) }
    }

    var body: some View {
        let text = WaterReminderStrings.localized(l10n.language)
        Group {
            SettingsRow(symbol: "drop.fill", title: text.title, caption: text.hint) {
                Toggle(text.title, isOn: $enabled).labelsHidden().toggleStyle(.switch)
            }
            if enabled {
                SettingsMenuRow(symbol: "repeat", title: text.interval, selection: Binding(
                    get: { WaterReminderSchedule.intervals.contains(minutes) ? minutes : 30 },
                    set: { minutes = $0 })) {
                    ForEach(WaterReminderSchedule.intervals, id: \.self) { value in
                        Text(AgentFormat.duration(TimeInterval(value * 60), locale: l10n.language.formattingLocale(),
                                                  style: .short)).tag(value)
                    }
                }
                SettingsRow(symbol: "arrow.up.left.and.arrow.down.right", title: text.fullscreen) {
                    Toggle(text.fullscreen, isOn: $skipFullscreen).labelsHidden().toggleStyle(.switch)
                }
                SettingsRow(symbol: "mic", title: text.microphone) {
                    Toggle(text.microphone, isOn: $skipMicrophone).labelsHidden().toggleStyle(.switch)
                }
                SettingsRow(symbol: "moon", title: text.quietHours) {
                    Toggle(text.quietHours, isOn: $quietHours).labelsHidden().toggleStyle(.switch)
                }
                SettingsRow(symbol: "speaker.wave.2", title: text.sound) {
                    Toggle(text.sound, isOn: $sound).labelsHidden().toggleStyle(.switch)
                }
                if sound, service.tones.count > 1 {
                    toneControls(text)
                }
                if let due = service.schedule.due {
                    HStack {
                        Button(FeatureStrings.notchEditor(l10n.language).preview, action: service.preview)
                        Spacer()
                        Image(systemName: service.schedule.snoozedUntil == nil ? "drop" : "moon.zzz")
                        Text(due, style: .time)
                    }
                    HStack {
                        if service.schedule.snoozedUntil != nil {
                            Button(FeatureStrings.notchActivities(l10n.language).resume, action: service.resume)
                        } else {
                            ViewThatFits(in: .horizontal) {
                                HStack { snoozeButtons(text) }
                                VStack(alignment: .leading) { snoozeButtons(text) }
                            }
                        }
                    }
                    .font(.callout)
                }
            }
        }
        .onChange(of: enabled) { _, _ in service.syncWithPreferences() }
        .onChange(of: minutes) { _, _ in service.syncWithPreferences() }
    }
}
