// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct AutoQuitSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var service = AutoQuitService.shared
    @ObservedObject private var maximizer = WindowMaximizer.shared
    @AppStorage(DefaultsKey.autoQuitHideInstead) private var hideInstead = false
    @AppStorage(DefaultsKey.autoQuitEnabled) private var enabled = false
    @State private var showingAppPicker = false
    @State private var showingDockAppPicker = false

    private var dockAppsText: AutoQuitDockAppsStrings {
        FeatureStrings.autoQuitDockApps(l10n.language)
    }

    private var text: HideOnCloseStrings { HideOnCloseStrings.localized(l10n.language) }

    var body: some View {
        Form {
            Section {
                Toggle(text.featureTitle, isOn: $enabled)
                    .onChange(of: enabled) { _, _ in
                        AutoQuitService.shared.syncWithPreferences()
                    }
                Picker(text.modeLabel, selection: $hideInstead) {
                    Text(l10n.s.autoQuitName).tag(false)
                    Text(text.title).tag(true)
                }
                .pickerStyle(.segmented)
                .disabled(!enabled)
                .onChange(of: hideInstead) { _, _ in
                    AutoQuitService.shared.syncWithPreferences()
                }
                Text(hideInstead ? text.caption : l10n.s.autoQuitEnableCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if enabled, hideInstead ? (permissions.accessibility && maximizer.isRunning) : service.isRunning {
                    Label(l10n.s.autoQuitActiveNow, systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
            }

            if hideInstead {
                Section(l10n.s.autoQuitHowTitle) {
                    bullet("rectangle.badge.xmark", text.closeStep)
                    bullet("eye.slash", text.hideStep)
                    Text(text.keyboardNote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Section(l10n.s.autoQuitHowTitle) {
                    bullet("rectangle.badge.xmark", l10n.s.autoQuitStep1)
                    bullet("bolt.fill", l10n.s.autoQuitStep2)
                    Text(l10n.s.autoQuitPredictableNote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Label(l10n.s.autoQuitOngoingWorkNote, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Section(l10n.s.autoQuitExceptionsTitle) {
                if sortedExceptions.isEmpty {
                    Text(l10n.s.autoQuitExceptionsEmpty)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(sortedExceptions, id: \.self) { bundleID in
                        HStack(spacing: 9) {
                            Image(nsImage: InstalledApps.icon(for: bundleID))
                                .resizable().frame(width: 20, height: 20)
                            Text(InstalledApps.name(for: bundleID))
                            Spacer()
                            if service.isMandatoryException(bundleID) {
                                Image(systemName: "lock.fill")
                                    .foregroundStyle(.tertiary)
                            } else {
                                Button {
                                    service.removeException(bundleID)
                                } label: {
                                    Image(systemName: "minus.circle.fill")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .disabled(!enabled)
                }

                Button {
                    showingAppPicker = true
                } label: {
                    Label(l10n.s.autoQuitAddApp, systemImage: "plus")
                }
                .disabled(!enabled)

                Text(hideInstead ? text.exceptionCaption : l10n.s.autoQuitExceptionsCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !hideInstead {
                Section(dockAppsText.listTitle) {
                    ForEach(sortedDockApps, id: \.self) { bundleID in
                        HStack(spacing: 9) {
                            Image(nsImage: InstalledApps.icon(for: bundleID))
                                .resizable().frame(width: 20, height: 20)
                            Text(InstalledApps.name(for: bundleID))
                            Spacer()
                            Button {
                                service.removeDockApp(bundleID)
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(dockAppsText.removeButton)
                        }
                    }
                    .disabled(!enabled)

                    Button {
                        showingDockAppPicker = true
                    } label: {
                        Label(dockAppsText.addButton, systemImage: "plus")
                    }
                    .disabled(!enabled)

                    Text(dockAppsText.caption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if enabled, !permissions.accessibility {
                Section(l10n.s.permissionRequired) {
                    PermissionRow(kind: .accessibility)
                }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showingAppPicker) {
            appPickerSheet
        }
        .sheet(isPresented: $showingDockAppPicker) {
            dockAppPickerSheet
        }
    }

    private var sortedExceptions: [String] {
        AutoQuitSupport.visibleExceptions(service.exceptions) {
            InstalledApps.url(for: $0) != nil
        }
        .sorted {
            InstalledApps.name(for: $0).localizedCaseInsensitiveCompare(InstalledApps.name(for: $1))
                == .orderedAscending
        }
    }

    private var appPickerSheet: some View {
        let excluded = Set(service.exceptions)
        return AppPickerView {
            showingAppPicker = false
        } onSelect: { url in
            showingAppPicker = false
            guard let bundleID = Bundle(url: url)?.bundleIdentifier else { return }
            service.addException(bundleID)
        } loadApps: {
            InstalledApps.installedBundleApplications(excluding: excluded)
        }
    }

    private var sortedDockApps: [String] {
        service.dockApps.sorted {
            InstalledApps.name(for: $0).localizedCaseInsensitiveCompare(InstalledApps.name(for: $1))
                == .orderedAscending
        }
    }

    private var dockAppPickerSheet: some View {
        let excluded = Set(service.dockApps + Defaults.mandatoryAutoQuitExceptionBundleIDs)
        return AppPickerView(emptyNote: dockAppsText.emptyNote) {
            showingDockAppPicker = false
        } onSelect: { url in
            showingDockAppPicker = false
            guard AutoQuitSupport.canAllowMenuBarQuit(bundleURL: url),
                  let bundleID = Bundle(url: url)?.bundleIdentifier else { return }
            service.addDockApp(bundleID)
        } loadApps: {
            InstalledApps.installedBundleApplications(excluding: excluded).filter {
                AutoQuitSupport.canAllowMenuBarQuit(bundleURL: $0.url)
            }
        }
    }

    private func bullet(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 12))
                .foregroundStyle(.tint)
                .frame(width: 18)
            Text(text)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
