// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// A switch for every Claude Code profile at once, then each profile found on
/// this Mac with a switch for its limits card and its spend. Shown only once
/// there is more than one.
struct ClaudeProfileCardsSettings: View {
    @AppStorage(DefaultsKey.notchAgentsClaudeProfile) private var selected = ""
    @AppStorage(DefaultsKey.notchAgentsAllClaudeProfiles) private var everyProfile = false
    @ObservedObject private var l10n = L10n.shared
    /// Bumped by a switch so the section redraws: the hidden profiles are a
    /// list, which `@AppStorage` cannot hold.
    @State private var revision = 0
    private var text: ClaudeProfileCardsStrings { FeatureStrings.claudeProfileCards(l10n.language) }

    var body: some View {
        // Read on each draw, not on appear: with one profile the section has
        // nothing on screen, so an appear handler would never run.
        let profiles = ClaudeAccountProfile.found(selected: ClaudeAccountProfile(directory: selected))
        let hidden = ClaudeAccountProfile.hiddenIDs()
        let defaultName = FeatureStrings.claudeAccount(l10n.language).defaultAccount
        Group {
            if profiles.count > 1 {
                VStack(alignment: .leading, spacing: 10) {
                    Text(text.title).font(.subheadline.weight(.medium))
                    Toggle(text.everyProfile, isOn: $everyProfile)
                        .toggleStyle(TrailingSwitchToggleStyle())
                        .onChange(of: everyProfile) { _, _ in AgentUsageService.shared.syncWithPreferences() }
                    Text(text.explanation)
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if everyProfile { ForEach(profiles) { profile in
                        Toggle(isOn: Binding(
                            get: { !hidden.contains(profile.id) },
                            set: { shown in
                                ClaudeAccountProfile.setHidden(!shown, id: profile.id)
                                revision += 1
                                AgentUsageService.shared.syncWithPreferences()
                            })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(profile.name(defaultName: defaultName))
                                if !profile.isDefault {
                                    Text(profile.directory).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                        .truncationMode(.middle).help(profile.directory)
                                }
                            }
                        }
                        .toggleStyle(TrailingSwitchToggleStyle())
                        .accessibilityLabel("Claude · " + profile.name(defaultName: defaultName))
                    } }
                }
                .id(revision)
            }
        }
    }
}
