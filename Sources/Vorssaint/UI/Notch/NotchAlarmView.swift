// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct NotchAlarmView: View {
    let size: CGSize
    @Binding var adding: Bool
    @Binding var editingAlarmID: UUID?
    @ObservedObject private var alarmService = NotchAlarmService.shared
    @ObservedObject private var l10n = L10n.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var pickerDate = Date().addingTimeInterval(60)
    @State private var labelText = ""
    @State private var selectedSound = NotchAlarmSound.loadDefault()
    @State private var selectedRingDuration: TimeInterval = NotchAlarmSupport.defaultRingDuration
    @State private var selectedSnoozeEnabled = true
    @State private var selectedEnabled = true
    @AppStorage(DefaultsKey.notchAlarmVolume) private var alarmVolume = 0.85

    private var text: NotchActivityStrings { FeatureStrings.notchActivities(l10n.language) }
    private var locale: Locale { Locale(identifier: l10n.language.rawValue) }
    private var isEditingOrAdding: Bool { adding || editingAlarmID != nil }

    var body: some View {
        VStack(spacing: 10) {
            if alarmService.state.isActive {
                activeBanner
            }
            if isEditingOrAdding {
                editorCard
            } else {
                alarmList
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .tint(.orange)
        .onChange(of: adding) { _, isAdding in
            if isAdding, editingAlarmID == nil {
                resetNewAlarmDraft()
            } else if !isEditingOrAdding {
                alarmService.stopPreview()
            }
        }
        .onChange(of: editingAlarmID) { _, id in
            if id == nil, !adding {
                alarmService.stopPreview()
            }
        }
    }

    private func resetNewAlarmDraft() {
        pickerDate = Date().addingTimeInterval(60)
        labelText = ""
        selectedSound = NotchAlarmSound.loadDefault()
        selectedRingDuration = NotchAlarmSupport.defaultRingDuration
        selectedSnoozeEnabled = true
        selectedEnabled = true
    }

    private func beginEditing(_ item: NotchAlarmItem) {
        editingAlarmID = item.id
        adding = false
        pickerDate = Calendar.current.date(bySettingHour: item.hour, minute: item.minute, second: 0, of: Date()) ?? Date()
        labelText = item.label
        selectedSound = item.sound
        selectedRingDuration = NotchAlarmSupport.sanitizedRingDuration(item.ringDuration)
        selectedSnoozeEnabled = item.snoozeEnabled
        selectedEnabled = item.enabled
    }

    @ViewBuilder private var activeBanner: some View {
        switch alarmService.state {
        case .idle:
            EmptyView()
        case let .ringing(_, label, timeText, _, ringEndsAt, _, _, snoozeEnabled):
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = max(0, Int(ceil(ringEndsAt.timeIntervalSince(context.date))))
                HStack(spacing: 10) {
                    Image(systemName: "alarm.waves.left.and.right.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.orange)
                        .symbolEffect(.pulse, isActive: !reduceMotion)
                        .frame(width: 32, height: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(label.isEmpty ? text.alarm : label)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text("\(timeText) · \(remaining)s")
                            .font(.system(size: 11, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(.orange)
                    }
                    Spacer(minLength: 6)
                    if snoozeEnabled {
                        NotchPillButton(title: text.snooze) { alarmService.snooze() }
                    }
                    NotchPillButton(title: text.dismiss, prominent: true) { alarmService.dismiss() }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.orange.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.orange.opacity(0.45), lineWidth: 1)
                )
            }
        case let .snoozed(_, label, _, snoozeCount, resumeAt, _, _, _):
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = max(0, resumeAt.timeIntervalSince(context.date))
                let countdown = NotchTimerSupport.clockText(remaining)
                HStack(spacing: 10) {
                    Image(systemName: "alarm")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.orange)
                        .frame(width: 28, height: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(text.snoozed) (\(snoozeCount)/\(NotchAlarmSupport.maxAutoSnoozes))")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(label.isEmpty ? countdown : "\(label) · \(countdown)")
                            .font(.system(size: 11, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(.orange)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    NotchPillButton(title: text.dismiss, prominent: true) { alarmService.dismiss() }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    @ViewBuilder private var alarmList: some View {
        if alarmService.alarms.isEmpty {
            VStack(spacing: 10) {
                Spacer(minLength: 8)
                Image(systemName: "alarm")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(.orange.opacity(0.75))
                Text(text.noAlarms)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                NotchPillButton(title: text.addAlarm, prominent: true) {
                    editingAlarmID = nil
                    resetNewAlarmDraft()
                    adding = true
                }
                Spacer(minLength: 8)
            }
            .frame(maxWidth: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(alarmService.alarms) { item in
                        alarmRow(item)
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func alarmRow(_ item: NotchAlarmItem) -> some View {
        let now = Date()
        let dayHint: String? = item.nextFireDate.map {
            Calendar.current.isDate($0, inSameDayAs: now) ? text.today : text.tomorrow
        }
        return HStack(spacing: 10) {
            Button {
                beginEditing(item)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(item.formattedTime(locale: locale))
                            .font(.system(size: 20, weight: .light))
                            .monospacedDigit()
                            .foregroundStyle(item.enabled ? .orange : .white.opacity(0.45))
                        if let dayHint, item.enabled {
                            Text(dayHint)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                    HStack(spacing: 6) {
                        if !item.label.isEmpty {
                            Text(item.label)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.white.opacity(0.8))
                                .lineLimit(1)
                        }
                        Text(item.sound.displayName(language: l10n.language))
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Text("\(Int(item.ringDuration))s")
                            .font(.system(size: 10))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        if item.snoozeEnabled {
                            Image(systemName: "zzz")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Toggle("", isOn: Binding(
                get: { item.enabled },
                set: { alarmService.setEnabled(item.id, enabled: $0) }
            ))
            .toggleStyle(.switch)
            .controlSize(.small)
            .labelsHidden()

            Button {
                alarmService.deleteAlarm(item.id)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(NotchButtonStyle(cornerRadius: 6, lifts: false))
            .accessibilityLabel(l10n.s.actionRemove)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var editorCard: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 10) {
                    DatePicker("", selection: $pickerDate, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                        .datePickerStyle(.stepperField)
                    TextField(text.alarmLabel, text: $labelText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                    Toggle(text.alarmActive, isOn: $selectedEnabled)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .labelsHidden()
                        .help(text.alarmActive)
                        .accessibilityLabel(text.alarmActive)
                }

                HStack(spacing: 8) {
                    Text(text.ringDuration)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    ringDurationMenu
                    Spacer(minLength: 4)
                    Toggle(text.snoozeEnabled, isOn: $selectedSnoozeEnabled)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 8) {
                    Text(text.alarmSound)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    soundMenu
                    Button {
                        alarmService.previewSound(selectedSound)
                    } label: {
                        let isPlaying = alarmService.previewingSoundID == selectedSound.preferenceValue
                        Image(systemName: isPlaying ? "stop.fill" : "play.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.orange)
                            .frame(width: 24, height: 24)
                            .background(Color.orange.opacity(0.18), in: Circle())
                    }
                    .buttonStyle(NotchButtonStyle(cornerRadius: 12))
                    .help(text.previewSound)
                    .accessibilityLabel(text.previewSound)
                }

                HStack(spacing: 8) {
                    Image(systemName: "speaker.wave.2")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Slider(value: $alarmVolume, in: 0.1...1.0)
                        .controlSize(.small)
                    Spacer(minLength: 4)
                    NotchPillButton(title: text.saveAlarm, prominent: true) {
                        saveEditor()
                    }
                }
            }
            .padding(10)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .scrollIndicators(.hidden)
    }

    private func saveEditor() {
        alarmService.stopPreview()
        let comps = Calendar.current.dateComponents([.hour, .minute], from: pickerDate)
        let hour = comps.hour ?? 7
        let minute = comps.minute ?? 0
        if let editingID = editingAlarmID {
            let updated = NotchAlarmItem(id: editingID,
                                         hour: hour,
                                         minute: minute,
                                         label: labelText,
                                         enabled: selectedEnabled,
                                         sound: selectedSound,
                                         ringDuration: selectedRingDuration,
                                         snoozeEnabled: selectedSnoozeEnabled)
            alarmService.updateAlarm(updated)
        } else {
            alarmService.addAlarm(hour: hour,
                                  minute: minute,
                                  label: labelText,
                                  sound: selectedSound,
                                  ringDuration: selectedRingDuration,
                                  snoozeEnabled: selectedSnoozeEnabled,
                                  enabled: selectedEnabled)
        }
        adding = false
        editingAlarmID = nil
    }

    private var ringDurationMenu: some View {
        let current = Int(NotchAlarmSupport.sanitizedRingDuration(selectedRingDuration))
        let choices = Array(Set(NotchAlarmSupport.ringDurationPresets + [current])).sorted()
        return NotchMenuButton(title: text.ringDuration, items: choices.map { seconds in
            NotchMenuItem(title: "\(seconds)s", checked: current == seconds) {
                selectedRingDuration = TimeInterval(seconds)
            }
        }) {
            HStack(spacing: 4) {
                Text("\(current)s")
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    private var soundMenu: some View {
        let systemSounds = AlertSoundStrings.sortedNames(TextSnippetSupport.alertSoundNames, language: l10n.language)
        var items = systemSounds.map { name in
            let choice = NotchAlarmSound.system(name: name)
            return NotchMenuItem(title: AlertSoundStrings.displayName(for: name, language: l10n.language),
                                 checked: selectedSound == choice) {
                selectedSound = choice
            }
        }
        items.append(NotchMenuItem(title: text.chooseSoundFile, checked: selectedSound.customFileName != nil) {
            pickCustomAudioFile()
        })
        return NotchMenuButton(title: text.alarmSound, items: items) {
            HStack(spacing: 4) {
                Text(selectedSound.displayName(language: l10n.language))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    private func pickCustomAudioFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = NotchAlarmSound.supportedAudioExtensions.compactMap {
            UTType(filenameExtension: $0)
        }
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url,
           let imported = NotchAlarmAlert.importCustomAudioFile(from: url) {
            selectedSound = imported
        }
    }
}
