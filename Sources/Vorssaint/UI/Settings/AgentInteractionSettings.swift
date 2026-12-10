// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Installation is explicit and independent for every selected provider.
struct AgentInteractionSettings: View {
    let providers: [AgentProvider]
    @AppStorage(DefaultsKey.notchAgentSessionMonitor) private var enabled = false
    @AppStorage(DefaultsKey.notchAgentSharedCodexSessions) private var sharedCodexSessions = false
    @AppStorage(DefaultsKey.notchAgentsClaudeDesktop) private var claudeDesktop = false
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var interaction = AgentInteractionService.shared
    @ObservedObject private var l10n = L10n.shared
    @State private var showsSessions = false
    @State private var installationFailed = false

    private var text: AgentInteractionStrings { FeatureStrings.agentInteraction(l10n.language) }
    private var capabilities: AgentInteractionProviderStrings { FeatureStrings.agentInteractionProviders(l10n.language) }
    private var newIntegrations: [AgentProvider] {
        enabled ? providers.filter { AgentSessionIntegrationRow.offeredProviders.contains($0) } : []
    }

    private var visibleIntegrations: [AgentProvider] {
        AgentProvider.allCases.filter { newIntegrations.contains($0) || interaction.installedProviders.contains($0) }
    }

    var body: some View {
        SettingsCard {
            DisclosureHeaderRow(isExpanded: $showsSessions) {
                Text(FeatureStrings.agentSessions(l10n.language).sessions).font(.headline)
                Spacer()
                Text(enabled ? capabilities.monitorOn : capabilities.monitorOff)
                    .font(.caption).foregroundStyle(.secondary)
            }
            if showsSessions {
                Divider()
                SettingsRow(symbol: "rectangle.stack", title: text.title, caption: text.setupHint) {
                    Toggle(text.title, isOn: $enabled).labelsHidden().toggleStyle(.switch)
                }
                hint(text.privacyHint)
                if (enabled && (providers.contains(.claude) || providers.contains(.codex))) || sharedCodexSessions {
                    Divider()
                    Text(capabilities.desktopApps).font(.subheadline.weight(.medium))
                    desktopSettings
                }
                if !visibleIntegrations.isEmpty {
                    Divider()
                    terminalSettings
                }
                Divider()
                AgentAlertSoundSettings()
                if installationFailed {
                    hint(text.installationFailed, color: .orange)
                } else if enabled && interaction.failure != nil {
                    hint(text.connectionFailed, color: .orange)
                }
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

    @ViewBuilder private var desktopSettings: some View {
        if enabled && providers.contains(.claude) {
            SettingsRow(symbol: "bubble.left.and.bubble.right", title: capabilities.claudeDesktopChat, caption: capabilities.desktopHint) {
                Toggle(capabilities.claudeDesktopChat, isOn: $claudeDesktop).labelsHidden().toggleStyle(.switch)
            }
            if claudeDesktop {
                PermissionRow(kind: .accessibility)
                    .padding(.leading, settingsRowTextInset)
            }
        }
        if enabled && providers.contains(.codex) {
            SettingsRow(symbol: "desktopcomputer", title: capabilities.codexDesktop, caption: capabilities.codexDesktopHint) {
                EmptyView()
            }
        }
        // Keep the off switch available for an existing shared-server connection.
        if sharedCodexSessions {
            SettingsRow(symbol: "server.rack", title: capabilities.sharedCodexSessions, caption: capabilities.sharedCodexSessionsHint) {
                Toggle(capabilities.sharedCodexSessions, isOn: $sharedCodexSessions).labelsHidden().toggleStyle(.switch)
            }
        }
    }

    @ViewBuilder private var terminalSettings: some View {
        Text("Terminal · iTerm2").font(.subheadline.weight(.medium))
        ForEach(visibleIntegrations) { provider in
            AgentSessionIntegrationRow(provider: provider,
                                       installed: interaction.installedProviders.contains(provider),
                                       canInstall: newIntegrations.contains(provider),
                                       language: l10n.language) { install in
                updateHooks(provider, install: install)
            }
        }
        hint(text.restartHint)
        if !newIntegrations.isEmpty {
            hint(capabilities.hookPermissionsHint)
            SettingsRow(symbol: "terminal", title: capabilities.terminalAutomationTitle,
                        caption: capabilities.terminalAutomationHint) { EmptyView() }
            Button(l10n.s.permissionOpenSettings) { permissions.openAutomationSettings() }
                .controlSize(.small)
                .accessibilityHint(capabilities.terminalAutomationTitle)
                .padding(.leading, settingsRowTextInset)
        }
    }

    private func hint(_ value: String, color: Color = .secondary) -> some View {
        Text(value).font(.caption).foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, settingsRowTextInset)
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

/// Installed integrations stay removable even if the provider or session monitor is off.
private struct AgentSessionIntegrationRow: View {
    static let offeredProviders: Set<AgentProvider> = [.claude, .codex]
    let provider: AgentProvider
    let installed: Bool
    let canInstall: Bool
    let language: AppLanguage
    let update: (Bool) -> Void

    private var text: AgentInteractionStrings { FeatureStrings.agentInteraction(language) }
    private var capabilities: AgentInteractionProviderStrings { FeatureStrings.agentInteractionProviders(language) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Image(systemName: provider.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 26, height: 26)
                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(installed ? text.installed : text.notInstalled)
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                if canInstall {
                    Text(provider == .claude ? text.defaultProfileHint : capabilities.codexSupport)
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                SettingsActionRow { actions }
                    .controlSize(.small)
            }
            .padding(.leading, settingsRowTextInset)
        }
    }

    private var title: String {
        switch provider {
        case .claude: return "Claude Code"
        case .codex: return "Codex CLI"
        default: return provider.displayName
        }
    }

    @ViewBuilder private var actions: some View {
        if canInstall {
            Button(installed ? capabilities.reinstall : text.install) { update(true) }
        }
        if installed {
            Button(text.uninstall) { update(false) }
        }
    }
}
