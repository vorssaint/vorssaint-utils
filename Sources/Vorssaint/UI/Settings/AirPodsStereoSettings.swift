// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import SwiftUI

struct AirPodsStereoSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = AirPodsStereoService.shared
    @AppStorage(DefaultsKey.airPodsStereoEnabled) private var enabled = false
    @AppStorage(DefaultsKey.airPodsInstantMic) private var instantMic = false
    @AppStorage(DefaultsKey.airPodsPauseOnSleep) private var pauseOnSleep = true
    @AppStorage(DefaultsKey.airPodsPauseOnLock) private var pauseOnLock = false
    @AppStorage(DefaultsKey.airPodsKeepPlaying) private var keepPlaying = true
    @AppStorage(DefaultsKey.airPodsIdleMinutes) private var idleMinutes = 10
    @AppStorage(DefaultsKey.airPodsOutputUID) private var outputUID = ""

    private var text: AirPodsStereoStrings { .localized(l10n.language) }
    private var preferences: [String] {
        [String(enabled), String(instantMic), String(pauseOnSleep), String(pauseOnLock),
         String(keepPlaying), String(idleMinutes), outputUID]
    }

    var body: some View {
        SettingsCard(title: text.title) {
            Toggle(text.title, isOn: $enabled)
                .disabled(!AirPodsStereoService.isSupported)
            Text(text.description)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !AirPodsStereoService.isSupported {
                Text(text.unsupported).foregroundStyle(.secondary)
            }
            if enabled {
                Divider()
                LabeledContent(text.device) {
                    Picker(text.device, selection: $outputUID) {
                        Text(text.automatic).tag("")
                        ForEach(service.headsets.filter(\.canUseStereoHFP)) { headset in
                            Text(headset.name).tag(headset.outputUID)
                        }
                        if !outputUID.isEmpty && !service.headsets.contains(where: { $0.outputUID == outputUID }) {
                            Text(l10n.s.audioPriorityUnavailable).tag(outputUID)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 300)
                }
                if let headset = service.selectedHeadset {
                    Text(verbatim: "\(headset.name) · \(headset.formattedSampleRate)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Text(status)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("airPodsStereoStatus")
                Divider()
                Toggle(text.instantMic, isOn: $instantMic)
                Text(text.instantCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if instantMic && service.micAuthStatus != .authorized {
                    Button(text.permission) {
                        if service.micAuthStatus == .denied || service.micAuthStatus == .restricted {
                            Permissions.shared.openMicrophoneSettings()
                        } else {
                            service.requestMicrophonePermission()
                        }
                    }
                }
                Picker(text.idle, selection: $idleMinutes) {
                    Text(text.never).tag(0)
                    ForEach([5, 10, 30], id: \.self) { minutes in
                        Text(Duration.seconds(minutes * 60), format: .units(allowed: [.minutes])).tag(minutes)
                    }
                }
                Toggle(text.keepPlaying, isOn: $keepPlaying)
                Toggle(text.sleep, isOn: $pauseOnSleep)
                Toggle(text.lock, isOn: $pauseOnLock)
                Text(text.limitations)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onChange(of: preferences) { service.syncWithPreferences() }
        .onChange(of: instantMic) {
            if enabled && instantMic && service.micAuthStatus == .notDetermined {
                service.requestMicrophonePermission()
            }
        }
        .onAppear { service.syncWithPreferences() }
    }

    private var status: String {
        switch service.state {
        case .off: return text.off
        case .noSupportedDevice: return text.noDevice
        case .enabling, .disabling: return text.switching
        case .activeHighStereo: return "Stereo HFP"
        case .activeLowOrDegraded, .failed: return text.degraded
        case .pendingMicReset: return text.waitingMic
        case .awaitingProfile: return text.awaitingProfile
        case .pendingAudioPause: return text.waitingAudio
        case .pausedForIdleOrLock: return text.paused
        }
    }
}
