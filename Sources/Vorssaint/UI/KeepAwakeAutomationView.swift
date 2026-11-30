// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct KeepAwakeAutomationEditor: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var awake = KeepAwakeManager.shared
    @AppStorage(DefaultsKey.keepAwakeExternalDisplay) private var externalDisplay = false
    @AppStorage(DefaultsKey.keepAwakeConnectedToPower) private var connectedToPower = false
    @AppStorage(DefaultsKey.keepAwakePowerDisconnectDelay) private var powerDisconnectDelay = 0
    @AppStorage(DefaultsKey.keepAwakeRunningApps) private var runningApps = false
    @AppStorage(DefaultsKey.keepAwakeAgentsWorking) private var agentsWorking = false
    @AppStorage(DefaultsKey.keepAwakeAgentsGrace) private var agentsGrace = 5
    @AppStorage(DefaultsKey.notchAgentsEnabled) private var agentsEnabled = false
    @AppStorage(DefaultsKey.keepAwakeAutomationRequireAll) private var requireAll = false

    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 10) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: compact ? 6 : 8),
                                GridItem(.flexible(), spacing: compact ? 6 : 8)],
                      alignment: .leading, spacing: compact ? 6 : 8) {
                conditionTile(
                    title: strings.externalDisplayToggle,
                    icon: "display",
                    selected: externalDisplay
                ) {
                    externalDisplay.toggle()
                    awake.automationPreferencesDidChange()
                }
                conditionTile(
                    title: strings.powerToggle,
                    icon: "powerplug.fill",
                    selected: connectedToPower
                ) {
                    connectedToPower.toggle()
                    awake.automationPreferencesDidChange()
                }
                conditionTile(
                    title: strings.runningAppsToggle,
                    icon: "app.fill",
                    selected: runningApps
                ) {
                    runningApps.toggle()
                    awake.automationPreferencesDidChange()
                }
                conditionTile(
                    title: strings.agentsToggle,
                    icon: "sparkle",
                    selected: agentsWorking
                ) {
                    agentsWorking.toggle()
                    awake.automationPreferencesDidChange()
                }
            }
            // One condition cannot be combined with anything, so the mode
            // would be a control with no effect (issue #1587).
            if selectedConditionCount > 1 {
                Picker(selection: $requireAll) {
                    Text(strings.matchAny).tag(false)
                    Text(strings.matchAll).tag(true)
                } label: { EmptyView() }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(compact ? .small : .regular)
                .font(.system(size: compact ? 10 : 12, weight: .medium))
                .onChange(of: requireAll) { _, _ in
                    awake.automationPreferencesDidChange()
                }
            }
            if connectedToPower {
                HStack(alignment: .firstTextBaseline) {
                    Text(strings.powerDisconnectDelay)
                        .font(.system(size: compact ? 10 : 12, weight: .medium))
                    Spacer()
                    Picker(strings.powerDisconnectDelay, selection: powerDisconnectDelaySelection) {
                        ForEach(Defaults.allowedKeepAwakePowerDisconnectDelays, id: \.self) { seconds in
                            Text(Duration.seconds(seconds).formatted(.units(
                                allowed: [.seconds], width: .abbreviated
                            ).locale(Locale(identifier: l10n.language.rawValue))))
                                .tag(seconds)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(compact ? .small : .regular)
                    .fixedSize()
                }
            }
            if agentsWorking {
                agentOptions
            }
            if runningApps {
                AppBundleList(title: strings.runningAppsListTitle,
                              caption: strings.runningAppsListCaption,
                              addTitle: strings.runningAppsAddButton,
                              removeLabel: strings.runningAppsRemoveButton,
                              bundleIDs: awake.runningAppBundleIDs,
                              reachesEveryApp: true,
                              onAdd: { saveRunningApps(awake.runningAppBundleIDs + [$0]) },
                              onRemove: { id in saveRunningApps(awake.runningAppBundleIDs.filter { $0 != id }) })
            }
        }
    }

    private var selectedConditionCount: Int {
        [externalDisplay, connectedToPower, runningApps, agentsWorking].filter { $0 }.count
    }

    /// Nothing reads the agents' logs unless AI Agents is on.
    private var agentsAvailable: Bool {
        agentsEnabled && KeepAwakeAgentWork.isAvailable()
    }

    private var agentOptions: some View {
        VStack(alignment: .leading, spacing: compact ? 5 : 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(strings.agentsGraceTitle)
                    .font(.system(size: compact ? 10 : 12, weight: .medium))
                Spacer()
                Picker(strings.agentsGraceTitle, selection: agentsGraceSelection) {
                    ForEach(Defaults.allowedKeepAwakeAgentsGraceMinutes, id: \.self) { minutes in
                        Text(KeepAwakeMouseJiggleIntervalPicker.label(for: minutes)).tag(minutes)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(compact ? .small : .regular)
                .fixedSize()
            }
            if !agentsAvailable {
                Text(strings.agentsUnavailable)
                    .font(.system(size: compact ? 9.5 : 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var agentsGraceSelection: Binding<Int> {
        Binding(
            get: { Defaults.sanitizedKeepAwakeAgentsGrace(agentsGrace) },
            set: {
                agentsGrace = $0
                awake.automationPreferencesDidChange()
            }
        )
    }

    private var strings: KeepAwakeAutomationStrings {
        FeatureStrings.keepAwakeAutomation(l10n.language)
    }

    private var powerDisconnectDelaySelection: Binding<Int> {
        Binding(
            get: { Defaults.sanitizedKeepAwakePowerDisconnectDelay(powerDisconnectDelay) },
            set: { powerDisconnectDelay = $0 }
        )
    }

    private func saveRunningApps(_ bundleIDs: [String]) {
        let sanitized = Defaults.sanitizedBundleIdentifierList(bundleIDs)
        UserDefaults.standard.set(sanitized, forKey: DefaultsKey.keepAwakeRunningAppBundleIDs)
        awake.automationPreferencesDidChange()
    }

    private func conditionTile(title: String,
                               icon: String,
                               selected: Bool,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: compact ? 5 : 7) {
                HStack {
                    Image(systemName: icon)
                        .font(.system(size: compact ? 14 : 17, weight: .semibold))
                        .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                    Spacer(minLength: 4)
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: compact ? 11 : 13, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                }
                Text(title)
                    .font(.system(size: compact ? 10 : 12, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .padding(compact ? 7 : 9)
            .frame(maxWidth: .infinity, minHeight: compact ? 65 : 78, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: compact ? 9 : 11, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(0.11) : Color.primary.opacity(0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: compact ? 9 : 11, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor.opacity(0.32) : Color.primary.opacity(0.08))
            )
            .contentShape(RoundedRectangle(cornerRadius: compact ? 9 : 11, style: .continuous))
        }
        .buttonStyle(.plain)
    }

}
