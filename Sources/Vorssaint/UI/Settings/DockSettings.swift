// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The Dock page: Dock Preview, Dock clicks and the window previews Dock
/// Preview shares with the switcher.
struct DockSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var features = FeatureRuntime.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var dockPreview = DockPreviewService.shared
    @AppStorage(DefaultsKey.dockPreviewEnabled) private var dockPreviewEnabled = false
    @AppStorage(DefaultsKey.dockPreviewAppScope) private var dockPreviewAppScope = DockPreviewAppFilter.Scope.all
    @AppStorage(DefaultsKey.dockPreviewCurrentSpaceOnly) private var dockPreviewCurrentSpaceOnly = false
    @AppStorage(DefaultsKey.dockPreviewBackgroundOpacity) private var dockPreviewBackgroundOpacity = 1.0
    @AppStorage(DefaultsKey.liquidGlassEnabled) private var liquidGlassEnabled = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @AppStorage(DefaultsKey.dockPreviewOpenDelay) private var dockPreviewOpenDelay = DockPreviewSupport.defaultOpenDelayMilliseconds
    @AppStorage(DefaultsKey.dockPreviewQuitAppOnClose) private var dockPreviewQuitAppOnClose = false
    @AppStorage(DefaultsKey.dockPreviewOrderByCreation) private var dockPreviewOrderByCreation = false
    @AppStorage(DefaultsKey.dockPreviewKeepDockVisible) private var dockPreviewKeepDockVisible = false
    @State private var dockPreviewMoreOptionsExpanded = false
    @AppStorage(DefaultsKey.dockClickMinimize) private var dockClickMinimize = false
    @AppStorage(DefaultsKey.dockClickHide) private var dockClickHide = false
    @AppStorage(DefaultsKey.dockClickCycleWindows) private var dockClickCycleWindows = false
    @AppStorage(DefaultsKey.spacesOrderEnabled) private var spacesOrderEnabled = false
    @ObservedObject private var instantSpaces = InstantSpacesService.shared
    @AppStorage(DefaultsKey.instantSpacesEnabled) private var instantSpacesEnabled = false
    @AppStorage(DefaultsKey.instantSpacesSpeed) private var instantSpacesSpeed = InstantSpacesSpeed.default.rawValue
    @AppStorage(DefaultsKey.instantSpacesTrackpad) private var instantSpacesTrackpad = false

    private var pages: SettingsPageStrings { FeatureStrings.settingsPages(l10n.language) }
    private var dockPreviewEngaged: Bool { dockPreviewEnabled && AppFeature.dockPreview.isAvailable }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(pages.dockTitle).font(.title2.bold())
                    Text(pages.dockDescription)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if AppFeature.dockPreview.isAvailable {
                    dockPreviewCard
                        .settingsSectionAnchor(.dock, cornerRadius: 16)
                }
                // Clicking a Dock icon is its own installable feature in the
                // hub, so it gets its own card here.
                if AppFeature.dockClick.isAvailable {
                    dockClickCard
                        .settingsSectionAnchor(.dockClick, cornerRadius: 16)
                }
                if AppFeature.spacesOrder.isAvailable {
                    spacesOrderCard
                        .settingsSectionAnchor(.spacesOrder, cornerRadius: 16)
                }
                if AppFeature.instantSpaces.isAvailable {
                    instantSpacesCard
                        .settingsSectionAnchor(.instantSpaces, cornerRadius: 16)
                }
                if AppFeature.dockPreview.isAvailable {
                    WindowPreviewsCard(sizeKey: DefaultsKey.previewSize,
                                       excludedAppsKey: DefaultsKey.windowPreviewExcludedApps)
                }
                if needsAccessibility, !permissions.accessibility {
                    SettingsCard(title: l10n.s.permissionRequired) {
                        PermissionRow(kind: .accessibility)
                    }
                }
                if dockPreviewEngaged, !permissions.screenRecording {
                    SettingsCard {
                        PermissionRow(kind: .screenRecording)
                    }
                }
            }
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            .padding(22)
        }
        .toggleStyle(.switch)
    }

    private var dockPreviewCard: some View {
        SettingsCard(title: l10n.s.dockPreviewName) {
            SettingsRow(symbol: "dock.rectangle", title: l10n.s.dockPreviewEnable, caption: dockPreviewCaption) {
                Toggle(l10n.s.dockPreviewEnable, isOn: $dockPreviewEnabled)
                    .labelsHidden()
                    .onChange(of: dockPreviewEnabled) { _, _ in
                        DockPreviewService.shared.syncWithPreferences()
                    }
            }
            if dockPreviewEnabled {
                dockPreviewAppRules
                SettingsRow(symbol: "rectangle.3.group", title: l10n.s.switcherCurrentSpaceOnly,
                            caption: l10n.s.dockPreviewCurrentSpaceOnlyCaption) {
                    Toggle(l10n.s.switcherCurrentSpaceOnly, isOn: $dockPreviewCurrentSpaceOnly)
                        .labelsHidden()
                        .onChange(of: dockPreviewCurrentSpaceOnly) { _, _ in
                            DockPreviewService.shared.syncWithPreferences()
                        }
                }
                SettingsRow(symbol: "timer", title: l10n.s.dockPreviewOpenDelay,
                            caption: l10n.s.dockPreviewOpenDelayCaption) {
                    HStack(spacing: 6) {
                        TextField("", value: dockPreviewOpenDelayBinding,
                                  formatter: Self.dockPreviewOpenDelayFormatter)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 64)
                        Stepper("", value: dockPreviewOpenDelayBinding,
                                in: DockPreviewSupport.openDelayMillisecondsRange,
                                step: 50)
                            .labelsHidden()
                        Text(verbatim: "ms")
                            .foregroundStyle(.secondary)
                    }
                }
                SettingsRow(symbol: "circle.lefthalf.filled", title: l10n.s.dockPreviewBackgroundOpacity,
                            caption: dockPreviewBackgroundIsGlass
                                ? l10n.s.dockPreviewBackgroundOpacityGlassCaption
                                : l10n.s.dockPreviewBackgroundOpacityCaption) {
                    HStack(spacing: 8) {
                        Slider(value: dockPreviewBackgroundOpacityBinding,
                               in: DockPreviewSupport.backgroundOpacityRange,
                               step: 0.05)
                            .frame(width: 140)
                        Text("\(dockPreviewBackgroundOpacityPercent)%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .trailing)
                    }
                    .disabled(dockPreviewBackgroundIsGlass)
                }
                SettingsRow(symbol: "xmark.circle", title: l10n.s.dockPreviewQuitAppOnClose,
                            caption: l10n.s.dockPreviewQuitAppOnCloseCaption) {
                    Toggle(l10n.s.dockPreviewQuitAppOnClose, isOn: $dockPreviewQuitAppOnClose).labelsHidden()
                }
                DisclosureGroup(isExpanded: $dockPreviewMoreOptionsExpanded) {
                    SettingsRow(symbol: "dock.rectangle", title: l10n.s.dockPreviewKeepDockVisible,
                                caption: l10n.s.dockPreviewKeepDockVisibleCaption) {
                        Toggle(l10n.s.dockPreviewKeepDockVisible, isOn: $dockPreviewKeepDockVisible)
                            .labelsHidden()
                            .disabled(!DockAutohideHold.isSupported && !dockPreviewKeepDockVisible)
                            .onChange(of: dockPreviewKeepDockVisible) { _, _ in
                                dockPreview.syncWithPreferences()
                            }
                    }
                    .padding(.top, 6)
                    SettingsRow(symbol: "clock.arrow.circlepath", title: l10n.s.dockPreviewOrderByCreation,
                                caption: l10n.s.dockPreviewOrderByCreationCaption) {
                        Toggle(l10n.s.dockPreviewOrderByCreation, isOn: $dockPreviewOrderByCreation).labelsHidden()
                    }
                } label: {
                    Text(FeatureStrings.recorder(l10n.language).moreOptions)
                        .font(.subheadline.weight(.medium))
                }
            }
        }
    }

    @ViewBuilder
    private var dockPreviewAppRules: some View {
        let labels = FeatureStrings.quitProtection(l10n.language)
        let previews = FeatureStrings.windowPreviewExclusions(l10n.language)
        SettingsRow(symbol: "app.dashed", title: labels.appScope) {
            Picker(labels.appScope, selection: Binding(
                get: { dockPreviewAppScope },
                set: { scope in
                    dockPreviewAppScope = scope
                    dockPreview.syncWithPreferences()
                }
            )) {
                Text(labels.allApps).tag(DockPreviewAppFilter.Scope.all)
                Text(labels.selectedOnly).tag(DockPreviewAppFilter.Scope.selectedOnly)
                Text(labels.allExceptSelected).tag(DockPreviewAppFilter.Scope.allExceptSelected)
            }
            .labelsHidden()
            .fixedSize()
        }
        if dockPreviewAppScope != .all {
            let apps = Array(dockPreview.appFilter.bundleIDs)
            AppBundleList(title: labels.exceptions,
                          caption: previews.dockAppScopeCaption,
                          addTitle: previews.addButton,
                          removeLabel: previews.removeButton,
                          bundleIDs: apps,
                          reachesEveryApp: true,
                          onAdd: { selectPreviewApp($0, selected: true) },
                          onRemove: { selectPreviewApp($0, selected: false) })
                .padding(.leading, settingsRowTextInset)
        }
    }

    private func selectPreviewApp(_ bundleID: String, selected: Bool) {
        DockPreviewAppFilter.setSelected(selected, bundleID: bundleID)
        dockPreview.syncWithPreferences()
    }

    private var dockClickCard: some View {
        SettingsCard(title: FeatureStrings.hub(l10n.language).titleDockClick) {
            SettingsRow(symbol: "dock.arrow.down.rectangle", title: l10n.s.dockClickMinimize,
                        caption: l10n.s.dockClickMinimizeCaption) {
                Toggle(l10n.s.dockClickMinimize, isOn: $dockClickMinimize)
                    .labelsHidden()
                    .onChange(of: dockClickMinimize) { _, enabled in
                        if enabled { dockClickHide = false }
                        DockClickService.shared.syncWithPreferences()
                    }
            }
            SettingsRow(symbol: "eye.slash", title: l10n.s.dockClickHide, caption: l10n.s.dockClickHideCaption) {
                Toggle(l10n.s.dockClickHide, isOn: $dockClickHide)
                    .labelsHidden()
                    .onChange(of: dockClickHide) { _, enabled in
                        if enabled { dockClickMinimize = false }
                        DockClickService.shared.syncWithPreferences()
                    }
            }
            SettingsRow(symbol: "arrow.triangle.2.circlepath", title: l10n.s.dockClickCycleWindows,
                        caption: l10n.s.dockClickCycleWindowsCaption) {
                Toggle(l10n.s.dockClickCycleWindows, isOn: $dockClickCycleWindows)
                    .labelsHidden()
                    .onChange(of: dockClickCycleWindows) { _, _ in
                        DockClickService.shared.syncWithPreferences()
                    }
            }
        }
    }

    private var spacesOrderCard: some View {
        SettingsCard {
            SettingsRow(symbol: AppFeature.spacesOrder.symbolName, title: l10n.s.spacesOrderName,
                        caption: l10n.s.spacesOrderCaption) {
                Toggle(l10n.s.spacesOrderName, isOn: $spacesOrderEnabled)
                    .labelsHidden()
                    .onChange(of: spacesOrderEnabled) { _, _ in
                        SpacesOrderHold.shared.syncWithPreferences()
                    }
            }
        }
    }

    private var instantSpacesCard: some View {
        let text = FeatureStrings.instantSpaces(l10n.language)
        return SettingsCard {
            SettingsRow(symbol: AppFeature.instantSpaces.symbolName, title: text.title,
                        caption: instantSpacesCaption(text)) {
                Toggle(text.title, isOn: $instantSpacesEnabled)
                    .labelsHidden()
                    .onChange(of: instantSpacesEnabled) { _, _ in
                        InstantSpacesService.shared.syncWithPreferences()
                    }
            }
            SettingsRow(symbol: "gauge.with.dots.needle.67percent", title: text.speedLabel, caption: nil) {
                Picker(text.speedLabel, selection: instantSpacesSpeedBinding) {
                    ForEach(InstantSpacesSpeed.allCases) { speed in
                        Text(text.speedName(speed)).tag(speed)
                    }
                }
                .labelsHidden()
                .fixedSize()
            }
            .disabled(!instantSpacesEnabled)
            SettingsRow(symbol: "hand.draw", title: text.trackpadTitle, caption: text.trackpadCaption) {
                Toggle(text.trackpadTitle, isOn: $instantSpacesTrackpad)
                    .labelsHidden()
                    .onChange(of: instantSpacesTrackpad) { _, _ in
                        InstantSpacesService.shared.syncWithPreferences()
                    }
            }
            .disabled(!instantSpacesEnabled)
        }
    }

    /// Writing through the sanitized value keeps an unknown stored speed from
    /// leaving the picker with nothing selected.
    private var instantSpacesSpeedBinding: Binding<InstantSpacesSpeed> {
        Binding(
            get: { InstantSpacesSpeed.sanitized(instantSpacesSpeed) },
            set: {
                instantSpacesSpeed = $0.rawValue
                InstantSpacesService.shared.syncWithPreferences()
            })
    }

    private func instantSpacesCaption(_ text: InstantSpacesStrings) -> String {
        guard instantSpacesEnabled else { return text.caption }
        if !permissions.accessibility { return "\(l10n.s.permissionRequired): \(l10n.s.permissionAccessibility)" }
        if instantSpaces.isRunning, instantSpaces.answeredShortcutCount == 0 { return text.noShortcuts }
        return text.shortcutsNote
    }

    // MARK: - State

    /// Dock Preview and every Dock click action work through Accessibility;
    /// the catalog knows which of them are on right now.
    private var needsAccessibility: Bool {
        FeatureVisibilitySupport.isPermissionNeeded(
            on: .dock, activeFeatures: AppFeature.activeFeatures(using: .accessibility))
    }

    private var dockPreviewCaption: String {
        guard dockPreviewEnabled else { return l10n.s.dockPreviewEnableCaption }
        if !permissions.accessibility { return "\(l10n.s.permissionRequired): \(l10n.s.permissionAccessibility)" }
        if !permissions.screenRecording { return "\(l10n.s.permissionRequired): \(l10n.s.permissionScreenRecording)" }
        switch dockPreview.blockedReason {
        case .dockUnavailable: return l10n.s.dockPreviewDockUnavailable
        default:
            return l10n.s.dockPreviewEnableCaption
        }
    }

    /// The slider only fades the classic material. Liquid Glass takes its
    /// transparency from System Settings, so the slider has nothing to change.
    private var dockPreviewBackgroundIsGlass: Bool {
        HUDBackdrop.drawsLiquidGlass(enabled: liquidGlassEnabled, reduceTransparency: reduceTransparency)
    }

    private var dockPreviewBackgroundOpacityBinding: Binding<Double> {
        Binding(
            get: { DockPreviewSupport.sanitizedBackgroundOpacity(dockPreviewBackgroundOpacity) },
            set: { dockPreviewBackgroundOpacity = DockPreviewSupport.sanitizedBackgroundOpacity($0) }
        )
    }

    private var dockPreviewBackgroundOpacityPercent: Int {
        Int((DockPreviewSupport.sanitizedBackgroundOpacity(dockPreviewBackgroundOpacity) * 100).rounded())
    }

    private var dockPreviewOpenDelayBinding: Binding<Int> {
        Binding(
            get: { DockPreviewSupport.sanitizedOpenDelay(milliseconds: dockPreviewOpenDelay) },
            set: { dockPreviewOpenDelay = DockPreviewSupport.sanitizedOpenDelay(milliseconds: $0) }
        )
    }

    /// Bounded here as well as in the binding: the field rejects an out-of-range
    /// number as it is typed rather than silently snapping it afterwards.
    private static let dockPreviewOpenDelayFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .none
        formatter.minimum = NSNumber(value: DockPreviewSupport.openDelayMillisecondsRange.lowerBound)
        formatter.maximum = NSNumber(value: DockPreviewSupport.openDelayMillisecondsRange.upperBound)
        formatter.usesGroupingSeparator = false
        return formatter
    }()
}

