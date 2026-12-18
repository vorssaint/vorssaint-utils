// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct AdvancedSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @State private var showClearConfirm = false
    @State private var showFactoryResetConfirm = false
    @State private var showUninstallConfirm = false
    @State private var showFailure = false
    @State private var failureTitle = ""
    @State private var failureBody = ""
    @State private var working = false
    @State private var cleared: Bool?
    @State private var exported: Bool?
    @State private var importFailed = false
    @State private var pendingImport: [String: Any]?
    @State private var showImportConfirm = false
    @State private var showConfigFileConfirm = false

    private var backup: BackupFeatureStrings {
        FeatureStrings.backup(l10n.language)
    }

    private var reset: FactoryResetStrings {
        FeatureStrings.factoryReset(l10n.language)
    }

    var body: some View {
        Form {
            Section(backup.title) {
                Text(backup.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                FlowLayoutLite(spacing: 10) {
                    Button {
                        importFailed = false
                        exported = SettingsBackup.runExportPanel()
                    } label: {
                        Label(backup.exportButton, systemImage: "square.and.arrow.up")
                    }
                    Button {
                        exported = nil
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
                    Button {
                        exported = nil
                        importFailed = false
                        showConfigFileConfirm = true
                    } label: {
                        Label(backup.configFileButton, systemImage: "doc.badge.gearshape")
                    }
                }
                if exported == true {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        Text(backup.exported).font(.caption).foregroundStyle(.green)
                    }
                } else if exported == false {
                    Text(backup.exportFailed)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                if importFailed {
                    Text(backup.invalidFile)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            dangerZone
        }
        .formStyle(.grouped)
        .disabled(working)
        .alert(l10n.s.advancedClearConfirmTitle, isPresented: $showClearConfirm) {
            Button(l10n.s.uninstallerCancel, role: .cancel) {}
            Button(l10n.s.advancedClearButton, role: .destructive) {
                working = true
                cleared = nil
                SelfUninstall.clearPermissions { succeeded in
                    working = false
                    cleared = succeeded
                }
            }
        } message: {
            Text(l10n.s.advancedClearConfirmBody)
        }
        .alert(reset.confirmTitle, isPresented: $showFactoryResetConfirm) {
            Button(l10n.s.uninstallerCancel, role: .cancel) {}
            Button(reset.keepPermissions, role: .destructive) { factoryReset(keepPermissions: true) }
            Button(reset.completeReset, role: .destructive) { factoryReset(keepPermissions: false) }
        } message: {
            if FileManager.default.fileExists(atPath: SettingsBackup.configFileURL.path) {
                Text(reset.confirmBody + "\n\n" + reset.configFileNotice)
            } else {
                Text(reset.confirmBody)
            }
        }
        .alert(l10n.s.advancedUninstallConfirmTitle, isPresented: $showUninstallConfirm) {
            Button(l10n.s.uninstallerCancel, role: .cancel) {}
            Button(l10n.s.advancedUninstallButton, role: .destructive) {
                working = true
                SelfUninstall.uninstallCompletely { body in
                    presentFailure(title: l10n.s.advancedUninstallFailedTitle, body: body)
                }
            }
        } message: {
            Text(l10n.s.advancedUninstallConfirmBody)
        }
        .alert(failureTitle, isPresented: $showFailure) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failureBody)
        }
        .alert(backup.importConfirmTitle, isPresented: $showImportConfirm) {
            Button(l10n.s.uninstallerCancel, role: .cancel) { pendingImport = nil }
            Button(backup.importAction) {
                if let pendingImport {
                    SettingsBackup.applyAndRelaunch(settings: pendingImport)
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
        .alert(backup.configFileConfirmTitle, isPresented: $showConfigFileConfirm) {
            Button(l10n.s.uninstallerCancel, role: .cancel) {}
            Button(backup.configFileAction) {
                exported = SettingsBackup.writeConfigFile()
            }
        } message: {
            // The path names the folder XDG_CONFIG_HOME selected, so a user
            // can tell which file a dotfiles manager will see change.
            Text(String(format: backup.configFileConfirmFormat,
                        (SettingsBackup.configFileURL.path as NSString).abbreviatingWithTildeInPath))
        }
    }

    private var dangerZone: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                dangerAction(l10n.s.advancedClearButton, icon: "lock.slash",
                             description: l10n.s.advancedResetDescription) {
                    showClearConfirm = true
                }
                if let cleared {
                    if cleared {
                        Label(l10n.s.advancedCleared, systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                    } else {
                        Text(l10n.s.advancedClearFailed)
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
                Divider()
                dangerAction(reset.title, icon: "arrow.counterclockwise",
                             description: reset.description) {
                    showFactoryResetConfirm = true
                }
                Divider()
                dangerAction(l10n.s.advancedUninstallButton, icon: "trash",
                             description: l10n.s.advancedUninstallConfirmBody) {
                    showUninstallConfirm = true
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(.red.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
        } header: {
            Label(reset.dangerZone, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.red)
        }
    }

    private func dangerAction(_ title: String, icon: String, description: String,
                              action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Button(role: .destructive, action: action) {
                Label(title, systemImage: icon)
            }
            .buttonStyle(.bordered)
            Text(description)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func factoryReset(keepPermissions: Bool) {
        working = true
        SelfUninstall.factoryReset(keepPermissions: keepPermissions) { body in
            presentFailure(title: reset.failedTitle, body: body)
        }
    }

    private func presentFailure(title: String, body: String) {
        working = false
        failureTitle = title
        failureBody = body
        showFailure = true
    }
}
