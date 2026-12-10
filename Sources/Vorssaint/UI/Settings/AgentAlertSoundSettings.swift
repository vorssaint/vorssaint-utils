// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct AgentAlertSoundSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @State private var showsSoundOptions = false
    private var text: AgentAlertSoundStrings { FeatureStrings.agentAlertSounds(l10n.language) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            DisclosureHeaderRow(isExpanded: $showsSoundOptions) {
                Label(text.title, systemImage: "speaker.wave.2").font(.subheadline.weight(.medium))
                Spacer()
            }
            if showsSoundOptions {
                Text(text.help).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(AgentAlertEvent.allCases) { event in AgentAlertSoundEventSettings(event: event) }
                    .onDisappear { AgentAlertSoundService.shared.stopPreview() }
            }
        }
    }
}

private struct AgentAlertSoundEventSettings: View {
    let event: AgentAlertEvent
    @ObservedObject private var l10n = L10n.shared
    @AppStorage private var enabled: Bool
    @AppStorage private var preset: String
    @AppStorage private var volume: Double
    @AppStorage private var customPath: String
    @State private var importFailed = false
    @State private var previewFailed = false

    init(event: AgentAlertEvent) {
        self.event = event
        _enabled = AppStorage(wrappedValue: false, event.enabledKey)
        _preset = AppStorage(wrappedValue: event.defaultPreset, event.presetKey)
        _volume = AppStorage(wrappedValue: 0.5, event.volumeKey)
        _customPath = AppStorage(wrappedValue: "", event.customPathKey)
    }

    private var text: AgentAlertSoundStrings { FeatureStrings.agentAlertSounds(l10n.language) }
    private var title: String { event == .inputRequired ? text.inputRequired : text.completed }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if event == .inputRequired {
                soundToggle(text.inputRequired, symbol: "questionmark.circle")
            } else {
                soundToggle(text.completed, symbol: "checkmark.circle")
            }
            VStack(alignment: .leading, spacing: 8) {
                SettingsActionRow {
                    Picker(text.sound, selection: $preset) {
                        ForEach(AlertSoundStrings.sortedNames(AgentAlertSoundSupport.presets, language: l10n.language), id: \.self) { name in
                            Text(AlertSoundStrings.displayName(for: name, language: l10n.language)).tag(name)
                        }
                        if !customPath.isEmpty || preset == AgentAlertSoundSupport.customPreset {
                            Text(text.custom).tag(AgentAlertSoundSupport.customPreset)
                        }
                    }
                    Button(text.preview, systemImage: "play.fill") {
                        previewFailed = !AgentAlertSoundService.shared.play(event, preview: true)
                    }
                    .disabled(volume <= 0)
                }
                HStack {
                    Text(text.volume).font(.caption).foregroundStyle(.secondary)
                    Slider(value: $volume, in: 0...1).labelsHidden()
                        .accessibilityLabel(title + " · " + text.volume)
                    Text(AgentFormat.percent(volume)).font(.caption.monospacedDigit())
                        .frame(width: 38, alignment: .trailing)
                }
                SettingsActionRow {
                    Button(text.choose) { chooseAudio() }
                    if !customPath.isEmpty {
                        Text(AgentAlertSoundService.shared.importedName(event) ?? text.custom)
                            .font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                        Button(text.remove, systemImage: "trash") {
                            AgentAlertSoundService.shared.removeImport(event)
                            importFailed = false; previewFailed = false
                        }
                    }
                }
                if preset == AgentAlertSoundSupport.customPreset,
                   AgentAlertSoundService.shared.importedName(event) == nil {
                    Text(text.missing).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if importFailed || previewFailed {
                    Text(importFailed ? text.invalid : text.previewFailed)
                        .font(.caption).foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.leading, settingsRowTextInset)
        }
        .onChange(of: preset) { _, _ in AgentAlertSoundService.shared.stop(); previewFailed = false }
    }

    private func soundToggle(_ title: String, symbol: String) -> some View {
        SettingsRow(symbol: symbol, title: title) {
            Toggle(title, isOn: $enabled).labelsHidden().toggleStyle(.switch)
        }
    }

    private func chooseAudio() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = ["wav", "mp3", "aiff", "m4a"].compactMap { UTType(filenameExtension: $0) }
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try AgentAlertSoundService.shared.importFile(url, event: event)
            importFailed = false; previewFailed = false
        } catch { importFailed = true }
    }
}
