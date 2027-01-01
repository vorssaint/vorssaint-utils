// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct CommandBarAppShortcutsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = CommandBarService.shared
    @ObservedObject private var features = FeatureRuntime.shared
    @AppStorage(DefaultsKey.commandBarRowShortcuts) private var shortcutsRaw = ""
    @AppStorage(DefaultsKey.commandBarAliases) private var aliasesRaw = ""
    @AppStorage(DefaultsKey.commandBarPins) private var pinsRaw = ""
    @State private var query = ""
    @State private var filter = AppFilter.all
    @State private var message: String?
    @State private var pendingTakeOver: (entry: CommandBarEntry, shortcut: GlobalShortcut)?
    @State private var sortOrder = [AppColumnOrder(column: .name)]

    private enum AppFilter { case all, pinned, shortcuts }
    private var showsCommandBarOptions: Bool { features.isAvailable(.commandBar) }
    private var showsShortcuts: Bool { features.isAvailable(.appShortcuts) }
    private var text: CommandBarFeatureStrings { FeatureStrings.commandBar(l10n.language) }

    var body: some View {
        let shortcuts = CommandBarRowShortcuts.decode(shortcutsRaw)
        let aliases = showsCommandBarOptions ? CommandBarPreferences.decodeAliases(aliasesRaw) : [:]
        let pins = Set(CommandBarPreferences.decodePins(pinsRaw))
        let apps = visibleApps(shortcuts: shortcuts, aliases: aliases, pins: pins)

        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(showsShortcuts ? text.appCenterTitle : text.sourceApps)
                    .font(.title2.weight(.semibold))
                if showsShortcuts {
                    Text(showsCommandBarOptions ? text.appCenterCaption : text.appShortcutsCaption)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField(l10n.s.uninstallerPickerSearch, text: $query)
                        .textFieldStyle(.plain)
                        .accessibilityLabel(l10n.s.uninstallerPickerSearch)
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(text.removeButton)
                    }
                }
                .padding(7)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 7))
                Picker(text.sourceApps, selection: $filter) {
                    Text(text.categoryAll).tag(AppFilter.all)
                    if showsCommandBarOptions { Text(text.pinnedTitle).tag(AppFilter.pinned) }
                    if showsShortcuts { Text(text.appShortcutsFilter).tag(AppFilter.shortcuts) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }

            appTable(apps, aliases: aliases, shortcuts: shortcuts, pins: pins)
            .tableStyle(.inset)
            .overlay {
                if apps.isEmpty {
                    VStack(spacing: 10) {
                        if service.appsLoading {
                            ProgressView().controlSize(.small)
                            Text(text.stillLooking)
                        } else {
                            Image(systemName: "magnifyingglass")
                                .font(.largeTitle)
                            Text(text.noResultsTitle)
                        }
                    }
                    .foregroundStyle(.secondary)
                }
            }

            if showsShortcuts, let pendingTakeOver {
                SystemShortcutTakeOverOffer(
                    shortcut: pendingTakeOver.shortcut,
                    onAccept: {
                        self.pendingTakeOver = nil
                        report(service.takeOverRowShortcut(pendingTakeOver.shortcut, for: pendingTakeOver.entry),
                               for: pendingTakeOver.entry)
                    },
                    onDismiss: {
                        self.pendingTakeOver = nil
                        report(String(format: l10n.s.shortcutConflictFormat, "macOS"), for: pendingTakeOver.entry)
                    })
            }

            HStack(alignment: .center, spacing: 16) {
                if let hint = message ?? (showsShortcuts ? text.shortcutCaptureHint : nil) {
                    Text(hint)
                        .font(.caption)
                        .foregroundStyle(message == nil ? Color.secondary : Color.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button(l10n.s.supportIntroDoneButton) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(width: showsCommandBarOptions ? 780 : 560, height: 560)
        .onAppear { service.refreshApplications() }
        .onChange(of: [showsCommandBarOptions, showsShortcuts]) { _, _ in
            if !showsCommandBarOptions && !showsShortcuts {
                dismiss()
            } else {
                filter = .all
                sortOrder = [AppColumnOrder(column: .name)]
                pendingTakeOver = nil
                message = nil
            }
        }
        .onChange(of: l10n.language) { _, _ in message = nil }
    }

    @ViewBuilder
    private func appTable(_ apps: [CommandBarEntry], aliases: [String: String],
                          shortcuts: [String: GlobalShortcut], pins: Set<String>) -> some View {
        if showsCommandBarOptions && showsShortcuts {
            Table(apps, sortOrder: $sortOrder) {
                nameColumn
                aliasColumn(aliases)
                shortcutColumn(shortcuts)
                pinColumn(pins)
            }
        } else if showsCommandBarOptions {
            Table(apps, sortOrder: $sortOrder) {
                nameColumn
                aliasColumn(aliases)
                pinColumn(pins)
            }
        } else {
            Table(apps, sortOrder: $sortOrder) {
                nameColumn
                shortcutColumn(shortcuts)
            }
        }
    }

    private var nameColumn: some TableColumnContent<CommandBarEntry, AppColumnOrder> {
        TableColumn(text.sourceApps, sortUsing: AppColumnOrder(column: .name)) { (entry: CommandBarEntry) in
            HStack(spacing: 8) {
                if let path = entry.revealPath {
                    Image(nsImage: CommandBarIconCache.icon(forPath: path))
                        .resizable()
                        .frame(width: 24, height: 24)
                        .accessibilityHidden(true)
                }
                Text(entry.title)
                    .lineLimit(1)
                    .help(entry.title)
            }
            .padding(.vertical, 4)
        }
        .width(min: 150, ideal: 210)
    }

    private func aliasColumn(_ aliases: [String: String]) -> some TableColumnContent<CommandBarEntry, AppColumnOrder> {
        TableColumn(text.appAliasLabel, sortUsing: AppColumnOrder(column: .alias)) { (entry: CommandBarEntry) in
            CommandBarAppAliasField(entry: entry, savedAlias: aliases[entry.stableKey] ?? "",
                                    text: text) { report($0, for: entry) }
        }
        .width(min: 110, ideal: 150)
    }

    private func shortcutColumn(_ shortcuts: [String: GlobalShortcut])
        -> some TableColumnContent<CommandBarEntry, AppColumnOrder> {
        TableColumn(text.appShortcutLabel, sortUsing: AppColumnOrder(column: .shortcut)) { (entry: CommandBarEntry) in
            shortcutField(for: entry, shortcut: shortcuts[entry.stableKey])
        }
        .width(180)
    }

    private func pinColumn(_ pins: Set<String>) -> some TableColumnContent<CommandBarEntry, AppColumnOrder> {
        TableColumn(text.pinnedTitle, sortUsing: AppColumnOrder(column: .pinned)) { (entry: CommandBarEntry) in
            let pinned = pins.contains(entry.stableKey)
            Button {
                service.togglePin(entry)
            } label: {
                Image(systemName: pinned ? "pin.fill" : "pin")
                    .foregroundStyle(pinned ? Color.accentColor : Color.secondary)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderless)
            .help(pinned ? text.actionUnpin : text.actionPin)
            .accessibilityLabel("\(entry.title): \(pinned ? text.actionUnpin : text.actionPin)")
        }
        .width(min: 60, ideal: 80)
    }

    private func visibleApps(shortcuts: [String: GlobalShortcut], aliases: [String: String],
                             pins: Set<String>) -> [CommandBarEntry] {
        let query = CommandBarSearch.normalized(query)
        // Several installed copies share one durable binding. Show that
        // binding once, using the same last entry the service launches.
        let entries = service.appEntries.reversed()
        let unique = CommandBarSearch.firstOccurrences(of: entries.map(\.stableKey))
        let candidates = Array(entries)
        let visible = unique.map { candidates[$0] }.filter { entry in
            let included = filter == .all
                || (filter == .pinned && pins.contains(entry.stableKey))
                || (filter == .shortcuts && shortcuts[entry.stableKey] != nil)
            return included && (query.isEmpty || CommandBarSearch.normalized(
                "\(entry.title) \(entry.keywords) \(aliases[entry.stableKey] ?? "")").contains(query))
        }
        let order = sortOrder.first ?? AppColumnOrder(column: .name)
        return CommandBarAppSort.sorted(visible, by: order.column, ascending: order.order == .forward,
                                        title: \.title, key: \.stableKey,
                                        aliases: aliases, shortcuts: shortcuts, pins: pins)
    }

    private func shortcutField(for entry: CommandBarEntry, shortcut: GlobalShortcut?) -> some View {
        HStack(spacing: 4) {
            ShortcutRecorderButton(
                shortcut: shortcut ?? .commandBarDefault,
                isEnabled: showsShortcuts,
                waitingTitle: l10n.s.shortcutPressKeys,
                emptyTitle: shortcut == nil ? text.appShortcutRecord : nil,
                clearAction: { report(service.setRowShortcut(nil, for: entry), for: entry) },
                notCapturedAction: { report(l10n.s.shortcutNotCaptured, for: entry) },
                recordingChanged: { if $0 { message = nil; pendingTakeOver = nil } },
                invalidAction: { report(l10n.s.shortcutInvalid, for: entry) },
                captureAction: { record($0, for: entry) })
                .frame(width: 140)
                .accessibilityLabel("\(entry.title): \(text.appShortcutLabel)")
            if service.refusedRowShortcutKeys.contains(entry.stableKey) {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .help(l10n.s.shortcutUnavailable)
                    .accessibilityLabel(l10n.s.shortcutUnavailable)
            }
            if shortcut != nil {
                Button { report(service.setRowShortcut(nil, for: entry), for: entry) } label: {
                    Image(systemName: "xmark.circle")
                }
                .buttonStyle(.borderless)
                .help(text.actionShortcutRemove)
                .accessibilityLabel("\(entry.title): \(text.actionShortcutRemove)")
            }
        }
    }

    /// The offer is the last word on a combination, as in every other
    /// shortcut field: it only appears once nothing but macOS is in the way.
    private func record(_ shortcut: GlobalShortcut, for entry: CommandBarEntry) {
        pendingTakeOver = nil
        if service.rowShortcutTakeOverOffer(shortcut, for: entry) {
            message = nil
            pendingTakeOver = (entry, shortcut)
            return
        }
        report(service.setRowShortcut(shortcut, for: entry), for: entry)
    }

    private func report(_ error: String?, for entry: CommandBarEntry) {
        message = error.map { "\(entry.title): \($0)" }
    }
}

private struct AppColumnOrder: SortComparator {
    let column: CommandBarAppSort.Column
    var order: SortOrder = .forward

    func compare(_ lhs: CommandBarEntry, _ rhs: CommandBarEntry) -> ComparisonResult {
        let result = lhs.title.localizedStandardCompare(rhs.title)
        guard order == .reverse else { return result }
        switch result {
        case .orderedAscending: return .orderedDescending
        case .orderedDescending: return .orderedAscending
        case .orderedSame: return .orderedSame
        }
    }
}

private struct CommandBarAppAliasField: View {
    let entry: CommandBarEntry
    let savedAlias: String
    let text: CommandBarFeatureStrings
    let report: (String?) -> Void
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(text.aliasPlaceholder, text: $draft)
            .textFieldStyle(.roundedBorder)
            .focused($focused)
            .accessibilityLabel("\(entry.title): \(text.appAliasLabel)")
            .onAppear { draft = savedAlias }
            .onChange(of: savedAlias) { _, value in if !focused { draft = value } }
            .onChange(of: focused) { _, value in if !value { save() } }
            .onSubmit(save)
            .onDisappear(perform: save)
    }

    private func save() {
        guard draft != savedAlias, AppFeature.commandBar.isAvailable else { return }
        let service = CommandBarService.shared
        let alias = String(draft.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        if let owner = service.rowAlreadyNamed(alias, excluding: entry) {
            report(String(format: text.aliasTakenFormat, owner))
            draft = savedAlias
            return
        }
        service.setAlias(alias, for: entry)
        draft = alias
        report(nil)
    }
}
