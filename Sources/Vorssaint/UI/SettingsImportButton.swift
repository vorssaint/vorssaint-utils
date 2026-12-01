// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct SettingsImportButton: View {
    @Binding var importFailed: Bool
    var fromFeaturePicker = false
    var onStart: () -> Void = {}

    @ObservedObject private var l10n = L10n.shared
    @State private var pendingImport: [String: Any]?
    @State private var showImportConfirm = false

    var body: some View {
        let backup = FeatureStrings.backup(l10n.language)
        Button {
            onStart()
            importFailed = false
            guard let url = SettingsBackup.runImportPanel() else { return }
            if let settings = SettingsBackup.readSettings(at: url) {
                pendingImport = settings
                showImportConfirm = true
            } else {
                importFailed = true
            }
        } label: {
            Label(backup.importButton, systemImage: "square.and.arrow.down")
        }
        .alert(backup.importConfirmTitle, isPresented: $showImportConfirm) {
            Button(l10n.s.uninstallerCancel, role: .cancel) { pendingImport = nil }
            Button(backup.importAction) {
                if let pendingImport {
                    let settings = fromFeaturePicker
                        ? SettingsBackupSupport.settingsForFeaturePicker(pendingImport) : pendingImport
                    SettingsBackup.applyAndRelaunch(settings: settings)
                }
            }
        } message: {
            let body = SettingsBackupSupport.omitsDynamicIslandSettings(pendingImport ?? [:])
                ? backup.importMissingIslandBody : backup.importConfirmBody
            if FileManager.default.fileExists(atPath: SettingsBackup.configFileURL.path) {
                Text(body + "\n\n" + backup.importConfigFileNotice)
            } else {
                Text(body)
            }
        }
    }
}
