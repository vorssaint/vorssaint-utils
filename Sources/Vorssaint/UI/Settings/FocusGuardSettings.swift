// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct FocusGuardSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var service = FocusGuardService.shared
    @AppStorage(DefaultsKey.focusGuardEnabled) private var enabled = false
    @State private var showingAppPicker = false

    private var strings: FocusGuardStrings { FeatureStrings.focusGuard(l10n.language) }

    var body: some View {
        Form {
            Section {
                Toggle(strings.enable, isOn: $enabled)
                    .onChange(of: enabled) { _, _ in service.syncWithPreferences() }
                Text(strings.enableCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if enabled, service.isRunning {
                    Label(l10n.s.autoQuitActiveNow, systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
            }

            if enabled, !permissions.accessibility {
                Section(l10n.s.permissionRequired) {
                    PermissionRow(kind: .accessibility)
                }
            }

            Section(strings.recentTitle) {
                if service.recentlyStopped.isEmpty { empty(strings.recentEmpty) }
                ForEach(service.recentlyStopped) { stopped in
                    row(stopped.bundleIdentifier) {
                        Text(stopped.time, style: .time).foregroundStyle(.secondary)
                        Button(strings.allow) { service.allow(stopped.bundleIdentifier) }
                    }
                }
            }

            Section(strings.allowedTitle) {
                if service.allowedApps.isEmpty { empty(strings.allowedEmpty) }
                ForEach(service.allowedApps, id: \.self) { bundleID in
                    row(bundleID) {
                        Button { service.removeAllowed(bundleID) } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                Button { showingAppPicker = true } label: {
                    Label(l10n.s.autoQuitAddApp, systemImage: "plus")
                }
                Text(strings.allowedCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .disabled(!enabled)
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showingAppPicker) {
            AppPickerView {
                showingAppPicker = false
            } onSelect: { url in
                showingAppPicker = false
                guard let bundleID = Bundle(url: url)?.bundleIdentifier else { return }
                service.allow(bundleID)
            } loadApps: {
                InstalledApps.installedBundleApplications(excluding: Set(service.allowedApps))
            }
        }
    }

    private func empty(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary)
    }

    private func row(_ bundleID: String, @ViewBuilder trailing: () -> some View) -> some View {
        HStack(spacing: 9) {
            Image(nsImage: InstalledApps.icon(for: bundleID)).resizable().frame(width: 20, height: 20)
            Text(InstalledApps.name(for: bundleID))
            Spacer()
            trailing()
        }
    }
}
