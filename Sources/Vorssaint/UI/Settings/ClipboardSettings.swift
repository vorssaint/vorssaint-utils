// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct ClipboardSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var features = FeatureRuntime.shared
    @ObservedObject private var history = ClipboardHistoryService.shared
    @ObservedObject private var pastePlain = PastePlainService.shared
    @ObservedObject private var permissions = Permissions.shared
    @State private var clearingIDs: [UUID: Date]?
    @AppStorage(DefaultsKey.pastePlainEnabled) private var pastePlainEnabled = false
    @AppStorage(DefaultsKey.clipboardHistoryEnabled) private var enabled = false
    @AppStorage(DefaultsKey.clipboardHistoryLimit) private var limit = 50
    @AppStorage(DefaultsKey.clipboardHistoryRetentionDays) private var retentionDays = 0
    @AppStorage(DefaultsKey.clipboardHistoryFilterSensitiveText) private var skipSensitive = false
    @AppStorage(DefaultsKey.clipboardHistoryIncludeImagesFiles) private var includeImagesFiles = true
    @AppStorage(DefaultsKey.clipboardHistoryShortcutEnabled) private var shortcutEnabled = true
    @AppStorage(DefaultsKey.clipboardHistoryShowSourceAppIcons) private var showSourceAppIcons = false
    @AppStorage(DefaultsKey.clipboardHistoryPasteOnSelect) private var pasteOnSelect = true
    @AppStorage(DefaultsKey.clipboardHistoryLayout) private var historyLayout = ClipboardHistoryLayout.list
    @AppStorage(DefaultsKey.clipboardHistoryMenuBarPreview) private var menuBarPreview = false
    @AppStorage(DefaultsKey.clipboardHistoryMenuBarPreviewLength)
    private var menuBarPreviewLength = Defaults.defaultClipboardMenuBarPreviewLength
    @AppStorage(DefaultsKey.panelUtilityClipboard) private var showInPanel = true
    @AppStorage(DefaultsKey.finderPasteImageAsFile) private var pasteImageAsFile = false
    @AppStorage(DefaultsKey.clipboardAutoClearOnDelay) private var autoClearOnDelay = false
    @AppStorage(DefaultsKey.clipboardAutoClearDelay)
    private var autoClearDelay = Defaults.defaultClipboardAutoClearDelay
    @AppStorage(DefaultsKey.clipboardAutoClearOnSleep) private var autoClearOnSleep = false
    @AppStorage(DefaultsKey.clipboardAutoClearOnDisplaySleep) private var autoClearOnDisplaySleep = false
    @AppStorage(DefaultsKey.clipboardAutoClearOnScreenLock) private var autoClearOnScreenLock = false

    private var text: ClipboardFeatureStrings {
        FeatureStrings.clipboard(l10n.language)
    }

    private var retentionText: ClipboardRetentionStrings {
        FeatureStrings.clipboardRetention(l10n.language)
    }

    @AppStorage(DefaultsKey.clipboardHistoryOpenAtRecent) private var opensAtRecent = false
    @AppStorage(DefaultsKey.clipboardHistoryLiquidGlass) private var drawsInGlass = false
    @AppStorage(DefaultsKey.clipboardHistoryActionsShortcut)
    private var actionsShortcut = GlobalShortcut.clipboardActionsDefault.storageValue
    @AppStorage(DefaultsKey.clipboardHistoryActionsOrder) private var actionsOrder = ""
    @AppStorage(DefaultsKey.clipboardHistoryActionsHidden) private var actionsHidden = ""
    @State private var actionsShortcutError: String?

    /// What the actions menu shows, in its order.
    private var actionsMenuSection: some View {
        let menu = ClipboardActionMenu(order: actionsOrder, hidden: actionsHidden, pastes: pasteOnSelect)
        return Section(detailText.actionsShortcut) {
            actionsShortcutRow
            ForEach(menu.order, id: \.self) { actionRow($0, in: menu) }
            HStack {
                Text(detailText.actionsListCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(l10n.s.shortcutReset) { (actionsOrder, actionsHidden) = ("", "") }
                    .disabled(actionsOrder.isEmpty && actionsHidden.isEmpty)
            }
        }
    }

    private func actionRow(_ action: ClipboardMenuAction, in menu: ClipboardActionMenu) -> some View {
        let title = title(action)
        return HStack(spacing: 10) {
            Toggle(isOn: Binding(get: { menu.shows(action) }, set: { _ in
                var next = menu
                next.toggle(action)
                actionsHidden = next.hiddenText
            })) {
                Label { Text(title) } icon: { Image(systemName: action.symbol).frame(width: 20) }
                    .foregroundStyle(menu.shows(action) ? .primary : .secondary)
            }
            .toggleStyle(.checkbox)
            .disabled(!menu.canHide(action))
            Spacer()
            moveButton(action, by: -1, in: menu, symbol: "chevron.up", help: text.moveUp, title: title)
            moveButton(action, by: 1, in: menu, symbol: "chevron.down", help: text.moveDown, title: title)
        }
    }

    private func moveButton(_ action: ClipboardMenuAction, by step: Int, in menu: ClipboardActionMenu,
                            symbol: String, help: String, title: String) -> some View {
        Button {
            var next = menu
            next.move(action, by: step)
            withAnimation(.easeOut(duration: 0.18)) { actionsOrder = next.orderText }
        } label: {
            Image(systemName: symbol).frame(width: 18, height: 18).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(!menu.canMove(action, by: step))
        .help(help)
        .accessibilityLabel("\(help): \(title)")
    }

    private func title(_ action: ClipboardMenuAction) -> String {
        switch action {
        case .paste: return detailText.paste
        case .copy: return text.copy
        case .plain: return l10n.s.pastePlainName
        case .keep: return detailText.copyKeepingWindow
        case .share: return detailText.share
        case .edit: return text.edit
        case .note: return text.addNote
        case .pin: return text.pin
        case .moveUp: return text.moveUp
        case .moveDown: return text.moveDown
        case .delete: return text.delete
        case .clear: return text.clearRecent
        case .deleteAll: return detailText.deleteAll
        }
    }

    private var actionsShortcutRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(detailText.actionsShortcut)
                Spacer()
                ShortcutRecorderButton(
                    shortcut: GlobalShortcut(storageValue: actionsShortcut) ?? .clipboardActionsDefault,
                    isEnabled: true,
                    waitingTitle: l10n.s.shortcutPressKeys,
                    notCapturedAction: { actionsShortcutError = l10n.s.shortcutNotCaptured },
                    recordingChanged: { if $0 { actionsShortcutError = nil } },
                    invalidAction: { actionsShortcutError = l10n.s.shortcutInvalid },
                    captureAction: { actionsShortcut = $0.storageValue }
                )
                .frame(width: 108)
                Button(l10n.s.shortcutReset) {
                    actionsShortcut = GlobalShortcut.clipboardActionsDefault.storageValue
                }
                .disabled(actionsShortcut == GlobalShortcut.clipboardActionsDefault.storageValue)
            }
            Text(actionsShortcutError ?? detailText.actionsShortcutCaption)
                .font(.caption)
                .foregroundStyle(actionsShortcutError == nil ? Color.secondary : Color.red)
        }
    }

    private var detailText: ClipboardDetailStrings {
        FeatureStrings.clipboardDetail(l10n.language)
    }

    private var pasteOnSelectText: ClipboardPasteOnSelectStrings {
        FeatureStrings.clipboardPasteOnSelect(l10n.language)
    }

    var body: some View {
        Form {
            if AppFeature.clipboardHistory.isAvailable {
                Section {
                    Toggle(text.enable, isOn: $enabled)
                        .onChange(of: enabled) { _, _ in
                            ClipboardHistoryService.shared.syncWithPreferences()
                        }
                    Text(text.caption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(text.localNote)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    if enabled, history.isRunning {
                        Label(text.active, systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                }
                .settingsFormSectionAnchor(.clipboardHistory)

                clipboardShortcutSection
                actionsMenuSection
                clipboardMenuBarPreviewSection

                Section {
                    Toggle(text.includeImagesFiles, isOn: $includeImagesFiles)
                        .disabled(!enabled)
                    Text(text.includeImagesFilesCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Toggle(text.skipSensitive, isOn: $skipSensitive)
                        .disabled(!enabled)
                    Text(text.skipSensitiveCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ClipboardIgnoredAppsList()
                        .disabled(!enabled)
                    Picker(text.limit, selection: $limit) {
                        ForEach(Defaults.allowedClipboardHistoryLimits, id: \.self) { value in
                            Text(value == 0 ? text.limitUnlimited : "\(value)").tag(value)
                        }
                    }
                    .disabled(!enabled)
                    Picker(retentionText.title, selection: $retentionDays) {
                        ForEach(Defaults.allowedClipboardHistoryRetentionDays, id: \.self) { value in
                            Text(retentionText.label(days: value)).tag(value)
                        }
                    }
                    .disabled(!enabled)
                    Text(retentionText.caption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                // Its own section because it is the one setting here that keeps
                // working with capture off: the panel entry stays, saying so,
                // and still opens the saved items. Sitting among the disabled
                // rows it read as one that had been missed.
                Section {
                    Toggle(text.showInPanel, isOn: $showInPanel)
                }

                clipboardAutoClearSection
            }

            if AppFeature.finderCutPaste.isAvailable {
                Section {
                    Toggle(text.pasteImageAsFile, isOn: $pasteImageAsFile)
                        .onChange(of: pasteImageAsFile) { _, _ in
                            FinderCutPaste.shared.syncWithPreferences()
                        }
                    Text(text.pasteImageAsFileCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if pasteImageAsFile, !permissions.accessibility {
                        PermissionRow(kind: .accessibility)
                    }
                }
            }

            if AppFeature.pastePlain.isAvailable {
                Section {
                    Toggle(l10n.s.pastePlainName, isOn: $pastePlainEnabled)
                        .onChange(of: pastePlainEnabled) { _, _ in
                            PastePlainService.shared.syncWithPreferences()
                        }
                    Text(l10n.s.pastePlainCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ShortcutPreferenceRow(role: .pastePlain,
                                          isEnabled: pastePlainEnabled) {
                        PastePlainService.shared.syncWithPreferences()
                    }
                    if pastePlainEnabled, pastePlain.shortcutRegistrationFailed {
                        Text(l10n.s.shortcutUnavailable)
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    if pastePlainEnabled, !permissions.accessibility {
                        PermissionRow(kind: .accessibility)
                    }
                } header: {
                    Text(l10n.s.pastePlainName)
                }
                .settingsFormSectionAnchor(.pastePlain)
            }

            if AppFeature.clipboardHistory.isAvailable {
                clipboardStatsSection
            }
        }
        .formStyle(.grouped)
        .onAppear {
            limit = Defaults.sanitizedClipboardHistoryLimit(limit)
            retentionDays = Defaults.sanitizedClipboardHistoryRetentionDays(retentionDays)
            autoClearDelay = Defaults.sanitizedClipboardAutoClearDelay(autoClearDelay)
            menuBarPreviewLength = Defaults.sanitizedClipboardMenuBarPreviewLength(menuBarPreviewLength)
        }
        .onChange(of: limit) { _, value in
            let sanitized = Defaults.sanitizedClipboardHistoryLimit(value)
            if sanitized != value { limit = sanitized }
            ClipboardHistoryService.shared.trimToLimit()
        }
        .onChange(of: retentionDays) { _, value in
            let sanitized = Defaults.sanitizedClipboardHistoryRetentionDays(value)
            if sanitized != value { retentionDays = sanitized }
            ClipboardHistoryService.shared.trimToLimit()
        }
        // No syncWithPreferences() here, unlike the auto-clear toggles: the
        // running poll reads this value from UserDefaults on every tick, so a
        // new delay takes effect on the next one. Syncing would just tear the
        // timer down and restart the wait.
        .onChange(of: autoClearDelay) { _, value in
            let sanitized = Defaults.sanitizedClipboardAutoClearDelay(value)
            if sanitized != value { autoClearDelay = sanitized }
        }
        .onChange(of: menuBarPreviewLength) { _, value in
            let sanitized = Defaults.sanitizedClipboardMenuBarPreviewLength(value)
            if sanitized != value { menuBarPreviewLength = sanitized }
        }
    }

    @ViewBuilder
    private var clipboardShortcutSection: some View {
        Section(text.shortcut) {
            Toggle(text.shortcut, isOn: $shortcutEnabled)
                .onChange(of: shortcutEnabled) { _, _ in
                    ClipboardHistoryService.shared.syncHotkey()
                }
                .disabled(!enabled)
            ShortcutPreferenceRow(role: .clipboard,
                                  isEnabled: enabled && shortcutEnabled,
                                  additionalConflict: WindowLayoutService.shared.shortcutConflictTitle) {
                ClipboardHistoryService.shared.syncHotkey()
            }
            if enabled, shortcutEnabled, history.shortcutRegistrationFailed {
                Text(l10n.s.shortcutUnavailable)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            Text(pasteOnSelect ? text.shortcutCaption : pasteOnSelectText.copyingShortcutCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
            // Not disabled with capture off: saved items are still picked.
            Toggle(pasteOnSelectText.title, isOn: $pasteOnSelect)
            Text(pasteOnSelectText.caption)
                .font(.caption)
                .foregroundStyle(.secondary)
            Picker(detailText.openingSelection, selection: $opensAtRecent) {
                Text(detailText.selectTop).tag(false)
                Text(detailText.selectRecent).tag(true)
            }
            // Not disabled with capture off: the window still opens on the
            // saved items, like the button below.
            Picker(text.historyLayout, selection: $historyLayout) {
                Text(text.historyLayoutList).tag(ClipboardHistoryLayout.list)
                Text(text.historyLayoutCards).tag(ClipboardHistoryLayout.cards)
            }
            .pickerStyle(.segmented)
            if #available(macOS 26.0, *) {
                Toggle("Liquid Glass", isOn: $drawsInGlass)
            }
            Toggle(text.showSourceAppIconsInList, isOn: $showSourceAppIcons)
            Button {
                ClipboardHistoryService.shared.showHistoryWindow()
            } label: {
                Label(text.shortcut, systemImage: "doc.on.clipboard")
            }
            .disabled(history.entries.isEmpty)
        }
    }

    @ViewBuilder
    private var clipboardMenuBarPreviewSection: some View {
        Section {
            Toggle(text.menuBarPreview, isOn: $menuBarPreview)
                .disabled(!enabled)
            HStack {
                Text(text.menuBarPreviewLength)
                Spacer()
                TextField("", value: $menuBarPreviewLength, formatter: Self.menuBarPreviewLengthFormatter)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 50)
                    .multilineTextAlignment(.trailing)
                Text(text.menuBarPreviewLengthSuffix)
                    .foregroundStyle(.secondary)
            }
            .disabled(!enabled || !menuBarPreview)
            Text(text.menuBarPreviewCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private static let menuBarPreviewLengthFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .none
        formatter.minimum = NSNumber(value: Defaults.allowedClipboardMenuBarPreviewLengthRange.lowerBound)
        formatter.maximum = NSNumber(value: Defaults.allowedClipboardMenuBarPreviewLengthRange.upperBound)
        formatter.usesGroupingSeparator = false
        return formatter
    }()

    // Never disabled by the capture toggle, unlike the sections above it:
    // emptying the pasteboard is a security setting in its own right, and
    // someone who keeps no history is exactly who reaches for it.
    @ViewBuilder
    private var clipboardAutoClearSection: some View {
        Section {
            HStack {
                Toggle(text.autoClearEnable, isOn: $autoClearOnDelay)
                    .onChange(of: autoClearOnDelay) { _, _ in
                        ClipboardAutoClearService.shared.syncWithPreferences()
                    }
                TextField("", value: $autoClearDelay, formatter: Self.delayFieldFormatter)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 60)
                    .disabled(!autoClearOnDelay)
                Text(text.autoClearSecondsSuffix)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Toggle(text.autoClearOnSleep, isOn: $autoClearOnSleep)
                .onChange(of: autoClearOnSleep) { _, _ in
                    ClipboardAutoClearService.shared.syncWithPreferences()
                }
            Toggle(text.autoClearOnDisplaySleep, isOn: $autoClearOnDisplaySleep)
                .onChange(of: autoClearOnDisplaySleep) { _, _ in
                    ClipboardAutoClearService.shared.syncWithPreferences()
                }
            Toggle(text.autoClearOnScreenLock, isOn: $autoClearOnScreenLock)
                .onChange(of: autoClearOnScreenLock) { _, _ in
                    ClipboardAutoClearService.shared.syncWithPreferences()
                }
            Text(text.autoClearCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private static let delayFieldFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .none
        formatter.minimum = NSNumber(value: Defaults.allowedClipboardAutoClearDelayRange.lowerBound)
        formatter.maximum = NSNumber(value: Defaults.allowedClipboardAutoClearDelayRange.upperBound)
        formatter.usesGroupingSeparator = false
        return formatter
    }()

    private var clipboardStatsSection: some View {
            Section {
                HStack {
                    Text("\(history.pinnedEntries.count)")
                    Text(text.pinned)
                        .foregroundStyle(.secondary)
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text("\(history.recentEntries.count)")
                    Text(text.recent)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(text.clearRecent) {
                        clearingIDs = history.recentEntriesSnapshot
                    }
                    .disabled(history.recentEntries.isEmpty)
                    .modifier(ClipboardClearRecentConfirmation(entryIDs: $clearingIDs))
                }
            }
    }
}
