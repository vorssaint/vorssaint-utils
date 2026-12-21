// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct AgentInteractionSettings: View {
    let selectedProviders: [AgentProvider]
    @AppStorage(DefaultsKey.notchAgentSessionMonitor) private var enabled = false
    @AppStorage(DefaultsKey.notchAgentHideFinishedAfterHours) private var hideAfter = AgentSessionHideDelay.oneDay
    @AppStorage(DefaultsKey.notchAgentSharedCodexSessions) private var sharedCodexSessions = false
    @AppStorage(DefaultsKey.notchAgentsClaudeDesktop) private var claudeDesktop = false
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var interaction = AgentInteractionService.shared
    @ObservedObject private var l10n = L10n.shared
    @State private var detailedProvider: AgentProvider?
    @State private var showsTerminalAccess = false

    private var text: AgentInteractionStrings { FeatureStrings.agentInteraction(l10n.language) }
    private var capabilities: AgentInteractionProviderStrings { FeatureStrings.agentInteractionProviders(l10n.language) }
    private var selectedSessionProviders: [AgentProvider] { selectedProviders.filter(\.supportsSessionSetup) }

    var body: some View {
        let labels = FeatureStrings.agentSessions(l10n.language)
        let title = labels.sessions
        SettingsCard {
            HStack {
                Label(title, systemImage: "rectangle.stack").font(.headline)
                Spacer(minLength: 12)
                Toggle(title, isOn: Binding(get: { enabled }, set: { on in
                    enabled = on
                    if on { selectedSessionProviders.forEach { interaction.configureSessions(for: $0) } }
                }))
                .labelsHidden().toggleStyle(.switch)
                .accessibilityHint(capabilities.sessionSetupHint)
            }
            .help(text.setupHint + " " + capabilities.sessionSetupHint)
            .contextMenu {
                if !interaction.installedProviders.isEmpty {
                    Menu(text.uninstall) {
                        ForEach(AgentProvider.allCases.filter { interaction.installedProviders.contains($0) }) { provider in
                            Button(provider.integrationName) { try? interaction.uninstall(provider) }
                        }
                    }
                }
                if sharedCodexSessions {
                    Toggle(capabilities.sharedCodexSessions, isOn: $sharedCodexSessions).toggleStyle(.automatic)
                }
            }
            if enabled {
                Text(selectedSessionProviders.isEmpty ? capabilities.selectSupportedAgent : capabilities.sessionSetupHint)
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                SettingsMenuRow(symbol: "clock", title: labels.hideFinishedAfter, selection: $hideAfter) {
                    ForEach(AgentSessionHideDelay.allCases, id: \.self) { delay in
                        Text(delay.title(in: l10n.language)).tag(delay)
                    }
                }
                .onChange(of: hideAfter) { _, delay in interaction.syncSessions(hideAfter: delay) }
                ForEach(AgentProvider.allCases.filter(\.supportsSessionSetup)) { provider in
                    providerCard(provider)
                }
                if !selectedSessionProviders.isEmpty {
                    automationSettings
                }
                Divider()
                AgentAlertSoundSettings()
                Text(text.privacyHint).font(.caption).foregroundStyle(.secondary)
            }
            if !interaction.configurationFailures.isSubset(of: enabled ? Set(selectedSessionProviders) : []) {
                Text(text.installationFailed).font(.caption).foregroundStyle(.orange)
            }
            if enabled && interaction.failure != nil {
                Text(text.connectionFailed).font(.caption).foregroundStyle(.orange)
            }
        }
        .onAppear { interaction.refreshHookStatus() }
        .onChange(of: selectedProviders) { _, selected in
            if let detailedProvider, !selected.contains(detailedProvider) { self.detailedProvider = nil }
        }
        .onChange(of: enabled) { _, _ in NotchService.shared.syncWithPreferences() }
        .onChange(of: claudeDesktop) { _, _ in NotchService.shared.syncWithPreferences() }
        .onChange(of: sharedCodexSessions) { _, _ in NotchService.shared.syncWithPreferences() }
    }

    private func providerCard(_ provider: AgentProvider) -> some View {
        let installed = interaction.installedProviders.contains(provider)
        let isClaude = provider == .claude
        let needsAccess = isClaude && claudeDesktop && !permissions.accessibility
        return AgentSessionIntegrationRow(provider: provider, selected: selectedProviders.contains(provider),
                                         subtitle: capabilities.sessionClients(for: provider), settingsLabel: capabilities.manageIntegration,
                                         showsDetails: Binding(get: { detailedProvider == provider },
                                                               set: { detailedProvider = $0 ? provider : nil })) {
            if interaction.configurationFailures.contains(provider) {
                Text(text.installationFailed).font(.caption).foregroundStyle(.orange)
            }
            if !installed || (isClaude && !claudeDesktop) {
                Button(capabilities.completeSetup) { interaction.configureSessions(for: provider) }
                    .controlSize(.small)
            }
            if needsAccess { PermissionRow(kind: .accessibility) }
            if provider == .codex && installed { note(capabilities.codexSupport) }
        } details: {
            switch provider {
            case .claude:
                note(capabilities.desktopHint)
                if claudeDesktop && !needsAccess { PermissionRow(kind: .accessibility) }
                note(text.defaultProfileHint)
            case .codex:
                note(capabilities.codexDesktopHint)
                if sharedCodexSessions {
                    Toggle(capabilities.sharedCodexSessions, isOn: $sharedCodexSessions)
                    note(capabilities.sharedCodexSessionsHint)
                }
            case .opencode:
                note(capabilities.openCodeHint)
                PermissionRow(kind: .accessibility)
            case .copilot, .cursor:
                EmptyView()
            }
            Label(provider.integrationName + " · " + (installed ? text.installed : text.notInstalled),
                  systemImage: installed ? "checkmark.circle" : "circle")
                .font(.caption).foregroundStyle(.secondary)
            if installed {
                SettingsActionRow {
                    Button(capabilities.reinstall) { try? interaction.install(provider) }
                    Button(text.uninstall) { try? interaction.uninstall(provider) }
                }
                .controlSize(.small)
                note(text.restartHint)
            }
        }
    }

    private var automationSettings: some View {
        VStack(alignment: .leading, spacing: 6) {
            DisclosureHeaderRow(isExpanded: $showsTerminalAccess) {
                Label(capabilities.terminalAutomationTitle, systemImage: "terminal").font(.subheadline.weight(.medium))
                Spacer()
            }
            if showsTerminalAccess {
                note(capabilities.terminalAutomationHint)
                Button(l10n.s.permissionOpenSettings) { permissions.openAutomationSettings() }
                    .controlSize(.small)
                    .accessibilityHint(capabilities.terminalAutomationTitle)
            }
        }
    }

    private func note(_ value: String) -> some View {
        Text(value).font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private extension AgentProvider {
    var integrationName: String {
        switch self {
        case .claude: return "Claude Code"
        case .codex: return "Codex CLI"
        default: return displayName
        }
    }
}

private struct AgentSessionIntegrationRow<Requirements: View, Details: View>: View {
    let provider: AgentProvider
    let selected: Bool
    let subtitle: String
    let settingsLabel: String
    @Binding var showsDetails: Bool
    @ViewBuilder var requirements: Requirements
    @ViewBuilder var details: Details

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            DisclosureHeaderRow(isExpanded: $showsDetails) {
                NotchAgentMark(provider: provider, size: 19)
                    .frame(width: 36, height: 36)
                    .background(provider.tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(provider.displayName).font(.headline)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
            }
            .help(settingsLabel)
            if selected {
                requirements
                if showsDetails {
                    Divider()
                    details
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(provider.tint.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(provider.tint.opacity(0.22))
                .allowsHitTesting(false)
        }
        .disabled(!selected)
        .saturation(selected ? 1 : 0)
    }
}
