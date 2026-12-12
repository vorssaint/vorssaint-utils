// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum ClaudeAccountLimitsTests {
    static func run(_ suite: TestSuite) {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent("claude-accounts-" + UUID().uuidString)
        let home = root.appending(path: "home")
        defer { try? manager.removeItem(at: root) }
        let domain = "com.vorssaint.tests.claude-accounts." + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: domain) else { return suite.expect(false, "Claude account defaults") }
        defer { defaults.removePersistentDomain(forName: domain) }
        do {
            try manager.createDirectory(at: home, withIntermediateDirectories: true)
            let usual = ClaudeAccountProfile()
            suite.expect(ClaudeAccountProfile.found(home: home, selected: usual) == [usual],
                         "Without profiles the chosen login is the only one")
            try Data("{}".utf8).write(to: home.appending(path: ".claude.json"))
            suite.expect(ClaudeAccountProfile.found(home: home, selected: usual) == [usual],
                         "The usual ~/.claude alone keeps the provider's own card")
            for name in [".claude-work", ".claude-nik"] {
                try profile(home.appending(path: name))
            }
            // A plugin's data folder is no profile.
            try manager.createDirectory(at: home.appending(path: ".claude-mem/projects"), withIntermediateDirectories: true)
            // A folder chosen in Settings can have any name and live anywhere.
            let custom = root.appending(path: "Accounts/Client")
            try profile(custom)
            let chosen = ClaudeAccountProfile(directory: custom.path)

            let found = ClaudeAccountProfile.found(home: home, selected: chosen)
            let names = found.map { $0.name(defaultName: "Default") }
            suite.expect(names == ["Default", "nik", "work", "Client"],
                         "Every profile is found, the chosen folder kept beside them")
            suite.expect(ClaudeAccountProfile.found(home: home, selected: found[2]).count == 3,
                         "A chosen profile that was also found is listed once")

            let alone = AgentLogRoot.all(home: home, claudeProfile: chosen, providers: [.claude], defaults: defaults)
                .map { $0.url.deletingLastPathComponent().lastPathComponent }
            suite.expect(alone == ["Client"], "Until every profile is on, only the chosen one counts")
            defaults.set(true, forKey: DefaultsKey.notchAgentsAllClaudeProfiles)
            let roots = AgentLogRoot.all(home: home, claudeProfile: chosen, providers: [.claude], defaults: defaults)
                .map { $0.url.deletingLastPathComponent().lastPathComponent }
            // The usual login reads ~/.claude and ~/.config/claude.
            suite.expect(roots == [".claude", "claude", ".claude-nik", ".claude-work", "Client"],
                         "Spend reads every profile's logs, the chosen folder's included")

            ClaudeAccountProfile.setHidden(true, id: found[1].id, in: defaults)
            ClaudeAccountProfile.setHidden(true, id: usual.id, in: defaults)
            let counted = AgentLogRoot.all(home: home, claudeProfile: chosen, providers: [.claude], defaults: defaults)
                .map { $0.url.deletingLastPathComponent().lastPathComponent }
            suite.expect(counted == [".claude-work", "Client"], "A profile turned off is not counted in spend")
            suite.expect(ClaudeAccountProfile.counted(home: home, selected: usual, defaults: defaults)
                            .map { $0.name(defaultName: "Default") } == ["work"],
                         "Cards and spend count the same profiles")
            ClaudeAccountProfile.setHidden(false, id: found[1].id, in: defaults)
            ClaudeAccountProfile.setHidden(false, id: usual.id, in: defaults)

            let card = found[3].limitsProfile(defaultName: "Default")
            suite.expect(card.isClaude && card.id != found[3].id && card.directory == custom.path,
                         "A Claude profile's card is kept apart from Codex homes")
            suite.expect(CodexAccountProfile.decode(CodexAccountProfile.encode([card])).isEmpty,
                         "Claude profiles are never restored from saved Codex homes")

            let tiles = NotchAgentSupport.tiles(cards: [.limits], providers: [.claude],
                                                claudeAccount: chosen.id, claudeAccounts: found.map(\.id))
            suite.expect(tiles.map(\.accountID) == found.map(\.id), "Each Claude profile has a limits card")

            let plans = [AgentPlan(name: "Pro", monthlyPrice: 20), AgentPlan(name: "Max 5×", monthlyPrice: 100)]
            let combined = ClaudeAccountProfile.combined(plans + [AgentPlan(name: "Team", monthlyPrice: nil)])
            suite.expect(combined?.monthlyPrice == 120 && combined?.name.contains(" + ") == true,
                         "Claude plans combine at the sum of their known prices")
            suite.expect(ClaudeAccountProfile.combined([AgentPlan(name: "Team", monthlyPrice: nil)]) == nil,
                         "Plans without a known price give no multiple")

            hiding(suite, profiles: found)
        } catch { suite.expect(false, "Claude account contract: \(error)") }
        strings(suite)
    }

    private static func profile(_ folder: URL) throws {
        try FileManager.default.createDirectory(at: folder.appending(path: "projects"), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: folder.appending(path: ".claude.json"))
    }

    private static func hiding(_ suite: TestSuite, profiles: [ClaudeAccountProfile]) {
        let domain = "com.vorssaint.tests.claude-cards." + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: domain) else { return suite.expect(false, "Claude card defaults") }
        defer { defaults.removePersistentDomain(forName: domain) }
        let service = CodexProfileLimitsService(defaults: defaults, reader: { _, _, _ in .failure(.unavailable) },
                                                claudeProfiles: { profiles })
        let ids = profiles.map { $0.limitsProfile(defaultName: "Default").id }
        service.synchronize()
        suite.expect(service.states.isEmpty && service.claudePlan == nil, "Claude profile cards wait for every profile to be on")
        defaults.set(true, forKey: DefaultsKey.notchAgentsAllClaudeProfiles)
        service.synchronize()
        suite.expect(service.states.map(\.id) == ids, "Every Claude profile shows while none is turned off")

        ClaudeAccountProfile.setHidden(true, id: profiles[0].id, in: defaults)
        service.synchronize()
        suite.expect(service.states.map(\.id) == Array(ids.dropFirst()), "A profile turned off loses its card")

        ClaudeAccountProfile.setHidden(false, id: profiles[0].id, in: defaults)
        service.synchronize()
        suite.expect(service.states.map(\.id) == ids, "Turning a profile back on restores its card")

        let single = CodexProfileLimitsService(defaults: defaults, reader: { _, _, _ in .failure(.unavailable) },
                                               claudeProfiles: { [profiles[0]] })
        single.synchronize()
        suite.expect(single.states.isEmpty && single.claudePlan == nil,
                     "A single profile keeps the provider's own card and plan")

        let payload: [String: Any] = [SettingsBackupSupport.formatVersionKey: 1,
            SettingsBackupSupport.settingsKey: [DefaultsKey.notchAgentsHiddenClaudeProfiles: ["/Users/someone/.claude-work"]]]
        suite.expect(!SettingsBackupSupport.exportKeys().contains(DefaultsKey.notchAgentsHiddenClaudeProfiles)
                        && SettingsBackupSupport.sanitizedSettings(from: payload)?[DefaultsKey.notchAgentsHiddenClaudeProfiles] == nil,
                     "Turned-off Claude profiles, folders on this Mac, stay out of settings backups")
    }

    private static func strings(_ suite: TestSuite) {
        for language in AppLanguage.allCases {
            let text = FeatureStrings.claudeProfileCards(language)
            suite.expect(!text.title.isEmpty && text.explanation.contains("~/.claude-work"),
                         "Claude account settings are translated for \(language.rawValue)")
        }
    }
}
