// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Speech
import SwiftUI

/// The teleprompter's script and reading options, inside Quick Tools.
struct TeleprompterSettingsSection: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = TeleprompterService.shared
    @ObservedObject private var permissions = Permissions.shared
    @AppStorage(DefaultsKey.teleprompterScript) private var script = ""
    @AppStorage(DefaultsKey.teleprompterMode) private var mode = TeleprompterMode.classic.rawValue
    @AppStorage(DefaultsKey.teleprompterPlacement) private var placement = TeleprompterPlacement.notch.rawValue
    @AppStorage(DefaultsKey.teleprompterWidth) private var width = TeleprompterSupport.defaultWidth
    @AppStorage(DefaultsKey.teleprompterHeight) private var height = TeleprompterSupport.defaultHeight
    @AppStorage(DefaultsKey.teleprompterTextSize) private var textSize = TeleprompterSupport.defaultTextSize
    @AppStorage(DefaultsKey.teleprompterOpacity) private var opacity = TeleprompterSupport.defaultOpacity
    @AppStorage(DefaultsKey.teleprompterSpeed) private var speed = TeleprompterSupport.defaultSpeed
    @AppStorage(DefaultsKey.teleprompterMirror) private var mirror = false
    @AppStorage(DefaultsKey.teleprompterCountdown) private var countdown = TeleprompterSupport.defaultCountdown
    @AppStorage(DefaultsKey.teleprompterHideFromCapture) private var hideFromCapture = false
    @AppStorage(DefaultsKey.teleprompterSpeechLocale) private var speechLocale = ""
    @AppStorage(DefaultsKey.teleprompterShortcutEnabled) private var shortcutEnabled = false
    @State private var speechLocales: [Locale] = []

    private var strings: TeleprompterStrings { FeatureStrings.teleprompter(l10n.language) }
    private var selectedMode: TeleprompterMode { TeleprompterMode.sanitized(mode) }

    var body: some View {
        Section {
            Button {
                TeleprompterService.shared.show()
            } label: {
                Label(strings.openButton, systemImage: AppFeature.teleprompter.symbolName)
            }
            Text(strings.caption)
                .font(.caption)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 6) {
                Text(strings.scriptLabel)
                PlainTextEditor(text: $script)
                    .frame(minHeight: 120)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12))
                    )
                Text(strings.pageBreakHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Picker(strings.modeLabel, selection: $mode) {
                Text(strings.modeClassic).tag(TeleprompterMode.classic.rawValue)
                Text(strings.modeVoice).tag(TeleprompterMode.voice.rawValue)
                Text(strings.modeTracking).tag(TeleprompterMode.tracking.rawValue)
            }
            if selectedMode == .tracking {
                Picker(strings.speechLanguageLabel, selection: $speechLocale) {
                    Text(strings.systemLanguage).tag("")
                    ForEach(speechLocales, id: \.identifier) { locale in
                        Text(locale.localizedString(forIdentifier: locale.identifier) ?? locale.identifier)
                            .tag(locale.identifier)
                    }
                }
                Text(strings.trackingCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if selectedMode.needsMicrophone, permissions.microphone == .denied {
                deniedRow(FeatureStrings.recorder(l10n.language).microphonePermissionName) {
                    Permissions.shared.openMicrophoneSettings()
                }
            }
            if selectedMode.needsSpeechRecognition, permissions.speechRecognition == .denied {
                deniedRow(strings.speechPermissionName) { Permissions.shared.openSpeechRecognitionSettings() }
            }
            if selectedMode != .tracking {
                slider(strings.speedLabel, value: $speed, in: TeleprompterSupport.speedRange, step: 0.5,
                       reading: String(format: "%.1f", locale: MetricFormat.locale, speed))
            }
            Picker(strings.placementLabel, selection: $placement) {
                Text(strings.placementNotch).tag(TeleprompterPlacement.notch.rawValue)
                Text(strings.placementFloating).tag(TeleprompterPlacement.floating.rawValue)
            }
            slider(strings.widthLabel, value: $width, in: TeleprompterSupport.widthRange, step: 10,
                   reading: "\(Int(width))")
            slider(strings.heightLabel, value: $height, in: TeleprompterSupport.heightRange, step: 10,
                   reading: "\(Int(height))")
            slider(strings.textSizeLabel, value: $textSize, in: TeleprompterSupport.textSizeRange, step: 1,
                   reading: "\(Int(textSize))")
            slider(strings.opacityLabel, value: $opacity, in: TeleprompterSupport.opacityRange, step: 0.05,
                   reading: "\(Int((opacity * 100).rounded())) %")
            Picker(strings.countdownLabel, selection: $countdown) {
                ForEach(TeleprompterSupport.countdownChoices, id: \.self) { seconds in
                    Text(seconds == 0 ? strings.countdownOff : String(format: strings.secondsFormat, seconds))
                        .tag(seconds)
                }
            }
            Toggle(strings.mirrorLabel, isOn: $mirror)
            Toggle(strings.hideFromCaptureLabel, isOn: $hideFromCapture)
            Text(strings.hideFromCaptureCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
            Toggle(l10n.s.quickToolShortcutToggle, isOn: $shortcutEnabled)
                .onChange(of: shortcutEnabled) { _, _ in TeleprompterService.shared.syncWithPreferences() }
            ShortcutPreferenceRow(role: .teleprompter, isEnabled: shortcutEnabled) {
                TeleprompterService.shared.syncWithPreferences()
            }
            if shortcutEnabled, service.shortcutRegistrationFailed {
                Text(l10n.s.shortcutUnavailable)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        } header: {
            Text(strings.pageTitle)
        }
        .settingsFormSectionAnchor(.teleprompter)
        .onAppear { Permissions.shared.refresh() }
        .task(id: selectedMode) {
            // Only languages this Mac can recognize without sending audio
            // away, looked up once the mode that needs them is chosen.
            guard selectedMode == .tracking, speechLocales.isEmpty else { return }
            speechLocales = SFSpeechRecognizer.supportedLocales()
                .filter { SFSpeechRecognizer(locale: $0)?.supportsOnDeviceRecognition == true }
                .sorted { $0.identifier < $1.identifier }
        }
    }

    private func slider(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>, step: Double,
                        reading: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Text(reading).foregroundStyle(.secondary).monospacedDigit()
            }
            Slider(value: Binding(get: { TeleprompterSupport.clamped(value.wrappedValue, to: range,
                                                                     fallback: range.lowerBound) },
                                  set: { value.wrappedValue = $0 }),
                   in: range, step: step)
                .accessibilityLabel(title)
        }
    }

    private func deniedRow(_ name: String, open: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                Text(name)
                Spacer()
                Text(l10n.s.permissionMissing).font(.caption).foregroundStyle(.orange)
            }
            Button(l10n.s.permissionOpenSettings, action: open).controlSize(.small)
        }
    }
}
