// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Advanced-page section for settings sync: opt in, pick a shared file, choose
/// categories (with a separate consent for snippets), make the first-connection
/// choice, resolve conflicts, and read status. See `SettingsSync`.
struct SettingsSyncSection: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var sync = SettingsSync.shared

    private var s: SettingsSyncStrings { SettingsSyncStrings.localized(l10n.language) }

    private var defaultCategories: Set<SettingsSyncSupport.SyncCategory> {
        [.shortcuts, .windowLayout, .appearance]
    }

    var body: some View {
        Section {
            Text(s.sectionDescription)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Toggle(s.enableToggle, isOn: enabledBinding)

            if sync.isEnabled {
                fileRow

                Divider()

                Text(s.categoriesTitle).font(.caption).bold()
                ForEach(SettingsSyncSupport.SyncCategory.allCases, id: \.self) { category in
                    Toggle(categoryTitle(category), isOn: categoryBinding(category))
                }
                if sync.categories.contains(.snippets) {
                    Text(s.snippetsWarning)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }

                firstConnectionControls
                statusRow
                conflictControls

                if sync.hasLocalSnapshot {
                    Button(s.restoreSnapshot) { _ = sync.restoreSnapshot() }
                        .controlSize(.small)
                }
            }
        } header: {
            Text(s.sectionTitle)
        }
    }

    // MARK: Enable / disable

    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { sync.isEnabled },
            set: { on in
                if on {
                    if let url = sync.syncURL {
                        // Use the saved selection as-is, even when it is empty:
                        // an explicitly cleared selection is a real choice and
                        // must not silently fall back to the defaults.
                        sync.enable(url: url, categories: sync.categories)
                    } else {
                        chooseExistingFile()
                    }
                } else {
                    sync.disable()
                }
            })
    }

    // MARK: File

    private var fileRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(sync.syncURL.map { ($0.path as NSString).abbreviatingWithTildeInPath }
                 ?? s.noFileChosen)
                .font(.caption)
                .foregroundStyle(sync.syncURL == nil ? .secondary : .primary)
                .lineLimit(2)
                .truncationMode(.middle)
            FlowLayoutLite(spacing: 8) {
                Button(sync.syncURL == nil ? s.chooseFile : s.changeFile) {
                    chooseExistingFile()
                }
                Button(s.createFile) { createNewFile() }
            }
        }
        .padding(.vertical, 2)
    }

    private func chooseExistingFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.propertyList, .data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        applyChosenFile(url)
    }

    private func createNewFile() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Vorssaint Sync.plist"
        panel.allowedContentTypes = [.propertyList]
        panel.canCreateDirectories = true
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        applyChosenFile(url)
    }

    private func applyChosenFile(_ url: URL) {
        if sync.isEnabled {
            sync.setURL(url)
        } else {
            let cats = sync.syncURL == nil && sync.categories.isEmpty
                ? defaultCategories : sync.categories
            sync.enable(url: url, categories: cats)
        }
    }

    // MARK: Categories

    private func categoryBinding(_ category: SettingsSyncSupport.SyncCategory) -> Binding<Bool> {
        Binding(
            get: { sync.categories.contains(category) },
            set: { on in
                var next = sync.categories
                if on { next.insert(category) } else { next.remove(category) }
                sync.setCategories(next)
            })
    }

    private func categoryTitle(_ category: SettingsSyncSupport.SyncCategory) -> String {
        switch category {
        case .shortcuts: return s.categoryShortcuts
        case .windowLayout: return s.categoryWindowLayout
        case .appearance: return s.categoryAppearance
        case .snippets: return s.categorySnippets
        }
    }

    // MARK: First connection

    @ViewBuilder
    private var firstConnectionControls: some View {
        switch sync.status {
        case .chooseUseOrPublish:
            VStack(alignment: .leading, spacing: 6) {
                Text(s.firstConnectionTitle).font(.caption).bold()
                Text(s.firstConnectionBody)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                FlowLayoutLite(spacing: 8) {
                    Button(s.useShared) { sync.useSharedSettings() }
                    Button(s.publishThisMac) { sync.publishLocalSettings() }
                }
            }
        case .readyToPublish:
            VStack(alignment: .leading, spacing: 6) {
                Text(s.statusReadyToPublish)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button(s.publishAction) { sync.publishLocalSettings() }
            }
        default:
            EmptyView()
        }
    }

    // MARK: Status

    @ViewBuilder
    private var statusRow: some View {
        switch sync.status {
        case .disabled:
            EmptyView()
        case .syncing:
            Label(s.statusSyncing, systemImage: "arrow.triangle.2.circlepath")
                .font(.caption).foregroundStyle(.green)
        case .pendingConflict:
            Label(s.statusPendingConflict, systemImage: "exclamationmark.triangle")
                .font(.caption).foregroundStyle(.orange)
        case .error(let message):
            Label(message.isEmpty ? s.statusError : message, systemImage: "exclamationmark.triangle.fill")
                .font(.caption).foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        case .readyToPublish, .chooseUseOrPublish:
            EmptyView()
        }
    }

    // MARK: Conflicts

    @ViewBuilder
    private var conflictControls: some View {
        if !sync.pendingConflicts.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(s.conflictTitle).font(.caption).bold()
                Text(s.conflictBody)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(sync.pendingConflicts) { conflict in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(conflict.key).font(.caption2).foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            Text(localDescription(conflict.localValue))
                                .font(.caption)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text("↔")
                            Text(localDescription(conflict.sharedValue))
                                .font(.caption)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        FlowLayoutLite(spacing: 8) {
                            Button(s.keepThisMac) {
                                sync.resolveConflict(key: conflict.key, choice: .keepThisMac)
                            }
                            Button(s.useSharedVersion) {
                                sync.resolveConflict(key: conflict.key, choice: .useShared)
                            }
                        }
                    }
                    .padding(8)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    private func localDescription(_ value: Any?) -> String {
        switch value {
        case nil: return "—"
        case let string as String: return string
        case let number as NSNumber: return number.stringValue
        case let data as Data: return "(\(data.count) bytes)"
        default: return String(describing: value!)
        }
    }
}
