// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct VoiceTypingSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.voiceTypingEnabled) private var enabled = false
    @AppStorage(DefaultsKey.voiceTypingDoubleTapIntervalMs) private var interval = 400.0
    @AppStorage(DefaultsKey.voiceTypingPauseSeconds) private var pause = 0.6
    @AppStorage(DefaultsKey.voiceTypingCommandsEnabled) private var commandsEnabled = true
    @AppStorage(DefaultsKey.voiceTypingPasteText) private var pasteText = false
    @AppStorage(DefaultsKey.voiceTypingMicrophoneUID) private var microphoneUID = ""
    @State private var microphones: [MixerInputDevice] = []
    @AppStorage(DefaultsKey.voiceTypingReplacements) private var storedFixes = "[]"
    @AppStorage(DefaultsKey.voiceTypingToggleKey) private var toggleKey = VoiceToggleKey.command.rawValue
    @AppStorage(DefaultsKey.voiceTypingHoldKey) private var holdKey = VoiceHoldKey.off.rawValue
    @AppStorage(DefaultsKey.voiceTypingEscapeCancels) private var escCancels = true
    @AppStorage(DefaultsKey.voiceTypingPasteLastEnabled) private var pasteLastEnabled = false
    @AppStorage(DefaultsKey.voiceTypingCopyLastEnabled) private var copyLastEnabled = false
    @State private var newHeard = ""
    @State private var newType = ""
    @ObservedObject private var parakeet = ParakeetEngine.shared
    @ObservedObject private var historyStore = VoiceHistoryStore.shared

    private var strings: VoiceTypingFeatureStrings { FeatureStrings.voiceTyping(l10n.language) }

    private var fixes: [VoiceReplacement] { VoiceReplacement.decode(storedFixes) }
    private func setFixes(_ list: [VoiceReplacement]) { storedFixes = VoiceReplacement.encode(list) }

    @ViewBuilder private var modelStatus: some View {
        switch parakeet.state {
        case .unsupported:
            EmptyView()
        case .notDownloaded, .failed:
            if parakeet.state == .failed {
                Text(strings.downloadFailed).font(.caption).foregroundStyle(.red)
            }
            Button(String(format: strings.downloadFormat, "450 MB")) { parakeet.download() }
        case .downloading(let fraction):
            ProgressView(value: fraction) { Text(strings.downloading).font(.caption) }
        case .downloaded, .loading:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(strings.preparingModel).font(.caption).foregroundStyle(.secondary)
            }
            Button(strings.removeModel, role: .destructive) { parakeet.deleteModel() }
        case .ready:
            Label(strings.modelReady, systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green)
            Button(strings.removeModel, role: .destructive) { parakeet.deleteModel() }
        }
    }

    var body: some View {
        Form {
            Section(strings.title) {
                Toggle(strings.enable, isOn: $enabled)
                    .onChange(of: enabled) { _, _ in VoiceTypingService.shared.syncWithPreferences() }
                Text(strings.hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Text(strings.tapSpeed)
                    Slider(value: $interval, in: 200...800, step: 50)
                        .onChange(of: interval) { _, _ in VoiceTypingService.shared.syncWithPreferences() }
                    Text("\(Int(interval)) ms")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .disabled(!enabled)
                HStack {
                    Text(strings.pauseLength)
                    Slider(value: $pause, in: 0.3...1.5, step: 0.1)
                    Text(String(format: "%.1f s", locale: MetricFormat.locale, pause))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .disabled(!enabled)
            }
            Section {
                Picker(strings.microphone, selection: $microphoneUID) {
                    Text(strings.macInput).tag("")
                    ForEach(microphones) { Text($0.name).tag($0.uid) }
                }
                .onAppear { microphones = AudioInputDeviceManager.inputDevices(defaultUID: nil) }
                Toggle(strings.commands, isOn: $commandsEnabled)
                Text(strings.commandsCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker(strings.insertBy, selection: $pasteText) {
                    Text(strings.insertTyping).tag(false)
                    Text(strings.insertPasting).tag(true)
                }
                .pickerStyle(.segmented)
                Text(strings.pasteCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .disabled(!enabled)
            Section(strings.shortcuts) {
                Picker(strings.startStop, selection: $toggleKey) {
                    Text(String(format: strings.doubleTapFormat, "⌘")).tag(VoiceToggleKey.command.rawValue)
                    Text(String(format: strings.doubleTapFormat, "⌥")).tag(VoiceToggleKey.option.rawValue)
                    Text(String(format: strings.doubleTapFormat, "⌃")).tag(VoiceToggleKey.control.rawValue)
                    Text(strings.off).tag(VoiceToggleKey.off.rawValue)
                }
                Picker(strings.holdToTalk, selection: $holdKey) {
                    Text(strings.off).tag(VoiceHoldKey.off.rawValue)
                    Text("Fn").tag(VoiceHoldKey.fn.rawValue)
                    Text(String(format: strings.rightKeyFormat, "⌥")).tag(VoiceHoldKey.rightOption.rawValue)
                    Text(String(format: strings.rightKeyFormat, "⌘")).tag(VoiceHoldKey.rightCommand.rawValue)
                    Text(String(format: strings.rightKeyFormat, "⌃")).tag(VoiceHoldKey.rightControl.rawValue)
                }
                Text(strings.holdCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle(strings.escCancels, isOn: $escCancels)
                Toggle(strings.pasteLast, isOn: $pasteLastEnabled)
                    .onChange(of: pasteLastEnabled) { _, _ in VoiceTypingService.shared.syncWithPreferences() }
                ShortcutPreferenceRow(role: .voiceTypingPasteLast, isEnabled: pasteLastEnabled) {
                    VoiceTypingService.shared.syncWithPreferences()
                }
                Toggle(strings.copyLast, isOn: $copyLastEnabled)
                    .onChange(of: copyLastEnabled) { _, _ in VoiceTypingService.shared.syncWithPreferences() }
                ShortcutPreferenceRow(role: .voiceTypingCopyLast, isEnabled: copyLastEnabled) {
                    VoiceTypingService.shared.syncWithPreferences()
                }
            }
            .disabled(!enabled)
            Section(strings.dictionary) {
                Text(strings.dictionaryCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ForEach(fixes) { fix in
                    HStack {
                        Text(fix.heard).foregroundStyle(.secondary)
                        Image(systemName: "arrow.right").foregroundStyle(.tertiary)
                        Text(fix.type)
                        Spacer()
                        Button { setFixes(fixes.filter { $0.id != fix.id }) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                    }
                }
                HStack {
                    TextField(strings.whenItHears, text: $newHeard)
                    Image(systemName: "arrow.right").foregroundStyle(.tertiary)
                    TextField(strings.typeInstead, text: $newType)
                    Button(strings.addFix) {
                        setFixes(fixes + [VoiceReplacement(heard: newHeard, type: newType)])
                        newHeard = ""
                        newType = ""
                    }
                    .disabled(newHeard.trimmingCharacters(in: .whitespaces).isEmpty
                              || newType.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .disabled(!enabled)
            if parakeet.state != .unsupported {
                Section(strings.highAccuracy) {
                    Text(strings.highAccuracyCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    modelStatus
                }
                .disabled(!enabled)
            }
            Section(strings.history) {
                if historyStore.history.entries.isEmpty {
                    Text(strings.historyEmpty).font(.caption).foregroundStyle(.secondary)
                }
                ForEach(historyStore.history.entries) { entry in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.text).lineLimit(3).textSelection(.enabled)
                            Text(entry.date, style: .relative).font(.caption2).foregroundStyle(.tertiary)
                        }
                        Spacer()
                        Button(strings.copy) { historyStore.copy(entry.text) }
                            .buttonStyle(.borderless)
                    }
                }
                if !historyStore.history.entries.isEmpty {
                    Button(strings.clearHistory, role: .destructive) { historyStore.clear() }
                }
            }
        }
        .formStyle(.grouped)
    }
}
