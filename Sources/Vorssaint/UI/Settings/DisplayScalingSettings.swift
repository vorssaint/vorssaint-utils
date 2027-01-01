// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The flexible scaling card on the Energy page: the switch, the smallest size
/// the list reaches, and one row per connected external display model with its
/// current override and the action that changes it.
struct DisplayScalingSettingsCard: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = DisplayScalingService.shared
    @AppStorage(DefaultsKey.displayScalingEnabled) private var enabled = false
    @AppStorage(DefaultsKey.displayScalingMinimumPercent)
    private var minimumPercent = DisplayScalingSupport.defaultMinimumPercent

    var body: some View {
        let strings = FeatureStrings.displayScaling(l10n.language)
        SettingsCard {
            SettingsRow(symbol: "rectangle.expand.vertical", title: strings.enable,
                        caption: strings.enableCaption) {
                Toggle(strings.enable, isOn: $enabled)
                    .labelsHidden()
                    .onChange(of: enabled) { _, _ in service.syncWithPreferences() }
            }
            if enabled {
                SettingsRow(symbol: "arrow.down.right.and.arrow.up.left", title: strings.smallestSize,
                            caption: strings.smallestSizeCaption) {
                    Picker(strings.smallestSize, selection: $minimumPercent) {
                        ForEach(Defaults.allowedDisplayScalingMinimumPercents, id: \.self) { percent in
                            Text(strings.percentOfNative(percent)).tag(percent)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                if service.displays.isEmpty {
                    SettingsRow(symbol: "display", title: strings.pageTitle, caption: strings.noDisplays) {
                        EmptyView()
                    }
                }
                ForEach(service.displays) { display in
                    displayRow(display, strings: strings)
                }
                if let outcome = service.lastOutcome {
                    Text(outcomeText(outcome, strings: strings))
                        .font(.caption)
                        .foregroundStyle(outcome == .failed ? Color.red : Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .onAppear {
            minimumPercent = Defaults.sanitizedDisplayScalingMinimumPercent(minimumPercent)
            service.syncWithPreferences()
        }
        // The note about a waiting file asks for a trip to Finder.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if enabled { service.refresh() }
        }
    }

    private func displayRow(_ display: DisplayScalingService.Display,
                            strings: DisplayScalingStrings) -> some View {
        var caption = "\(strings.native(display.nativeWidth, display.nativeHeight)) · \(strings.state(display.state))"
        var blocked = !display.isExtendable
        if blocked {
            caption += "\n" + strings.cannotExtend
        } else if case .foreign = display.state {
            blocked = display.waitingOriginal != nil
            caption += "\n" + (display.waitingOriginal.map(strings.replaceBlocked) ?? strings.replaceCaption)
        }
        let working = service.workingModelID == display.id
        let busy = service.workingModelID != nil
        // A monitor's own name is not a setting, so the row is laid out here
        // rather than as a searchable SettingsRow.
        return HStack(alignment: .center, spacing: 12) {
            Image(systemName: "display")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 26, height: 26)
                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(display.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                if working { ProgressView().controlSize(.small) }
                switch display.state {
                case .none:
                    Button(strings.install) { service.install(display) }
                        .disabled(blocked)
                case .vorssaint:
                    Button(strings.update) { service.install(display) }
                    Button(strings.remove) { service.remove(display) }
                case .foreign:
                    Button(strings.replace) { service.install(display) }
                        .disabled(blocked)
                }
            }
            .disabled(busy)
        }
        .accessibilityElement(children: .contain)
    }

    private func outcomeText(_ outcome: DisplayScalingService.Outcome, strings: DisplayScalingStrings) -> String {
        switch outcome {
        case .installed(let reconnected): return reconnected ? strings.installedReconnectedNote : strings.installedNote
        case .removed(let reconnected): return reconnected ? strings.removedReconnectedNote : strings.removedNote
        case .failed: return strings.failedNote
        }
    }
}
