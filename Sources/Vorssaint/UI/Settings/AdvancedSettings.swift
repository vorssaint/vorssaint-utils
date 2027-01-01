// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Advanced page: a clean way to reset every permission the app holds, and a
/// full self-uninstall. Both actions are confirmation-gated and scoped entirely
/// to this app (see `SelfUninstall`).
struct AdvancedSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @State private var showClearConfirm = false
    @State private var showUninstallConfirm = false
    @State private var uninstallFailed = false
    @State private var uninstallFailedBody = ""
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

            Section(l10n.s.advancedResetSection) {
                Text(l10n.s.advancedResetDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(role: .destructive) {
                    showClearConfirm = true
                } label: {
                    Label(l10n.s.advancedClearButton, systemImage: "lock.slash")
                }
                .disabled(working)
                if cleared == true {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        Text(l10n.s.advancedCleared).font(.caption).foregroundStyle(.green)
                    }
                } else if cleared == false {
                    Text(l10n.s.advancedClearFailed)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            Section(l10n.s.advancedUninstallSection) {
                Text(l10n.s.advancedUninstallDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(role: .destructive) {
                    showUninstallConfirm = true
                } label: {
                    Label(l10n.s.advancedUninstallButton, systemImage: "trash")
                }
                .disabled(working)
            }

            if DeveloperSettingsSupport.isVisible(isDeveloperBuild: AppInfo.isDeveloperBuild) {
                DeveloperSettingsSection()
            }
        }
        .formStyle(.grouped)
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
        .alert(l10n.s.advancedUninstallConfirmTitle, isPresented: $showUninstallConfirm) {
            Button(l10n.s.uninstallerCancel, role: .cancel) {}
            Button(l10n.s.advancedUninstallButton, role: .destructive) {
                working = true
                SelfUninstall.uninstallCompletely { body in
                    working = false
                    uninstallFailedBody = body
                    // Stopping leaves the Mac exactly as it was, so the only
                    // thing left to do is say so: the button going quiet on
                    // its own reads as the app ignoring the request.
                    uninstallFailed = true
                }
            }
        } message: {
            Text(l10n.s.advancedUninstallConfirmBody)
        }
        .alert(l10n.s.advancedUninstallFailedTitle, isPresented: $uninstallFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(uninstallFailedBody)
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
}

/// Developer builds only: which build is running, and the beta badge switch.
/// Kept in its own view so the official app never observes the dev-only key.
private struct DeveloperSettingsSection: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.simulateBetaUI) private var simulateBetaUI = false

    var body: some View {
        let text = FeatureStrings.developerSettings(l10n.language)
        let bundle = Bundle.main.bundleIdentifier
        Section(text.title) {
            row(l10n.s.versionPrefix, AppInfo.version)
            row(text.commit, AppInfo.buildCommit)
            row(text.bundle, bundle)
            // Preferences live in UserDefaults.standard, whose domain is the bundle identifier.
            row(text.preferences, bundle)
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(
                    DeveloperSettingsSupport.buildReport(
                        version: AppInfo.version, commit: AppInfo.buildCommit,
                        bundle: bundle, preferences: bundle),
                    forType: .string)
            } label: {
                Label(l10n.s.menuCopy, systemImage: "doc.on.doc")
            }
            Toggle(text.betaToggle, isOn: $simulateBetaUI)
            Text(text.betaFootnote)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func row(_ label: String, _ detail: String?) -> some View {
        LabeledContent(label) {
            Text(DeveloperSettingsSupport.value(detail))
                .font(.callout.monospaced())
                .textSelection(.enabled)
        }
    }
}
