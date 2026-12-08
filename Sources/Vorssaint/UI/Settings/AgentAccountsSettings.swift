// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// More than one login on the AI page: extra Claude account folders shown
/// together, and the memory of accounts that signed out. Plain English for
/// now, like other newer settings pages.
struct AgentAccountsSettings: View {
    @AppStorage(DefaultsKey.notchAgentsRememberAccounts) private var remember = true
    @AppStorage(DefaultsKey.notchAgentsClaudeExtraProfiles) private var saved = ""
    @AppStorage(DefaultsKey.notchAgentsClaudeProfile) private var followed = ""
    @ObservedObject private var memory = AgentAccountMemory.shared
    let showsClaude: Bool
    @State private var message: String?

    private var folders: [ClaudeAccountProfile] { ClaudeExtraAccountsService.decode(saved) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(AgentAccountText.settingsTitle).font(.subheadline.weight(.medium))
            SettingsRow(symbol: "clock.arrow.circlepath", title: AgentAccountText.remember,
                        caption: AgentAccountText.rememberHelp) {
                Toggle(AgentAccountText.remember, isOn: $remember).labelsHidden().toggleStyle(.switch)
            }
            if showsClaude {
                ForEach(folders) { folder in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Claude · " + folder.name(defaultName: "Claude")).font(.callout)
                            Text(folder.directory).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                .truncationMode(.middle).help(folder.directory)
                        }
                        Spacer()
                        Button { save(folders.filter { $0.id != folder.id }) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.plain).help(AgentAccountText.remove).accessibilityLabel(AgentAccountText.remove)
                    }
                }
                HStack {
                    Button(AgentAccountText.findClaude) { findFolders() }
                        .disabled(folders.count >= ClaudeExtraAccountsService.maximum)
                    Button(AgentAccountText.addClaudeFolder) { addFolder() }
                        .disabled(folders.count >= ClaudeExtraAccountsService.maximum)
                }
                Text(AgentAccountText.addClaudeHelp).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if remember {
                if memory.ledger.accounts.isEmpty {
                    Text(AgentAccountText.noneRemembered).font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(memory.ledger.accounts) { entry in
                        HStack(spacing: 8) {
                            Text(entry.provider.displayName + " · " + entry.label).font(.callout).lineLimit(1)
                            Spacer()
                            Button { memory.forget(provider: entry.provider, id: entry.id) } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.plain).help(AgentAccountText.forget).accessibilityLabel(AgentAccountText.forget)
                        }
                    }
                    Button(AgentAccountText.forgetAll) { memory.forgetAll() }
                }
            }
            if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
        }
        .onChange(of: remember) { _, _ in memory.synchronize() }
        .onChange(of: saved) { _, _ in ClaudeExtraAccountsService.shared.synchronize() }
    }

    private func save(_ profiles: [ClaudeAccountProfile]) {
        saved = ClaudeExtraAccountsService.encode(profiles)
    }

    /// Account folders in the usual places: `~/.claude-<name>` and `~/.config/claude`. The
    /// ordinary `~/.claude` is the default login, which already has its card.
    private func findFolders() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let usual = home.appending(path: ".claude", directoryHint: .isDirectory).standardizedFileURL.path
        let existing = Set(folders.map(\.directory))
        let found = ClaudeAccountProfile.discover(home: home).filter {
            URL(fileURLWithPath: $0.directory).standardizedFileURL.path != usual
                && $0.directory != followed && !existing.contains($0.directory)
        }
        guard !found.isEmpty else { message = AgentAccountText.nothingFound; return }
        save(Array((folders + found).prefix(ClaudeExtraAccountsService.maximum)))
        message = AgentAccountText.found(found.count)
    }

    private func addFolder() {
        message = nil
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        let home = FileManager.default.homeDirectoryForCurrentUser
        panel.directoryURL = home
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let profile = ClaudeAccountProfile(directory: url.path)
        guard profile.isAvailable(home: home) else { message = AgentAccountText.invalidFolder; return }
        guard !folders.contains(profile), profile.directory != followed else { message = AgentAccountText.alreadyShown; return }
        save(folders + [profile])
    }
}
