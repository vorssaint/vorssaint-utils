// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

struct TrackpadGesturesSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var service = TrackpadGesturesService.shared
    @AppStorage(DefaultsKey.trackpadGesturesEnabled) private var enabled = false
    @AppStorage(DefaultsKey.trackpadGesturesConfig) private var configData = Data()
    @State private var selectedFingers: TrackpadFingerCount = .three
    @State private var shortcutPopoverKind: TrackpadGestureKind?

    private var text: TrackpadGestureStrings {
        FeatureStrings.trackpadGestures(l10n.language)
    }

    private var config: TrackpadGestureConfig {
        TrackpadGestureConfig.decode(configData.isEmpty ? nil : configData)
    }

    private func updateConfig(_ mutate: (inout TrackpadGestureConfig) -> Void) {
        var next = config
        mutate(&next)
        if let encoded = next.encode() {
            configData = encoded
        }
        TrackpadGesturesService.shared.syncWithPreferences()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(text.pageTitle).font(.title2.bold())
                    Text(text.pageDescription)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                masterCard
                gesturesCard
                advancedCard

                if enabled {
                    SettingsCard {
                        MouseExceptionsList(scope: .trackpadGestures)
                    }
                }

                if enabled, !permissions.accessibility {
                    SettingsCard(title: l10n.s.permissionRequired) {
                        PermissionRow(kind: .accessibility)
                    }
                }
            }
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            .padding(22)
        }
        .onAppear {
            TrackpadGesturesService.shared.refreshConflicts()
        }
        .onChange(of: enabled) { _, value in
            TrackpadGesturesService.shared.syncWithPreferences()
            guard value, !permissions.accessibility else { return }
            permissions.requestAccessibility()
            permissions.openAccessibilitySettings()
        }
    }

    // MARK: - Master toggle

    private var masterCard: some View {
        SettingsCard {
            VStack(alignment: .leading, spacing: 10) {
                Toggle(text.enableToggle, isOn: $enabled)
                    .toggleStyle(.switch)
                Text(text.enableCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if enabled {
                    if service.touchDeviceMissing {
                        Label(text.touchDeviceMissing, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    } else if service.isRunning {
                        Label(text.activeNow, systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                }
            }
        }
    }

    // MARK: - Finger selector & gesture list

    private var gesturesCard: some View {
        let currentConfig = config
        let fingerEnabled = currentConfig.isEnabled(selectedFingers)
        let conflicts = service.conflictsByFingers[selectedFingers] ?? []

        return SettingsCard {
            VStack(alignment: .leading, spacing: 14) {
                fingerPicker(config: currentConfig)

                Toggle(text.useFingerCountToggle, isOn: Binding(
                    get: { currentConfig.isEnabled(selectedFingers) },
                    set: { value in
                        updateConfig { $0.setEnabled(value, for: selectedFingers) }
                    }
                ))
                .toggleStyle(.switch)

                if enabled, fingerEnabled, !conflicts.isEmpty {
                    conflictBanner(conflicts)
                }

                if selectedFingers != .two {
                    Divider()
                    continuousSection(config: currentConfig, fingerEnabled: fingerEnabled)
                }

                Divider()

                VStack(spacing: 8) {
                    ForEach(TrackpadGestureKind.allCases) { kind in
                        gestureRow(kind: kind,
                                   fingers: selectedFingers,
                                   action: currentConfig.action(for: selectedFingers, kind: kind),
                                   continuous: currentConfig.continuousConfig(for: selectedFingers),
                                   fingerEnabled: fingerEnabled)
                    }
                }
            }
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.55)
        }
    }

    private func fingerPicker(config: TrackpadGestureConfig) -> some View {
        HStack(spacing: 8) {
            ForEach(TrackpadFingerCount.allCases) { fingers in
                let isSelected = selectedFingers == fingers
                let isActive = config.hasAnyActiveBinding(for: fingers)
                Button {
                    selectedFingers = fingers
                } label: {
                    HStack(spacing: 6) {
                        Text(text.fingersLabel(fingers))
                            .font(.subheadline.weight(isSelected ? .semibold : .regular))
                        if isActive {
                            Circle()
                                .fill(isSelected ? Color.white : Color.accentColor)
                                .frame(width: 6, height: 6)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.06))
                    )
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func conflictBanner(_ conflicts: [TrackpadGestureConflict]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(conflicts, id: \.self) { conflict in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.caption)
                        .padding(.top, 2)
                    Text(text.conflictMessage(conflict))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if conflicts.contains(where: {
                switch $0 {
                case .systemThreeFingerDrag, .systemThreeFingerSwipe, .systemFourFingerSwipe:
                    return true
                case .middleClickTap, .radialMenuTap:
                    return false
                }
            }) {
                Button(text.openTrackpadSettings) {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Trackpad-Settings.extension") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .controlSize(.small)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.orange.opacity(0.10))
        )
    }

    private func continuousSection(config: TrackpadGestureConfig,
                                   fingerEnabled: Bool) -> some View {
        let cfg = config.continuousConfig(for: selectedFingers)
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(text.continuousSectionTitle)
                    .font(.subheadline.weight(.semibold))
                Text(text.continuousSectionCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Text(text.continuousHorizontal)
                    .font(.callout)
                Spacer()
                continuousPicker(selection: cfg.horizontal) { next in
                    updateConfig {
                        var updated = $0.continuousConfig(for: selectedFingers)
                        updated.horizontal = next
                        $0.setContinuousConfig(updated, for: selectedFingers)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Toggle(text.continuousVerticalSplit, isOn: Binding(
                    get: { cfg.verticalSplit },
                    set: { value in
                        updateConfig {
                            var updated = $0.continuousConfig(for: selectedFingers)
                            updated.verticalSplit = value
                            $0.setContinuousConfig(updated, for: selectedFingers)
                        }
                    }
                ))
                .toggleStyle(.checkbox)
                .font(.callout)

                if cfg.verticalSplit {
                    HStack(spacing: 12) {
                        HStack {
                            Text(text.continuousLeftHalf)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                            Spacer()
                            continuousPicker(selection: cfg.verticalLeft, allowSwitcher: false) { next in
                                updateConfig {
                                    var updated = $0.continuousConfig(for: selectedFingers)
                                    updated.verticalLeft = next
                                    $0.setContinuousConfig(updated, for: selectedFingers)
                                }
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.primary.opacity(0.03))
                        )

                        HStack {
                            Text(text.continuousRightHalf)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                            Spacer()
                            continuousPicker(selection: cfg.verticalRight, allowSwitcher: false) { next in
                                updateConfig {
                                    var updated = $0.continuousConfig(for: selectedFingers)
                                    updated.verticalRight = next
                                    $0.setContinuousConfig(updated, for: selectedFingers)
                                }
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.primary.opacity(0.03))
                        )
                    }
                } else {
                    HStack {
                        Text(text.continuousVertical)
                            .font(.callout)
                        Spacer()
                        continuousPicker(selection: cfg.vertical, allowSwitcher: false) { next in
                            updateConfig {
                                var updated = $0.continuousConfig(for: selectedFingers)
                                updated.vertical = next
                                $0.setContinuousConfig(updated, for: selectedFingers)
                            }
                        }
                    }
                }
            }
        }
        .disabled(!fingerEnabled)
        .opacity(fingerEnabled ? 1 : 0.5)
    }

    private func continuousPicker(selection: TrackpadContinuousAction,
                                  allowSwitcher: Bool = true,
                                  onSelect: @escaping (TrackpadContinuousAction) -> Void) -> some View {
        let choices: [TrackpadContinuousAction] = allowSwitcher
            ? [.none, .switcher, .volume, .brightness]
            : [.none, .brightness, .volume]
        return Menu {
            ForEach(choices) { candidate in
                Button {
                    onSelect(candidate)
                } label: {
                    menuItemLabel(text.continuousActionTitle(candidate), selected: selection == candidate)
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(text.continuousActionTitle(selection))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(selection.isNone ? Color.primary.opacity(0.05) : Color.accentColor.opacity(0.14))
            )
            .foregroundStyle(selection.isNone ? .secondary : Color.accentColor)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    private func gestureRow(kind: TrackpadGestureKind,
                            fingers: TrackpadFingerCount,
                            action: TrackpadGestureAction,
                            continuous: TrackpadFingerContinuousConfig,
                            fingerEnabled: Bool) -> some View {
        let supported = kind.isSupported(for: fingers)
        let overriddenByContinuous: Bool = {
            switch kind {
            case .swipeLeft, .swipeRight:
                return continuous.hasHorizontal
            case .swipeUp, .swipeDown:
                return continuous.verticalSplit
                    ? (!continuous.verticalLeft.isNone && !continuous.verticalRight.isNone)
                    : !continuous.vertical.isNone
            default:
                return false
            }
        }()
        let rowInteractive = supported && !overriddenByContinuous && fingerEnabled

        return HStack(spacing: 12) {
            TrackpadGestureIcon(fingers: fingers.rawValue, kind: kind, dimmed: !rowInteractive)
                .frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: 2) {
                Text(text.gestureTitle(kind))
                    .font(.body.weight(.medium))
                    .foregroundStyle(rowInteractive ? .primary : .secondary)
                if !supported {
                    Text(text.reservedByMacOS)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                } else if overriddenByContinuous {
                    Text(text.overriddenByContinuous)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                } else {
                    Text(text.actionTitle(action))
                        .font(.caption)
                        .foregroundStyle(action.isNone ? .tertiary : .secondary)
                }
            }

            Spacer(minLength: 8)

            if supported && !overriddenByContinuous {
                actionMenu(kind: kind, fingers: fingers, currentAction: action)
                    .disabled(!fingerEnabled)
                    .popover(isPresented: Binding(
                        get: { shortcutPopoverKind == kind },
                        set: { if !$0 { shortcutPopoverKind = nil } }
                    ), arrowEdge: .trailing) {
                        shortcutPopover(kind: kind, fingers: fingers, currentAction: action)
                    }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(rowInteractive ? 0.04 : 0.02))
        )
        .opacity(supported && !overriddenByContinuous ? (fingerEnabled ? 1 : 0.5) : 0.45)
    }

    private func actionMenu(kind: TrackpadGestureKind,
                            fingers: TrackpadFingerCount,
                            currentAction: TrackpadGestureAction) -> some View {
        Menu {
            Button {
                updateConfig { $0.setAction(.none, for: fingers, kind: kind) }
            } label: {
                menuItemLabel(text.actionNone, selected: currentAction == .none)
            }

            Divider()

            ForEach(TrackpadGestureAction.builtInByCategory, id: \.category) { group in
                Menu(text.categoryTitle(group.category)) {
                    ForEach(group.actions, id: \.self) { candidate in
                        Button {
                            updateConfig { $0.setAction(candidate, for: fingers, kind: kind) }
                        } label: {
                            menuItemLabel(text.actionTitle(candidate), selected: currentAction == candidate)
                        }
                    }
                }
            }

            Divider()

            Button {
                shortcutPopoverKind = kind
            } label: {
                if case .shortcut(let shortcut) = currentAction {
                    menuItemLabel("\(text.customShortcut) (\(shortcut.displayString))", selected: true)
                } else {
                    Text(text.customShortcut)
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(text.actionTitle(currentAction))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(currentAction.isNone ? Color.primary.opacity(0.05) : Color.accentColor.opacity(0.14))
            )
            .foregroundStyle(currentAction.isNone ? .secondary : Color.accentColor)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    @ViewBuilder
    private func menuItemLabel(_ title: String, selected: Bool) -> some View {
        if selected {
            Label(title, systemImage: "checkmark")
        } else {
            Text(title)
        }
    }

    private func shortcutPopover(kind: TrackpadGestureKind,
                                 fingers: TrackpadFingerCount,
                                 currentAction: TrackpadGestureAction) -> some View {
        let existing: GlobalShortcut = {
            if case .shortcut(let shortcut) = currentAction { return shortcut }
            return GlobalShortcut(keyCode: 0, modifiers: [])
        }()
        return VStack(alignment: .leading, spacing: 10) {
            Text(text.customShortcut)
                .font(.headline)
            ShortcutRecorderButton(
                shortcut: existing,
                isEnabled: true,
                waitingTitle: text.recordShortcutTitle,
                requiresModifier: true,
                emptyTitle: text.recordShortcutTitle,
                clearAction: {
                    updateConfig { $0.setAction(.none, for: fingers, kind: kind) }
                    shortcutPopoverKind = nil
                },
                invalidAction: {},
                captureAction: { captured in
                    updateConfig { $0.setAction(.shortcut(captured), for: fingers, kind: kind) }
                    shortcutPopoverKind = nil
                }
            )
            .frame(width: 180)
        }
        .padding(14)
    }

    // MARK: - Advanced card

    private var advancedCard: some View {
        SettingsCard(title: text.advancedSection) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(text.sensitivityTitle)
                    Spacer()
                    Picker(text.sensitivityTitle, selection: Binding(
                        get: { config.sensitivity },
                        set: { value in
                            updateConfig { $0.sensitivity = value }
                        }
                    )) {
                        ForEach(TrackpadGestureSensitivity.allCases) { level in
                            Text(text.sensitivityTitle(level)).tag(level)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 240)
                }

                Divider()

                HStack {
                    Spacer()
                    Button(text.resetDefaults) {
                        if let encoded = TrackpadGestureConfig.defaultConfig.encode() {
                            configData = encoded
                        }
                        TrackpadGesturesService.shared.syncWithPreferences()
                    }
                    .controlSize(.small)
                }
            }
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.55)
        }
    }
}

// MARK: - Gesture visual badge

private struct TrackpadGestureIcon: View {
    let fingers: Int
    let kind: TrackpadGestureKind
    let dimmed: Bool

    private var strokeColor: Color {
        dimmed ? Color.secondary.opacity(0.5) : Color.primary.opacity(0.85)
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.accentColor.opacity(dimmed ? 0.05 : 0.11))
            iconContent
                .foregroundStyle(strokeColor)
        }
    }

    @ViewBuilder
    private var iconContent: some View {
        switch kind {
        case .swipeLeft:
            VStack(spacing: fingers >= 4 ? 1.5 : 2.5) {
                ForEach(0..<fingers, id: \.self) { _ in
                    Image(systemName: "arrow.left")
                        .font(.system(size: fingers >= 4 ? 7.5 : 9, weight: .semibold))
                }
            }
        case .swipeRight:
            VStack(spacing: fingers >= 4 ? 1.5 : 2.5) {
                ForEach(0..<fingers, id: \.self) { _ in
                    Image(systemName: "arrow.right")
                        .font(.system(size: fingers >= 4 ? 7.5 : 9, weight: .semibold))
                }
            }
        case .swipeUp:
            HStack(spacing: fingers >= 4 ? 1.5 : 2.5) {
                ForEach(0..<fingers, id: \.self) { _ in
                    Image(systemName: "arrow.up")
                        .font(.system(size: fingers >= 4 ? 7.5 : 9, weight: .semibold))
                }
            }
        case .swipeDown:
            HStack(spacing: fingers >= 4 ? 1.5 : 2.5) {
                ForEach(0..<fingers, id: \.self) { _ in
                    Image(systemName: "arrow.down")
                        .font(.system(size: fingers >= 4 ? 7.5 : 9, weight: .semibold))
                }
            }
        case .pinchIn:
            Image(systemName: "arrow.down.right.and.arrow.up.left")
                .font(.system(size: 14, weight: .medium))
        case .pinchOut:
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 14, weight: .medium))
        case .singleTap:
            HStack(spacing: fingers >= 4 ? 2.5 : 3.5) {
                ForEach(0..<fingers, id: \.self) { _ in
                    Circle()
                        .stroke(strokeColor, lineWidth: 1.4)
                        .frame(width: fingers >= 4 ? 5.5 : 6.5, height: fingers >= 4 ? 5.5 : 6.5)
                }
            }
        case .doubleTap:
            HStack(spacing: fingers >= 4 ? 2 : 3) {
                ForEach(0..<fingers, id: \.self) { _ in
                    ZStack {
                        Circle()
                            .stroke(strokeColor, lineWidth: 1.1)
                            .frame(width: fingers >= 4 ? 6.5 : 7.5, height: fingers >= 4 ? 6.5 : 7.5)
                        Circle()
                            .stroke(strokeColor, lineWidth: 1.0)
                            .frame(width: fingers >= 4 ? 3.2 : 3.8, height: fingers >= 4 ? 3.2 : 3.8)
                    }
                }
            }
        case .longTap:
            HStack(spacing: fingers >= 4 ? 2.5 : 3.5) {
                ForEach(0..<fingers, id: \.self) { _ in
                    Circle()
                        .fill(strokeColor)
                        .frame(width: fingers >= 4 ? 5.5 : 6.5, height: fingers >= 4 ? 5.5 : 6.5)
                }
            }
        }
    }
}
