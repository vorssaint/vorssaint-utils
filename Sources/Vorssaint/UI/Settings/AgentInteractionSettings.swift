// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Installation is explicit and independent for every selected provider.
struct AgentInteractionSettings: View {
    let providers: [AgentProvider]
    @AppStorage(DefaultsKey.notchAgentsInteractivePrompts) private var enabled = false
    @AppStorage(DefaultsKey.notchAgentsCodexQuestions) private var sharedCodexSessions = false
    @AppStorage(DefaultsKey.notchAgentsClaudeDesktop) private var claudeDesktop = false
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var interaction = AgentInteractionService.shared
    @ObservedObject private var l10n = L10n.shared
    @State private var installationFailed = false

    private var text: AgentInteractionStrings { FeatureStrings.agentInteraction(l10n.language) }
    private var capabilities: AgentInteractionProviderStrings { FeatureStrings.agentInteractionProviders(l10n.language) }
    private var visibleProviders: [AgentProvider] {
        AgentProvider.allCases.filter { providers.contains($0) || interaction.installedProviders.contains($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingsRow(symbol: "rectangle.stack", title: text.title, caption: text.setupHint) {
                Toggle(text.title, isOn: $enabled).labelsHidden().toggleStyle(.switch)
            }
            if enabled {
                Text(capabilities.hookPermissionsHint).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                SettingsRow(symbol: "terminal", title: capabilities.terminalAutomationTitle,
                            caption: capabilities.terminalAutomationHint) {
                    Button(l10n.s.permissionOpenSettings) { permissions.openAutomationSettings() }
                        .controlSize(.small)
                        .accessibilityHint(capabilities.terminalAutomationTitle)
                }
            }
            if enabled || !interaction.installedProviders.isEmpty {
                ForEach(visibleProviders) { provider in
                    providerRow(provider)
                }
                Text(text.restartHint).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(text.privacyHint).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if installationFailed {
                Text(text.installationFailed).font(.caption).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            } else if interaction.failure != nil {
                Text(text.connectionFailed).font(.caption).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear {
            interaction.refreshHookStatus()
            NotchService.shared.syncWithPreferences()
        }
        .onChange(of: enabled) { _, _ in
            installationFailed = false
            NotchService.shared.syncWithPreferences()
        }
        .onChange(of: claudeDesktop) { _, _ in NotchService.shared.syncWithPreferences() }
        .onChange(of: sharedCodexSessions) { _, _ in NotchService.shared.syncWithPreferences() }
        .onChange(of: providers) { _, _ in NotchService.shared.syncWithPreferences() }
    }

    private func providerRow(_ provider: AgentProvider) -> some View {
        let installed = interaction.installedProviders.contains(provider)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Label(provider.displayName, systemImage: provider.symbol).font(.subheadline.weight(.medium))
                Spacer(minLength: 0)
                if installed {
                    Button(capabilities.reinstall) { updateHooks(provider, install: true) }
                    Button(text.uninstall) { updateHooks(provider, install: false) }
                } else {
                    Button(text.install) { updateHooks(provider, install: true) }
                        .disabled(!enabled || !providers.contains(provider))
                }
            }
            Label(installed ? text.installed : text.notInstalled,
                  systemImage: installed ? "checkmark.circle" : "info.circle")
                .font(.caption).foregroundStyle(.secondary)
            if let hint = capabilities.installationHint(for: provider) {
                Text(hint).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if provider == .claude {
                Text(text.defaultProfileHint).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Toggle("Claude Desktop · Chat / Cowork / Code", isOn: $claudeDesktop)
                    .toggleStyle(.switch)
                    .disabled(!enabled || !providers.contains(.claude))
                if enabled && providers.contains(.claude) {
                    Text(capabilities.desktopHint).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if claudeDesktop && !permissions.accessibility {
                        PermissionRow(kind: .accessibility)
                    } else {
                        Button(l10n.s.permissionOpenSettings) { permissions.openAccessibilitySettings() }
                            .controlSize(.small)
                            .accessibilityHint(l10n.s.permissionAccessibility)
                    }
                }
            }
            if provider == .codex {
                SettingsRow(symbol: "server.rack", title: capabilities.sharedCodexSessions, caption: capabilities.sharedCodexSessionsHint) {
                    Toggle(capabilities.sharedCodexSessions, isOn: $sharedCodexSessions).labelsHidden().toggleStyle(.switch)
                        .disabled(!enabled || !providers.contains(.codex))
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func updateHooks(_ provider: AgentProvider, install: Bool) {
        do {
            if install { try interaction.install(provider) }
            else { try interaction.uninstall(provider) }
            interaction.refreshHookStatus()
            NotchService.shared.syncWithPreferences()
            installationFailed = false
        } catch {
            installationFailed = true
        }
    }
}
