// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

struct CommandBarSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = CommandBarService.shared
    @ObservedObject private var secureInput = SecureInputMonitor.shared
    @AppStorage(DefaultsKey.commandBarShortcutEnabled) private var shortcutEnabled = false
    @AppStorage(DefaultsKey.commandBarCompactMode) private var compactMode = false
    @AppStorage(DefaultsKey.commandBarEmojiSkinTone) private var emojiSkinTone = ""
    @AppStorage(DefaultsKey.commandBarEmojiTileSize) private var emojiTileSize = CommandBarEmojiTileSize.medium.rawValue
    @AppStorage(DefaultsKey.commandBarEmojiShortcutEnabled) private var emojiShortcutEnabled = false
    @AppStorage(DefaultsKey.commandBarASCIILayoutEnabled) private var asciiLayoutEnabled = false
    @AppStorage(DefaultsKey.commandBarDisabledSources) private var disabledSources = ""
    @AppStorage(DefaultsKey.commandBarAliases) private var aliasesRaw = ""
    @AppStorage(DefaultsKey.commandBarPins) private var pinsRaw = ""
    @AppStorage(DefaultsKey.commandBarHidden) private var hiddenRaw = ""
    @AppStorage(DefaultsKey.commandBarLinks) private var linksData = Data()
    @AppStorage(DefaultsKey.commandBarRowShortcuts) private var rowShortcutsRaw = ""
    @AppStorage(DefaultsKey.commandBarFileScopes) private var fileScopesRaw = ""
    @AppStorage(DefaultsKey.commandBarFileIgnores) private var fileIgnoresRaw = ""
    @State private var editing: CommandBarLink?
    @State private var ignoreDraft = ""
    @State private var showsFileOptions = false
    @State private var showsLayoutOptions = false
    @State private var managing: CommandBarAppShortcutsView.Kind?
    @AppStorage(DefaultsKey.commandBarSourceAliases) private var sourceAliasesRaw = ""
    @State private var aliasProblem: String?
    /// The take-over the emoji key's toggle is asking about. Shown until the
    /// person accepts (the toggle arms with the take-over written) or declines
    /// (the toggle stays off: a key macOS answers is not taken quietly).
    @State private var pendingEmojiTakeOver: GlobalShortcut?

    /// The emoji key's toggle asks before it arms. A combination macOS answers
    /// becomes the grid's key only through the offer; any other key, or one
    /// whose take-over is already agreed, arms at once.
    private var emojiShortcutBinding: Binding<Bool> {
        Binding(get: { emojiShortcutEnabled },
                set: { wanted in
                    // The person moving the toggle is the answer the switched-off
                    // reason was waiting for. The sync below can state it again
                    // if the key still may not arm, and a sync that only observes
                    // the written-off toggle no longer erases it.
                    CommandBarService.shared.acknowledgeEmojiShortcutSwitchOff()
                    guard wanted else {
                        emojiShortcutEnabled = false
                        return
                    }
                    let shortcut = GlobalShortcut.saved(for: DefaultsKey.commandBarEmojiShortcut,
                                                        fallback: .commandBarEmojiDefault)
                    if SystemShortcutTakeoverSupport.emojiShortcutMayArm(
                        conflictsWithMacOS: SystemShortcutTakeover.conflictsWithMacOS(
                            shortcut, for: .commandBarEmoji),
                        takenOver: SystemShortcutTakeover.isTakenOver(DefaultsKey.commandBarEmojiShortcut, for: shortcut)) {
                        emojiShortcutEnabled = true
                    } else {
                        pendingEmojiTakeOver = shortcut
                    }
                })
    }

    private var text: CommandBarFeatureStrings { FeatureStrings.commandBar(l10n.language) }
    /// The snippet library already says "save", "delete" and "name" in every
    /// language; saying them twice would only mean two things to keep.
    private var common: SnippetFeatureStrings { FeatureStrings.snippets(l10n.language) }
    private var editLabel: String { FeatureStrings.screenshot(l10n.language).editButton }

    /// The examples do double duty: they say what the bar can do, which no
    /// list of toggles ever manages to.
    private var examples: [String] {
        ["100 km to mi", "2+2*3", "brightness 40", "fire", "battery"].filter {
            $0 != "battery" || PowerSampler.hasInternalBattery
        }
    }

    var body: some View {
        Form {
            Section {
                // One choice, open it or recenter it, so one row. Neither
                // carries an icon: a ⌘ glyph in front of "Open the bar now"
                // reads as the shortcut that opens it, which it is not.
                HStack(spacing: 10) {
                    Button(text.openButton) {
                        CommandBarService.shared.show()
                    }
                    Button(text.resetPositionButton) {
                        CommandBarService.shared.resetPanelPosition()
                    }
                    .disabled(!service.hasCustomPosition)
                }
                // One row for the whole explanation. As separate rows the form
                // drew a divider between every sentence, cutting one paragraph
                // about one feature into four cards that looked like settings.
                VStack(alignment: .leading, spacing: 6) {
                    Text(text.positionCaption)
                    Text(text.settingsCaption)
                    Label(text.privacyNote, systemImage: "lock.laptopcomputer")
                    HStack(spacing: 6) {
                        Text(text.tryTheseLabel)
                            .foregroundStyle(.tertiary)
                        ForEach(examples, id: \.self) { example in
                            Text(example)
                                .font(.system(size: 10.5, design: .rounded))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.primary.opacity(0.06)))
                        }
                    }
                    .padding(.top, 2)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                // No callback: the bar reads this on every open, and opening
                // Settings has already hidden it, so the two can never be on
                // screen with a stale value between them.
                Toggle(text.compactModeToggle, isOn: $compactMode)
                Text(text.compactModeCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if CommandBarPreferences.isEnabled(.emoji, disabledRaw: disabledSources) {
                    Picker(text.emojiSkinToneLabel, selection: $emojiSkinTone) {
                        ForEach(CommandBarEmoji.SkinTone.allCases) { tone in
                            Text(tone.swatch).tag(tone.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text(text.emojiSkinToneCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Picker(text.emojiTileSizeLabel, selection: $emojiTileSize) {
                        Text(text.emojiTileSizeSmall).tag(CommandBarEmojiTileSize.small.rawValue)
                        Text(text.emojiTileSizeMedium).tag(CommandBarEmojiTileSize.medium.rawValue)
                        Text(text.emojiTileSizeLarge).tag(CommandBarEmojiTileSize.large.rawValue)
                    }
                    .pickerStyle(.segmented)
                    Text(text.emojiTileSizeCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    // The emoji grid's own key, the same row any feature's shortcut
                    // gets: recorded here, offered as a take-over when macOS
                    // answers the combination, and listed on the shortcuts page.
                    // Turning the toggle on with macOS's own key under it is the
                    // moment the offer is asked: the shortcut arms only once the
                    // take-over is agreed, or the picker and the grid would both
                    // answer the same press. The source's own switch above it has
                    // to be on: while emoji are switched off the key is released
                    // with the rows it would insert, so the shortcut settings go
                    // with the source instead of showing a key that does nothing.
                    VStack(alignment: .leading, spacing: 6) {
                        Toggle(text.emojiShortcutToggle, isOn: emojiShortcutBinding)
                            .onChange(of: emojiShortcutEnabled) { _, _ in
                                CommandBarService.shared.syncWithPreferences()
                            }
                        if let takeOver = pendingEmojiTakeOver {
                            SystemShortcutTakeOverOffer(shortcut: takeOver,
                                                        onAccept: {
                                                            pendingEmojiTakeOver = nil
                                                            guard takeOver == GlobalShortcut.saved(
                                                                for: DefaultsKey.commandBarEmojiShortcut,
                                                                fallback: .commandBarEmojiDefault) else { return }
                                                            SystemShortcutTakeover.setTakeOver(
                                                                DefaultsKey.commandBarEmojiShortcut, true, shortcut: takeOver)
                                                            emojiShortcutEnabled = true
                                                        },
                                                        onDismiss: {
                                                            // Declining the offer is the
                                                            // person's answer to the reason
                                                            // the key was put down.
                                                            CommandBarService.shared.acknowledgeEmojiShortcutSwitchOff()
                                                            pendingEmojiTakeOver = nil
                                                        })
                        }
                        if emojiShortcutEnabled {
                            ShortcutPreferenceRow(role: .commandBarEmoji,
                                                  isEnabled: emojiShortcutEnabled) {
                                // A new combination answers a reason about the old
                                // one.
                                CommandBarService.shared.acknowledgeEmojiShortcutSwitchOff()
                                CommandBarService.shared.syncWithPreferences()
                            }
                        }
                        if emojiShortcutEnabled, service.emojiShortcutRegistrationFailed {
                            Text(l10n.s.shortcutUnavailable)
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                        if service.emojiShortcutSwitchedOff {
                            Text(String(format: l10n.s.shortcutConflictFormat, "macOS"))
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                        Text(text.emojiShortcutCaption)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                // Not the shared "Global shortcut" label the other feature
                // pages use: this page already has an "open the bar" button at
                // the top, so the toggle has to say which of the two it arms.
                Toggle(text.shortcutToggle, isOn: $shortcutEnabled)
                    .onChange(of: shortcutEnabled) { _, _ in
                        CommandBarService.shared.syncWithPreferences()
                    }
                ShortcutPreferenceRow(role: .commandBar, isEnabled: shortcutEnabled) {
                    CommandBarService.shared.syncWithPreferences()
                }
                if shortcutEnabled, service.shortcutRegistrationFailed {
                    Text(l10n.s.shortcutUnavailable)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                if secureInput.holder != .off {
                    SecureInputRow()
                }
                DisclosureHeaderRow(isExpanded: $showsLayoutOptions) {
                    Text(FeatureStrings.recorder(l10n.language).moreOptions)
                    Spacer()
                }
                if showsLayoutOptions {
                    // Like compact mode this needs no callback: the bar reads
                    // the toggle on every open, so there is no live state to
                    // sync.
                    Toggle(text.asciiLayoutToggle, isOn: $asciiLayoutEnabled)
                    Text(text.asciiLayoutCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text(text.pageTitle)
            }

            CommandBarLayoutSettings()

            Section {
                manageRow(.commands, title: text.sourceActions, symbol: CommandBarSource.actions.symbolName)
                manageRow(.apps, title: text.sourceApps, symbol: CommandBarSource.apps.symbolName)
            } header: {
                Text(aliasText.manageTitle)
            } footer: {
                Text(aliasText.manageCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                let aliases = CommandBarPreferences.decodeAliases(sourceAliasesRaw)
                ForEach(CommandBarSource.allCases) { source in
                    let name = title(for: source)
                    sourceRow(name, symbol: source.symbolName, isOn: binding(for: source),
                              isFixed: source.isAlwaysOn, alias: aliases[source.rawValue] ?? "",
                              owner: { service.ownerOfAlias($0, excludingSource: source) },
                              save: { service.setAlias($0, for: source) })
                }
                // One command among the kinds: it is the one people look for here.
                let trash = CommandBarPreferences.emptyTrashRowID
                sourceRow(FeatureStrings.quickToggles(l10n.language).emptyTrashTitle, symbol: "trash",
                          isOn: Binding(get: { !CommandBarPreferences.decodeHidden(hiddenRaw).contains(trash) },
                                        set: { shown in
                                            guard shown == CommandBarPreferences.decodeHidden(hiddenRaw).contains(trash)
                                            else { return }
                                            service.toggleHidden(key: trash)
                                        }),
                          alias: CommandBarPreferences.decodeAliases(aliasesRaw)[trash] ?? "",
                          owner: { service.ownerOfAlias($0, excludingRow: trash) },
                          save: { service.setAlias($0, forKey: trash) })
                if let aliasProblem {
                    Text(aliasProblem).font(.caption).foregroundStyle(.orange)
                }
            } header: {
                Text(text.sourcesTitle)
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(text.sourcesCaption)
                    Text(aliasText.aliasCaption)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Section {
                Text(text.filesCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if fileScopes.isEmpty {
                    Text(text.filesEmpty)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(fileScopes, id: \.self) { scope in
                    HStack(spacing: 8) {
                        Image(systemName: "folder")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 16)
                        Text(scope)
                            .font(.system(size: 12))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button(text.removeButton) { removeFileScope(scope) }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                    }
                }
                Button {
                    addFileScope()
                } label: {
                    Label(text.filesAddFolder, systemImage: "plus")
                }
                DisclosureHeaderRow(isExpanded: $showsFileOptions) {
                    Text(FeatureStrings.recorder(l10n.language).moreOptions)
                    Spacer()
                }
                if showsFileOptions {
                    Group {
                        Text(text.filesIgnoreCaption)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ForEach(fileIgnores, id: \.self) { pattern in
                            HStack(spacing: 8) {
                                Image(systemName: "eye.slash")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 16)
                                Text(pattern)
                                    .font(.system(size: 12))
                                    .lineLimit(1)
                                Spacer()
                                Button(text.removeButton) { removeFileIgnore(pattern) }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                            }
                        }
                        HStack(spacing: 8) {
                            TextField(text.filesIgnorePlaceholder, text: $ignoreDraft)
                                .textFieldStyle(.roundedBorder)
                                .onSubmit { addFileIgnore() }
                            Button(text.filesIgnoreAdd) { addFileIgnore() }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(ignoreDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
                    .disclosureIndent()
                }
            } header: {
                Text(text.filesTitle)
            }

            Section {
                if links.isEmpty {
                    Text(text.linksEmpty)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(links) { link in
                    HStack(spacing: 8) {
                        Image(systemName: link.kind.symbolName)
                            .font(.system(size: 11))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 16)
                        Text(link.name)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                        Text(link.destination)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button(editLabel) { editing = link }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        Button(text.removeButton) { removeLink(link) }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                    }
                }
                Button {
                    editing = CommandBarLink()
                } label: {
                    Label(text.linkAddButton, systemImage: "plus")
                }
            } header: {
                Text(text.linksTitle)
            }

            Section {
                if boundRows.isEmpty {
                    Text(text.rowShortcutsEmpty)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(boundRows, id: \.key) { entry in
                    HStack {
                        Text(entry.alias)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.accentColor)
                        Text(entry.title)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer()
                        // A combination another app already holds never fires,
                        // and a row showing a dead key is worse than no key.
                        if service.refusedRowShortcutKeys.contains(entry.key) {
                            Text(l10n.s.shortcutUnavailable)
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                        Button(text.removeButton) { removeRowShortcut(entry.key) }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                    }
                }
            } header: {
                Text(text.rowShortcutsTitle)
            }

            Section {
                if named.isEmpty {
                    Text(text.namedEmpty)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(named, id: \.key) { entry in
                    HStack {
                        Text(entry.alias)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.accentColor)
                        Text(entry.title)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer()
                        Button(text.removeButton) { removeAlias(entry.key) }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                    }
                }
            } header: {
                Text(text.namedTitle)
            }

            Section {
                if pinned.isEmpty {
                    Text(text.pinnedEmpty)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(pinned, id: \.key) { entry in
                    HStack {
                        Text(entry.title)
                            .font(.system(size: 12))
                            .lineLimit(1)
                        Spacer()
                        Button(text.removeButton) { removePin(entry.key) }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                    }
                }
            } header: {
                Text(text.pinnedTitle)
            }

            Section {
                if hidden.isEmpty {
                    Text(text.hiddenEmpty)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(hidden, id: \.key) { entry in
                    HStack {
                        Text(entry.title)
                            .font(.system(size: 12))
                            .lineLimit(1)
                        Spacer()
                        Button(text.removeButton) { unhide(entry.key) }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                    }
                }
                Button(text.forgetAllButton) {
                    CommandBarService.shared.forgetLearnedRanking()
                }
            } header: {
                Text(text.hiddenTitle)
            }
        }
        .formStyle(.grouped)
        .observesSecureInput()
        .sheet(item: $managing) { kind in
            CommandBarAppShortcutsView(kind: kind)
        }
        .sheet(item: $editing) { link in
            CommandBarLinkEditor(draft: link, text: text, common: common) { saved in
                save(saved)
                editing = nil
            } cancel: {
                editing = nil
            }
        }
    }

    // MARK: - The places the person saved

    private var links: [CommandBarLink] { CommandBarLinks.decode(linksData) }

    private var boundRows: [NamedRow] {
        CommandBarRowShortcuts.decode(rowShortcutsRaw)
            .map { NamedRow(key: $0.key, title: title(forKey: $0.key), alias: $0.value.displayString) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private func removeRowShortcut(_ key: String) {
        var next = CommandBarRowShortcuts.decode(rowShortcutsRaw)
        next.removeValue(forKey: key)
        rowShortcutsRaw = CommandBarRowShortcuts.encode(next) ?? ""
        CommandBarService.shared.syncWithPreferences()
    }

    private func save(_ link: CommandBarLink) {
        var next = links
        if let index = next.firstIndex(where: { $0.id == link.id }) {
            next[index] = link
        } else {
            next.append(link)
        }
        linksData = CommandBarLinks.encode(next) ?? Data()
    }

    private func removeLink(_ link: CommandBarLink) {
        linksData = CommandBarLinks.encode(links.filter { $0.id != link.id }) ?? Data()
    }

    // MARK: - The lists, resolved to something readable

    private struct NamedRow {
        let key: String
        let title: String
        let alias: String
    }

    /// A key whose row is not in the catalog right now (an app that was
    /// removed) still shows, by its key, so nothing the person set can become
    /// invisible and unremovable. An uninstalled hub feature is dropped
    /// instead: its pin is not a leftover id.
    private func title(forKey key: String) -> String {
        service.entryTitle(forStableKey: key) ?? key
    }

    private var named: [NamedRow] {
        CommandBarPreferences.decodeAliases(aliasesRaw)
            .map { NamedRow(key: $0.key, title: title(forKey: $0.key), alias: $0.value) }
            .sorted { $0.alias.localizedStandardCompare($1.alias) == .orderedAscending }
    }

    private var pinned: [NamedRow] {
        CommandBarPreferences.listedPins(
            CommandBarPreferences.decodePins(pinsRaw),
            present: service.presentStableKeys)
            .map { NamedRow(key: $0, title: title(forKey: $0), alias: "") }
    }

    private var hidden: [NamedRow] {
        CommandBarPreferences.decodeHidden(hiddenRaw)
            .sorted()
            .map { NamedRow(key: $0, title: title(forKey: $0), alias: "") }
    }

    private var aliasText: CommandBarAliasStrings { FeatureStrings.commandBarAliases(l10n.language) }

    /// One kind of result: what it is, the name that searches it alone, and
    /// its switch.
    private func sourceRow(_ name: String, symbol: String, isOn: Binding<Bool>, isFixed: Bool = false,
                           alias: String, owner: @escaping (String) -> String?,
                           save: @escaping (String) -> Void) -> some View {
        HStack(spacing: 12) {
            Label(name, systemImage: symbol)
            Spacer(minLength: 8)
            CommandBarAliasField(name: name, savedAlias: alias, placeholder: text.appAliasLabel,
                                 owner: owner, save: save,
                                 report: { problem in aliasProblem = problem.map { "\(name): \($0)" } })
                .frame(width: 120)
                .disabled(!isOn.wrappedValue)
            Toggle(name, isOn: isOn)
                .labelsHidden()
                .disabled(isFixed)
        }
    }

    /// Opens the list where each command or app is switched, named and bound.
    private func manageRow(_ kind: CommandBarAppShortcutsView.Kind, title: String, symbol: String) -> some View {
        let source: CommandBarSource = kind == .apps ? .apps : .actions
        let off = CommandBarPreferences.decodeHidden(hiddenRaw)
            .filter { CommandBarPreferences.source(ofRowID: $0) == source }.count
        return Button { managing = kind } label: {
            HStack(spacing: 8) {
                Label(title, systemImage: symbol)
                Spacer()
                if off > 0 {
                    Text(String(format: aliasText.offCountFormat, off)).foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func binding(for source: CommandBarSource) -> Binding<Bool> {
        Binding {
            CommandBarPreferences.isEnabled(source, disabledRaw: disabledSources)
        } set: { isOn in
            var current = CommandBarPreferences.disabledSources(from: disabledSources)
            if isOn { current.remove(source) } else { current.insert(source) }
            disabledSources = CommandBarPreferences.storageValue(for: current)
            CommandBarService.shared.syncWithPreferences()
        }
    }

    private func title(for source: CommandBarSource) -> String {
        switch source {
        case .actions: return text.sourceActions
        case .apps: return text.sourceApps
        case .menus: return text.sourceMenus
        case .windows: return text.sourceWindows
        case .quitApps: return text.sourceQuitApps
        case .uninstallApps: return l10n.s.uninstallerName
        case .settingsPages: return text.sourceSettingsPages
        case .macSettings: return text.sourceMacSettings
        case .snippets: return text.sourceSnippets
        case .clipboard: return text.sourceClipboard
        case .emoji: return text.sourceEmoji
        case .folders: return text.sourceFolders
        case .answers: return text.sourceAnswers
        case .calculator: return text.sourceCalculator
        case .selection: return text.sourceSelection
        case .links: return text.linksTitle
        case .files: return text.sourceFiles
        case .killProcess: return FeatureStrings.killProcess(l10n.language).pageTitle
        }
    }

    // MARK: - The folders a file search looks in

    private var fileScopes: [String] {
        CommandBarFileSearchSupport.decodeList(fileScopesRaw)
    }

    private var fileIgnores: [String] {
        CommandBarFileSearchSupport.decodeList(fileIgnoresRaw)
    }

    /// Stored with a tilde, so a list made on one Mac still points somewhere
    /// on another and a settings export stays portable.
    private func addFileScope() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        let added = panel.urls.map { ($0.path as NSString).abbreviatingWithTildeInPath }
        writeFileScopes(fileScopes + added)
    }

    private func removeFileScope(_ scope: String) {
        writeFileScopes(fileScopes.filter { $0 != scope })
    }

    private func addFileIgnore() {
        let pattern = ignoreDraft.trimmingCharacters(in: .whitespaces)
        guard !pattern.isEmpty else { return }
        ignoreDraft = ""
        writeFileIgnores(fileIgnores + [pattern])
    }

    private func removeFileIgnore(_ pattern: String) {
        writeFileIgnores(fileIgnores.filter { $0 != pattern })
    }

    /// Both lists are resolved once and kept, so typing never pays for
    /// reading them; the service is told the moment they change.
    private func writeFileScopes(_ scopes: [String]) {
        fileScopesRaw = CommandBarFileSearchSupport.encodeList(scopes)
        CommandBarService.shared.syncWithPreferences()
    }

    private func writeFileIgnores(_ patterns: [String]) {
        fileIgnoresRaw = CommandBarFileSearchSupport.encodeList(patterns)
        CommandBarService.shared.syncWithPreferences()
    }

    private func removeAlias(_ key: String) {
        var aliases = CommandBarPreferences.decodeAliases(aliasesRaw)
        aliases.removeValue(forKey: key)
        aliasesRaw = CommandBarPreferences.encodeAliases(aliases) ?? ""
    }

    private func removePin(_ key: String) {
        pinsRaw = CommandBarPreferences.encodePins(
            CommandBarPreferences.decodePins(pinsRaw).filter { $0 != key })
    }

    private func unhide(_ key: String) {
        var keys = CommandBarPreferences.decodeHidden(hiddenRaw)
        keys.remove(key)
        hiddenRaw = CommandBarPreferences.encodeHidden(keys)
        CommandBarService.shared.syncWithPreferences()
    }
}

/// Saving a place: a name to call it by, where it goes, and the words that
/// get filled in when it opens. Deliberately three fields and a picker — the
/// person has to look at it once and know what to do.
private struct CommandBarLinkEditor: View {
    @State var draft: CommandBarLink
    let text: CommandBarFeatureStrings
    let common: SnippetFeatureStrings
    let save: (CommandBarLink) -> Void
    let cancel: () -> Void

    @ObservedObject private var l10n = L10n.shared

    private var canSave: Bool {
        !draft.name.trimmingCharacters(in: .whitespaces).isEmpty
            && !draft.destination.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(text.linksTitle)
                .font(.system(size: 15, weight: .semibold))

            Picker("", selection: $draft.kind) {
                Text(text.linkKindLink).tag(CommandBarLink.Kind.link)
                Text(text.linkKindPlace).tag(CommandBarLink.Kind.place)
                Text(text.linkKindScript).tag(CommandBarLink.Kind.script)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            VStack(alignment: .leading, spacing: 5) {
                Text(common.nameLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("", text: $draft.name)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(text.linkDestinationLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    TextField("", text: $draft.destination)
                        .textFieldStyle(.roundedBorder)
                    if draft.kind == .place || draft.kind == .script {
                        // Typing a path by hand is how people get it wrong.
                        Button(FeatureStrings.radialMenu(l10n.language).chooseButton) {
                            chooseDestination()
                        }
                    }
                }
            }

            if draft.kind != .script {
                VStack(alignment: .leading, spacing: 6) {
                    Text(text.linkPlaceholdersHint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        ForEach(CommandBarLinkPlaceholder.allCases) { placeholder in
                            Button {
                                draft.destination += placeholder.token
                            } label: {
                                VStack(spacing: 1) {
                                    Text(placeholder.token)
                                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                    Text(meaning(of: placeholder))
                                        .font(.system(size: 9))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Color.primary.opacity(0.06)))
                            }
                            .buttonStyle(.plain)
                            .help(meaning(of: placeholder))
                        }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text(text.scriptHint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Toggle(text.scriptRunsWithoutArgument, isOn: $draft.runsWithoutArgument)
                        .font(.caption)
                    Toggle(text.scriptRunsDirectly, isOn: $draft.runsDirectly)
                        .font(.caption)
                }
            }

            HStack {
                Spacer()
                Button(l10n.s.uninstallerCancel, action: cancel)
                Button(common.saveButton) {
                    var clean = draft
                    clean.name = clean.name.trimmingCharacters(in: .whitespaces)
                    clean.destination = clean.destination.trimmingCharacters(in: .whitespaces)
                    save(clean)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canSave)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private func meaning(of placeholder: CommandBarLinkPlaceholder) -> String {
        switch placeholder {
        case .query: return text.placeholderQuery
        case .clipboard: return text.placeholderClipboard
        case .selection: return text.placeholderSelection
        case .date: return text.placeholderDate
        }
    }

    private func chooseDestination() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        // A script is a file, never a folder; a place can be either.
        panel.canChooseDirectories = draft.kind == .place
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        draft.destination = url.path
        if draft.name.isEmpty { draft.name = url.lastPathComponent }
    }
}
