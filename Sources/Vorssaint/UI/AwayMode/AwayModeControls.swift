// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import SwiftUI

/// The pieces of the Away mode controls the Energy settings and the menu panel
/// share, so both ask for Touch ID and explain the same limits.
extension AwayModeService {
    /// Turning the switch off while armed waits for Touch ID, so the switch
    /// keeps showing on until then.
    var enabledBinding: Binding<Bool> {
        Binding(get: { self.enabled }, set: { self.setEnabled($0) })
    }

    /// Why the switch is unavailable or what would stop it from capturing.
    func note(strings: AwayModeStrings, permissions: Permissions) -> String? {
        if !touchIDAvailable, !enabled { return strings.noTouchIDNote }
        guard enabled else { return nil }
        if permissions.camera == .denied { return strings.cameraOffNote }
        if !permissions.screenRecording { return strings.screenRecordingOffNote }
        return nil
    }
}

struct AwayModeGracePicker: View {
    @Binding var seconds: Int
    let strings: AwayModeStrings

    var body: some View {
        Picker(strings.graceTitle, selection: $seconds) {
            ForEach(Defaults.allowedAwayModeGraceSeconds, id: \.self) { value in
                Text(String(format: strings.secondsFormat, value)).tag(value)
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .controlSize(.small)
        .fixedSize()
    }
}

struct AwayModeRetentionPicker: View {
    @Binding var days: Int
    let strings: AwayModeStrings
    let language: AppLanguage

    var body: some View {
        Picker(strings.retentionTitle, selection: $days) {
            ForEach(Defaults.allowedAwayModeRetentionDays, id: \.self) { value in
                Text(strings.retentionLabel(days: value, agreement: language.countAgreement)).tag(value)
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .controlSize(.small)
        .fixedSize()
    }
}
