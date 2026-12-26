// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum ClaudeAccountProfileTests {
    static func run(_ suite: TestSuite) {
        let manager = FileManager.default
        let home = manager.temporaryDirectory.appending(path: "vorssaint-claude-profiles-\(UUID())")
        defer { try? manager.removeItem(at: home) }
        do {
            try manager.createDirectory(at: home, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let personal = ClaudeAccountProfile()
            let work = ClaudeAccountProfile(directory: home.appending(path: ".claude-work account").path)
            for (profile, name, used) in [(personal, "personal", 91), (work, "work", 12)] {
                let folder = profile.configurationURL(home: home)
                try manager.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                try saveAccount(name, to: profile.profileURL(home: home))
                try Data(String(used).utf8).write(to: folder.appending(path: "test-usage"))
                let log = folder.appending(path: "projects/project/session.jsonl")
                try manager.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
                // The same session/message ids in separate accounts must not
                // make one account's counts survive a switch to the other.
                let line = #"{"type":"assistant","timestamp":\#(Date().timeIntervalSince1970),"sessionId":"session","requestId":"r","message":{"id":"m","model":"claude-opus-5-5","stop_reason":"end_turn","usage":{"input_tokens":\#(used),"output_tokens":1}}}"#
                try Data((line + "\n").utf8).write(to: log)
            }
            suite.expect(personal.profileURL(home: home) == home.appending(path: ".claude.json")
                            && work.profileURL(home: home) == work.configurationURL(home: home).appending(path: ".claude.json")
                            && personal.read(home: home).identity?.email == "personal@example.invalid"
                            && work.read(home: home).identity?.email == "work@example.invalid",
                         "default and explicit Claude profiles read their own account metadata")
            let discovered = ClaudeAccountProfile.discover(home: home)
            suite.expect(discovered == [work],
                         "profile discovery preserves the work folder: \(discovered.map(\.directory)); expected \(work.directory)")
            try groupedProfiles(suite, home: home, work: work)
            let defaultRoots = AgentLogRoot.all(home: home)
            let workRoots = AgentLogRoot.all(home: home, claudeProfile: work)
            suite.expect(workRoots.filter { $0.provider == .claude }.map(\.url)
                            == work.logURLs(home: home).map(AgentLogRoot.canonical)
                            && workRoots.filter { $0.provider != .claude } == defaultRoots.filter { $0.provider != .claude },
                         "the selected Claude profile replaces only Claude's log roots")
            let host = AgentUsageReadTests.Host()
            host.home = home
            host.start(session: 1, providers: [.claude], cancellation: AgentUsageReadTests.Cancellation())
            let saved = AgentUsageArchive.Contents(providers: [.claude], store: host.store.saved,
                                                   cursors: host.cursors.values.map(\.saved))
            suite.expect(host.snapshot.usage(.today).total.tokens.input == 91, "the default profile starts with its own history")
            host.start(session: 2, providers: [.claude], cancellation: AgentUsageReadTests.Cancellation(), claudeProfile: work)
            let watchedFolder = AgentLogRoot.canonical(work.configurationURL(home: home)).path + "/"
            suite.expect(host.snapshot.usage(.today).total.tokens.input == 12 && host.store.records.count == 1
                            && host.watchedRoots.allSatisfy { $0.provider != .claude || $0.url.path.hasPrefix(watchedFolder) },
                         "switching profiles replaces history and watches: tokens \(host.snapshot.usage(.today).total.tokens.input), records \(host.store.records.count), roots \(host.watchedRoots.map { $0.url.path }), profile \(work.directory)")
            let resumed = AgentUsageArchive.resume(saved, logs: Set(host.cursors.keys), since: Date().addingTimeInterval(-86_400))
            suite.expect(resumed.store.records.isEmpty && resumed.cursors.isEmpty,
                         "a previous profile's cached history cannot enter the new profile on relaunch")
            host.start(session: 3, providers: [.claude], cancellation: AgentUsageReadTests.Cancellation())
            suite.expect(host.snapshot.usage(.today).total.tokens.input == 91, "choosing the default account again restores its own history")

            try environment(suite, home: home, work: work)
            try conversations(suite, home: home, work: work)
            try sourceChanges(suite, home: home, work: work)
            try desktopRecovery(suite, home: home.appending(path: "desktop"))
            try desktopAlerts(suite, home: home.appending(path: "alerts"))
            try boundaries(suite, home: home, work: work)
        } catch { suite.expect(false, "Claude account profiles: \(error)") }
        for language in AppLanguage.allCases {
            let text = FeatureStrings.claudeAccount(language)
            suite.expect([text.title, text.defaultAccount, text.chooseFolder, text.explanation, text.invalidFolder,
                          text.unknownAccount, text.noLimits, text.signInHelp].allSatisfy { !$0.isEmpty },
                         "Claude account selection is localized in \(language.rawValue)")
        }
        let payload: [String: Any] = [SettingsBackupSupport.formatVersionKey: SettingsBackupSupport.formatVersion,
            SettingsBackupSupport.settingsKey: [DefaultsKey.notchAgentsClaudeProfile: "/private/account"]]
        suite.expect(Defaults.registeredDefaults[DefaultsKey.notchAgentsClaudeProfile] as? String == ""
                        && !SettingsBackupSupport.exportKeys().contains(DefaultsKey.notchAgentsClaudeProfile)
                        && SettingsBackupSupport.sanitizedSettings(from: payload)?[DefaultsKey.notchAgentsClaudeProfile] == nil,
                     "the default remains unchanged and account folders never travel in settings backups")
        let tiles = NotchAgentSupport.tiles(cards: [.limits], providers: [.claude, .codex], claudeAccount: "work")
        suite.expect(tiles.first?.accountID == "work" && tiles.last?.accountID == nil
                        && NotchAgentSupport.height(of: tiles) == NotchAgentSupport.accountCardHeight,
                     "a selected Claude account has room for its identity, refresh and failure state")
    }

    private static func saveAccount(_ name: String, to url: URL) throws {
        try JSONSerialization.data(withJSONObject: ["oauthAccount": ["accountUuid": name, "emailAddress": "\(name)@example.invalid",
            "organizationUuid": "same-organization", "organizationType": "claude_max"]]).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private static func groupedProfiles(_ suite: TestSuite, home: URL, work: ClaudeAccountProfile) throws {
        let manager = FileManager.default
        let group = home.appending(path: ".claude-accounts", directoryHint: .isDirectory)
        func folder(_ url: URL) throws {
            try manager.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        @discardableResult func login(_ path: String) throws -> ClaudeAccountProfile {
            let url = home.appending(path: path, directoryHint: .isDirectory)
            try folder(url)
            let profile = ClaudeAccountProfile(directory: url.path)
            try saveAccount(url.lastPathComponent, to: profile.profileURL(home: home))
            return profile
        }
        func discover() -> [ClaudeAccountProfile] { ClaudeAccountProfile.discover(home: home) }
        try folder(group)
        let account = try login(".claude-accounts/work team")
        try login(".claude-accounts/.hidden")
        try login(".claude-accounts/empty/too-deep")
        try login(".claude/projects/other")
        try login(".claude-work account/other")
        try manager.createSymbolicLink(at: group.appending(path: "alias"), withDestinationURL: account.configurationURL(home: home))
        suite.expect(discover() == [account, work] && account.read(home: home).identity?.account == "work team",
                     "only visible logins one level below a group are discovered, preserving the configuration path")

        let underscored = try login(".claude_work")
        suite.expect(discover() == [account, work, underscored] && underscored.name(defaultName: "Default") == "work",
                     "a login folder named with an underscore is discovered and named like a hyphenated one")
        try folder(home.appending(path: ".claude_empty"))
        try login(".claudework")
        suite.expect(discover() == [account, work, underscored],
                     "a folder without a login, or that only shares the prefix, is not offered")
        for name in [".claude_work", ".claude_empty", ".claudework"] { try manager.removeItem(at: home.appending(path: name)) }

        let linkedHome = home.appending(path: "linked-home", directoryHint: .isDirectory)
        try manager.createSymbolicLink(at: linkedHome, withDestinationURL: home)
        let expected = linkedHome.appending(path: ".claude-accounts/work team", directoryHint: .isDirectory)
        suite.expect(ClaudeAccountProfile.discover(home: linkedHome).first?.directory == expected.path,
                     "a link in the trusted home path preserves the spelling used for sign-in")
        try manager.removeItem(at: linkedHome)

        try manager.setAttributes([.posixPermissions: 0o770], ofItemAtPath: home.path)
        suite.expect(!discover().contains(account) && !account.isAvailable(home: home),
                     "a writable home cannot supply a trusted group")
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: home.path)
        try manager.setAttributes([.posixPermissions: 0o702], ofItemAtPath: account.directory)
        suite.expect(discover() == [work], "a private group cannot make a writable child safe")
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: account.directory)
        for mode in [0o660, 0o602] {
            let path = account.profileURL(home: home).path
            try manager.setAttributes([.posixPermissions: mode], ofItemAtPath: path)
            suite.expect(discover() == [work] && !account.isAvailable(home: home)
                            && account.read(home: home).identity == nil && account.logURLs(home: home).isEmpty,
                         "group or world writable metadata cannot identify a login in a private folder")
            try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
        }
        let linked = group.appending(path: "linked")
        try folder(linked)
        try manager.createSymbolicLink(at: linked.appending(path: ".claude.json"), withDestinationURL: work.profileURL(home: home))
        suite.expect(discover() == [account, work], "a grouped login cannot borrow another account through a file link")

        let host = AgentClaudeServerTests.Host()
        host.home = home
        host.readerClaudeProfile = account
        host.readClaudePlan()
        let originalReading = account.read(home: home)
        suite.expect(host.claudeIdentity == originalReading.identity && host.claudePlan != nil,
                     "a grouped login supplies the service's identity and plan")
        try manager.setAttributes([.posixPermissions: 0o770], ofItemAtPath: group.path)
        suite.expect(discover() == [work], "a group writable by others is excluded even when its child is private")
        suite.expect(!account.isAvailable(home: home) && account.read(home: home).identity == nil && account.logURLs(home: home).isEmpty,
                     "a previously selected login loses access when its group becomes unsafe")
        host.readClaudePlan()
        suite.expect(host.claudeIdentity == nil && host.claudePlan == nil && host.claudeOrganization == nil,
                     "a refused group invalidates the last successful reading")
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: group.path)
        host.readClaudePlan()
        suite.expect(host.claudeIdentity == originalReading.identity && host.claudePlan == originalReading.plan,
                     "repairing only the group permissions restores the login on the next check")
        let moved = home.appending(path: "moved", directoryHint: .isDirectory)
        try manager.moveItem(at: group, to: moved)
        try manager.createSymbolicLink(at: group, withDestinationURL: moved)
        suite.expect(discover() == [work] && !account.isAvailable(home: home),
                     "a link replacing a group cannot redirect discovery or a saved selection")
        host.readClaudePlan()
        suite.expect(host.claudeIdentity == nil, "a replacement link cannot retain the cached login")
        try manager.removeItem(at: group)
        try manager.moveItem(at: moved, to: group)
        host.readClaudePlan()
        suite.expect(host.claudeIdentity == originalReading.identity, "restoring the original group recovers the unchanged login")
        let marker = group.appending(path: ".claude.json")
        try manager.createSymbolicLink(at: marker, withDestinationURL: home.appending(path: "missing"))
        suite.expect(discover() == [work], "invalid account metadata does not turn a rejected account into a group")
        try manager.removeItem(at: marker)

        let config = try login(".config/claude")
        for index in 0..<40 { try folder(group.appending(path: "empty-\(index)")) }
        suite.expect(discover() == [account, work, config],
                     "empty siblings do not consume login slots or displace the usual folders")
        let extra = try (0..<35).map { try login(String(format: ".claude-accounts/team-%02d", $0)) }
        suite.expect(discover() == Array(extra.prefix(30)) + [work, config],
                     "the 32 login limit reserves space for direct accounts before filling it in path order")
        try manager.removeItem(at: group)

        try folder(group)
        let first = try login(".claude-accounts/aaa")
        let last = try login(".claude-accounts/zzz")
        for index in 0..<126 { try folder(group.appending(path: "empty-\(index)")) }
        suite.expect(discover() == [first, last, work, config],
                     "all 128 entries of a group are eligible regardless of filesystem order")
        try Data().write(to: group.appending(path: ".extra"))
        try folder(home.appending(path: ".claude-team"))
        let other = try login(".claude-team/other")
        suite.expect(discover() == [other, work, config] && last.read(home: home).identity?.account == "zzz",
                     "an oversized group is skipped as a whole without affecting other groups or explicit choices")
        try manager.removeItem(at: group)
        try manager.removeItem(at: home.appending(path: ".claude-team"))
        try manager.removeItem(at: home.appending(path: ".config"))
    }

    private static func environment(_ suite: TestSuite, home: URL, work: ClaudeAccountProfile) throws {
        try JSONSerialization.data(withJSONObject: ["env": ["HTTPS_PROXY": "https://work-proxy.invalid",
            "DISABLE_TELEMETRY": "1", "CLAUDE_CONFIG_DIR": "/another-account", "ANTHROPIC_API_KEY": "unused-test-value"]])
            .write(to: work.configurationURL(home: home).appending(path: "settings.json"))
        let base = ["PATH": "/usr/bin:/bin", "HOME": home.path, "CLAUDE_CONFIG_DIR": "/wrong-account",
                    "CLAUDE_CONFIG_PATH": "/wrong-profile", "CLAUDE_CODE_OAUTH_TOKEN": "unused-test-value",
                    "ANTHROPIC_API_KEY": "unused-test-value", "ANTHROPIC_AUTH_TOKEN": "unused-test-value",
                    "ANTHROPIC_BASE_URL": "https://wrong.invalid", "CLAUDE_CODE_USE_BEDROCK": "1", "CLAUDECODE": "nested"]
        let selected = AgentClaudeServer.environment(base, home: home, profile: work)
        let ordinary = AgentClaudeServer.environment(base, home: home)
        suite.expect(selected["CLAUDE_CONFIG_DIR"] == work.directory && ordinary["CLAUDE_CONFIG_DIR"] == nil
                        && selected["HTTPS_PROXY"] == "https://work-proxy.invalid" && selected["DISABLE_TELEMETRY"] == "1"
                        && selected["PATH"] == base["PATH"] && selected["HOME"] == home.path,
                     "the selected login and its network settings replace inherited configuration without changing HOME")
        let overrides = ["CLAUDE_CONFIG_PATH", "CLAUDE_CODE_OAUTH_TOKEN", "ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN",
                         "ANTHROPIC_BASE_URL", "CLAUDE_CODE_USE_BEDROCK", "CLAUDECODE"]
        let isolated = [selected, ordinary].allSatisfy { env in overrides.allSatisfy { env[$0] == nil } }
        suite.expect(isolated, "an inherited personal token or provider cannot override either selected account")
    }

    private static func conversations(_ suite: TestSuite, home: URL, work: ClaudeAccountProfile) throws {
        let tool = home.appending(path: "test-claude")
        try Data(standIn.utf8).write(to: tool)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        let base = ["PATH": "/usr/bin:/bin", "HOME": home.path, "CLAUDE_CONFIG_DIR": "/wrong-account"]
        let personal = try AgentClaudeServer.Request().run(tool, home: home, environment: base, timeout: 3).get()
        let selected = try AgentClaudeServer.Request().run(tool, home: home, environment: base, profile: work, timeout: 3).get()
        suite.expect(personal.identity?.account == "personal" && personal.limits.windows.first?.usedPercent == 91
                        && selected.identity?.account == "work" && selected.limits.windows.first?.usedPercent == 12,
                     "the real transport asks each profile for its own allowance without a login or model request")
        let changed = AgentClaudeServer.Request().run(tool, home: home,
            environment: base.merging(["SWITCH_ACCOUNT": "1"], uniquingKeysWith: { _, new in new }), profile: work, timeout: 3)
        suite.expect(changed == .failure(.unreachable),
                     "a delayed answer is rejected after the account changes, even inside the same organization")
        try saveAccount("work", to: work.profileURL(home: home))
        let marker = home.appending(path: "test-started")
        try FileManager.default.removeItem(at: marker)
        let missing = ClaudeAccountProfile(directory: home.appending(path: "removed-profile").path)
        let answer = AgentClaudeServer.Request().run(tool, home: home, environment: base, profile: missing, timeout: 3)
        suite.expect(answer == .failure(.needsSignIn) && !FileManager.default.fileExists(atPath: marker.path),
                     "a missing profile never starts Claude with the default account")
        let cancelled = AgentClaudeServer.Request()
        cancelled.cancel()
        suite.expect(cancelled.run(tool, home: home, environment: base, profile: work, timeout: 3) == .failure(.unreachable)
                        && !FileManager.default.fileExists(atPath: marker.path),
                     "a cancelled profile request cannot start later with a stale selection")
    }

    private static func sourceChanges(_ suite: TestSuite, home: URL, work: ClaudeAccountProfile) throws {
        let now = Date()
        let host = AgentClaudeServerTests.Host()
        host.home = home
        host.readerClaudeProfile = work
        host.readClaudePlan()
        let reading = AgentLimits(provider: .claude, windows: [AgentLimitWindow(id: "claude.fh", kind: .session,
            minutes: 300, scope: nil, usedPercent: 12, resetsAt: now.addingTimeInterval(3_600))], observedAt: now, source: .account)
        host.claudeAccountLimits = reading
        host.readClaudeApp(now: now)
        suite.expect(host.store.limits[.claude] == reading, "a selected profile displays its own account reading")
        let desktop = AgentClaudeAppUsage.historyURL(home: home)
        try FileManager.default.createDirectory(at: desktop.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: ["version": 2, "samples": [["t": now.timeIntervalSince1970 * 1_000,
            "org": "same-organization", "u": ["fh": 91, "sd": 80]]]]).write(to: desktop)
        host.claudeAccountLimits = nil
        host.readClaudeApp(now: now)
        suite.expect(host.store.limits[.claude] == nil && host.claudeAppSamples.isEmpty,
                     "an unavailable work account never borrows the personal desktop reading, even in the same organization")
        host.claudeAccountLimits = reading
        host.store.setLimits(reading)
        host.previousLimits[.claude] = reading
        host.warned["claude.fh"] = (.claude, reading.windows[0])
        try saveAccount("replacement", to: work.profileURL(home: home))
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(1)],
                                              ofItemAtPath: work.profileURL(home: home).path)
        host.readClaudePlan()
        suite.expect(host.claudeIdentity?.account == "replacement" && host.store.limits[.claude] == nil
                        && host.claudeAccountLimits == nil && host.previousLimits[.claude] == nil && host.warned.isEmpty,
                     "an identity change clears the former account's allowance and alerts before accepting new readings")
        let restored = home.appending(path: "restored")
        let metadata = work.profileURL(home: home)
        try saveAccount("restored", to: restored)
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(1)], ofItemAtPath: restored.path)
        try FileManager.default.removeItem(at: metadata)
        try FileManager.default.moveItem(at: restored, to: metadata)
        host.readClaudePlan()
        suite.expect(host.claudeIdentity?.account == "restored",
                     "a replacement login with the previous modification date cannot reuse the old identity")
    }

    private static func desktopRecovery(_ suite: TestSuite, home: URL) throws {
        let manager = FileManager.default
        let now = Date()
        let profile = ClaudeAccountProfile()
        let metadata = profile.profileURL(home: home)
        let desktop = AgentClaudeAppUsage.historyURL(home: home)
        try manager.createDirectory(at: home, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try manager.createDirectory(at: desktop.deletingLastPathComponent(), withIntermediateDirectories: true)
        try saveAccount("personal", to: metadata)
        let time = now.timeIntervalSince1970 * 1_000
        try JSONSerialization.data(withJSONObject: ["version": 2, "samples": [
            ["t": time - 30_000, "org": "same-organization", "u": ["fh": 30, "sd": 50]],
            ["t": time - 10_000, "org": "other", "u": ["fh": 90, "sd": 95]]
        ]]).write(to: desktop)
        func refresh(_ host: AgentClaudeServerTests.Host) -> [Double] {
            host.readClaudePlan()
            host.readClaudeApp(now: now)
            return host.store.limits[.claude]?.windows.map(\.usedPercent) ?? []
        }
        let host = AgentClaudeServerTests.Host()
        host.home = home
        suite.expect(refresh(host) == [30, 50], "the default login scopes Desktop readings to its organization")
        suite.expect(AgentClaudeAppUsage.lastCheck(home: home) == host.store.limits[.claude]?.observedAt,
                     "before startup Settings uses the same organization's time as the service")
        host.previousLimits = host.store.limits
        if let window = host.store.limits[.claude]?.windows.first { host.warned[window.id] = (.claude, window) }
        try manager.setAttributes([.posixPermissions: 0o660], ofItemAtPath: metadata.path)
        suite.expect(refresh(host).isEmpty && host.claudeIdentity == nil && host.claudeAppSamples.isEmpty
                        && host.previousLimits[.claude] == nil && host.warned.isEmpty,
                     "refusal drops cached limits, history and alerts even when the file date is unchanged")
        let cold = AgentClaudeServerTests.Host()
        cold.home = home
        suite.expect(refresh(cold).isEmpty && refresh(cold).isEmpty && AgentClaudeAppUsage.lastCheck(home: home) == nil,
                     "starting with refused metadata never borrows a newer reading from another organization")
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: metadata.path)
        suite.expect(refresh(host) == [30, 50] && refresh(cold) == [30, 50] && cold.claudeIdentity?.account == "personal",
                     "repair restores only the matching organization without rewriting either file")

        try manager.setAttributes([.posixPermissions: 0], ofItemAtPath: desktop.path)
        let unreadable = AgentClaudeServerTests.Host()
        unreadable.home = home
        suite.expect(refresh(host).isEmpty && refresh(unreadable).isEmpty && AgentClaudeAppUsage.lastCheck(home: home) == nil,
                     "unreadable history cannot retain a visible allowance")
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: desktop.path)
        suite.expect(refresh(host) == [30, 50] && refresh(unreadable) == [30, 50],
                     "permission repair alone recovers both a cached and an initially unreadable history")
        let moved = home.appending(path: "history")
        try manager.moveItem(at: desktop, to: moved)
        try manager.createSymbolicLink(at: desktop, withDestinationURL: moved)
        suite.expect(refresh(host).isEmpty && AgentClaudeAppUsage.lastCheck(home: home) == nil,
                     "the service and Settings both reject a linked history file")
        try manager.removeItem(at: desktop)
        try manager.moveItem(at: moved, to: desktop)

        // Dotfile managers keep the real file elsewhere and link it.
        let dotfiles = home.appending(path: "dotfiles", directoryHint: .isDirectory)
        let kept = dotfiles.appending(path: "claude.json")
        try manager.createDirectory(at: dotfiles, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try manager.moveItem(at: metadata, to: kept)
        try manager.createSymbolicLink(at: metadata, withDestinationURL: kept)
        suite.expect(refresh(host) == [30, 50] && host.claudeIdentity?.account == "personal"
                        && AgentClaudeAppUsage.lastCheck(home: home) == host.store.limits[.claude]?.observedAt,
                     "the default login is read through a link to the owner's own file")
        try saveAccount("renamed", to: kept)
        suite.expect(refresh(host) == [30, 50] && host.claudeIdentity?.account == "renamed",
                     "a change to the linked file is noticed although the link stays the same")
        try manager.setAttributes([.posixPermissions: 0o660], ofItemAtPath: kept.path)
        suite.expect(refresh(host).isEmpty && host.claudeIdentity == nil,
                     "a linked file writable by others is refused like a regular one")
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: kept.path)
        try manager.removeItem(at: metadata)
        try manager.createSymbolicLink(at: metadata, withDestinationURL: dotfiles)
        suite.expect(refresh(host).isEmpty && host.claudeIdentity == nil, "a link to a folder is not a login")
        try manager.removeItem(at: metadata)
        try manager.createSymbolicLink(at: metadata, withDestinationURL: home.appending(path: "missing"))
        suite.expect(refresh(host).isEmpty && AgentClaudeAppUsage.lastCheck(home: home) == nil,
                     "a link that leads nowhere is not taken for a signed-out login")
        try manager.removeItem(at: metadata)
        try manager.moveItem(at: kept, to: metadata)
        try saveAccount("personal", to: metadata)

        let partial = Data(#"{"oauthAccount":{"accountUuid":"personal"}}"#.utf8)
        try partial.write(to: metadata)
        suite.expect(refresh(host).isEmpty && host.claudeIdentity?.account == "personal"
                        && AgentClaudeAppUsage.lastCheck(home: home) == nil,
                     "a login without an organization cannot claim another organization's tagged reading")
        let direct = AgentLimits(provider: .claude, windows: [AgentLimitWindow(id: "claude.fh", kind: .session,
            minutes: 300, scope: nil, usedPercent: 23, resetsAt: nil)], observedAt: now, source: .account)
        host.claudeAccountLimits = direct
        suite.expect(refresh(host) == [23], "a partial login can still use its own direct allowance")
        try (partial + Data(repeating: 32, count: (4 << 20) + 1 - partial.count)).write(to: metadata)
        suite.expect(refresh(host).isEmpty && host.claudeIdentity == nil && AgentClaudeAppUsage.lastCheck(home: home) == nil,
                     "oversized metadata cannot authorize a previous allowance or an unscoped history")
        for bad in [#"{"oauthAccount":"unknown"}"#, #"{"oauthAccount":[{}]}"#] {
            try Data(bad.utf8).write(to: metadata)
            suite.expect(refresh(host).isEmpty && AgentClaudeAppUsage.lastCheck(home: home) == nil,
                         "malformed account data cannot be mistaken for a signed-out profile")
        }
        try Data(#"{"oauthAccount":null}"#.utf8).write(to: metadata)
        suite.expect(refresh(host) == [90, 95] && AgentClaudeAppUsage.lastCheck(home: home) != nil,
                     "an explicit null account leaves Desktop available")
        try Data("{}".utf8).write(to: metadata)
        suite.expect(refresh(host) == [90, 95] && host.claudeIdentity == nil
                        && AgentClaudeAppUsage.lastCheck(home: home) == host.store.limits[.claude]?.observedAt,
                     "a valid signed-out profile still allows Desktop limits")
        host.claudeAccountLimits = direct
        suite.expect(refresh(host) == [23] && refresh(host) == [23],
                     "rechecking an unchanged signed-out profile preserves a fresh direct reading")
        try manager.removeItem(at: metadata)
        suite.expect(refresh(host) == [90, 95] && AgentClaudeAppUsage.lastCheck(home: home) != nil,
                     "Desktop still works without a default login file")
        try partial.write(to: metadata)
        try JSONSerialization.data(withJSONObject: ["version": 1, "samples": [["t": time, "fh": 42]]]).write(to: desktop)
        suite.expect(refresh(host) == [42] && AgentClaudeAppUsage.lastCheck(home: home) != nil,
                     "a partial login remains compatible with untagged legacy history")
    }

    private static func desktopAlerts(_ suite: TestSuite, home: URL) throws {
        let host = AgentClaudeServerTests.Host()
        host.home = home
        host.store.reportsTransitions = true
        let desktop = AgentClaudeAppUsage.historyURL(home: home)
        try FileManager.default.createDirectory(at: desktop.deletingLastPathComponent(), withIntermediateDirectories: true)
        let now = Date()
        func update(_ organization: String, _ used: Int, after seconds: TimeInterval) throws {
            host.clock = now.addingTimeInterval(seconds)
            let sample: [String: Any] = ["org": organization, "u": ["fh": used],
                                         "t": host.clock.timeIntervalSince1970 * 1_000]
            try JSONSerialization.data(withJSONObject: ["version": 2, "samples": [sample]]).write(to: desktop, options: .atomic)
            host.readClaudePlan()
            host.readClaudeApp(now: host.clock)
            host.checkLimits()
        }
        try update("a", 20, after: 0)
        try update("b", 95, after: 1)
        suite.expect(host.events.isEmpty && host.store.limits[.claude]?.windows.first?.usedPercent == 95,
                     "a new Desktop organization starts with its own baseline")
        try update("b", 10, after: 2)
        try update("b", 90, after: 3)
        suite.expect(host.events.count == 1 && host.warned["claude.fh"] != nil,
                     "a real crossing in the new organization still warns")
        try update("a", 25, after: 4)
        suite.expect(host.events.count == 1 && host.warned.isEmpty,
                     "a different organization's lower usage cannot reset the previous warning")
    }

    private static func boundaries(_ suite: TestSuite, home: URL, work: ClaudeAccountProfile) throws {
        let manager = FileManager.default
        suite.expect(!ClaudeAccountProfile(directory: "/").isAvailable(home: home)
                        && !ClaudeAccountProfile(directory: home.path).isAvailable(home: home)
                        && !ClaudeAccountProfile(directory: "relative/profile").isAvailable(home: home),
                     "root, home and relative paths cannot become account folders")
        try manager.setAttributes([.posixPermissions: 0o777], ofItemAtPath: work.directory)
        suite.expect(!work.isAvailable(home: home) && work.read(home: home).identity == nil && work.logURLs(home: home).isEmpty,
                     "an unsafe profile yields neither account metadata nor logs")
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: work.directory)
        let personal = ClaudeAccountProfile()
        try manager.setAttributes([.posixPermissions: 0o660], ofItemAtPath: personal.profileURL(home: home).path)
        suite.expect(personal.read(home: home).identity == nil && personal.isAvailable(home: home),
                     "unsafe default metadata is ignored without requiring a login for default logs")
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: personal.profileURL(home: home).path)
        let saved = work.profileURL(home: home)
        try manager.setAttributes([.posixPermissions: 0o602], ofItemAtPath: saved.path)
        suite.expect(!work.isAvailable(home: home) && work.read(home: home).identity == nil,
                     "a direct profile also rejects account metadata writable by others")
        try manager.removeItem(at: saved)
        try manager.createSymbolicLink(at: saved, withDestinationURL: ClaudeAccountProfile().profileURL(home: home))
        suite.expect(!work.isAvailable(home: home), "a linked default profile cannot masquerade as an independent account")
        try manager.removeItem(at: saved)
        try manager.linkItem(at: ClaudeAccountProfile().profileURL(home: home), to: saved)
        suite.expect(!work.isAvailable(home: home), "hard-linked account metadata cannot identify an independent profile")
    }

    private static let standIn = #"""
    #!/bin/sh
    [ -z "$CLAUDECODE" ] && [ "$DISABLE_AUTOUPDATER" = 1 ] || exit 2
    [ "$1" = --print ] && [ "$2" = --input-format ] && [ "$3" = stream-json ] || exit 2
    profile="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
    printf started > "$HOME/test-started"
    while IFS= read -r line; do
      case "$line" in
        *'"subtype":"initialize"'*)
          printf '%s\n' '{"type":"control_response","response":{"subtype":"success","request_id":"initialize","response":{}}}' ;;
        *'"subtype":"get_usage"'*)
          case "$line" in *'"skip_behaviors":true'*) ;; *) exit 3 ;; esac
          [ "$SWITCH_ACCOUNT" = 1 ] && printf '%s' '{"oauthAccount":{"accountUuid":"another","emailAddress":"another@example.invalid","organizationUuid":"same-organization"}}' > "$profile/.claude.json"
          used=$(cat "$profile/test-usage")
          printf '{"type":"control_response","response":{"subtype":"success","request_id":"usage","response":{"rate_limits_available":true,"rate_limits":{"five_hour":{"utilization":%s,"resets_at":"2099-10-28T15:00:00Z"}}}}}\n' "$used" ;;
        *) exit 4 ;;
      esac
    done
    """#
}
