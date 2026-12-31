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
    @AppStorage(DefaultsKey.keepAwakeAutomationRequireAll) private var requireAll = false

    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 10) {
            HStack(alignment: .top, spacing: compact ? 6 : 8) {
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
        [externalDisplay, connectedToPower, runningApps].filter { $0 }.count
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

struct KeepAwakeLockDelayPicker: View {
    let title: String
    @Binding var minutes: Int

    var body: some View {
        let selection = Binding(get: { KeepAwakeLockDelay.minutes(minutes) }, set: { minutes = $0 })
        Stepper(value: selection, in: 1...240) {
            HStack {
                Text(title)
                Spacer()
                Text(Duration.seconds(selection.wrappedValue * 60).formatted(.units(allowed: [.minutes], width: .abbreviated)))
                    .monospacedDigit()
            }
        }
        .controlSize(.small)
    }
}

/// Reuse the existing opt-in so saved custom deadlines survive upgrades.
/// The system option releases the display assertion, never edits macOS settings.
struct KeepAwakeLockModePicker: View {
    let strings: KeepAwakeLockStrings
    let customAvailable: Bool
    @Binding var custom: Bool
    @Binding var allowDisplaySleep: Bool

    var body: some View {
        let selection = Binding(get: { custom }, set: { enabled in
            custom = enabled
            if !enabled { allowDisplaySleep = true }
        })
        Picker(strings.idle, selection: selection) {
            Text(strings.system).tag(false)
            Text(strings.custom).tag(true).disabled(!customAvailable)
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .fixedSize()
    }
}
