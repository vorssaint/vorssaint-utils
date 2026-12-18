// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Dedicated Settings page for hiding menu bar icons.
struct MenuBarHideSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var service = MenuBarHideService.shared

    @AppStorage(DefaultsKey.menuBarHideEnabled) private var enabled = false
    @AppStorage(DefaultsKey.menuBarHideAutoHideSeconds) private var autoHideSeconds = 0
    @AppStorage(DefaultsKey.menuBarHideToggleShortcut) private var shortcutRaw = ""
    @AppStorage(DefaultsKey.menuBarHideRevealOnScroll) private var revealOnScroll = false
    @AppStorage(DefaultsKey.menuBarHideRevealOnEmptyClick) private var revealOnEmptyClick = false
    @AppStorage(DefaultsKey.menuBarHideRevealOnShake) private var revealOnShake = false
    @AppStorage(DefaultsKey.menuBarHideArrowStyle) private var arrowStyleRaw = MenuBarHideArrowStyle.chevron.rawValue
    @AppStorage(DefaultsKey.menuBarHideStealthArrow) private var stealthArrow = false
    @AppStorage(DefaultsKey.menuBarHideShowOnCapture) private var showOnCapture = true
    @AppStorage(DefaultsKey.menuBarHidePresentationAutoMirror) private var presentationAutoMirror = false
    @AppStorage(DefaultsKey.menuBarHidePresentationSensitiveApps) private var sensitiveAppsRaw = ""

    @State private var shortcutRecording = false
    @State private var shortcutInvalid = false

    private var text: MenuBarHideStrings { FeatureStrings.menuBarHide(l10n.language) }

    private var arrowStyle: MenuBarHideArrowStyle {
        MenuBarHideArrowStyle.sanitized(arrowStyleRaw)
    }

    private var currentShortcut: GlobalShortcut {
        GlobalShortcut(storageValue: shortcutRaw) ?? GlobalShortcut(keyCode: 0, modifiers: [])
    }

    private var sensitiveBundles: [String] {
        MenuBarHideSupport.parseBundleSet(sensitiveAppsRaw).sorted()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                mainCard
                if enabled {
                    behaviorCard
                    revealCard
                    appearanceCard
                    if service.usesNativeHiding {
                        presentationCard
                        privacyCard
                    }
                }
            }
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            .padding(22)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text.title).font(.title2.bold())
            Text(service.usesNativeHiding ? text.subtitleNative : text.subtitleLegacy)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private var mainCard: some View {
        SettingsCard {
            SettingsRow(
                symbol: "eye.slash.circle",
                title: text.enableTitle,
                caption: service.usesNativeHiding ? text.enableCaptionNative : text.enableCaptionLegacy
            ) {
                Toggle(text.enableTitle, isOn: $enabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .onChange(of: enabled) { _, _ in
                        service.syncWithPreferences()
                    }
            }
            if enabled {
                Divider()
                HStack(spacing: 10) {
                    Button(service.isCollapsed ? text.showHiddenIconsButton : text.hideIconsButton) {
                        service.toggle()
                    }
                    Spacer()
                    Text(service.isPresenting ? text.statusPresenting : (service.isCollapsed ? text.statusHidden : text.statusExpanded))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.leading, settingsRowTextInset)
            }
            if let notice = service.statusNotice {
                Text(notice)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, settingsRowTextInset)
            }
        }
    }

    private var behaviorCard: some View {
        SettingsCard(title: text.behaviorSection) {
            SettingsRow(
                symbol: "timer",
                title: text.autoHideTitle,
                caption: text.autoHideCaption
            ) {
                Picker(text.autoHideTitle, selection: $autoHideSeconds) {
                    ForEach(MenuBarHideAutoHideChoice.allCases) { choice in
                        Text(choice.title(text)).tag(choice.rawValue)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 165)
                .onChange(of: autoHideSeconds) { _, _ in
                    service.syncWithPreferences()
                }
            }
            Divider()
            SettingsRow(
                symbol: "keyboard",
                title: text.shortcutTitle,
                caption: shortcutRecording
                    ? text.shortcutRecordingCaption
                    : (shortcutInvalid ? text.shortcutInvalidCaption : text.shortcutCaption)
            ) {
                HStack(spacing: 6) {
                    ShortcutRecorderButton(
                        shortcut: currentShortcut,
                        isEnabled: true,
                        waitingTitle: text.shortcutWaiting,
                        emptyTitle: shortcutRaw.isEmpty ? text.shortcutEmpty : nil,
                        clearAction: {
                            shortcutRaw = ""
                            shortcutInvalid = false
                            service.syncWithPreferences()
                        },
                        recordingChanged: { recording in
                            shortcutRecording = recording
                            if recording { shortcutInvalid = false }
                        },
                        invalidAction: {
                            shortcutInvalid = true
                        },
                        captureAction: { recorded in
                            shortcutRaw = recorded.storageValue
                            shortcutInvalid = false
                            service.syncWithPreferences()
                        }
                    )
                    .frame(width: 145)
                    if !shortcutRaw.isEmpty {
                        Button {
                            shortcutRaw = ""
                            shortcutInvalid = false
                            service.syncWithPreferences()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help(text.shortcutClear)
                    }
                }
            }
        }
    }

    private var revealCard: some View {
        SettingsCard(title: text.revealSection) {
            SettingsRow(
                symbol: "arrow.up.and.down",
                title: text.revealScrollTitle,
                caption: text.revealScrollCaption
            ) {
                Toggle(text.revealScrollTitle, isOn: $revealOnScroll)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .onChange(of: revealOnScroll) { _, _ in
                        service.syncWithPreferences()
                    }
            }
            Divider()
            SettingsRow(
                symbol: "cursorarrow.click",
                title: text.revealClickTitle,
                caption: text.revealClickCaption
            ) {
                Toggle(text.revealClickTitle, isOn: $revealOnEmptyClick)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .onChange(of: revealOnEmptyClick) { _, _ in
                        service.syncWithPreferences()
                    }
            }
            Divider()
            SettingsRow(
                symbol: "hand.wave",
                title: text.revealShakeTitle,
                caption: text.revealShakeCaption
            ) {
                Toggle(text.revealShakeTitle, isOn: $revealOnShake)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .onChange(of: revealOnShake) { _, _ in
                        service.syncWithPreferences()
                    }
            }
        }
    }

    private var appearanceCard: some View {
        SettingsCard(title: text.appearanceSection) {
            HStack(spacing: 10) {
                ForEach(MenuBarHideArrowStyle.allCases) { style in
                    ArrowStyleTileView(
                        style: style,
                        title: style.title(text),
                        selected: arrowStyle == style
                    ) {
                        arrowStyleRaw = style.rawValue
                        service.syncWithPreferences()
                    }
                }
            }
            Text(text.stylePreviewCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
            Divider()
            SettingsRow(
                symbol: "circle.lefthalf.filled",
                title: text.stealthTitle,
                caption: text.stealthCaption
            ) {
                Toggle(text.stealthTitle, isOn: $stealthArrow)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .onChange(of: stealthArrow) { _, _ in
                        service.syncWithPreferences()
                    }
            }
        }
    }

    private var presentationCard: some View {
        SettingsCard(title: text.presentationSection) {
            SettingsRow(
                symbol: "play.tv",
                title: text.presentationTitle,
                caption: text.presentationCaption
            ) {
                Button(service.isPresenting ? text.stopPresentingButton : text.startPresentingButton) {
                    service.togglePresentationMode()
                }
            }
            Divider()
            SettingsRow(
                symbol: "rectangle.on.rectangle",
                title: text.presentationAutoTitle,
                caption: text.presentationAutoCaption
            ) {
                Toggle(text.presentationAutoTitle, isOn: $presentationAutoMirror)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .onChange(of: presentationAutoMirror) { _, _ in
                        service.syncWithPreferences()
                    }
            }
            Divider()
            AppBundleList(
                title: text.sensitiveAppsTitle,
                caption: text.sensitiveAppsCaption,
                addTitle: text.sensitiveAppsAdd,
                removeLabel: text.sensitiveAppsRemove,
                bundleIDs: sensitiveBundles,
                reachesEveryApp: true,
                onAdd: { addSensitiveBundle($0) },
                onRemove: { removeSensitiveBundle($0) },
                accessory: { _ in EmptyView() }
            )
        }
    }

    private var privacyCard: some View {
        SettingsCard(title: text.privacySection) {
            SettingsRow(
                symbol: "accessibility",
                title: text.accessibilityTitle,
                caption: permissions.accessibility ? text.accessibilityGrantedCaption : text.accessibilityRequiredCaption
            ) {
                if permissions.accessibility {
                    Text(text.accessibilityGrantedLabel)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    Button(text.accessibilityGrantButton) {
                        permissions.requestAccessibility()
                    }
                }
            }
            Divider()
            SettingsRow(
                symbol: "mic.badge.plus",
                title: text.captureTitle,
                caption: text.captureCaption
            ) {
                Toggle(text.captureTitle, isOn: $showOnCapture)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .onChange(of: showOnCapture) { _, _ in
                        service.syncWithPreferences()
                    }
            }
        }
    }

    private func addSensitiveBundle(_ bundle: String) {
        var set = MenuBarHideSupport.parseBundleSet(sensitiveAppsRaw)
        set.insert(bundle)
        sensitiveAppsRaw = MenuBarHideSupport.encodeBundleSet(set)
    }

    private func removeSensitiveBundle(_ bundle: String) {
        var set = MenuBarHideSupport.parseBundleSet(sensitiveAppsRaw)
        set.remove(bundle)
        sensitiveAppsRaw = MenuBarHideSupport.encodeBundleSet(set)
    }
}

/// Visual preview tile for each arrow style (collapsed then expanded).
private struct ArrowStyleTileView: View {
    let style: MenuBarHideArrowStyle
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                HStack(spacing: 12) {
                    Image(systemName: style.symbolName(isCollapsed: true, isLTR: true))
                    Image(systemName: style.symbolName(isCollapsed: false, isLTR: true))
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity)
                .frame(height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.secondary.opacity(0.12))
                )
                Text(title)
                    .font(.caption.weight(selected ? .semibold : .regular))
                    .foregroundStyle(.primary)
            }
            .padding(8)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(0.10) : Color.secondary.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor : Color.secondary.opacity(0.18),
                                  lineWidth: selected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }
}
