// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import SwiftUI
import UniformTypeIdentifiers

/// Settings > Mouse & Trackpad > Touchpad control: interactive Force Touch
/// trackpad preview with live contact reticle, quick setup presets, 4-edge
/// overview selector, categorized action menu (including discovered macOS
/// Shortcuts, app launcher, URLs, and custom keystrokes), and gesture tuning.
struct TouchpadControlSection: View {
    @ObservedObject private var l10n = L10n.shared
    @Environment(\.colorScheme) private var colorScheme

    @AppStorage(DefaultsKey.touchpadControlEnabled) private var enabled = false
    @AppStorage(DefaultsKey.touchpadControlFingerCount) private var fingerCount = 1
    @AppStorage(DefaultsKey.touchpadControlEdgeWidth) private var edgeWidthPercent =
        TouchpadControlConfig.defaultEdgeWidth
    @AppStorage(DefaultsKey.touchpadControlSensitivity) private var sensitivity =
        TouchpadControlConfig.defaultSensitivity
    @AppStorage(DefaultsKey.touchpadControlShowHUD) private var showHUD = true

    @AppStorage(DefaultsKey.touchpadControlRightAction) private var rightActionRaw =
        TouchpadEdge.right.defaultAction.rawValue
    @AppStorage(DefaultsKey.touchpadControlLeftAction) private var leftActionRaw =
        TouchpadEdge.left.defaultAction.rawValue
    @AppStorage(DefaultsKey.touchpadControlBottomAction) private var bottomActionRaw =
        TouchpadEdge.bottom.defaultAction.rawValue
    @AppStorage(DefaultsKey.touchpadControlTopAction) private var topActionRaw =
        TouchpadEdge.top.defaultAction.rawValue

    @AppStorage(DefaultsKey.touchpadControlRightReversed) private var rightReversed = false
    @AppStorage(DefaultsKey.touchpadControlLeftReversed) private var leftReversed = false
    @AppStorage(DefaultsKey.touchpadControlBottomReversed) private var bottomReversed = false
    @AppStorage(DefaultsKey.touchpadControlTopReversed) private var topReversed = false

    @State private var selectedEdge: TouchpadEdge = .right
    @State private var showActionPicker = false
    @State private var edgeZones: [TouchpadEdge: TouchpadEdgeZone] = TouchpadControlConfig.decodeEdgeZones(
        UserDefaults.standard.dictionary(forKey: DefaultsKey.touchpadControlEdgeZones) as? [String: String]
    )
    @State private var customShortcuts: [String: GlobalShortcut] = TouchpadControlConfig.decodeCustomShortcuts(
        UserDefaults.standard.dictionary(forKey: DefaultsKey.touchpadControlCustomShortcuts) as? [String: String]
    )
    @State private var actionPayloads: [String: String] = TouchpadControlConfig.decodeActionPayloads(
        UserDefaults.standard.dictionary(forKey: DefaultsKey.touchpadControlActionPayloads) as? [String: String]
    )
    @State private var urlDrafts: [String: String] = [:]
    @State private var urlSyncWorkItems: [String: DispatchWorkItem] = [:]
    @State private var recordingSlotKey: String?
    @State private var recordErrorSlotKey: String?
    @State private var recordErrorMessage: String?

    private var text: TouchpadControlStrings { FeatureStrings.touchpadControl(l10n.language) }

    var body: some View {
        SettingsCard(title: text.title) {
            SettingsRow(symbol: "hand.point.up.left", title: text.enableLabel, caption: text.enableCaption) {
                Toggle(text.enableLabel, isOn: $enabled)
                    .labelsHidden()
                    .onChange(of: enabled) { _, on in
                        if !on {
                            flushPendingURLSync()
                            showActionPicker = false
                            recordingSlotKey = nil
                        }
                        TouchpadControlService.shared.syncWithPreferences()
                        TouchpadControlService.shared.setReportingLiveTouch(on)
                        if on {
                            MacOSShortcutsBridge.shared.refresh()
                            if !Permissions.shared.accessibility {
                                Permissions.shared.requestAccessibility()
                            }
                        }
                    }
            }

            if enabled {
                VStack(alignment: .leading, spacing: 16) {
                    statusAndPresetsBar

                    TrackpadEdgeDiagram(
                        zoneForEdge: { zone(for: $0) },
                        onUpdateZone: { edge, updated in updateZone(updated, for: edge) },
                        onResetZones: { resetZones() },
                        hasCustomZones: hasCustomZones,
                        actionForEdge: { action(for: $0) },
                        isReversed: { isReversed(for: $0) },
                        summaryForEdge: { shortBadgeLabel(for: $0) },
                        selectedEdge: $selectedEdge,
                        strings: text
                    )

                    VStack(alignment: .leading, spacing: 3) {
                        Text(text.livePreviewCaption)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(text.dragHandlesCaption)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(text.cornerGuideCaption)
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .fixedSize(horizontal: false, vertical: true)

                    overviewGrid

                    selectedEdgeInspector

                    Divider()

                    tuningControls

                    MouseExceptionsList(scope: .touchpadControl)
                }
                .padding(.top, 4)
            }
        }
        .background {
            TouchpadAccessibilitySyncObserver(enabled: enabled)
        }
        .onAppear {
            syncLocalMapsFromDefaults()
            if enabled {
                TouchpadControlService.shared.setReportingLiveTouch(true)
                MacOSShortcutsBridge.shared.refresh()
            }
        }
        .onDisappear {
            if enabled {
                TouchpadControlService.shared.setReportingLiveTouch(false)
            }
            flushPendingURLSync()
        }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: DispatchQueue.main)) { _ in
            syncLocalMapsFromDefaults()
        }
        .onChange(of: selectedEdge) { _, _ in
            flushPendingURLSync()
            showActionPicker = false
            recordingSlotKey = nil
            recordErrorSlotKey = nil
            recordErrorMessage = nil
        }
    }

    // MARK: - Status & Quick Presets Bar

    private var statusAndPresetsBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                TouchpadStatusPillsView(strings: text)
                Spacer(minLength: 8)
                presetsMenu
                Button(text.resetDefaultsButton) { resetDefaults() }
                    .controlSize(.small)
            }
            VStack(alignment: .leading, spacing: 8) {
                TouchpadStatusPillsView(strings: text)
                HStack(spacing: 8) {
                    presetsMenu
                    Button(text.resetDefaultsButton) { resetDefaults() }
                        .controlSize(.small)
                }
            }
        }
    }

    private var presetsMenu: some View {
        Menu {
            ForEach(TouchpadControlPreset.allCases) { preset in
                Button {
                    applyPreset(preset)
                } label: {
                    let title = matchesPreset(preset)
                        ? "\(preset.title(in: text)) ✓"
                        : preset.title(in: text)
                    Label(title, systemImage: preset.symbolName)
                }
            }
        } label: {
            Label(text.presetsLabel, systemImage: "slider.horizontal.3")
                .font(.caption.weight(.medium))
        }
        .menuStyle(.borderedButton)
        .controlSize(.small)
        .fixedSize()
    }

    // MARK: - 4-Edge Overview Selector

    private var overviewGrid: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text.edgesOverviewTitle)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(TouchpadEdge.allCases) { edge in
                    overviewTile(for: edge)
                }
            }
        }
    }

    private func overviewTile(for edge: TouchpadEdge) -> some View {
        let currentAction = action(for: edge)
        let isSelected = selectedEdge == edge

        return Button {
            withAnimation(.easeInOut(duration: 0.14)) {
                selectedEdge = edge
            }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: currentAction.symbolName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(currentAction == .none ? Color.secondary : Color.accentColor)
                    .frame(width: 28, height: 28)
                    .background(
                        (currentAction == .none ? Color.secondary : Color.accentColor).opacity(0.14),
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                    )

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(edge.title(in: text))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if isReversed(for: edge) && currentAction != .none {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text(shortBadgeLabel(for: edge))
                        .font(.caption2)
                        .foregroundStyle(currentAction == .none ? .tertiary : .secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .background(
                (isSelected ? Color.accentColor.opacity(0.10) : Color.secondary.opacity(0.06)),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isSelected ? Color.accentColor.opacity(0.65) : Color.secondary.opacity(0.12),
                        lineWidth: isSelected ? 1.2 : 0.8
                    )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Selected Edge Inspector

    private var selectedEdgeInspector: some View {
        let edge = selectedEdge
        let currentAction = action(for: edge)
        let dirLabels = currentAction.directionLabels(in: text, edge: edge)
        let negDisplay = isReversed(for: edge) ? dirLabels.positive : dirLabels.negative
        let posDisplay = isReversed(for: edge) ? dirLabels.negative : dirLabels.positive

        return VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    inspectorHeaderLabel(edge: edge, action: currentAction)
                    Spacer(minLength: 8)
                    edgeActionMenu(for: edge)
                }
                VStack(alignment: .leading, spacing: 8) {
                    inspectorHeaderLabel(edge: edge, action: currentAction)
                    edgeActionMenu(for: edge)
                }
            }

            if currentAction != .none {
                directionSummaryStrip(edge: edge,
                                      action: currentAction,
                                      negativeText: resolvedDirectionText(edge: edge, action: currentAction, positive: false, fallback: negDisplay),
                                      positiveText: resolvedDirectionText(edge: edge, action: currentAction, positive: true, fallback: posDisplay))
            }

            if currentAction == .customShortcut {
                customShortcutConfigurator(for: edge)
            } else if currentAction == .macOSShortcut {
                macOSShortcutConfigurator(for: edge)
            } else if currentAction == .launchApp {
                launchAppConfigurator(for: edge)
            } else if currentAction == .openURL {
                openURLConfigurator(for: edge)
            }

            if currentAction != .none {
                HStack(spacing: 10) {
                    Toggle(text.reverseDirectionLabel, isOn: reversedBinding(for: edge))
                        .toggleStyle(.checkbox)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if currentAction != .scroll {
                        HStack(spacing: 6) {
                            Button {
                                TouchpadControlService.shared.performPreview(edge: edge, direction: -1)
                            } label: {
                                Label(text.testActionButton, systemImage: edge.negativeDirectionSymbol)
                                    .font(.caption2)
                            }
                            .controlSize(.mini)

                            Button {
                                TouchpadControlService.shared.performPreview(edge: edge, direction: 1)
                            } label: {
                                Label(text.testActionButton, systemImage: edge.positiveDirectionSymbol)
                                    .font(.caption2)
                            }
                            .controlSize(.mini)
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(
            Color.secondary.opacity(colorScheme == .dark ? 0.12 : 0.06),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.accentColor.opacity(0.25), lineWidth: 1)
        }
    }

    private func inspectorHeaderLabel(edge: TouchpadEdge, action: TouchpadEdgeAction) -> some View {
        HStack(spacing: 9) {
            Image(systemName: action.symbolName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(action == .none ? Color.secondary : Color.accentColor)
                .frame(width: 28, height: 28)
                .background(
                    (action == .none ? Color.secondary : Color.accentColor).opacity(0.14),
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
            VStack(alignment: .leading, spacing: 1) {
                Text(edge.title(in: text))
                    .font(.subheadline.weight(.semibold))
                Text(edge.hint(in: text))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func directionSummaryStrip(edge: TouchpadEdge,
                                       action: TouchpadEdgeAction,
                                       negativeText: String,
                                       positiveText: String) -> some View {
        HStack(spacing: 8) {
            directionPill(symbol: edge.negativeDirectionSymbol, title: negativeText)
            directionPill(symbol: edge.positiveDirectionSymbol, title: positiveText)
        }
    }

    private func directionPill(symbol: String, title: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Color.accentColor)
            Text(title)
                .font(.caption)
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    // MARK: - Searchable Popover Action & macOS Shortcuts Browser

    private func edgeActionMenu(for edge: TouchpadEdge) -> some View {
        let current = action(for: edge)
        let primaryKey = edge.payloadStorageKey(for: .macOSShortcut, positive: !isReversed(for: edge))
        let currentPrimaryShortcut = MacOSShortcutInfo.decode(storageValue: actionPayloads[primaryKey])

        return Button {
            showActionPicker.toggle()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: current.symbolName)
                    .foregroundStyle(Color.accentColor)
                Text(current.supportsCustomPayload ? shortBadgeLabel(for: edge) : current.title(in: text))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .frame(minWidth: 175, maxWidth: 245, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05))
            )
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.secondary.opacity(0.25), lineWidth: 0.8)
            }
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showActionPicker, arrowEdge: .bottom) {
            TouchpadActionPickerPopover(
                edge: edge,
                strings: text,
                selectedAction: current,
                selectedMacOSShortcut: currentPrimaryShortcut,
                onSelectAction: { chosen in
                    setAction(chosen, for: edge)
                    showActionPicker = false
                },
                onSelectMacOSShortcut: { shortcut in
                    assignMacOSShortcutDirectly(shortcut, to: edge)
                    showActionPicker = false
                }
            )
        }
    }

    // MARK: - Action-Specific Configurators

    private func customShortcutConfigurator(for edge: TouchpadEdge) -> some View {
        let reversed = isReversed(for: edge)
        return VStack(alignment: .leading, spacing: 8) {
            shortcutRecorderRow(edge: edge, physicalPositive: true, slotPositive: !reversed, label: text.increaseShortcutLabel)
            shortcutRecorderRow(edge: edge, physicalPositive: false, slotPositive: reversed, label: text.decreaseShortcutLabel)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    Text(text.quickShortcutPresetsLabel)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    quickComboChip("⌘[ / ⌘]", edge: edge, reversed: reversed,
                                   neg: GlobalShortcut(keyCode: Int64(kVK_ANSI_LeftBracket), modifiers: .command),
                                   pos: GlobalShortcut(keyCode: Int64(kVK_ANSI_RightBracket), modifiers: .command))
                    quickComboChip("⌃⇧⇥ / ⌃⇥", edge: edge, reversed: reversed,
                                   neg: GlobalShortcut(keyCode: Int64(kVK_Tab), modifiers: [.control, .shift]),
                                   pos: GlobalShortcut(keyCode: Int64(kVK_Tab), modifiers: .control))
                    quickComboChip("⌘Z / ⇧⌘Z", edge: edge, reversed: reversed,
                                   neg: GlobalShortcut(keyCode: Int64(kVK_ANSI_Z), modifiers: .command),
                                   pos: GlobalShortcut(keyCode: Int64(kVK_ANSI_Z), modifiers: [.command, .shift]))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(text.quickShortcutPresetsLabel)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        quickComboChip("⌘[ / ⌘]", edge: edge, reversed: reversed,
                                       neg: GlobalShortcut(keyCode: Int64(kVK_ANSI_LeftBracket), modifiers: .command),
                                       pos: GlobalShortcut(keyCode: Int64(kVK_ANSI_RightBracket), modifiers: .command))
                        quickComboChip("⌃⇧⇥ / ⌃⇥", edge: edge, reversed: reversed,
                                       neg: GlobalShortcut(keyCode: Int64(kVK_Tab), modifiers: [.control, .shift]),
                                       pos: GlobalShortcut(keyCode: Int64(kVK_Tab), modifiers: .control))
                        quickComboChip("⌘Z / ⇧⌘Z", edge: edge, reversed: reversed,
                                       neg: GlobalShortcut(keyCode: Int64(kVK_ANSI_Z), modifiers: .command),
                                       pos: GlobalShortcut(keyCode: Int64(kVK_ANSI_Z), modifiers: [.command, .shift]))
                    }
                }
            }
        }
    }

    private func quickComboChip(_ title: String,
                                edge: TouchpadEdge,
                                reversed: Bool,
                                neg: GlobalShortcut,
                                pos: GlobalShortcut) -> some View {
        Button(title) {
            saveCustomShortcut(neg, slotKey: edge.customShortcutStorageKey(positive: reversed))
            saveCustomShortcut(pos, slotKey: edge.customShortcutStorageKey(positive: !reversed))
        }
        .buttonStyle(.bordered)
        .controlSize(.mini)
    }

    private func shortcutRecorderRow(edge: TouchpadEdge,
                                     physicalPositive: Bool,
                                     slotPositive: Bool,
                                     label: String) -> some View {
        let slotKey = edge.customShortcutStorageKey(positive: slotPositive)
        let saved = customShortcuts[slotKey]
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Image(systemName: physicalPositive ? edge.positiveDirectionSymbol : edge.negativeDirectionSymbol)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                Text(label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                ShortcutRecorderButton(
                    shortcut: saved ?? GlobalShortcut.keepAwakeDefault,
                    isEnabled: true,
                    waitingTitle: l10n.s.shortcutPressKeys,
                    requiresModifier: false,
                    emptyTitle: saved == nil ? text.setShortcutButton : nil,
                    clearAction: saved != nil ? { clearCustomShortcut(slotKey: slotKey) } : nil,
                    notCapturedAction: { setRecordError(l10n.s.shortcutNotCaptured, slotKey: slotKey) },
                    recordingChanged: { recording in
                        recordingSlotKey = recording ? slotKey : nil
                        if recording { setRecordError(nil, slotKey: slotKey) }
                    },
                    invalidAction: { setRecordError(l10n.s.shortcutInvalid, slotKey: slotKey) },
                    captureAction: { saveCustomShortcut($0, slotKey: slotKey) }
                )
                .id(slotKey)
                .frame(width: 130)
            }
            if let recordErrorMessage, recordErrorSlotKey == slotKey {
                Text(recordErrorMessage)
                    .font(.caption2)
                    .foregroundStyle(.orange)
            } else if recordingSlotKey == slotKey {
                Text(ShortcutRecordingCaption.text(l10n.s, canClear: saved != nil))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func macOSShortcutConfigurator(for edge: TouchpadEdge) -> some View {
        let reversed = isReversed(for: edge)
        let primaryKey = edge.payloadStorageKey(for: .macOSShortcut, positive: !reversed)
        let secondaryKey = edge.payloadStorageKey(for: .macOSShortcut, positive: reversed)
        return TouchpadMacOSShortcutConfigurator(
            edge: edge,
            strings: text,
            increaseLabel: text.increaseShortcutLabel,
            decreaseLabel: text.decreaseShortcutLabel,
            primaryInfo: MacOSShortcutInfo.decode(storageValue: actionPayloads[primaryKey]),
            secondaryInfo: MacOSShortcutInfo.decode(storageValue: actionPayloads[secondaryKey]),
            onSelectPrimary: { setPayload($0.storageValue, key: primaryKey) },
            onClearPrimary: { clearPayload(key: primaryKey) },
            onSelectSecondary: { setPayload($0.storageValue, key: secondaryKey) },
            onClearSecondary: { clearPayload(key: secondaryKey) }
        )
        .id(edge)
    }

    private func launchAppConfigurator(for edge: TouchpadEdge) -> some View {
        let reversed = isReversed(for: edge)
        return VStack(alignment: .leading, spacing: 8) {
            launchAppDirectionRow(edge: edge, physicalPositive: true, slotPositive: !reversed, label: text.increaseShortcutLabel)
            launchAppDirectionRow(edge: edge, physicalPositive: false, slotPositive: reversed, label: text.decreaseShortcutLabel)
        }
    }

    private func launchAppDirectionRow(edge: TouchpadEdge,
                                       physicalPositive: Bool,
                                       slotPositive: Bool,
                                       label: String) -> some View {
        let key = edge.payloadStorageKey(for: .launchApp, positive: slotPositive)
        let path = actionPayloads[key]
        let validatedURL = TouchpadControlConfig.validatedAppBundleURL(from: path)
        let display = validatedURL.map {
            FileManager.default.displayName(atPath: $0.path)
                .replacingOccurrences(of: ".app", with: "")
        }
        var seenBundlePaths = Set<String>()
        let runningApps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .filter { app in
                guard let path = app.bundleURL?.path else { return false }
                return seenBundlePaths.insert(path).inserted
            }
            .sorted { ($0.localizedName ?? "").localizedCaseInsensitiveCompare($1.localizedName ?? "") == .orderedAscending }

        return HStack(spacing: 8) {
            Image(systemName: physicalPositive ? edge.positiveDirectionSymbol : edge.negativeDirectionSymbol)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            if let validatedURL {
                Image(nsImage: NSWorkspace.shared.icon(forFile: validatedURL.path))
                    .resizable()
                    .frame(width: 16, height: 16)
            }
            Menu {
                if !physicalPositive {
                    Button(text.sameAsPrimaryOption) {
                        clearPayload(key: key)
                    }
                    Divider()
                }
                ForEach(runningApps, id: \.processIdentifier) { app in
                    if let bundleURL = app.bundleURL {
                        let name = app.localizedName ?? bundleURL.deletingPathExtension().lastPathComponent
                        Button {
                            setPayload(bundleURL.path, key: key)
                        } label: {
                            Text(path == bundleURL.path ? "\(name) ✓" : name)
                        }
                    }
                }
                if !runningApps.isEmpty { Divider() }
                Button {
                    chooseApplication(forKey: key)
                } label: {
                    Label(text.chooseAppButton, systemImage: "folder")
                }
                if path != nil {
                    Divider()
                    Button(text.clearButton, role: .destructive) {
                        clearPayload(key: key)
                    }
                }
            } label: {
                Text(display ?? (physicalPositive ? text.chooseAppButton : text.sameAsPrimaryOption))
                    .font(.caption)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .menuStyle(.borderedButton)
            .controlSize(.small)
            .frame(maxWidth: 210, alignment: .trailing)

            if path != nil {
                Button {
                    clearPayload(key: key)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(text.clearButton)
            }
        }
    }

    private func openURLConfigurator(for edge: TouchpadEdge) -> some View {
        let reversed = isReversed(for: edge)
        return VStack(alignment: .leading, spacing: 8) {
            openURLDirectionRow(edge: edge, physicalPositive: true, slotPositive: !reversed, label: text.increaseShortcutLabel)
            openURLDirectionRow(edge: edge, physicalPositive: false, slotPositive: reversed, label: text.decreaseShortcutLabel)
        }
    }

    private func openURLDirectionRow(edge: TouchpadEdge,
                                     physicalPositive: Bool,
                                     slotPositive: Bool,
                                     label: String) -> some View {
        let key = edge.payloadStorageKey(for: .openURL, positive: slotPositive)
        let current = urlDrafts[key] ?? actionPayloads[key] ?? ""
        let binding = Binding<String>(
            get: { urlDrafts[key] ?? actionPayloads[key] ?? "" },
            set: { newValue in
                urlDrafts[key] = newValue
                scheduleURLPayloadSync(newValue, key: key)
            }
        )
        let isValid = current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || TouchpadControlConfig.normalizedURLString(current) != nil

        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Image(systemName: physicalPositive ? edge.positiveDirectionSymbol : edge.negativeDirectionSymbol)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                Text(label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 85, alignment: .leading)
                    .layoutPriority(1)
                    .lineLimit(1)
                TextField(text.urlLabel,
                          text: binding,
                          prompt: Text(physicalPositive ? text.urlPlaceholder : text.sameAsPrimaryOption))
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)
                    .onSubmit {
                        commitURLPayload(key: key)
                    }
            }
            if !isValid {
                Text(text.urlInvalid)
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .padding(.leading, 105)
            }
        }
    }

    // MARK: - Tuning Controls

    private var tuningControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsChoiceRow(symbol: "hand.raised", title: text.fingerCountLabel,
                              selection: fingerCountBinding) {
                Text(text.oneFinger).tag(1)
                Text(text.twoFingers).tag(2)
            }
            Text(text.fingerCountCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, settingsRowTextInset)

            sensitivityControl

            SettingsRow(symbol: "rectangle.badge.checkmark",
                        title: text.showHUDLabel,
                        caption: text.showHUDCaption) {
                Toggle(text.showHUDLabel, isOn: $showHUD)
                    .labelsHidden()
                    .onChange(of: showHUD) { _, _ in
                        TouchpadControlService.shared.syncWithPreferences()
                    }
            }
        }
    }

    private var sensitivityControl: some View {
        let current = TouchpadControlConfig.sanitizedSensitivity(sensitivity)
        return sliderSettingRow(
            symbol: "gauge.with.dots.needle.67percent",
            title: text.sensitivityLabel,
            valueText: "\(current)%",
            caption: text.sensitivityCaption,
            value: sensitivityBinding,
            range: Double(TouchpadControlConfig.sensitivityRange.lowerBound)...Double(TouchpadControlConfig.sensitivityRange.upperBound),
            step: 5
        )
    }

    private func sliderSettingRow(symbol: String,
                                  title: String,
                                  valueText: String,
                                  caption: String,
                                  value: Binding<Double>,
                                  range: ClosedRange<Double>,
                                  step: Double) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 26, height: 26)
                .background(Color.accentColor.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(title)
                    Spacer()
                    Text(valueText)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Slider(value: value, in: range, step: step)
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Bindings & Persistence

    private var fingerCountBinding: Binding<Int> {
        Binding(
            get: { TouchpadControlConfig.sanitizedFingerCount(fingerCount) },
            set: { newValue in
                fingerCount = TouchpadControlConfig.sanitizedFingerCount(newValue)
                TouchpadControlService.shared.syncWithPreferences()
            }
        )
    }

    private func zone(for edge: TouchpadEdge) -> TouchpadEdgeZone {
        edgeZones[edge] ?? .default(depthPercent: TouchpadControlConfig.sanitizedEdgeWidthPercent(edgeWidthPercent))
    }

    private var hasCustomZones: Bool {
        TouchpadEdge.allCases.contains { !zone(for: $0).isDefault }
    }

    private func updateZone(_ updated: TouchpadEdgeZone, for edge: TouchpadEdge) {
        let sanitized = TouchpadEdgeZone(
            depthPercent: updated.depthPercent,
            startPercent: updated.startPercent,
            endPercent: updated.endPercent
        )
        guard edgeZones[edge] != sanitized else { return }
        edgeZones[edge] = sanitized
        persistEdgeZones()
    }

    private func resetZones() {
        edgeWidthPercent = TouchpadControlConfig.defaultEdgeWidth
        edgeZones = [:]
        UserDefaults.standard.removeObject(forKey: DefaultsKey.touchpadControlEdgeZones)
        TouchpadControlService.shared.syncWithPreferences()
    }

    private func persistEdgeZones() {
        UserDefaults.standard.set(
            TouchpadControlConfig.encodeEdgeZones(edgeZones),
            forKey: DefaultsKey.touchpadControlEdgeZones
        )
        TouchpadControlService.shared.syncWithPreferences()
    }

    private var sensitivityBinding: Binding<Double> {
        Binding(
            get: { Double(TouchpadControlConfig.sanitizedSensitivity(sensitivity)) },
            set: { newValue in
                sensitivity = TouchpadControlConfig.sanitizedSensitivity(Int(newValue.rounded()))
                TouchpadControlService.shared.syncWithPreferences()
            }
        )
    }

    private func action(for edge: TouchpadEdge) -> TouchpadEdgeAction {
        let raw: String
        switch edge {
        case .right: raw = rightActionRaw
        case .left: raw = leftActionRaw
        case .bottom: raw = bottomActionRaw
        case .top: raw = topActionRaw
        }
        return TouchpadEdgeAction(rawValue: raw) ?? edge.defaultAction
    }

    private func setAction(_ newAction: TouchpadEdgeAction, for edge: TouchpadEdge) {
        switch edge {
        case .right: rightActionRaw = newAction.rawValue
        case .left: leftActionRaw = newAction.rawValue
        case .bottom: bottomActionRaw = newAction.rawValue
        case .top: topActionRaw = newAction.rawValue
        }
        selectedEdge = edge
        TouchpadControlService.shared.syncWithPreferences()
    }

    private func isReversed(for edge: TouchpadEdge) -> Bool {
        switch edge {
        case .right: return rightReversed
        case .left: return leftReversed
        case .bottom: return bottomReversed
        case .top: return topReversed
        }
    }

    private func reversedBinding(for edge: TouchpadEdge) -> Binding<Bool> {
        Binding(
            get: { isReversed(for: edge) },
            set: { value in
                switch edge {
                case .right: rightReversed = value
                case .left: leftReversed = value
                case .bottom: bottomReversed = value
                case .top: topReversed = value
                }
                recordingSlotKey = nil
                recordErrorSlotKey = nil
                recordErrorMessage = nil
                TouchpadControlService.shared.syncWithPreferences()
            }
        )
    }

    private func assignMacOSShortcutDirectly(_ info: MacOSShortcutInfo, to edge: TouchpadEdge) {
        let reversed = isReversed(for: edge)
        let primaryKey = edge.payloadStorageKey(for: .macOSShortcut, positive: !reversed)
        let secondaryKey = edge.payloadStorageKey(for: .macOSShortcut, positive: reversed)
        actionPayloads[primaryKey] = info.storageValue
        actionPayloads.removeValue(forKey: secondaryKey)
        UserDefaults.standard.set(
            TouchpadControlConfig.decodeActionPayloads(actionPayloads),
            forKey: DefaultsKey.touchpadControlActionPayloads
        )
        setAction(.macOSShortcut, for: edge)
    }

    private func matchesPreset(_ preset: TouchpadControlPreset) -> Bool {
        let target = preset.edgeActions()
        return TouchpadEdge.allCases.allSatisfy { edge in
            action(for: edge) == target[edge] && !isReversed(for: edge)
        }
    }

    private func syncLocalMapsFromDefaults() {
        let latestShortcuts = TouchpadControlConfig.decodeCustomShortcuts(
            UserDefaults.standard.dictionary(forKey: DefaultsKey.touchpadControlCustomShortcuts) as? [String: String]
        )
        if latestShortcuts != customShortcuts {
            customShortcuts = latestShortcuts
        }
        let latestPayloads = TouchpadControlConfig.decodeActionPayloads(
            UserDefaults.standard.dictionary(forKey: DefaultsKey.touchpadControlActionPayloads) as? [String: String]
        )
        if latestPayloads != actionPayloads {
            actionPayloads = latestPayloads
            urlDrafts = urlDrafts.filter { urlSyncWorkItems[$0.key] != nil }
        }
        let latestZones = TouchpadControlConfig.decodeEdgeZones(
            UserDefaults.standard.dictionary(forKey: DefaultsKey.touchpadControlEdgeZones) as? [String: String]
        )
        if latestZones != edgeZones {
            edgeZones = latestZones
        }
    }

    private func scheduleURLPayloadSync(_ rawValue: String, key: String) {
        urlSyncWorkItems[key]?.cancel()
        let item = DispatchWorkItem { [rawValue, key] in
            urlSyncWorkItems.removeValue(forKey: key)
            let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                clearPayload(key: key)
            } else {
                setPayload(trimmed, key: key)
            }
        }
        urlSyncWorkItems[key] = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: item)
    }

    private func commitURLPayload(key: String) {
        urlSyncWorkItems.removeValue(forKey: key)?.cancel()
        guard let rawValue = urlDrafts.removeValue(forKey: key) else { return }
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            clearPayload(key: key)
        } else {
            setPayload(trimmed, key: key)
        }
    }

    private func flushPendingURLSync() {
        for item in urlSyncWorkItems.values { item.cancel() }
        urlSyncWorkItems.removeAll()
        guard !urlDrafts.isEmpty else { return }
        let drafts = urlDrafts
        urlDrafts = [:]
        var changed = false
        for (key, rawValue) in drafts {
            let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                if actionPayloads.removeValue(forKey: key) != nil { changed = true }
            } else if actionPayloads[key] != trimmed {
                actionPayloads[key] = trimmed
                changed = true
            }
        }
        if changed { persistActionPayloads() }
    }

    private func shortBadgeLabel(for edge: TouchpadEdge) -> String {
        let current = action(for: edge)
        let primaryFirst = !isReversed(for: edge)
        if current == .macOSShortcut {
            let primary = MacOSShortcutInfo.decode(
                storageValue: actionPayloads[edge.payloadStorageKey(for: .macOSShortcut, positive: primaryFirst)]
                    ?? actionPayloads[edge.payloadStorageKey(for: .macOSShortcut, positive: !primaryFirst)]
            )
            return primary?.name ?? current.title(in: text)
        }
        if current == .launchApp {
            let path = actionPayloads[edge.payloadStorageKey(for: .launchApp, positive: primaryFirst)]
                ?? actionPayloads[edge.payloadStorageKey(for: .launchApp, positive: !primaryFirst)]
            if let appURL = TouchpadControlConfig.validatedAppBundleURL(from: path) {
                return FileManager.default.displayName(atPath: appURL.path)
                    .replacingOccurrences(of: ".app", with: "")
            }
        }
        if current == .openURL {
            let raw = actionPayloads[edge.payloadStorageKey(for: .openURL, positive: primaryFirst)]
                ?? actionPayloads[edge.payloadStorageKey(for: .openURL, positive: !primaryFirst)]
            if let normalized = TouchpadControlConfig.normalizedURLString(raw),
               let host = URL(string: normalized)?.host {
                return host
            }
        }
        return current.title(in: text)
    }

    private func resolvedDirectionText(edge: TouchpadEdge,
                                       action: TouchpadEdgeAction,
                                       positive: Bool,
                                       fallback: String) -> String {
        let effectivePositive = isReversed(for: edge) ? !positive : positive
        if action == .customShortcut {
            let saved = customShortcuts[edge.customShortcutStorageKey(positive: effectivePositive)]
            return saved?.displayString ?? text.setShortcutButton
        }
        if action == .macOSShortcut {
            let val = actionPayloads[edge.payloadStorageKey(for: .macOSShortcut, positive: effectivePositive)]
                ?? actionPayloads[edge.payloadStorageKey(for: .macOSShortcut, positive: !effectivePositive)]
            return MacOSShortcutInfo.decode(storageValue: val)?.name ?? text.actionMacOSShortcut
        }
        if action == .launchApp {
            let val = actionPayloads[edge.payloadStorageKey(for: .launchApp, positive: effectivePositive)]
                ?? actionPayloads[edge.payloadStorageKey(for: .launchApp, positive: !effectivePositive)]
            if let val {
                return FileManager.default.displayName(atPath: (val as NSString).expandingTildeInPath)
                    .replacingOccurrences(of: ".app", with: "")
            }
            return text.chooseAppButton
        }
        if action == .openURL {
            let primaryKey = edge.payloadStorageKey(for: .openURL, positive: effectivePositive)
            let secondaryKey = edge.payloadStorageKey(for: .openURL, positive: !effectivePositive)
            let primaryVal = (urlDrafts[primaryKey] ?? actionPayloads[primaryKey])?.trimmingCharacters(in: .whitespacesAndNewlines)
            let secondaryVal = (urlDrafts[secondaryKey] ?? actionPayloads[secondaryKey])?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let primaryVal, !primaryVal.isEmpty { return primaryVal }
            if let secondaryVal, !secondaryVal.isEmpty { return secondaryVal }
            return text.urlPlaceholder
        }
        return fallback
    }

    private func chooseApplication(forKey key: String) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.keyWindow, window.isVisible {
            panel.beginSheetModal(for: window) { response in
                guard response == .OK, let url = panel.url else { return }
                setPayload(url.path, key: key)
            }
        } else if panel.runModal() == .OK, let url = panel.url {
            setPayload(url.path, key: key)
        }
    }

    private func setPayload(_ value: String, key: String) {
        actionPayloads[key] = value
        persistActionPayloads()
    }

    private func clearPayload(key: String) {
        actionPayloads.removeValue(forKey: key)
        persistActionPayloads()
    }

    private func persistActionPayloads() {
        UserDefaults.standard.set(
            TouchpadControlConfig.decodeActionPayloads(actionPayloads),
            forKey: DefaultsKey.touchpadControlActionPayloads
        )
        TouchpadControlService.shared.syncWithPreferences()
    }

    private func saveCustomShortcut(_ shortcut: GlobalShortcut, slotKey: String) {
        customShortcuts[slotKey] = shortcut
        persistCustomShortcuts()
        setRecordError(nil, slotKey: slotKey)
    }

    private func clearCustomShortcut(slotKey: String) {
        customShortcuts.removeValue(forKey: slotKey)
        persistCustomShortcuts()
        setRecordError(nil, slotKey: slotKey)
    }

    private func persistCustomShortcuts() {
        UserDefaults.standard.set(
            TouchpadControlConfig.encodeCustomShortcuts(customShortcuts),
            forKey: DefaultsKey.touchpadControlCustomShortcuts
        )
        TouchpadControlService.shared.syncWithPreferences()
    }

    private func setRecordError(_ message: String?, slotKey: String) {
        recordErrorMessage = message
        recordErrorSlotKey = message == nil ? nil : slotKey
    }

    private func applyPreset(_ preset: TouchpadControlPreset) {
        let map = preset.edgeActions()
        if let r = map[.right] { rightActionRaw = r.rawValue }
        if let l = map[.left] { leftActionRaw = l.rawValue }
        if let b = map[.bottom] { bottomActionRaw = b.rawValue }
        if let t = map[.top] { topActionRaw = t.rawValue }
        rightReversed = false
        leftReversed = false
        bottomReversed = false
        topReversed = false
        TouchpadControlService.shared.syncWithPreferences()
    }

    private func resetDefaults() {
        for item in urlSyncWorkItems.values { item.cancel() }
        urlSyncWorkItems.removeAll()
        urlDrafts = [:]
        recordingSlotKey = nil
        recordErrorSlotKey = nil
        recordErrorMessage = nil
        fingerCount = 1
        edgeWidthPercent = TouchpadControlConfig.defaultEdgeWidth
        edgeZones = [:]
        UserDefaults.standard.removeObject(forKey: DefaultsKey.touchpadControlEdgeZones)
        sensitivity = TouchpadControlConfig.defaultSensitivity
        showHUD = true
        applyPreset(.defaultMediaSpaces)
        customShortcuts = [:]
        actionPayloads = [:]
        persistCustomShortcuts()
        persistActionPayloads()
    }
}

/// Observes accessibility permission changes without coupling TouchpadControlSection
/// (or its open popovers) to background permission polling ticks.
private struct TouchpadAccessibilitySyncObserver: View {
    let enabled: Bool
    @ObservedObject private var permissions = Permissions.shared

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onChange(of: permissions.accessibility) { _, trusted in
                if enabled && trusted {
                    TouchpadControlService.shared.syncWithPreferences()
                    TouchpadControlService.shared.setReportingLiveTouch(true)
                }
            }
    }
}

/// Isolated status badge row so 30 Hz `liveTouch` updates never tear down open
/// action popovers or menus elsewhere in TouchpadControlSection.
private struct TouchpadStatusPillsView: View {
    let strings: TouchpadControlStrings

    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var service = TouchpadControlService.shared
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 6) {
            if !permissions.accessibility {
                Button {
                    permissions.requestAccessibility()
                } label: {
                    Label(strings.grantAccessibilityButton, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .controlSize(.small)
            } else if service.touchDeviceMissing {
                Label(strings.noTrackpad, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.orange.opacity(0.12), in: Capsule())
            } else if service.isRunning {
                Label(strings.activeNow, systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(PanelMetricColor.green(for: colorScheme))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(PanelMetricColor.green(for: colorScheme).opacity(0.12), in: Capsule())
            }

            if let touch = service.liveTouch, let active = touch.activeEdge {
                Text(String(format: strings.previewTouchingEdgeFormat, active.title(in: strings)))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.accentColor.opacity(0.12), in: Capsule())
            }
        }
    }
}

/// Searchable, non-dismissing popover Action Browser for selecting any edge
/// action, Custom Shortcut / App / URL automation, or live macOS Shortcut.
private struct TouchpadActionPickerPopover: View {
    private enum FilterScope: Hashable {
        case all
        case category(TouchpadActionCategory)
        case macOSShortcuts
    }

    let edge: TouchpadEdge
    let strings: TouchpadControlStrings
    let selectedAction: TouchpadEdgeAction
    let selectedMacOSShortcut: MacOSShortcutInfo?
    let onSelectAction: (TouchpadEdgeAction) -> Void
    let onSelectMacOSShortcut: (MacOSShortcutInfo) -> Void

    @ObservedObject private var shortcutsBridge = MacOSShortcutsBridge.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var searchText = ""
    @State private var scope: FilterScope = .all

    private var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func matchesQuery(_ candidates: String...) -> Bool {
        guard !trimmedQuery.isEmpty else { return true }
        return candidates.contains { $0.lowercased().contains(trimmedQuery) }
    }

    private var visibleShortcuts: [MacOSShortcutInfo] {
        shortcutsBridge.shortcuts.filter { item in
            matchesQuery(item.name, strings.macOSShortcutsMenuLabel)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Search field
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField(strings.searchActionsPlaceholder, text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.subheadline)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )

            // Category filter chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    filterChip(title: strings.allCategoriesLabel, symbol: nil, target: .all)
                    ForEach(TouchpadActionCategory.allCases.filter { $0 != .off && $0 != .automation }) { category in
                        filterChip(title: category.title(in: strings), symbol: category.symbolName, target: .category(category))
                    }
                    filterChip(
                        title: shortcutsBridge.shortcuts.isEmpty
                            ? strings.macOSShortcutsMenuLabel
                            : "\(strings.macOSShortcutsMenuLabel) (\(shortcutsBridge.shortcuts.count))",
                        symbol: "sparkles",
                        target: .macOSShortcuts
                    )
                    filterChip(
                        title: TouchpadActionCategory.automation.title(in: strings),
                        symbol: TouchpadActionCategory.automation.symbolName,
                        target: .category(.automation)
                    )
                }
            }

            Divider()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if scope == .all && matchesQuery(TouchpadEdgeAction.none.title(in: strings), "off", "disable") {
                        actionRow(.none)
                    }

                    ForEach(TouchpadActionCategory.allCases.filter { $0 != .off }) { category in
                        let showCategory = scope == .all || scope == .category(category)
                        if showCategory {
                            let items = category.actions.filter { item in
                                let dirs = item.directionLabels(in: strings, edge: edge)
                                return matchesQuery(
                                    item.title(in: strings),
                                    category.title(in: strings),
                                    dirs.negative,
                                    dirs.positive
                                )
                            }
                            if !items.isEmpty {
                                VStack(alignment: .leading, spacing: 3) {
                                    categoryHeader(title: category.title(in: strings), symbol: category.symbolName)
                                    ForEach(items) { item in
                                        actionRow(item)
                                    }
                                }
                            }
                        }
                    }

                    if scope == .macOSShortcuts
                        || (scope == .all && (trimmedQuery.isEmpty || !visibleShortcuts.isEmpty || shortcutsBridge.shortcuts.isEmpty)) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                categoryHeader(title: strings.macOSShortcutsMenuLabel, symbol: "sparkles")
                                Spacer()
                                Button {
                                    shortcutsBridge.refresh(force: true)
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.caption2)
                                }
                                .buttonStyle(.plain)
                                .help(strings.refreshShortcutsButton)
                                .disabled(shortcutsBridge.isRefreshing)

                                Button {
                                    shortcutsBridge.openShortcutsApp()
                                } label: {
                                    Image(systemName: "arrow.up.forward.app")
                                        .font(.caption2)
                                }
                                .buttonStyle(.plain)
                                .help(strings.openShortcutsAppButton)
                            }

                            if shortcutsBridge.isRefreshing && !shortcutsBridge.hasLoadedOnce {
                                HStack(spacing: 6) {
                                    ProgressView().controlSize(.small)
                                    Text("…")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 4)
                            } else if visibleShortcuts.isEmpty {
                                Text(strings.noMacOSShortcutsFound)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .padding(.vertical, 4)
                            } else {
                                ForEach(visibleShortcuts) { shortcut in
                                    macOSShortcutRow(shortcut)
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(maxHeight: 320)
        }
        .padding(12)
        .frame(width: 350)
        .onAppear {
            if !shortcutsBridge.hasLoadedOnce {
                shortcutsBridge.refresh()
            }
        }
        .onDisappear {
            searchText = ""
            scope = .all
        }
    }

    private func filterChip(title: String, symbol: String?, target: FilterScope) -> some View {
        let active = scope == target
        return Button {
            scope = target
        } label: {
            HStack(spacing: 4) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 10, weight: .semibold))
                }
                Text(title)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                active ? Color.accentColor : Color.secondary.opacity(colorScheme == .dark ? 0.16 : 0.10),
                in: Capsule()
            )
            .foregroundStyle(active ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }

    private func categoryHeader(title: String, symbol: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.caption2.weight(.semibold))
            Text(title)
                .font(.caption2.weight(.semibold))
                .textCase(.uppercase)
        }
        .foregroundStyle(.secondary)
        .padding(.top, 4)
        .padding(.horizontal, 4)
    }

    private func actionRow(_ item: TouchpadEdgeAction) -> some View {
        let selected = selectedAction == item
        let dirs = item.directionLabels(in: strings, edge: edge)
        return Button {
            onSelectAction(item)
        } label: {
            HStack(spacing: 9) {
                Image(systemName: item.symbolName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                    .frame(width: 22, height: 22)
                    .background(
                        (selected ? Color.accentColor : Color.secondary).opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title(in: strings))
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if item != .none && !dirs.negative.isEmpty && !dirs.positive.isEmpty {
                        Text("\(dirs.negative) / \(dirs.positive)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                selected ? Color.accentColor.opacity(0.14) : Color.clear,
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func macOSShortcutRow(_ shortcut: MacOSShortcutInfo) -> some View {
        let isSelected = selectedAction == .macOSShortcut && selectedMacOSShortcut != nil
            && ((!selectedMacOSShortcut!.id.isEmpty && selectedMacOSShortcut!.id == shortcut.id)
                || selectedMacOSShortcut!.name == shortcut.name)
        return Button {
            onSelectMacOSShortcut(shortcut)
        } label: {
            HStack(spacing: 9) {
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .frame(width: 22, height: 22)
                    .background(
                        (isSelected ? Color.accentColor : Color.secondary).opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
                Text(shortcut.name)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected ? Color.accentColor.opacity(0.14) : Color.clear,
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Isolated macOS Shortcuts picker section so background `shortcuts list`
/// refreshes only re-render this subsection, never tearing down other menus.
private struct TouchpadMacOSShortcutConfigurator: View {
    let edge: TouchpadEdge
    let strings: TouchpadControlStrings
    let increaseLabel: String
    let decreaseLabel: String
    let primaryInfo: MacOSShortcutInfo?
    let secondaryInfo: MacOSShortcutInfo?
    let onSelectPrimary: (MacOSShortcutInfo) -> Void
    let onClearPrimary: () -> Void
    let onSelectSecondary: (MacOSShortcutInfo) -> Void
    let onClearSecondary: () -> Void

    @ObservedObject private var shortcutsBridge = MacOSShortcutsBridge.shared
    @State private var showPrimaryPopover = false
    @State private var showSecondaryPopover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            directionRow(
                physicalPositive: true,
                label: increaseLabel,
                currentInfo: primaryInfo,
                allowClearToPrimary: false,
                isPresented: $showPrimaryPopover,
                onSelect: onSelectPrimary,
                onClear: onClearPrimary
            )
            directionRow(
                physicalPositive: false,
                label: decreaseLabel,
                currentInfo: secondaryInfo,
                allowClearToPrimary: true,
                isPresented: $showSecondaryPopover,
                onSelect: onSelectSecondary,
                onClear: onClearSecondary
            )

            HStack(spacing: 8) {
                Button {
                    shortcutsBridge.refresh(force: true)
                } label: {
                    Label(strings.refreshShortcutsButton, systemImage: "arrow.clockwise")
                        .font(.caption)
                }
                .controlSize(.small)
                .disabled(shortcutsBridge.isRefreshing)

                Button {
                    shortcutsBridge.openShortcutsApp()
                } label: {
                    Label(strings.openShortcutsAppButton, systemImage: "arrow.up.forward.app")
                        .font(.caption)
                }
                .controlSize(.small)

                if shortcutsBridge.isRefreshing {
                    ProgressView().controlSize(.small)
                }
            }

            if let error = shortcutsBridge.lastError, !error.isEmpty {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            } else if shortcutsBridge.hasLoadedOnce && shortcutsBridge.shortcuts.isEmpty {
                Text(strings.noMacOSShortcutsFound)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .onAppear {
            shortcutsBridge.refresh()
        }
    }

    private func directionRow(physicalPositive: Bool,
                              label: String,
                              currentInfo: MacOSShortcutInfo?,
                              allowClearToPrimary: Bool,
                              isPresented: Binding<Bool>,
                              onSelect: @escaping (MacOSShortcutInfo) -> Void,
                              onClear: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: physicalPositive ? edge.positiveDirectionSymbol : edge.negativeDirectionSymbol)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            Button {
                isPresented.wrappedValue.toggle()
            } label: {
                HStack(spacing: 4) {
                    Text(currentInfo?.name ?? (physicalPositive ? strings.setShortcutButton : strings.sameAsPrimaryOption))
                        .font(.caption)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .controlSize(.small)
            .popover(isPresented: isPresented, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    if allowClearToPrimary {
                        Button(strings.sameAsPrimaryOption) {
                            onClear()
                            isPresented.wrappedValue = false
                        }
                        .buttonStyle(.plain)
                        .font(.subheadline)
                        Divider()
                    }
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            if shortcutsBridge.shortcuts.isEmpty {
                                Text(strings.noMacOSShortcutsFound)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                ForEach(shortcutsBridge.shortcuts) { item in
                                    let isSelected = currentInfo != nil
                                        && ((!currentInfo!.id.isEmpty && currentInfo!.id == item.id)
                                            || currentInfo!.name == item.name)
                                    Button {
                                        onSelect(item)
                                        isPresented.wrappedValue = false
                                    } label: {
                                        HStack {
                                            Text(item.name)
                                                .font(.subheadline)
                                                .lineLimit(1)
                                            Spacer()
                                            if isSelected {
                                                Image(systemName: "checkmark")
                                                    .font(.caption.weight(.bold))
                                                    .foregroundStyle(Color.accentColor)
                                            }
                                        }
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 4)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 220)
                    if currentInfo != nil && !allowClearToPrimary {
                        Divider()
                        Button(strings.clearButton, role: .destructive) {
                            onClear()
                            isPresented.wrappedValue = false
                        }
                        .controlSize(.small)
                    }
                }
                .padding(10)
                .frame(width: 240)
            }
        }
    }
}

/// Interactive glass Force Touch trackpad visualizer with directly resizable
/// edge bars & corner spans, a top Reset Size control, and isolated live reticle.
private struct TrackpadEdgeDiagram: View {
    private enum HandleKind: Hashable {
        case depth
        case start
        case end
    }

    private struct DragBaseline: Equatable {
        let edge: TouchpadEdge
        let handle: HandleKind
        let zone: TouchpadEdgeZone
    }

    private struct HoveredHandle: Equatable {
        let edge: TouchpadEdge
        let handle: HandleKind
    }

    let zoneForEdge: (TouchpadEdge) -> TouchpadEdgeZone
    let onUpdateZone: (TouchpadEdge, TouchpadEdgeZone) -> Void
    let onResetZones: () -> Void
    let hasCustomZones: Bool
    let actionForEdge: (TouchpadEdge) -> TouchpadEdgeAction
    let isReversed: (TouchpadEdge) -> Bool
    let summaryForEdge: (TouchpadEdge) -> String
    @Binding var selectedEdge: TouchpadEdge
    let strings: TouchpadControlStrings

    @Environment(\.colorScheme) private var colorScheme
    @State private var dragBaseline: DragBaseline?
    @State private var hoveredHandle: HoveredHandle?

    var body: some View {
        let activeZone = zoneForEdge(selectedEdge)
        VStack(spacing: 8) {
            // Top bar right above the trackpad display: live size metrics + Reset size button
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: actionForEdge(selectedEdge).symbolName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    Text(selectedEdge.title(in: strings))
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
                Text(String(format: strings.edgeZoneMetricsFormat,
                            activeZone.depthPercent,
                            activeZone.startPercent,
                            activeZone.endPercent))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.secondary.opacity(0.10), in: Capsule())
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button {
                    dragBaseline = nil
                    hoveredHandle = nil
                    syncHandleCursor()
                    withAnimation(.easeInOut(duration: 0.16)) {
                        onResetZones()
                    }
                } label: {
                    Label(strings.resetSizeButton, systemImage: "arrow.counterclockwise")
                        .font(.caption2.weight(.medium))
                }
                .controlSize(.small)
                .disabled(!hasCustomZones)
            }
            .frame(maxWidth: 420)

            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: colorScheme == .dark
                                ? [Color(white: 0.14), Color(white: 0.09)]
                                : [Color(white: 0.96), Color(white: 0.90)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(Color.secondary.opacity(colorScheme == .dark ? 0.35 : 0.25), lineWidth: 1)
                    }
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.08), radius: 10, y: 3)

                GeometryReader { geometry in
                    let inset: CGFloat = 6
                    let cw = max(80, geometry.size.width - inset * 2)
                    let ch = max(80, geometry.size.height - inset * 2)
                    let canvasSize = CGSize(width: cw, height: ch)

                    ZStack(alignment: .topLeading) {
                        cornerBracket(top: true, left: true, in: geometry.size)
                        cornerBracket(top: true, left: false, in: geometry.size)
                        cornerBracket(top: false, left: true, in: geometry.size)
                        cornerBracket(top: false, left: false, in: geometry.size)

                        ForEach(TouchpadEdge.allCases) { edge in
                            resizableEdgeStrip(edge, inset: inset, canvasSize: canvasSize)
                        }

                        TrackpadLiveTouchOverlay(
                            inset: inset,
                            canvasSize: canvasSize,
                            selectedEdge: selectedEdge,
                            actionForEdge: actionForEdge,
                            summaryForEdge: summaryForEdge,
                            strings: strings
                        )
                    }
                    .coordinateSpace(name: "TrackpadCanvas")
                }
            }
            .frame(maxWidth: 420)
            .frame(height: 214)
        }
        .frame(maxWidth: .infinity)
    }

    private func cornerBracket(top: Bool, left: Bool, in size: CGSize) -> some View {
        let inset: CGFloat = 11
        let arm: CGFloat = 9
        let x: CGFloat = left ? inset : size.width - inset
        let y: CGFloat = top ? inset : size.height - inset
        let dx: CGFloat = left ? arm : -arm
        let dy: CGFloat = top ? arm : -arm
        return Path { path in
            path.move(to: CGPoint(x: x + dx, y: y))
            path.addLine(to: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x, y: y + dy))
        }
        .stroke(Color.secondary.opacity(0.32), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
        .allowsHitTesting(false)
    }

    private func barRect(for edge: TouchpadEdge,
                         zone: TouchpadEdgeZone,
                         inset: CGFloat,
                         canvasSize: CGSize) -> CGRect {
        let cw = canvasSize.width
        let ch = canvasSize.height
        switch edge {
        case .left:
            let barW = cw * CGFloat(zone.depthPercent) / 100.0
            let yTop = (1.0 - CGFloat(zone.endPercent) / 100.0) * ch
            let yBot = (1.0 - CGFloat(zone.startPercent) / 100.0) * ch
            return CGRect(x: inset, y: inset + yTop, width: max(18, barW), height: max(28, yBot - yTop))
        case .right:
            let barW = cw * CGFloat(zone.depthPercent) / 100.0
            let yTop = (1.0 - CGFloat(zone.endPercent) / 100.0) * ch
            let yBot = (1.0 - CGFloat(zone.startPercent) / 100.0) * ch
            return CGRect(x: inset + cw - max(18, barW), y: inset + yTop, width: max(18, barW), height: max(28, yBot - yTop))
        case .top:
            let barH = ch * CGFloat(zone.depthPercent) / 100.0
            let xLeft = CGFloat(zone.startPercent) / 100.0 * cw
            let xRight = CGFloat(zone.endPercent) / 100.0 * cw
            return CGRect(x: inset + xLeft, y: inset, width: max(36, xRight - xLeft), height: max(16, barH))
        case .bottom:
            let barH = ch * CGFloat(zone.depthPercent) / 100.0
            let xLeft = CGFloat(zone.startPercent) / 100.0 * cw
            let xRight = CGFloat(zone.endPercent) / 100.0 * cw
            return CGRect(x: inset + xLeft, y: inset + ch - max(16, barH), width: max(36, xRight - xLeft), height: max(16, barH))
        }
    }

    @ViewBuilder
    private func resizableEdgeStrip(_ edge: TouchpadEdge, inset: CGFloat, canvasSize: CGSize) -> some View {
        let zone = zoneForEdge(edge)
        let rect = barRect(for: edge, zone: zone, inset: inset, canvasSize: canvasSize)
        let action = actionForEdge(edge)
        let selected = selectedEdge == edge
        let reversed = isReversed(edge)
        let fill: Color = selected
            ? Color.accentColor.opacity(0.22)
            : (action == .none ? Color.secondary.opacity(0.09) : Color.accentColor.opacity(0.11))

        ZStack {
            // Selectable bar body
            Button {
                withAnimation(.easeInOut(duration: 0.14)) {
                    selectedEdge = edge
                }
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(fill)
                        .overlay {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(
                                    selected ? Color.accentColor : Color.secondary.opacity(0.22),
                                    lineWidth: selected ? 1.5 : 0.8
                                )
                        }

                    if edge.isVertical {
                        VStack(spacing: 3) {
                            Image(systemName: action.symbolName)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(action == .none ? Color.secondary : Color.accentColor)
                            if rect.width >= 72 {
                                Text(summaryForEdge(edge))
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                            }
                            HStack(spacing: 2) {
                                Image(systemName: edge.axisSymbol)
                                    .font(.system(size: 8, weight: .bold))
                                if reversed {
                                    Image(systemName: "arrow.triangle.2.circlepath")
                                        .font(.system(size: 8, weight: .bold))
                                }
                            }
                            .foregroundStyle(.secondary)
                        }
                        .padding(4)
                    } else {
                        HStack(spacing: 5) {
                            Image(systemName: action.symbolName)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(action == .none ? Color.secondary : Color.accentColor)
                            if rect.width >= 90 {
                                Text(summaryForEdge(edge))
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                            }
                            if reversed {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 6)
                    }
                }
                .frame(width: rect.width, height: rect.height)
            }
            .buttonStyle(.plain)
            .position(x: rect.midX, y: rect.midY)
            .help("\(edge.title(in: strings)): \(summaryForEdge(edge))")

            // Direct resize handles: center depth handle on every bar, plus
            // non-overlapping corner span handles on the selected bar.
            depthHandle(for: edge, rect: rect, selected: selected, canvasSize: canvasSize)
            if selected {
                spanHandle(for: edge, kind: .start, rect: rect, selected: selected, canvasSize: canvasSize)
                spanHandle(for: edge, kind: .end, rect: rect, selected: selected, canvasSize: canvasSize)
            }
        }
        .zIndex(selected ? 2 : 1)
        .onDisappear {
            dragBaseline = nil
            hoveredHandle = nil
            NSCursor.arrow.set()
        }
    }

    private func depthHandle(for edge: TouchpadEdge,
                             rect: CGRect,
                             selected: Bool,
                             canvasSize: CGSize) -> some View {
        let isVertical = edge.isVertical
        let pos: CGPoint = switch edge {
        case .left: CGPoint(x: rect.maxX, y: rect.midY)
        case .right: CGPoint(x: rect.minX, y: rect.midY)
        case .top: CGPoint(x: rect.midX, y: rect.maxY)
        case .bottom: CGPoint(x: rect.midX, y: rect.minY)
        }
        let hitW: CGFloat = isVertical ? 14 : max(24, rect.width * 0.5)
        let hitH: CGFloat = isVertical ? max(24, rect.height * 0.5) : 14
        let pillW: CGFloat = isVertical ? 4 : min(26, max(12, rect.width * 0.35))
        let pillH: CGFloat = isVertical ? min(26, max(12, rect.height * 0.35)) : 4

        return ZStack {
            Capsule()
                .fill(selected ? Color.accentColor : Color.secondary.opacity(0.45))
                .frame(width: pillW, height: pillH)
                .shadow(color: .black.opacity(0.18), radius: 1.5, y: 0.5)
        }
        .frame(width: hitW, height: hitH)
        .contentShape(Rectangle())
        .onHover { hovering in
            let current = HoveredHandle(edge: edge, handle: .depth)
            hoveredHandle = hovering ? current : (hoveredHandle == current ? nil : hoveredHandle)
            syncHandleCursor()
        }
        .position(pos)
        .gesture(
            DragGesture(minimumDistance: 2, coordinateSpace: .named("TrackpadCanvas"))
                .onChanged { value in
                    selectedEdge = edge
                    let baseline = beginOrReuseBaseline(edge: edge, handle: .depth)
                    syncHandleCursor()
                    let deltaDepth: Int
                    switch edge {
                    case .left:
                        deltaDepth = Int((value.translation.width / canvasSize.width * 100.0).rounded())
                    case .right:
                        deltaDepth = Int((-value.translation.width / canvasSize.width * 100.0).rounded())
                    case .top:
                        deltaDepth = Int((value.translation.height / canvasSize.height * 100.0).rounded())
                    case .bottom:
                        deltaDepth = Int((-value.translation.height / canvasSize.height * 100.0).rounded())
                    }
                    var next = baseline.zone
                    next.depthPercent = min(max(baseline.zone.depthPercent + deltaDepth,
                                                TouchpadEdgeZone.depthRange.lowerBound),
                                            TouchpadEdgeZone.depthRange.upperBound)
                    onUpdateZone(edge, next)
                }
                .onEnded { _ in
                    dragBaseline = nil
                    syncHandleCursor()
                }
        )
    }

    private func spanHandle(for edge: TouchpadEdge,
                            kind: HandleKind,
                            rect: CGRect,
                            selected: Bool,
                            canvasSize: CGSize) -> some View {
        let isVertical = edge.isVertical
        let pos: CGPoint
        switch edge {
        case .left, .right:
            pos = CGPoint(x: rect.midX, y: kind == .end ? rect.minY + 3 : rect.maxY - 3)
        case .top, .bottom:
            pos = CGPoint(x: kind == .start ? rect.minX + 3 : rect.maxX - 3, y: rect.midY)
        }
        let hitW: CGFloat = isVertical ? max(16, rect.width - 8) : 14
        let hitH: CGFloat = isVertical ? 14 : max(14, rect.height - 6)
        let pillW: CGFloat = isVertical ? min(18, max(8, rect.width * 0.45)) : 4
        let pillH: CGFloat = isVertical ? 4 : min(16, max(8, rect.height * 0.45))

        return ZStack {
            Capsule()
                .fill(selected ? Color.accentColor.opacity(0.92) : Color.secondary.opacity(0.32))
                .frame(width: pillW, height: pillH)
        }
        .frame(width: hitW, height: hitH)
        .contentShape(Rectangle())
        .onHover { hovering in
            let current = HoveredHandle(edge: edge, handle: kind)
            hoveredHandle = hovering ? current : (hoveredHandle == current ? nil : hoveredHandle)
            syncHandleCursor()
        }
        .position(pos)
        .gesture(
            DragGesture(minimumDistance: 2, coordinateSpace: .named("TrackpadCanvas"))
                .onChanged { value in
                    selectedEdge = edge
                    let baseline = beginOrReuseBaseline(edge: edge, handle: kind)
                    syncHandleCursor()
                    var next = baseline.zone
                    if isVertical {
                        // Normalized y=0 is bottom (maxY), y=1 is top (minY)
                        let deltaYPercent = Int((-value.translation.height / canvasSize.height * 100.0).rounded())
                        if kind == .start {
                            let maxStart = next.endPercent - TouchpadEdgeZone.spanMinLength
                            next.startPercent = min(max(baseline.zone.startPercent + deltaYPercent, 0), maxStart)
                        } else {
                            let minEnd = next.startPercent + TouchpadEdgeZone.spanMinLength
                            next.endPercent = min(max(baseline.zone.endPercent + deltaYPercent, minEnd), 100)
                        }
                    } else {
                        let deltaXPercent = Int((value.translation.width / canvasSize.width * 100.0).rounded())
                        if kind == .start {
                            let maxStart = next.endPercent - TouchpadEdgeZone.spanMinLength
                            next.startPercent = min(max(baseline.zone.startPercent + deltaXPercent, 0), maxStart)
                        } else {
                            let minEnd = next.startPercent + TouchpadEdgeZone.spanMinLength
                            next.endPercent = min(max(baseline.zone.endPercent + deltaXPercent, minEnd), 100)
                        }
                    }
                    onUpdateZone(edge, next)
                }
                .onEnded { _ in
                    dragBaseline = nil
                    syncHandleCursor()
                }
        )
    }

    private func syncHandleCursor() {
        let activeEdge: TouchpadEdge?
        let activeHandle: HandleKind?
        if let dragBaseline {
            activeEdge = dragBaseline.edge
            activeHandle = dragBaseline.handle
        } else if let hoveredHandle {
            activeEdge = hoveredHandle.edge
            activeHandle = hoveredHandle.handle
        } else {
            NSCursor.arrow.set()
            return
        }
        guard let edge = activeEdge, let handle = activeHandle else {
            NSCursor.arrow.set()
            return
        }
        let horizontalCursor = (handle == .depth && edge.isVertical) || (handle != .depth && edge.isHorizontal)
        (horizontalCursor ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).set()
    }

    private func beginOrReuseBaseline(edge: TouchpadEdge, handle: HandleKind) -> DragBaseline {
        if let existing = dragBaseline, existing.edge == edge, existing.handle == handle {
            return existing
        }
        let created = DragBaseline(edge: edge, handle: handle, zone: zoneForEdge(edge))
        dragBaseline = created
        return created
    }
}

/// Renders only the center live-status hub and live finger reticle so 30 Hz
/// touch tracking never invalidates draggable resize handles or parent menus.
private struct TrackpadLiveTouchOverlay: View {
    let inset: CGFloat
    let canvasSize: CGSize
    let selectedEdge: TouchpadEdge
    let actionForEdge: (TouchpadEdge) -> TouchpadEdgeAction
    let summaryForEdge: (TouchpadEdge) -> String
    let strings: TouchpadControlStrings

    @ObservedObject private var service = TouchpadControlService.shared

    var body: some View {
        let cw = canvasSize.width
        let ch = canvasSize.height
        let liveTouch = service.liveTouch
        let shownEdge = liveTouch?.activeEdge ?? selectedEdge
        let shownAction = actionForEdge(shownEdge)

        ZStack {
            VStack(spacing: 4) {
                Image(systemName: shownAction.symbolName)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(shownAction == .none ? Color.secondary : Color.accentColor)
                Text(summaryForEdge(shownEdge))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Image(systemName: shownEdge.axisSymbol)
                        .font(.system(size: 9, weight: .bold))
                    Text(shownEdge.title(in: strings))
                        .font(.caption2)
                }
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            .minimumScaleFactor(0.85)
            .frame(maxWidth: max(72, cw * 0.36))
            .position(x: inset + cw / 2, y: inset + ch / 2)

            if let touch = liveTouch {
                let px = inset + min(max(CGFloat(touch.x), 0), 1) * cw
                let py = inset + min(max(CGFloat(1.0 - touch.y), 0), 1) * ch
                ZStack {
                    Circle()
                        .fill((touch.activeEdge != nil ? Color.accentColor : Color.orange).opacity(0.24))
                        .frame(width: 26, height: 26)
                    Circle()
                        .fill(touch.activeEdge != nil ? Color.accentColor : Color.orange)
                        .frame(width: 12, height: 12)
                        .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
                        .shadow(radius: 2)
                }
                .position(x: px, y: py)
            }
        }
        .allowsHitTesting(false)
    }
}
