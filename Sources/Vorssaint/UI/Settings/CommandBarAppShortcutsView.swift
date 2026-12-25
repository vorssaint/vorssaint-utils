// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Every command, or every app, the bar can run: each one switched on or off,
/// named, bound to a shortcut and pinned in its own row.
struct CommandBarAppShortcutsView: View {
    enum Kind: String, Identifiable {
        case commands, apps
        var id: String { rawValue }
    }

    @State var kind: Kind
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = CommandBarService.shared
    @ObservedObject private var features = FeatureRuntime.shared
    @AppStorage(DefaultsKey.commandBarRowShortcuts) private var shortcutsRaw = ""
    @AppStorage(DefaultsKey.commandBarAliases) private var aliasesRaw = ""
    @AppStorage(DefaultsKey.commandBarPins) private var pinsRaw = ""
    @AppStorage(DefaultsKey.commandBarHidden) private var hiddenRaw = ""
    @State private var query = ""
    @State private var filter = AppFilter.all
    @State private var message: String?
    @State private var pendingTakeOver: (entry: CommandBarEntry, shortcut: GlobalShortcut)?
    @State private var sortOrder = [AppColumnOrder(column: .name)]

    private enum AppFilter { case all, pinned, shortcuts, off }
    private var aliasText: CommandBarAliasStrings { FeatureStrings.commandBarAliases(l10n.language) }
    private var kindTitle: String { kind == .apps ? text.sourceApps : text.sourceActions }
    private var text: CommandBarFeatureStrings { FeatureStrings.commandBar(l10n.language) }

    var body: some View {
        let shortcuts = CommandBarRowShortcuts.decode(shortcutsRaw)
        let aliases = CommandBarPreferences.decodeAliases(aliasesRaw)
        let pins = Set(CommandBarPreferences.decodePins(pinsRaw))
        let hidden = CommandBarPreferences.decodeHidden(hiddenRaw)
        let apps = visibleApps(shortcuts: shortcuts, aliases: aliases, pins: pins, hidden: hidden)

        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Picker(aliasText.manageTitle, selection: $kind) {
                    Text(text.sourceActions).tag(Kind.commands)
                    Text(text.sourceApps).tag(Kind.apps)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
                Text(aliasText.manageCaption)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    let prompt = kind == .apps ? l10n.s.uninstallerPickerSearch : text.searchPlaceholder
                    TextField(prompt, text: $query)
                        .textFieldStyle(.plain)
                        .accessibilityLabel(prompt)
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
                    Text(text.pinnedTitle).tag(AppFilter.pinned)
                    Text(text.appShortcutsFilter).tag(AppFilter.shortcuts)
                    Text(aliasText.offFilter).tag(AppFilter.off)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }

            Table(apps, sortOrder: $sortOrder) {
                TableColumn("", sortUsing: AppColumnOrder(column: .shown)) { entry in
                    Toggle(aliasText.showInBar, isOn: Binding(
                        get: { !hidden.contains(entry.stableKey) },
                        set: { shown in
                            guard shown == hidden.contains(entry.stableKey) else { return }
                            service.toggleHidden(entry)
                        }))
                        .labelsHidden()
                        .toggleStyle(.checkbox)
                        .help(aliasText.showInBar)
                        .accessibilityLabel("\(entry.title): \(aliasText.showInBar)")
                }
                .width(24)

                TableColumn(kindTitle, sortUsing: AppColumnOrder(column: .name)) { entry in
                    HStack(spacing: 8) {
                        icon(entry)
                            .frame(width: 24, height: 24)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(entry.title)
                                .lineLimit(1)
                            // "Bottom left" says little without the area it belongs to.
                            if kind == .commands {
                                Text(entry.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .help(entry.title)
                    }
                    .opacity(hidden.contains(entry.stableKey) ? 0.45 : 1)
                    .padding(.vertical, 4)
                }
                .width(min: 150, ideal: 210)

                TableColumn(text.appAliasLabel, sortUsing: AppColumnOrder(column: .alias)) { entry in
                    CommandBarAliasField(name: entry.title, savedAlias: aliases[entry.stableKey] ?? "",
                                         placeholder: text.aliasPlaceholder,
                                         owner: { service.rowAlreadyNamed($0, excluding: entry) },
                                         save: { service.setAlias($0, for: entry) },
                                         report: { report($0, for: entry) })
                }
                .width(min: 110, ideal: 150)

                TableColumn(text.appShortcutLabel, sortUsing: AppColumnOrder(column: .shortcut)) { entry in
                    shortcutField(for: entry, shortcut: shortcuts[entry.stableKey])
                }
                .width(180)

                TableColumn(text.pinnedTitle, sortUsing: AppColumnOrder(column: .pinned)) { entry in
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
            .tableStyle(.inset)
            .overlay {
                if apps.isEmpty {
                    VStack(spacing: 10) {
                        if kind == .apps, service.appsLoading {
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

            if let pendingTakeOver {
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
                Text(message ?? text.shortcutCaptureHint)
                    .font(.caption)
                    .foregroundStyle(message == nil ? Color.secondary : Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button(l10n.s.supportIntroDoneButton) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(width: 780, height: 560)
        .onAppear { service.refreshApplications() }
        .onChange(of: kind) { _, _ in
            message = nil
            pendingTakeOver = nil
        }
        .onChange(of: features.revision) { _, _ in
            if !AppFeature.commandBar.isAvailable { dismiss() }
        }
        .onChange(of: l10n.language) { _, _ in message = nil }
    }

    @ViewBuilder private func icon(_ entry: CommandBarEntry) -> some View {
        switch entry.icon {
        case .symbol(let name):
            Image(systemName: name)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
        default:
            if let path = entry.revealPath {
                Image(nsImage: CommandBarIconCache.icon(forPath: path)).resizable()
            }
        }
    }

    private func visibleApps(shortcuts: [String: GlobalShortcut], aliases: [String: String],
                             pins: Set<String>, hidden: Set<String>) -> [CommandBarEntry] {
        let query = CommandBarSearch.normalized(query)
        // Several installed copies share one durable binding. Show that
        // binding once, using the same last entry the service launches.
        let entries = kind == .apps ? service.appEntries.reversed() : service.commandEntries
        let unique = CommandBarSearch.firstOccurrences(of: entries.map(\.stableKey))
        let visible = unique.map { entries[$0] }.filter { entry in
            let included = filter == .all
                || (filter == .pinned && pins.contains(entry.stableKey))
                || (filter == .shortcuts && shortcuts[entry.stableKey] != nil)
                || (filter == .off && hidden.contains(entry.stableKey))
            return included && (query.isEmpty || CommandBarSearch.normalized(
                "\(entry.title) \(entry.keywords) \(aliases[entry.stableKey] ?? "")").contains(query))
        }
        let order = sortOrder.first ?? AppColumnOrder(column: .name)
        let sorted = CommandBarAppSort.sorted(visible, by: order.column, ascending: order.order == .forward,
                                              title: \.title, key: \.stableKey,
                                              aliases: aliases, shortcuts: shortcuts, pins: pins, hidden: hidden)
        guard kind == .commands, order.column == .name else { return sorted }
        // Dozens of window layouts would bury every other command by name.
        return sorted.filter { !CommandBarPreferences.isLayoutRow($0.id) }
            + sorted.filter { CommandBarPreferences.isLayoutRow($0.id) }
    }

    private func shortcutField(for entry: CommandBarEntry, shortcut: GlobalShortcut?) -> some View {
        HStack(spacing: 4) {
            ShortcutRecorderButton(
                shortcut: shortcut ?? .commandBarDefault,
                isEnabled: AppFeature.commandBar.isAvailable,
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

/// The name a row, or a whole kind of result, answers to in the bar. Saved on
/// Return or when the field is left; a name in use elsewhere is given back.
struct CommandBarAliasField: View {
    let name: String
    let savedAlias: String
    let placeholder: String
    /// Whoever already answers to the name.
    let owner: (String) -> String?
    let save: (String) -> Void
    let report: (String?) -> Void
    @ObservedObject private var l10n = L10n.shared
    @State private var draft = ""
    @FocusState private var focused: Bool
    private var text: CommandBarFeatureStrings { FeatureStrings.commandBar(l10n.language) }

    var body: some View {
        TextField(name, text: $draft, prompt: Text(placeholder))
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .focused($focused)
            .accessibilityLabel("\(name): \(text.appAliasLabel)")
            .onAppear { draft = savedAlias }
            .onChange(of: savedAlias) { _, value in if !focused { draft = value } }
            .onChange(of: focused) { _, value in if !value { commit() } }
            .onSubmit(commit)
            .onDisappear(perform: commit)
    }

    private func commit() {
        guard draft != savedAlias, AppFeature.commandBar.isAvailable else { return }
        let alias = String(draft.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        if let owner = owner(alias) {
            report(String(format: text.aliasTakenFormat, owner))
            draft = savedAlias
            return
        }
        save(alias)
        draft = alias
        report(nil)
    }
}
