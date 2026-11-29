// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum ClaudeMultiAccountTests {
    static func run(_ suite: TestSuite) {
        cardLoading(suite)
        let manager = FileManager.default
        let home = manager.temporaryDirectory.appending(path: "vorssaint-multiple-claude-\(UUID())")
        defer { try? manager.removeItem(at: home) }
        do {
            let accounts = [ClaudeMonitoredAccount(directory: "", name: "Personal"),
                            ClaudeMonitoredAccount(directory: home.appending(path: ".claude-work").path, name: "Work")]
            for (index, account) in accounts.enumerated() {
                let profile = account.profile
                let projects = profile.configurationURL(home: home).appending(path: "projects/project")
                try manager.createDirectory(at: projects, withIntermediateDirectories: true)
                try JSONSerialization.data(withJSONObject: ["oauthAccount": ["accountUuid": account.name]])
                    .write(to: profile.profileURL(home: home))
                let log = projects.appending(path: "same-session.jsonl")
                let line = #"{"type":"assistant","timestamp":\#(Date().timeIntervalSince1970),"sessionId":"same-session","requestId":"request-\#(index)","message":{"id":"message-\#(index)","model":"claude-opus-5-5","stop_reason":"end_turn","usage":{"input_tokens":\#(10 + index * 10),"output_tokens":1}}}"#
                try Data((line + "\n").utf8).write(to: log)
            }
            let host = AgentUsageReadTests.Host()
            host.home = home
            host.start(session: 1, providers: [.claude], cancellation: AgentUsageReadTests.Cancellation(),
                       claudeProfile: accounts[0].profile, claudeAccounts: accounts)
            let now = Date()
            let individual = accounts.map { host.store.claudeSnapshot(roots: $0.profile.logURLs(home: home), now: now) }
            suite.expect(host.snapshot.usage(.today).total.tokens.total == 32 && host.store.records.count == 2,
                         "simultaneous Claude profiles both contribute to combined usage")
            suite.expect(individual.map { $0.usage(.today).total.tokens.total } == [11, 21],
                         "account selection projects only that profile's tokens, costs, models and projects")
            let roots = AgentLogRoot.all(home: home, additionalClaudeProfiles: [accounts[1].profile, accounts[1].profile])
            suite.expect(roots.filter { $0.provider == .claude }.count == 3,
                         "configured roots include both default locations and each additional profile once")
            let restored = AgentUsageStore(saved: host.store.saved)
            suite.expect(restored.claudeSnapshot(roots: accounts[1].profile.logURLs(home: home), now: now)
                .usage(.today).total.tokens.total == 21,
                         "account attribution survives a usage cache round trip without storing account identities")
            let resumed = AgentUsageArchive.resume(.init(providers: [.claude], store: host.store.saved,
                cursors: host.cursors.values.map(\.saved)),
                logs: Set(host.cursors.keys.filter { $0.hasPrefix(AgentLogRoot.canonical(accounts[1].profile.configurationURL(home: home)).path + "/") }), since: .distantPast)
            suite.expect(resumed.store.snapshot(plans: [:], providers: [.claude], now: now).usage(.today).total.tokens.total == 21,
                         "removing a profile drops its archived counters without losing the other account")
            let personalRoot = AgentLogRoot.canonical(accounts[0].profile.logURLs(home: home)[0])
            let workRoot = AgentLogRoot.canonical(accounts[1].profile.logURLs(home: home)[0])
            let personalFile = personalRoot.appending(path: "project/same-session.jsonl").path
            let workFile = workRoot.appending(path: "project/same-session.jsonl").path
            for file in [personalFile, workFile] {
                host.store.apply([.turnBegan(now)], file: file, provider: .claude, tracksTurns: true, modified: now)
            }
            _ = host.store.closeEndedTurns(.init(ended: ["same-session"], listed: true), root: personalRoot)
            suite.expect(host.store.live.map(\.id) == [workFile],
                         "an ended personal process cannot end the work profile's identically named live session")
            suite.expect(host.store.claudeSnapshot(roots: [personalRoot], now: now).live.isEmpty
                            && host.store.claudeSnapshot(roots: [workRoot], now: now).live.count == 1,
                         "live sessions remain separate even when usage summaries are cached")
            let legacy = ClaudeMonitoredAccount(directory: home.appending(path: ".config/claude").path, name: "Legacy")
            try manager.createDirectory(at: legacy.profile.configurationURL(home: home), withIntermediateDirectories: true)
            try JSONSerialization.data(withJSONObject: ["oauthAccount": ["accountUuid": "legacy"]])
                .write(to: legacy.profile.profileURL(home: home))
            let legacyProjects = legacy.profile.configurationURL(home: home).appending(path: "projects/project")
            try manager.createDirectory(at: legacyProjects, withIntermediateDirectories: true)
            try manager.copyItem(at: URL(fileURLWithPath: personalFile), to: legacyProjects.appending(path: "same-session.jsonl"))
            let all = accounts + [legacy]
            let combined = AgentUsageReadTests.Host()
            combined.home = home
            combined.start(session: 2, providers: [.claude], cancellation: AgentUsageReadTests.Cancellation(),
                           claudeProfile: all[0].profile, claudeAccounts: all)
            let totals = all.map { combined.store.claudeSnapshot(roots: $0.logURLs(home: home), now: Date()).usage(.today).total.tokens.total }
            suite.expect(totals == [11, 21, 11] && combined.snapshot.usage(.today).total.tokens.total == 32,
                         "history copied into an explicit legacy-location login shows in both views and counts once in the total")
            let removed = AgentUsageReadTests.Host()
            removed.home = home
            removed.start(session: 3, providers: [.claude], cancellation: AgentUsageReadTests.Cancellation(),
                          claudeProfile: accounts[0].profile, claudeAccounts: accounts)
            suite.expect(removed.snapshot.usage(.today).total.tokens.total == 32,
                         "removing a legacy-location account does not transfer its history to the default login")
            // A profile can keep its own metadata while sharing another profile's log tree.
            try manager.removeItem(at: legacy.profile.profileURL(home: home))
            let alias = ClaudeMonitoredAccount(directory: home.appending(path: ".claude-alias").path)
            try manager.createDirectory(at: alias.profile.configurationURL(home: home), withIntermediateDirectories: true)
            try JSONSerialization.data(withJSONObject: ["oauthAccount": ["accountUuid": "alias"]])
                .write(to: alias.profile.profileURL(home: home))
            try manager.createSymbolicLink(at: alias.profile.configurationURL(home: home).appending(path: "projects"),
                                           withDestinationURL: legacyProjects.deletingLastPathComponent())
            let sharedLegacy = [accounts[0], alias]
            let legacyScopes = ClaudeMonitoredAccount.logScopes(sharedLegacy, home: home)
            suite.expect(ClaudeMonitoredAccount.decode(ClaudeMonitoredAccount.encode(sharedLegacy), home: home) == sharedLegacy
                            && alias.logURLs(home: home, scopes: legacyScopes).isEmpty,
                         "a profile sharing the default legacy log tree keeps its login without claiming that history")
            preferences(suite, home: home, accounts: accounts)
            try folderFeedback(suite, home: home, accounts: accounts)
            backgroundFolders(suite, home: home, accounts: accounts)
            try liveLimits(suite, home: home, accounts: accounts)
            spendPlans(suite, home: home, accounts: accounts)
            try sourceAliases(suite, home: home, accounts: accounts)
            try sharedHistory(suite, home: home, accounts: accounts)
            try nestedHistory(suite, home: home, accounts: accounts)
            try archiveKeys(suite, home: home)
            try cachedPlans(suite, home: home)
            try immediateProfileMetadata(suite, home: home)
            try loginRace(suite, home: home)
            codexOnly(suite, home: home, accounts: accounts)
            try ownershipChanges(suite, home: home)
            lifecycle(suite, accounts: accounts)
        } catch { suite.expect(false, "multiple Claude fixtures run: \(error)") }
    }

    private static func cardLoading(_ suite: TestSuite) {
        let tiles = NotchAgentSupport.tiles(cards: NotchAgentCard.allCases, providers: [.claude, .codex],
                                           codexAccounts: ["codex"], claudeAccounts: ["claude"])
        let usageCards: [NotchAgentCard] = [.spend, .live, .trend, .models, .projects, .activity]
        func loadingCards(_ snapshot: AgentUsageSnapshot) -> [NotchAgentCard] {
            tiles.filter { NotchAgentSupport.cardIsLoading($0.card, snapshot: snapshot) }.map(\.card)
        }
        let pending = AgentUsageSnapshot()
        var loaded = pending
        loaded.loaded = true

        let allPending = NotchAgentSupport.displayedSnapshot(pending, claudeSnapshots: [:], filter: nil)
        suite.expect(loadingCards(allPending) == usageCards,
                     "with Codex configured, cold All accounts usage cards load while Claude and Codex limits and resets stay visible")
        let allLoaded = NotchAgentSupport.displayedSnapshot(loaded, claudeSnapshots: ["claude": pending], filter: nil)
        suite.expect(loadingCards(allLoaded).isEmpty,
                     "All accounts shows loaded usage even while an individual Claude snapshot is pending")

        let missingAccount = NotchAgentSupport.displayedSnapshot(loaded, claudeSnapshots: [:], filter: "claude")
        let pendingAccount = NotchAgentSupport.displayedSnapshot(loaded, claudeSnapshots: ["claude": pending], filter: "claude")
        suite.expect(loadingCards(missingAccount) == usageCards && loadingCards(pendingAccount) == usageCards,
                     "with Codex configured, missing or pending filtered Claude usage loads without hiding either provider's limits")
        let loadedAccount = NotchAgentSupport.displayedSnapshot(pending, claudeSnapshots: ["claude": loaded], filter: "claude")
        suite.expect(loadingCards(loadedAccount).isEmpty,
                     "a loaded filtered Claude snapshot shows its usage even while the combined snapshot is pending")
    }

    private static func folderFeedback(_ suite: TestSuite, home: URL, accounts: [ClaudeMonitoredAccount]) throws {
        let defaultFolder = ClaudeAccountProfile(directory: home.appending(path: ".claude").path)
        let duplicate = ClaudeMonitoredAccount.adding([defaultFolder], to: accounts, home: home)
        suite.expect(duplicate.accounts == accounts && duplicate.issue == .duplicate,
                     "choosing the listed default folder reports a duplicate instead of an invalid profile")
        let alias = home.appending(path: ".claude-folder-alias")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: accounts[1].profile.configurationURL(home: home))
        let linked = ClaudeMonitoredAccount.adding([ClaudeAccountProfile(directory: alias.path)], to: accounts, home: home)
        suite.expect(linked.accounts == accounts && linked.issue == .duplicate,
                     "a second path to a listed configuration reports the same duplicate message")
        let invalid = ClaudeAccountProfile(directory: home.appending(path: "missing-profile").path)
        let rejected = ClaudeMonitoredAccount.adding([invalid], to: accounts, home: home)
        suite.expect(rejected.accounts == accounts && rejected.issue == .invalid,
                     "an unusable folder still reports the invalid-folder message")
        let added = ClaudeMonitoredAccount.adding([accounts[1].profile], to: [accounts[0]], home: home)
        suite.expect(added.accounts.map(\.directory) == accounts.map(\.directory) && added.issue == nil,
                     "a valid additional account is accepted without an alert")
        let mixed = ClaudeMonitoredAccount.adding([defaultFolder, accounts[1].profile, invalid], to: [accounts[0]], home: home)
        suite.expect(mixed.accounts.map(\.directory) == accounts.map(\.directory) && mixed.issue == .invalid,
                     "mixed folder selections add valid accounts and retain feedback about unusable folders")
        var extras: [ClaudeAccountProfile] = []
        for index in 1...ClaudeMonitoredAccount.maximum {
            let folder = home.appending(path: ".claude-cap-\(index)", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try Data("{}".utf8).write(to: folder.appending(path: ".claude.json"))
            extras.append(ClaudeAccountProfile(directory: folder.path))
        }
        let capped = ClaudeMonitoredAccount.adding(extras, to: [accounts[0]], home: home)
        suite.expect(capped.accounts.count == ClaudeMonitoredAccount.maximum && capped.issue == nil,
                     "valid folders beyond the eight-account limit stop at the cap without reporting an invalid folder")
    }

    private static func backgroundFolders(_ suite: TestSuite, home: URL, accounts: [ClaudeMonitoredAccount]) {
        let entered = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0)
        var completed = false
        var offMain = false
        ClaudeMonitoredAccount.adding({
            offMain = !Thread.isMainThread
            entered.signal()
            _ = release.wait(timeout: .now() + 3)
            return [accounts[1].profile]
        }, to: [accounts[0]], home: home) { result in
            suite.expect(offMain && Thread.isMainThread
                            && result.accounts == [accounts[0], ClaudeMonitoredAccount(directory: accounts[1].directory)]
                            && result.issue == nil,
                         "selected-folder validation returns valid accounts on the main thread")
            completed = true
        }
        let started = entered.wait(timeout: .now() + 2) == .success
        suite.expect(started && !completed, "slow folder discovery leaves the main thread free before validation completes")
        release.signal()
        wait { completed }
        suite.expect(completed, "background selected-folder validation completes")
        completed = false
        offMain = false
        let known = Set(accounts.map { $0.profile.configurationURL(home: home).resolvingSymlinksInPath().path })
        ClaudeMonitoredAccount.adding({
            offMain = !Thread.isMainThread
            return [ClaudeAccountProfile()] + ClaudeAccountProfile.discover(home: home).filter {
                known.contains($0.configurationURL(home: home).resolvingSymlinksInPath().path)
            }
        }, to: accounts, home: home, ignoringKnown: true) { result in
            suite.expect(offMain && Thread.isMainThread && result.accounts == accounts && result.issue == nil,
                         "background account discovery ignores already configured logins without a duplicate alert")
            completed = true
        }
        wait { completed }
        suite.expect(completed, "background account discovery completes")
    }

    private static func liveLimits(_ suite: TestSuite, home: URL, accounts: [ClaudeMonitoredAccount]) throws {
        let now = Date()
        let scopes = accounts.map { AgentLogRoot.canonical($0.profile.configurationURL(home: home)).path }
        try session("work", account: accounts[1], home: home)
        let registries = AgentSessionRegistry.read(accounts: accounts, home: home)
        func limits(_ used: Double) -> AgentLimits {
            AgentLimits(provider: .claude, windows: [.init(id: "session", kind: .session, minutes: 300, scope: nil,
                usedPercent: used, resetsAt: now.addingTimeInterval(300))], observedAt: now, source: .account)
        }
        let personal = limits(10), work = limits(75)
        let state = ClaudeProfileLimitsState(account: accounts[1], limits: work,
            folder: AgentLogRoot.canonical(accounts[1].profile.configurationURL(home: home)).path)
        let store = AgentUsageStore()
        store.apply([.turnBegan(now.addingTimeInterval(-120))], file: scopes[1] + "/projects/work.jsonl",
            provider: .claude, tracksTurns: true, modified: now, now: now)
        store.updateLimits(personal)
        store.closeEndedTurns(accounts: registries)
        var snapshot = store.snapshot(plans: [:], providers: [.claude], now: now)
        snapshot.claudeLimits = ClaudeProfileLimitsState.readings(primary: accounts[0], limits: personal,
            additional: [state], keys: ClaudeProfileLimitsState.limitKeys(accounts, home: home))
        suite.expect(snapshot.live.first?.claudeProfile == scopes[1]
                        && NotchAgentSupport.stripReading(snapshot, readout: .limit, display: .remaining, now: now)
                            == AgentFormat.percent(0.25)
                        && NotchAgentSupport.stripReading(snapshot, readout: .limit, display: .used, now: now)
                            == AgentFormat.percent(0.75),
                     "a Work-only live session uses Work's limits even with Personal listed first")
        let other = ClaudeAccountProfile.Identity(account: "someone-else", email: nil, organization: nil)
        let team = ClaudeAccountProfile.Identity(account: "same", email: nil, organization: "team")
        let solo = ClaudeAccountProfile.Identity(account: "same", email: nil, organization: nil)
        suite.expect(ClaudeMonitoredAccount.paying(accounts, aliases: [], identities: [accounts[0].id: team, accounts[1].id: team])
                        == [accounts[0]]
                        && ClaudeMonitoredAccount.paying(accounts, aliases: [], identities: [accounts[0].id: team, accounts[1].id: solo])
                        == accounts
                        && ClaudeMonitoredAccount.paying(accounts, aliases: [accounts[1].id], identities: [:]) == [accounts[0]],
                     "one login signed in from two folders, or reached through a link, pays for one plan")
        suite.expect(ClaudeProfileLimitsState.readings(primary: nil, limits: nil, additional: [state],
                        keys: ClaudeProfileLimitsState.limitKeys(accounts, home: home),
                        logins: [accounts[1].id: .init(identity: other, observed: ProcessInfo.processInfo.systemUptime)]).isEmpty,
                     "limits checked for one login are not shown after another signs in in that folder")
        var checked = state
        checked.identityObserved = ProcessInfo.processInfo.systemUptime
        suite.expect(!ClaudeProfileLimitsState.readings(primary: nil, limits: nil, additional: [checked],
                        keys: ClaudeProfileLimitsState.limitKeys(accounts, home: home),
                        logins: [accounts[1].id: .init(identity: other, observed: 0)]).isEmpty,
                     "an older sighting of the folder's login cannot hide limits a newer check read")
        let max = AgentPlan(name: "Max", monthlyPrice: 100)
        var signedOut = state
        signedOut.identityObserved = nil
        let unread = ClaudeProfileLimitsState.cardPlan(signedOut, snapshot: max)
        _ = signedOut.adopt(nil, observed: ProcessInfo.processInfo.systemUptime)
        signedOut.plan = nil
        suite.expect(unread == max && ClaudeProfileLimitsState.cardPlan(signedOut, snapshot: max) == nil
                        && ClaudeProfileLimitsState.cardPlan(nil, snapshot: max) == max,
                     "a card shows the usage reader's plan only until its profile is read, and no plan after a sign-out")
        var relinked = state
        relinked.folder = "/elsewhere"
        suite.expect(ClaudeProfileLimitsState.readings(primary: nil, limits: nil, additional: [relinked],
                        keys: ClaudeProfileLimitsState.limitKeys(accounts, home: home)).isEmpty,
                     "limits read before a folder was relinked are not shown for whoever is there now")
        suite.expect(NotchAgentSupport.restingLimit(snapshot, focus: .mostUsed, now: now)?.window.usedPercent == 10,
                     "the resting island keeps using the first Claude account's limits")
        suite.expect(NotchAgentSupport.stripReading(snapshot, readout: .limit, display: .remaining,
                        now: now.addingTimeInterval(300)) == AgentFormat.clock(420),
                     "a secondary live allowance expires at its reset and falls back to elapsed time")
        var partial = work
        partial.windows.append(.init(id: "weekly", kind: .weekly, minutes: 10_080, scope: nil,
                                     usedPercent: 60, resetsAt: now.addingTimeInterval(600)))
        snapshot.claudeLimits[scopes[1]] = partial
        suite.expect(NotchAgentSupport.stripReading(snapshot, readout: .limit, display: .remaining, focus: .session,
                        now: now.addingTimeInterval(300)) == AgentFormat.percent(0.4),
                     "a still-current weekly allowance remains available after the session window expires")
        suite.expect(NotchAgentSupport.stripReading(snapshot, readout: .limit, display: .remaining,
                        now: now.addingTimeInterval(600)) == AgentFormat.clock(720),
                     "elapsed time replaces the allowance once every reported window has expired")
        snapshot.claudeLimits[scopes[1]] = work
        snapshot.claudeLimits = ClaudeProfileLimitsState.readings(primary: accounts[0], limits: personal,
            additional: [.init(account: accounts[1])], keys: ClaudeProfileLimitsState.limitKeys(accounts, home: home))
        suite.expect(NotchAgentSupport.stripReading(snapshot, readout: .limit, display: .remaining, now: now)
                        == AgentFormat.clock(120),
                     "a Work session without its own limits shows elapsed time instead of Personal's allowance")
        snapshot.claudeLimits = ClaudeProfileLimitsState.readings(primary: accounts[0], limits: personal,
            additional: [state], keys: ClaudeProfileLimitsState.limitKeys(accounts, home: home))
        snapshot.live[0].claudeProfile = nil
        suite.expect(NotchAgentSupport.stripReading(snapshot, readout: .limit, display: .remaining, now: now)
                        == AgentFormat.clock(120),
                     "a session with unknown account ownership shows elapsed time despite available Claude limits")
        snapshot.live[0].claudeProfile = scopes[0]
        suite.expect(NotchAgentSupport.stripReading(snapshot, readout: .limit, display: .remaining, now: now)
                        == AgentFormat.percent(0.9),
                     "a Personal session still uses Personal's own limits")
        let resumed = AgentUsageStore()
        resumed.apply([.turnActive(now)], file: scopes[1] + "/projects/resumed.jsonl", provider: .claude,
            tracksTurns: true, modified: now, now: now)
        try session("resumed", account: accounts[1], home: home)
        resumed.closeEndedTurns(accounts: AgentSessionRegistry.read(accounts: accounts, home: home))
        suite.expect(resumed.snapshot(plans: [:], providers: [.claude], now: now)
                        .live.first?.claudeProfile == scopes[1],
                     "sessions first seen through activity retain their Claude account too")
        var saved = store.saved
        let privateIdentity = "account-ownership-is-not-archived"
        saved.turns[0].claudeProfile = privateIdentity
        let data = AgentUsageArchive.encode(.init(providers: [.claude], store: saved, cursors: []), build: "ownership")
        guard let archive = AgentUsageArchive.decode(data, build: "ownership") else {
            suite.expect(false, "Claude ownership fixture round-trips through the binary archive")
            return
        }
        suite.expect(data.range(of: Data(privateIdentity.utf8)) == nil && archive.store.turns.first?.claudeProfile == nil,
                     "Claude account identity is not persisted in the binary archive")
        let restored = AgentUsageStore(saved: archive.store)
        restored.closeEndedTurns(accounts: registries)
        suite.expect(restored.snapshot(plans: [:], providers: [.claude], now: now)
                        .live.first?.claudeProfile == scopes[1],
                     "live sessions restored from the usage archive regain their account from a running login registry")
        // File watcher updates attribute a newly started Claude turn right away
        // instead of waiting for the fast poller.
        let personalSessions = accounts[0].profile.configurationURL(home: home).appending(path: "sessions")
        try session("watched-live", account: accounts[0], home: home)
        let watcher = AgentUsageReadTests.Host()
        watcher.home = home
        watcher.enabled = [.claude]
        watcher.readerClaudeProfile = accounts[0].profile
        watcher.readerClaudeAccounts = accounts
        watcher.readerClaudeScopes = ClaudeMonitoredAccount.logScopes(accounts, home: home)
        let personalRoot = AgentLogRoot.canonical(accounts[0].profile.configurationURL(home: home).appending(path: "projects"))
        watcher.watchedRoots = [AgentLogRoot(provider: .claude, url: personalRoot)]
        let liveFile = personalRoot.appending(path: "project/watched-live.jsonl")
        let began = #"{"type":"user","timestamp":\#(now.timeIntervalSince1970),"sessionId":"watched-live","message":{"content":"hello"}}"#
        try Data((began + "\n").utf8).write(to: liveFile)
        watcher.filesChanged([liveFile.path], rescan: false)
        suite.expect(watcher.store.live.first?.claudeProfile == scopes[0],
                     "file-watcher updates attribute a new Claude live turn immediately")
        try? FileManager.default.removeItem(at: liveFile)
        try? FileManager.default.removeItem(at: personalSessions)
    }

    private static func spendPlans(_ suite: TestSuite, home: URL, accounts: [ClaudeMonitoredAccount]) {
        let now = Date()
        let pro = AgentPlan(name: "Pro", monthlyPrice: 20)
        let store = AgentUsageStore()
        for account in accounts {
            let root = account.profile.configurationURL(home: home).appending(path: "projects")
            let record = AgentUsageRecord(provider: .claude, date: now, model: "claude-opus-5-5", project: "app",
                session: "session", tokens: AgentTokens(output: 1), cost: 100, savings: 0)
            store.apply([.usage(key: "response-" + account.id, record: record, billable: AgentBillable(tokens: record.tokens))],
                file: root.appending(path: "session.jsonl").path, provider: .claude, tracksTurns: false,
                modified: now, now: now)
        }
        let combined = store.snapshot(plans: [.claude: AgentPlans.combined([pro, pro])!], providers: [.claude], now: now)
        suite.expect(combined.usage(.month).total.cost == 200 && combined.planMultiple(for: .claude) == 5,
                     "two accounts with $100 each and $20 plans show a combined 5x multiple")
        for account in accounts {
            let selected = store.claudeSnapshot(roots: account.profile.logURLs(home: home), now: now, plan: pro)
            suite.expect(selected.plans[.claude] == pro && selected.planMultiple(for: .claude) == 5,
                         "selecting \(account.name) keeps its own plan and $100 / $20 multiple")
        }
        let maxPlan = AgentPlan(name: "Max", monthlyPrice: 100)
        let selected = store.claudeSnapshot(roots: accounts[1].profile.logURLs(home: home), now: now, plan: maxPlan)
        suite.expect(selected.planMultiple(for: .claude) == 1
                        && AgentPlans.combined([pro, maxPlan])?.monthlyPrice == 120,
                     "different account plans and changed plans use their own prices even with cached usage")
        for unknown in [nil, AgentPlan(name: "New plan", monthlyPrice: nil)] as [AgentPlan?] {
            var plans: [AgentProvider: AgentPlan] = [:]
            plans[.claude] = AgentPlans.combined([pro, unknown])
            let incomplete = store.snapshot(plans: plans, providers: [.claude], now: now)
            suite.expect(incomplete.planMultiple(for: .claude) == nil,
                         "the combined Claude multiple is hidden if any account's plan or price is unknown")
        }
        let unpriced = store.claudeSnapshot(roots: accounts[1].profile.logURLs(home: home), now: now)
        suite.expect(unpriced.planMultiple(for: .claude) == nil,
                     "a selected account without a known plan does not reuse a cached account's price")
    }

    private static func sourceAliases(_ suite: TestSuite, home: URL, accounts: [ClaudeMonitoredAccount]) throws {
        let root = accounts[0].profile.configurationURL(home: home).appending(path: "projects")
        let alias = home.appending(path: "personal-history")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: root)
        let now = Date()
        let record = AgentUsageRecord(provider: .claude, date: now, model: "claude-opus-5-5", project: "app",
            session: "aliased", tokens: AgentTokens(output: 7), cost: 2, savings: 0)
        let store = AgentUsageStore()
        // The file may have gone since it was read; its parent still resolves.
        store.apply([.turnBegan(now), .usage(key: "aliased", record: record, billable: .init(tokens: record.tokens))],
            file: alias.appending(path: "missing.jsonl").path, provider: .claude, tracksTurns: true,
            modified: now, now: now)
        let restored = AgentUsageStore(saved: store.saved)
        let personal = restored.claudeSnapshot(roots: [root], now: now)
        let viaAlias = restored.claudeSnapshot(roots: [alias], now: now)
        let work = restored.claudeSnapshot(roots: accounts[1].profile.logURLs(home: home), now: now)
        let combined = restored.snapshot(plans: [:], providers: [.claude], now: now)
        suite.expect(personal.usage(.month).total.tokens.total == 7 && personal.usage(.month).total.cost == 2
                        && personal.live.count == 1 && personal == viaAlias
                        && combined.usage(.month).total == personal.usage(.month).total
                        && work.usage(.month).total.tokens.total == 0 && work.live.isEmpty,
                     "source aliases preserve Personal's tokens, spend and live turns after restoring cached usage")
    }

    private static func sharedHistory(_ suite: TestSuite, home: URL, accounts: [ClaudeMonitoredAccount]) throws {
        let manager = FileManager.default
        let personal = accounts[0], work = accounts[1]
        let personalRoot = personal.profile.configurationURL(home: home).appending(path: "projects")
        let workRoot = work.profile.configurationURL(home: home).appending(path: "projects")
        try manager.removeItem(at: workRoot)
        try manager.createSymbolicLink(at: workRoot, withDestinationURL: personalRoot)
        let duplicate = ClaudeMonitoredAccount(directory: home.appending(path: ".claude-work-alias").path)
        try manager.createSymbolicLink(at: duplicate.profile.configurationURL(home: home),
                                       withDestinationURL: work.profile.configurationURL(home: home))
        let linked = ClaudeMonitoredAccount.decode(ClaudeMonitoredAccount.encode(accounts + [work, duplicate]), home: home)
        suite.expect(linked == accounts + [duplicate]
                        && duplicate.logURLs(home: home, scopes: ClaudeMonitoredAccount.logScopes(linked, home: home)).isEmpty,
                     "decoding drops a repeated folder without reading the disk, and a linked copy owns no history")
        suite.expect(ClaudeMonitoredAccount.adding([duplicate.profile], to: accounts, home: home).issue == .duplicate,
                     "adding a config folder reached through a link is refused as a duplicate")
        let aliasHost = AgentUsageReadTests.Host()
        aliasHost.home = home
        aliasHost.start(session: 13, providers: [.claude], cancellation: AgentUsageReadTests.Cancellation(),
                        claudeProfile: linked[0].profile, claudeAccounts: linked)
        suite.expect(aliasHost.readerClaudeAliases == [duplicate.id],
                     "a saved folder that resolves to an earlier account's is that account, so its plan is not paid twice")
        let decoded = accounts
        suite.expect(personal.profile.read(home: home).identity?.account == "Personal"
                        && work.profile.read(home: home).identity?.account == "Work",
                     "shared session history preserves each login's own account metadata")
        let scopes = ClaudeMonitoredAccount.logScopes(decoded, home: home)
        suite.expect(scopes[AgentLogRoot.canonical(personalRoot).path + "/"]
                        == AgentLogRoot.canonical(personal.profile.configurationURL(home: home)).path
                        && work.logURLs(home: home, scopes: scopes).isEmpty,
                     "the first Claude account alone owns the shared log root")
        let host = AgentUsageReadTests.Host()
        host.home = home
        host.start(session: 4, providers: [.claude], cancellation: AgentUsageReadTests.Cancellation(),
                   claudeProfile: personal.profile, claudeAccounts: decoded)
        let now = Date()
        let totals = accounts.map {
            host.store.claudeSnapshot(roots: $0.logURLs(home: home, scopes: scopes), now: now).usage(.today).total
        }
        suite.expect(host.snapshot.usage(.today).total.tokens.total == 11
                        && totals.map { $0.tokens.total } == [11, 0]
                        && totals[0].cost == host.snapshot.usage(.today).total.cost && totals[1].cost == 0,
                     "shared logs contribute tokens and API value to the first account and combined usage only once")
        try sharedSessions(suite, home: home, accounts: accounts, host: host, now: now)
        let cached = AgentUsageArchive.Contents(providers: [.claude], store: host.store.saved,
            cursors: host.cursors.values.map(\.saved))
        let resumed = AgentUsageArchive.resume(cached, logs: Set(host.cursors.keys), since: now.addingTimeInterval(-86_400))
        let personalUsage = resumed.store.claudeSnapshot(roots: personal.logURLs(home: home, scopes: scopes), now: now)
        suite.expect(personal.id.isEmpty && personalUsage.usage(.month).total.tokens.total == 11
                        && resumed.store.snapshot(plans: [:], providers: [.claude], now: now).usage(.month).total
                            == personalUsage.usage(.month).total,
                     "a relaunch keeps shared cached history in All accounts and Personal despite Personal's empty account id")
        let reordered = [work, personal]
        let reorderedScopes = ClaudeMonitoredAccount.logScopes(reordered, home: home)
        let legacyRoot = AgentLogRoot.canonical(home.appending(path: ".config/claude/projects"))
        suite.expect(reorderedScopes[AgentLogRoot.canonical(personalRoot).path + "/"]
                        == AgentLogRoot.canonical(work.profile.configurationURL(home: home)).path
                        && personal.logURLs(home: home, scopes: reorderedScopes).map { AgentLogRoot.canonical($0) } == [legacyRoot],
                     "reordering transfers shared history to the earlier login while the later login keeps its separate legacy root")
        let roots = AgentLogRoot.all(home: home, claudeProfile: work.profile, additionalClaudeProfiles: [personal.profile])
        suite.expect(roots.filter { $0.provider == .claude }.map(\.url) == [AgentLogRoot.canonical(personalRoot), legacyRoot],
                     "log discovery monitors each owned Claude history root once")
    }

    private static func session(_ id: String, account: ClaudeMonitoredAccount, home: URL,
                                pid: Int32 = ProcessInfo.processInfo.processIdentifier) throws {
        let folder = account.profile.configurationURL(home: home).appending(path: "sessions")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: ["pid": Int(pid), "sessionId": id, "pidDomain": "darwin"])
            .write(to: folder.appending(path: "\(pid).json"))
    }

    private static func sharedSessions(_ suite: TestSuite, home: URL, accounts: [ClaudeMonitoredAccount],
                                       host: AgentUsageReadTests.Host, now: Date) throws {
        let manager = FileManager.default
        let personalSessions = accounts[0].profile.configurationURL(home: home).appending(path: "sessions")
        try manager.createDirectory(at: personalSessions, withIntermediateDirectories: true)
        try session("same-session", account: accounts[1], home: home)
        let file = AgentLogRoot.canonical(accounts[0].profile.configurationURL(home: home).appending(path: "projects"))
            .appending(path: "project/same-session.jsonl").path
        host.store.apply([.turnBegan(now.addingTimeInterval(-120))], file: file, provider: .claude,
                         tracksTurns: true, modified: now, now: now)
        host.store = AgentUsageStore(saved: host.store.saved)
        host.closeEndedTurns(atLaunch: true)
        var snapshot = host.store.snapshot(plans: [:], providers: [.claude], now: now)
        let work = AgentLogRoot.canonical(accounts[1].profile.configurationURL(home: home)).path
        suite.expect(snapshot.live.count == 1 && snapshot.live.first?.claudeProfile == work,
                     "startup retains a Work turn in shared history when Personal's readable sessions registry is empty")
        let personalKey = AgentLogRoot.canonical(accounts[0].profile.configurationURL(home: home)).path
        let personalView = host.store.claudeSnapshot(roots: accounts[0].logURLs(home: home), profile: personalKey, now: now)
        let workView = host.store.claudeSnapshot(roots: accounts[1].logURLs(home: home), profile: work, now: now)
        suite.expect(personalView.live.isEmpty && workView.live.count == 1,
                     "a Work session in Personal's shared history shows under Work when the account filter is on")
        let personalLimits = AgentLimits(provider: .claude, windows: [.init(id: "session", kind: .session,
            minutes: 300, scope: nil, usedPercent: 10, resetsAt: now.addingTimeInterval(300))], observedAt: now, source: .account)
        let workLimits = AgentLimits(provider: .claude, windows: [.init(id: "session", kind: .session,
            minutes: 300, scope: nil, usedPercent: 75, resetsAt: now.addingTimeInterval(300))], observedAt: now, source: .account)
        snapshot.claudeLimits = ClaudeProfileLimitsState.readings(primary: accounts[0], limits: personalLimits,
            additional: [.init(account: accounts[1], limits: workLimits,
                folder: AgentLogRoot.canonical(accounts[1].profile.configurationURL(home: home)).path)], keys: ClaudeProfileLimitsState.limitKeys(accounts, home: home))
        suite.expect(NotchAgentSupport.stripReading(snapshot, readout: .limit, display: .remaining, now: now)
                        == AgentFormat.percent(0.25),
                     "a Work process in Personal's shared history displays Work's allowance")
        try session("same-session", account: accounts[0], home: home)
        suite.expect(host.closeEndedTurns(), "an ownership change requests a fresh live snapshot")
        snapshot.live = host.store.live
        suite.expect(snapshot.live.first?.claudeProfile == nil
                        && NotchAgentSupport.stripReading(snapshot, readout: .limit, display: .remaining, now: now)
                            == AgentFormat.clock(120),
                     "two logins registering the same shared session make its allowance ambiguous and show elapsed time")
        try manager.removeItem(at: personalSessions.appending(path: "\(ProcessInfo.processInfo.processIdentifier).json"))
        let unrelated = ClaudeMonitoredAccount(directory: home.appending(path: ".claude-unrelated").path)
        try manager.createDirectory(at: unrelated.profile.configurationURL(home: home).appending(path: "projects"),
                                    withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: unrelated.profile.profileURL(home: home))
        try session("unrelated-only", account: unrelated, home: home)
        let missing = URL(fileURLWithPath: file).deletingLastPathComponent().appending(path: "unrelated-only.jsonl").path
        host.store.apply([.turnBegan(now)], file: missing, provider: .claude, tracksTurns: true, modified: now, now: now)
        host.readerClaudeAccounts = accounts + [unrelated]
        host.closeEndedTurns(atLaunch: true)
        suite.expect(host.store.live.map(\.id) == [file] && host.store.live.first?.claudeProfile == work,
                     "a registry for an unrelated root cannot preserve or claim a missing shared-history session")
        host.readerClaudeAccounts = accounts
        let incomplete = personalSessions.appending(path: "1.json")
        try Data("{".utf8).write(to: incomplete)
        host.closeEndedTurns()
        suite.expect(host.store.live.count == 1 && host.store.live.first?.claudeProfile == nil,
                     "an incomplete account registry preserves a running shared session without guessing its allowance")
        try manager.removeItem(at: incomplete)
    }

    private static func nestedHistory(_ suite: TestSuite, home: URL, accounts: [ClaudeMonitoredAccount]) throws {
        let manager = FileManager.default
        let personalRoot = AgentLogRoot.canonical(accounts[0].profile.configurationURL(home: home).appending(path: "projects"))
        let team = personalRoot.appending(path: "team")
        try manager.createDirectory(at: team, withIntermediateDirectories: true)
        let workRoot = accounts[1].profile.configurationURL(home: home).appending(path: "projects")
        try manager.removeItem(at: workRoot)
        try manager.createSymbolicLink(at: workRoot, withDestinationURL: team)
        let now = Date()
        let line = #"{"type":"assistant","timestamp":\#(now.timeIntervalSince1970),"sessionId":"team","requestId":"team-request","message":{"id":"team-message","model":"claude-opus-5-5","stop_reason":"end_turn","usage":{"input_tokens":20,"output_tokens":1}}}"#
        let teamLog = team.appending(path: "team.jsonl")
        try Data((line + "\n").utf8).write(to: teamLog)
        let ordered = [accounts[1], accounts[0]]
        let scopes = ClaudeMonitoredAccount.logScopes(ordered, home: home)
        let host = AgentUsageReadTests.Host()
        host.home = home
        host.start(session: 5, providers: [.claude], cancellation: AgentUsageReadTests.Cancellation(),
                   claudeProfile: ordered[0].profile, claudeAccounts: ordered)
        let totals = ordered.map { account in
            host.store.claudeSnapshot(roots: account.logURLs(home: home, scopes: scopes),
                excluding: account.excludedLogURLs(home: home, scopes: scopes), now: now).usage(.today).total
        }
        suite.expect(host.cursors[teamLog.path] != nil
                        && host.cursors[personalRoot.appending(path: "project/same-session.jsonl").path] != nil
                        && host.snapshot.usage(.today).total.tokens.total == 32
                        && totals.map { $0.tokens.total } == [21, 11],
                     "a first account's shared subtree cannot hide the later account's other projects or count the overlap twice")
        let restored = AgentUsageStore(saved: host.store.saved)
        let selected = restored.claudeSnapshot(roots: accounts[0].logURLs(home: home, scopes: scopes),
            excluding: accounts[0].excludedLogURLs(home: home, scopes: scopes), now: now)
        suite.expect(selected.usage(.today).total == totals[1]
                        && totals.reduce(0) { $0 + $1.cost } == host.snapshot.usage(.today).total.cost,
                     "nested history keeps account costs and archived attribution consistent with the combined totals")
    }

    private static func archiveKeys(_ suite: TestSuite, home: URL) throws {
        let manager = FileManager.default
        let home = home.appending(path: "archive-privacy")
        let account = ClaudeMonitoredAccount(directory: home.appending(path: "private-configuration").path)
        let history = home.appending(path: "external-history/project")
        try manager.createDirectory(at: account.profile.configurationURL(home: home), withIntermediateDirectories: true)
        try manager.createDirectory(at: history, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: account.profile.profileURL(home: home))
        try manager.createSymbolicLink(at: account.profile.configurationURL(home: home).appending(path: "projects"),
                                       withDestinationURL: history.deletingLastPathComponent())
        let now = Date()
        let line = #"{"type":"assistant","timestamp":\#(now.timeIntervalSince1970),"sessionId":"private-session","message":{"id":"private-message","model":"claude-opus-5-5","stop_reason":"end_turn","usage":{"input_tokens":7,"output_tokens":1}}}"#
        let file = history.appending(path: "private-session.jsonl")
        try Data((line + "\n").utf8).write(to: file)
        let host = AgentUsageReadTests.Host()
        host.home = home
        host.start(session: 6, providers: [.claude], cancellation: AgentUsageReadTests.Cancellation(),
                   claudeProfile: account.profile, claudeAccounts: [account])
        let data = AgentUsageArchive.encode(.init(providers: [.claude], store: host.store.saved,
            cursors: host.cursors.values.map(\.saved)), build: "private-keys")
        guard let decoded = AgentUsageArchive.decode(data, build: "private-keys") else {
            suite.expect(false, "private record-key fixture round-trips through the usage archive")
            return
        }
        let configuration = account.profile.configurationURL(home: home).path
        suite.expect(decoded.store.records.count == 1
                        && decoded.store.records.allSatisfy { !$0.key.contains(configuration) && !$0.key.contains(home.path) }
                        && data.range(of: Data(configuration.utf8)) == nil,
                     "serialized response keys and the archive contain no configuration-directory path when history lives elsewhere")
        host.store = AgentUsageStore(saved: decoded.store)
        host.cursors.removeAll()
        host.read(file.path, provider: .claude)
        suite.expect(host.store.records.count == 1 && host.store.records.first?.tokens.total == 8,
                     "private response keys still deduplicate a full log reread after restoring the archive")
        host.cursors.removeAll()
        let alias = home.appending(path: "history-reread")
        try manager.createSymbolicLink(at: alias, withDestinationURL: history.deletingLastPathComponent())
        let linkedFile = alias.appending(path: "project/private-session.jsonl")
        host.read(linkedFile.path, provider: .claude)
        suite.expect(host.store.records.count == 1 && host.store.records.first?.tokens.total == 8,
                     "a full reread through a history symlink keeps the same private response key")
    }

    private static func preferences(_ suite: TestSuite, home: URL, accounts: [ClaudeMonitoredAccount]) {
        let domain = "com.vorssaint.tests.multiple-claude.\(UUID())"
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        defaults.set(accounts[1].directory, forKey: DefaultsKey.notchAgentsClaudeProfile)
        defaults.set("", forKey: DefaultsKey.notchAgentsClaudeAccounts)
        suite.expect(ClaudeMonitoredAccount.configured(in: defaults).map(\.directory) == [accounts[1].directory],
                     "the previous single-account selection migrates without changing the login")
        let encoded = ClaudeMonitoredAccount.encode(accounts)
        suite.expect(ClaudeMonitoredAccount.decode(encoded, home: home) == accounts,
                     "account names and exact config-directory spelling survive persistence")
        let duplicate = ClaudeMonitoredAccount(directory: home.appending(path: ".claude").path)
        suite.expect(ClaudeMonitoredAccount.decode(ClaudeMonitoredAccount.encode(accounts + [duplicate]), home: home) == accounts,
                     "two profiles resolving to the same configuration directory cannot be added twice")
        suite.expect(ClaudeMonitoredAccount.decode(ClaudeMonitoredAccount.encode([
            .init(directory: "relative"), .init(directory: "/valid", name: String(repeating: "x", count: 41))])).isEmpty,
                     "invalid profile paths and oversized labels are rejected")
        suite.expect(!SettingsBackupSupport.exportKeys().contains(DefaultsKey.notchAgentsClaudeAccounts),
                     "machine-specific profile paths and custom account names stay out of settings backups")
        let tiles = NotchAgentSupport.tiles(cards: [.limits, .spend], providers: [.claude, .codex],
                                           codexAccounts: ["codex"], claudeAccounts: accounts.map(\.id))
        suite.expect(tiles.filter { $0.provider == .claude }.map(\.accountID) == accounts.map { Optional($0.id) }
                        && Set(tiles.map(\.id)).count == tiles.count,
                     "simultaneous default and work Claude cards have distinct identities beside Codex")
        var seen = AgentUsageSnapshot(loaded: true)
        seen.seen = [.codex]
        for provider in AgentProvider.allCases where provider != .claude && provider != .codex {
            defaults.set(false, forKey: NotchAgentSupport.key(for: provider))
        }
        let claudeOn = NotchAgentSupport.pageProviders(snapshot: seen, hasCodexAccounts: false,
            hasClaudeAccount: NotchAgentSupport.hasClaudeAccounts(accounts), claudeFilter: accounts[1].id, in: defaults)
        defaults.set(false, forKey: DefaultsKey.notchAgentsClaude)
        let claudeOff = NotchAgentSupport.pageProviders(snapshot: seen, hasCodexAccounts: false,
            hasClaudeAccount: NotchAgentSupport.hasClaudeAccounts(accounts), claudeFilter: accounts[1].id, in: defaults)
        suite.expect(claudeOn == [.claude] && claudeOff == [.codex]
                && NotchAgentSupport.claudeAccountIDs(accounts, filter: accounts[1].id) == [accounts[1].id],
                     "card rendering and height use the same filter and ignore Claude selection when Claude is off")
        for language in AppLanguage.allCases {
            let text = FeatureStrings.claudeAccount(language)
            suite.expect(!text.accountsTitle.isEmpty && !text.allAccounts.isEmpty && !text.multipleExplanation.isEmpty
                            && !text.duplicateFolder.isEmpty && text.duplicateFolder != text.invalidFolder,
                         "multiple Claude accounts have labels and help in \(language)")
        }
        let unnamedDefault = ClaudeMonitoredAccount(directory: "")
        let namedDefault = ClaudeMonitoredAccount(directory: "", name: "Personal")
        let unnamedWork = ClaudeMonitoredAccount(directory: accounts[1].directory)
        let namedWork = ClaudeMonitoredAccount(directory: accounts[1].directory, name: "Work")
        let emailNamed = ClaudeMonitoredAccount(directory: accounts[1].directory, name: "work@example.invalid")
        suite.expect(unnamedDefault.displayName(defaultName: "Default account", email: "me@example.invalid") == "me@example.invalid"
                        && unnamedDefault.displayName(defaultName: "Default account", email: nil) == "Default account"
                        && namedDefault.displayName(defaultName: "Default account", email: "me@example.invalid") == "Personal · me@example.invalid"
                        && unnamedWork.displayName(defaultName: "Default account", email: "work@example.invalid") == "work · work@example.invalid"
                        && namedWork.displayName(defaultName: "Default account", email: "work@example.invalid") == "Work · work@example.invalid"
                        && emailNamed.displayName(defaultName: "Default account", email: "work@example.invalid") == "work@example.invalid",
                     "account display names include the signed-in email without repeating an email label")
    }

    private static func cachedPlans(_ suite: TestSuite, home: URL) throws {
        let manager = FileManager.default
        let isolated = home.appending(path: "cached-plans", directoryHint: .isDirectory)
        let secondaryFolder = isolated.appending(path: ".claude-team", directoryHint: .isDirectory)
        try manager.createDirectory(at: secondaryFolder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let profileURL = secondaryFolder.appending(path: ".claude.json")
        try JSONSerialization.data(withJSONObject: [
            "oauthAccount": ["accountUuid": "team", "organizationType": "claude_pro"]
        ]).write(to: profileURL)
        let accounts = [ClaudeMonitoredAccount(directory: ""), ClaudeMonitoredAccount(directory: secondaryFolder.path)]
        let host = AgentUsageReadTests.Host()
        host.home = isolated
        host.enabled = [.claude]
        host.readerClaudeAccounts = accounts
        host.readAdditionalClaudePlans()
        suite.expect(host.additionalClaudePlans[accounts[1].id]?.plan?.name == "Pro",
                     "additional Claude account plans are cached from profile metadata")
        let stale = AgentPlan(name: "Stale", monthlyPrice: 1)
        let cached = host.additionalClaudePlans[accounts[1].id]!
        host.additionalClaudePlans[accounts[1].id] = (cached.modified, cached.prices, stale, cached.login)
        host.readAdditionalClaudePlans()
        let kept = host.additionalClaudePlans[accounts[1].id]?.plan == stale
        let current = AgentPricing.list
        let corrected = AgentPriceList(updated: current.updated, claude: current.claude, codex: current.codex,
                                       claudePlans: current.claudePlans, codexPlans: current.codexPlans,
                                       webSearch: current.webSearch + 1, usOnlyMultiplier: current.usOnlyMultiplier)
        host.additionalClaudePlans[accounts[1].id] = (cached.modified, corrected, stale, cached.login)
        host.readAdditionalClaudePlans()
        suite.expect(kept && host.additionalClaudePlans[accounts[1].id]?.plan?.name == "Pro",
                     "a cached plan is read again with a price list corrected on the same day, though its profile is unchanged")
        let updated = Date().addingTimeInterval(5)
        try JSONSerialization.data(withJSONObject: [
            "oauthAccount": ["accountUuid": "team", "organizationType": "claude_max"]
        ]).write(to: profileURL)
        try manager.setAttributes([.modificationDate: updated], ofItemAtPath: profileURL.path)
        host.readAdditionalClaudePlans()
        suite.expect(host.additionalClaudePlans[accounts[1].id]?.plan?.name == "Max",
                     "modifying a secondary profile's .claude.json refreshes its cached plan")
        let beforeLogin = host.inputs
        try JSONSerialization.data(withJSONObject: [
            "oauthAccount": ["accountUuid": "other-team", "organizationType": "claude_max"]
        ]).write(to: profileURL)
        try manager.setAttributes([.modificationDate: updated.addingTimeInterval(5)], ofItemAtPath: profileURL.path)
        host.readAdditionalClaudePlans()
        suite.expect(host.additionalClaudePlans[accounts[1].id]?.plan?.name == "Max"
                        && host.additionalClaudePlans[accounts[1].id]?.login.identity?.account == "other-team"
                        && host.inputs != beforeLogin,
                     "another login on the same plan changes what the next tick compares, so the snapshot is published again")
        let contentDate = try manager.attributesOfItem(atPath: profileURL.path)[.modificationDate] as! Date
        try JSONSerialization.data(withJSONObject: [
            "oauthAccount": ["accountUuid": "restored-team", "organizationType": "claude_max"]
        ]).write(to: profileURL)
        try manager.setAttributes([.modificationDate: contentDate], ofItemAtPath: profileURL.path)
        host.readAdditionalClaudePlans()
        suite.expect(host.additionalClaudePlans[accounts[1].id]?.login.identity?.account == "restored-team",
                     "a profile replaced by one with the cached content date is read again")
        // A profile on a disconnected volume comes back unchanged.
        let away = isolated.appending(path: "away", directoryHint: .isDirectory)
        try manager.moveItem(at: secondaryFolder, to: away)
        host.readAdditionalClaudePlans()
        let missing = host.additionalClaudePlans[accounts[1].id]!.login
        try manager.moveItem(at: away, to: secondaryFolder)
        host.readAdditionalClaudePlans()
        let back = host.additionalClaudePlans[accounts[1].id]!.login
        var shown = ClaudeProfileLimitsState(account: accounts[1])
        _ = shown.adopt(missing.identity, observed: missing.observed)
        suite.expect(missing.identity == nil && back.identity?.account == "restored-team" && shown.accepts(back.observed),
                     "a profile that comes back unchanged after it went missing shows its login again")
        _ = shown.adopt(nil, observed: ProcessInfo.processInfo.systemUptime)
        host.readAdditionalClaudePlans()
        suite.expect(shown.accepts(host.additionalClaudePlans[accounts[1].id]!.login.observed),
                     "an unchanged profile's cached login is current again after the limits service saw the folder missing")
        let checked = ClaudeProfileLimitsService.check(accounts[1].profile, home: isolated) { .failure(.unreachable) }
        let spoiled = ClaudeProfileLimitsService.check(accounts[1].profile, home: isolated) {
            try? JSONSerialization.data(withJSONObject: ["oauthAccount": ["accountUuid": "signed-in-again"]]).write(to: profileURL)
            return .failure(.unreachable)
        }
        suite.expect(!checked.switched && spoiled.switched && spoiled.metadata.identity?.account == "signed-in-again",
                     "a check knows when someone signed in again in its folder while it ran")
        try JSONSerialization.data(withJSONObject: [
            "oauthAccount": ["accountUuid": "restored-team", "organizationType": "claude_max"]
        ]).write(to: profileURL)
        try manager.removeItem(at: profileURL)
        host.readAdditionalClaudePlans()
        suite.expect(host.additionalClaudePlans[accounts[1].id]?.plan == nil,
                     "removing a secondary profile clears its cached plan")
        // Retargeting a profile's projects symlink while paused must refresh
        // account scopes and record scopes on resume().
        try JSONSerialization.data(withJSONObject: [
            "oauthAccount": ["accountUuid": "team"]
        ]).write(to: profileURL)
        let targetA = isolated.appending(path: "history-a/project", directoryHint: .isDirectory)
        let targetB = isolated.appending(path: "history-b/project", directoryHint: .isDirectory)
        try manager.createDirectory(at: targetA, withIntermediateDirectories: true)
        try manager.createDirectory(at: targetB, withIntermediateDirectories: true)
        let projectsLink = secondaryFolder.appending(path: "projects")
        try manager.createSymbolicLink(at: projectsLink, withDestinationURL: targetA.deletingLastPathComponent())
        let oldLog = targetA.appending(path: "old.jsonl")
        func oldLine(_ input: Int) -> String {
            #"{"type":"assistant","timestamp":\#(Date().timeIntervalSince1970),"sessionId":"old","requestId":"o","message":{"id":"o","model":"claude-opus-5-5","stop_reason":"end_turn","usage":{"input_tokens":\#(input),"output_tokens":1}}}"# + "\n"
        }
        try Data(oldLine(3).utf8).write(to: oldLog)
        let resumeHost = AgentUsageReadTests.Host()
        resumeHost.home = isolated
        resumeHost.start(session: 7, providers: [.claude], cancellation: AgentUsageReadTests.Cancellation(),
                         claudeProfile: accounts[0].profile, claudeAccounts: accounts)
        let beforeRoot = AgentLogRoot.canonical(targetA.deletingLastPathComponent()).path + "/"
        suite.expect(resumeHost.readerClaudeScopes[beforeRoot] != nil,
                     "initial start maps the symlinked projects root")
        try manager.removeItem(at: projectsLink)
        try manager.createSymbolicLink(at: projectsLink, withDestinationURL: targetB.deletingLastPathComponent())
        let now = Date()
        let line = #"{"type":"assistant","timestamp":\#(now.timeIntervalSince1970),"sessionId":"resumed","requestId":"r","message":{"id":"m","model":"claude-opus-5-5","stop_reason":"end_turn","usage":{"input_tokens":5,"output_tokens":2}}}"#
        try Data((line + "\n").utf8).write(to: targetB.appending(path: "resumed.jsonl"))
        let handle = try FileHandle(forWritingTo: oldLog)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(oldLine(30).utf8))
        try handle.close()
        resumeHost.paused = true
        resumeHost.resume()
        let afterRoot = AgentLogRoot.canonical(targetB.deletingLastPathComponent()).path + "/"
        let resumedTokens = resumeHost.store.claudeSnapshot(
            roots: accounts[1].logURLs(home: isolated, scopes: resumeHost.readerClaudeScopes), now: now).usage(.today).total.tokens.total
        suite.expect(resumeHost.readerClaudeScopes[afterRoot] != nil
                        && resumedTokens == 7,
                     "resuming after a projects symlink retarget rebuilds account scopes and attributes newly discovered logs")
        let oldPath = AgentLogRoot.canonical(targetA.deletingLastPathComponent()).path + "/project/old.jsonl"
        suite.expect(resumeHost.cursors[oldPath] == nil && resumeHost.store.records.contains { $0.session == "old" },
                     "a folder no account reaches after the retarget is no longer polled, and what it counted stays")
        resumeHost.read(oldPath, provider: .claude)
        let continued = resumeHost.store.records.filter { $0.session == "old" }
        suite.expect(continued.count == 1 && continued.first?.tokens.input == 30,
                     "a log left under the old target that keeps growing updates the response it already counted")
    }

    /// Ownership can move while the watched folders stay the same, and saved
    /// progress can hold responses counted under a namespace that moved.
    private static func ownershipChanges(_ suite: TestSuite, home: URL) throws {
        let manager = FileManager.default
        let isolated = home.appending(path: "ownership-changes", directoryHint: .isDirectory)
        let historyA = isolated.appending(path: "history-a", directoryHint: .isDirectory)
        let historyB = isolated.appending(path: "history-b", directoryHint: .isDirectory)
        func line(_ id: String, input: Int = 4) -> Data {
            Data((#"{"type":"assistant","timestamp":\#(Date().timeIntervalSince1970),"sessionId":"\#(id)","requestId":"\#(id)","message":{"id":"\#(id)","model":"claude-opus-5-5","stop_reason":"end_turn","usage":{"input_tokens":\#(input),"output_tokens":1}}}"# + "\n").utf8)
        }
        for (history, id) in [(historyA, "a"), (historyB, "b")] {
            try manager.createDirectory(at: history.appending(path: "project"), withIntermediateDirectories: true)
            try line(id).write(to: history.appending(path: "project/\(id).jsonl"))
        }
        var accounts: [ClaudeMonitoredAccount] = []
        for (name, history) in [("first", historyA), ("middle", historyB), ("last", historyB)] {
            let folder = isolated.appending(path: ".claude-\(name)", directoryHint: .isDirectory)
            try manager.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try JSONSerialization.data(withJSONObject: ["oauthAccount": ["accountUuid": name]])
                .write(to: folder.appending(path: ".claude.json"))
            try manager.createSymbolicLink(at: folder.appending(path: "projects"), withDestinationURL: history)
            accounts.append(ClaudeMonitoredAccount(directory: folder.path))
        }
        let host = AgentUsageReadTests.Host()
        host.home = isolated
        host.start(session: 10, providers: [.claude], cancellation: AgentUsageReadTests.Cancellation(),
                   claudeProfile: accounts[0].profile, claudeAccounts: accounts)
        let rootB = AgentLogRoot.canonical(historyB).path + "/"
        func owner(_ account: ClaudeMonitoredAccount) -> String {
            AgentLogRoot.canonical(account.profile.configurationURL(home: isolated)).path
        }
        let watched = host.watchedRoots
        suite.expect(host.readerClaudeScopes[rootB] == owner(accounts[1]) && !host.refreshClaudeOwnership(),
                     "the middle account owns the history it shares with the last, and an unchanged folder keeps it")
        let middleProjects = accounts[1].profile.configurationURL(home: isolated).appending(path: "projects")
        try manager.removeItem(at: middleProjects)
        try manager.createSymbolicLink(at: middleProjects, withDestinationURL: historyA)
        let moved = host.refreshClaudeOwnership()
        suite.expect(moved && host.readerClaudeScopes[rootB] == owner(accounts[2]) && host.store.records.count == 2
                        && AgentLogRoot.all(home: isolated, claudeProfile: accounts[0].profile,
                            additionalClaudeProfiles: accounts.dropFirst().map(\.profile), providers: [.claude])
                            .filter(\.exists) == watched,
                     "ownership that moves while the watched folders stay the same is noticed, keeping what was counted")

        // Two logins can share one folder: the default reads the profile in the
        // home folder, the other the profile inside its own folder.
        let shared = isolated.appending(path: "shared-folder", directoryHint: .isDirectory)
        try manager.createDirectory(at: shared.appending(path: ".claude"), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: ["oauthAccount": ["accountUuid": "home"]])
            .write(to: shared.appending(path: ".claude.json"))
        try JSONSerialization.data(withJSONObject: ["oauthAccount": ["accountUuid": "inside"]])
            .write(to: shared.appending(path: ".claude/.claude.json"))
        try manager.createSymbolicLink(at: shared.appending(path: "work"), withDestinationURL: shared.appending(path: ".claude"))
        let sharing = [ClaudeMonitoredAccount(directory: ""), ClaudeMonitoredAccount(directory: shared.appending(path: "work").path)]
        let sharingHost = AgentUsageReadTests.Host()
        sharingHost.home = shared
        sharingHost.start(session: 14, providers: [.claude], cancellation: AgentUsageReadTests.Cancellation(),
                          claudeProfile: sharing[0].profile, claudeAccounts: sharing)
        suite.expect(sharingHost.readerClaudeAliases.isEmpty && sharingHost.readerClaudeLimitKeys.isEmpty,
                     "two logins sharing one folder both keep their plans, and neither one's limits stand for that folder")

        // The default login groups both of its folders under the one that sorts first.
        let legacy = isolated.appending(path: "legacy", directoryHint: .isDirectory)
        let defaults = legacy.appending(path: ".config/claude/projects", directoryHint: .isDirectory)
        let early = legacy.appending(path: "-history", directoryHint: .isDirectory)
        let late = legacy.appending(path: "zz-history", directoryHint: .isDirectory)
        for folder in [defaults.appending(path: "project"), early, late] {
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try manager.createDirectory(at: legacy.appending(path: ".claude"), withIntermediateDirectories: true)
        try line("legacy").write(to: defaults.appending(path: "project/legacy.jsonl"))
        let link = legacy.appending(path: ".claude/projects")
        try manager.createSymbolicLink(at: link, withDestinationURL: early)
        let single = [ClaudeMonitoredAccount(directory: "")]
        let before = AgentUsageReadTests.Host()
        before.home = legacy
        before.start(session: 11, providers: [.claude], cancellation: AgentUsageReadTests.Cancellation(),
                     claudeProfile: single[0].profile, claudeAccounts: single)
        let saved = AgentUsageReadProductionArchive.Contents(providers: [.claude], store: before.store.saved,
                                                             cursors: before.cursors.values.map(\.saved))
        try manager.removeItem(at: link)
        try manager.createSymbolicLink(at: link, withDestinationURL: late)
        let legacyLog = AgentLogRoot.canonical(defaults).appending(path: "project/legacy.jsonl")
        let handle = try FileHandle(forWritingTo: legacyLog)
        try handle.seekToEnd()
        try handle.write(contentsOf: line("legacy", input: 40))
        try handle.close()
        AgentUsageReadTests.AgentUsageArchive.stored = saved
        defer { AgentUsageReadTests.AgentUsageArchive.stored = nil }
        let after = AgentUsageReadTests.Host()
        after.home = legacy
        after.start(session: 12, providers: [.claude], cancellation: AgentUsageReadTests.Cancellation(),
                    claudeProfile: single[0].profile, claudeAccounts: single)
        let resumed = after.store.records.filter { $0.session == "legacy" }
        suite.expect(saved.store.records.count == 1 && resumed.count == 1 && resumed.first?.tokens.input == 40,
                     "a response saved before its folder's namespace moved between launches is updated, not counted again")
    }

    /// A Codex-only session never waits on a configured Claude folder, at
    /// start or on the way back from a pause.
    private static func codexOnly(_ suite: TestSuite, home: URL, accounts: [ClaudeMonitoredAccount]) {
        let host = AgentUsageReadTests.Host()
        host.home = home
        host.claudeFolderDelay = 0.2
        host.start(session: 8, providers: [.codex], cancellation: AgentUsageReadTests.Cancellation(),
                   claudeProfile: accounts[0].profile, claudeAccounts: accounts)
        host.paused = true
        host.resume()
        suite.expect(host.claudeFolderResolutions == 0 && host.readerClaudeScopes.isEmpty
                        && !host.watchedRoots.contains { $0.provider == .claude },
                     "a Codex-only session never resolves a slow secondary Claude folder at start or resume")
        let claude = AgentUsageReadTests.Host()
        claude.home = home
        claude.claudeFolderDelay = 0.2
        claude.start(session: 9, providers: [.claude, .codex], cancellation: AgentUsageReadTests.Cancellation(),
                     claudeProfile: accounts[0].profile, claudeAccounts: accounts)
        suite.expect(claude.claudeFolderResolutions == 1 && !claude.readerClaudeScopes.isEmpty,
                     "a session that reads Claude still resolves every configured Claude folder")
    }

    private static func immediateProfileMetadata(_ suite: TestSuite, home: URL) throws {
        let manager = FileManager.default
        let isolated = home.appending(path: "profile-metadata", directoryHint: .isDirectory)
        let secondaryFolder = isolated.appending(path: ".claude-email", directoryHint: .isDirectory)
        try manager.createDirectory(at: secondaryFolder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let profileURL = secondaryFolder.appending(path: ".claude.json")
        try JSONSerialization.data(withJSONObject: [
            "oauthAccount": ["accountUuid": "email-acct", "emailAddress": "work@example.invalid", "organizationType": "claude_max"]
        ]).write(to: profileURL)
        let domain = "com.vorssaint.tests.multiple-claude.metadata.\(UUID())"
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        for (key, value) in Defaults.registeredDefaults where key.hasPrefix("notch") { defaults.set(value, forKey: key) }
        for feature in AppFeature.allCases { defaults.set(true, forKey: feature.availabilityKey) }
        defaults.set(true, forKey: DefaultsKey.notchEnabled)
        defaults.set(true, forKey: DefaultsKey.notchAgentsEnabled)
        let accounts = [ClaudeMonitoredAccount(directory: ""), ClaudeMonitoredAccount(directory: secondaryFolder.path)]
        defaults.set(ClaudeMonitoredAccount.encode(accounts), forKey: DefaultsKey.notchAgentsClaudeAccounts)
        let lock = NSLock()
        var cliCalls = 0
        let service = ClaudeProfileLimitsService(defaults: defaults, home: isolated) { _, _ in
            lock.withLock { cliCalls += 1 }
            let identity = ClaudeAccountProfile.Identity(account: "email-acct", email: "work@example.invalid", organization: nil)
            let limits = AgentLimits(provider: .claude, windows: [.init(id: "claude.fh", kind: .session,
                minutes: 300, scope: nil, usedPercent: 18, resetsAt: Date().addingTimeInterval(300))], observedAt: Date(), source: .account)
            return .init(metadata: .init(identity: identity, plan: AgentPlan(name: "Max", monthlyPrice: 100)),
                         result: .success(.init(limits: limits, identity: identity)))
        }
        defer { service.pause() }
        // While Claude is turned off, synchronize() does not read additional profiles.
        defaults.set(false, forKey: DefaultsKey.notchAgentsClaude)
        service.synchronize()
        _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        suite.expect(service.states.first?.identity == nil && service.states.first?.plan == nil,
                     "disabled Claude does not read additional profile metadata during synchronize")
        defaults.set(true, forKey: DefaultsKey.notchAgentsClaude)
        service.synchronize()
        wait { service.states.first?.identity?.email != nil }
        suite.expect(service.states.first?.identity?.email == "work@example.invalid"
                        && service.states.first?.plan?.name == "Max"
                        && lock.withLock { cliCalls } == 0,
                     "listing an additional Claude account loads its signed-in email and plan before any CLI limits check runs")
        // After a CLI limits check completes, forced metadata refresh (e.g.
        // reopening Settings after switching logins) updates email and drops
        // the previous login's allowance.
        service.refresh(force: true)
        wait { service.states.first?.limits != nil }
        try JSONSerialization.data(withJSONObject: [
            "oauthAccount": ["accountUuid": "new-acct", "emailAddress": "switched@example.invalid", "organizationType": "claude_pro"]
        ]).write(to: profileURL)
        service.readProfiles(force: true)
        wait { service.states.first?.identity?.email == "switched@example.invalid" }
        suite.expect(service.states.first?.identity?.email == "switched@example.invalid"
                        && service.states.first?.plan?.name == "Pro"
                        && service.states.first?.limits == nil
                        && service.states.first?.failure == nil
                        && service.states.first?.failures == 0
                        && service.states.first?.attempted == nil,
                     "forced metadata refresh after a completed limits check updates the email and clears stale limits and retry state")
        // Even with the Limits card hidden, reopening the AI page refreshes
        // secondary profile metadata after a login switch.
        defaults.set(NotchAgentCard.limits.rawValue, forKey: DefaultsKey.notchAgentsHiddenCards)
        try JSONSerialization.data(withJSONObject: [
            "oauthAccount": ["accountUuid": "hidden-acct", "emailAddress": "hidden@example.invalid", "organizationType": "claude_max"]
        ]).write(to: profileURL)
        service.pageDidAppear()
        wait { service.states.first?.identity?.email == "hidden@example.invalid" }
        suite.expect(service.states.first?.identity?.email == "hidden@example.invalid"
                        && service.states.first?.plan?.name == "Max",
                     "reopening the AI page with the Limits card hidden refreshes secondary profile metadata")
        // A metadata read invalidated by pause() before completion retries on
        // the next synchronize() instead of staying permanently skipped.
        let retried = ClaudeProfileLimitsService(defaults: defaults, home: isolated) { _, _ in
            .init(metadata: .init(), result: .failure(.missing))
        }
        defer { retried.pause() }
        retried.synchronize()
        retried.pause()
        _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        suite.expect(retried.states.first?.identity == nil,
                     "pausing discards an in-flight profile metadata read")
        retried.synchronize()
        wait { retried.states.first?.identity?.email == "hidden@example.invalid" }
        suite.expect(retried.states.first?.identity?.email == "hidden@example.invalid",
                     "an invalidated profile metadata read retries on the next synchronize")
        // Switching logins while paused refreshes metadata on resume's synchronize().
        retried.pause()
        try JSONSerialization.data(withJSONObject: [
            "oauthAccount": ["accountUuid": "resumed-acct", "emailAddress": "resumed@example.invalid", "organizationType": "claude_pro"]
        ]).write(to: profileURL)
        retried.synchronize()
        wait { retried.states.first?.identity?.email == "resumed@example.invalid" }
        suite.expect(retried.states.first?.identity?.email == "resumed@example.invalid"
                        && retried.states.first?.plan?.name == "Pro",
                     "switching a secondary login while paused refreshes metadata on the next synchronize")
    }

    /// A login seen in a folder while its check waits or runs replaces the
    /// previous one's email and allowance at once, and that check's outcome,
    /// read for the previous login, is thrown away and checked again.
    private static func loginRace(_ suite: TestSuite, home: URL) throws {
        let manager = FileManager.default
        let isolated = home.appending(path: "login-race", directoryHint: .isDirectory)
        var accounts = [ClaudeMonitoredAccount(directory: "")]
        for name in ["a", "b"] {
            let folder = isolated.appending(path: ".claude-\(name)", directoryHint: .isDirectory)
            try manager.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try JSONSerialization.data(withJSONObject: ["oauthAccount": ["accountUuid": name]])
                .write(to: folder.appending(path: ".claude.json"))
            accounts.append(ClaudeMonitoredAccount(directory: folder.path))
        }
        let domain = "com.vorssaint.tests.multiple-claude.race.\(UUID())"
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        for (key, value) in Defaults.registeredDefaults where key.hasPrefix("notch") { defaults.set(value, forKey: key) }
        for feature in AppFeature.allCases { defaults.set(true, forKey: feature.availabilityKey) }
        defaults.set(true, forKey: DefaultsKey.notchEnabled)
        defaults.set(true, forKey: DefaultsKey.notchAgentsEnabled)
        defaults.set(ClaudeMonitoredAccount.encode(accounts), forKey: DefaultsKey.notchAgentsClaudeAccounts)
        func login(_ account: String) -> ClaudeAccountProfile.Identity {
            ClaudeAccountProfile.Identity(account: account, email: nil, organization: nil)
        }
        let lock = NSLock()
        let started = DispatchSemaphore(value: 0), proceed = DispatchSemaphore(value: 0)
        var calls: [String] = []
        let now = { ProcessInfo.processInfo.systemUptime }
        // What the next check of each folder sees: the CLI's login, and the
        // profile metadata with when it was read.
        var seen: [String: (cli: String, metadata: String, observed: TimeInterval)] = [
            accounts[1].directory: ("a", "a", now()), accounts[2].directory: ("b", "b", now())]
        // The next check starts under one login and fails once the profile
        // names another.
        var switching = false, failing = false
        let service = ClaudeProfileLimitsService(defaults: defaults, home: isolated) { profile, _ in
            lock.withLock { calls.append(profile.directory) }
            started.signal()
            _ = proceed.wait(timeout: .now() + 3)
            let (next, switched, fails) = lock.withLock { () -> ((cli: String, metadata: String, observed: TimeInterval), Bool, Bool) in
                defer { switching = false }
                return (seen[profile.directory]!, switching, failing)
            }
            let limits = AgentLimits(provider: .claude, windows: [.init(id: "claude.fh", kind: .session,
                minutes: 300, scope: nil, usedPercent: 30, resetsAt: Date().addingTimeInterval(300))], observedAt: Date(), source: .account)
            return .init(metadata: .init(identity: login(next.metadata), plan: AgentPlan(name: "Max", monthlyPrice: 100),
                                         observed: next.observed),
                         result: switched || fails ? .failure(.unreachable) : .success(.init(limits: limits, identity: login(next.cli))),
                         switched: switched)
        }
        defer { service.pause() }
        func state(_ index: Int) -> ClaudeProfileLimitsState? { service.states.first { $0.id == accounts[index].id } }
        // Results reach the main thread, so wait without blocking it.
        func begun() -> Bool {
            var begun = false
            wait { begun = started.wait(timeout: .now()) == .success; return begun }
            return begun
        }
        service.pageDidAppear()
        // The checks read after the profile reads the page started.
        wait { state(2)?.identity == login("b") }
        lock.withLock {
            seen[accounts[1].directory] = ("a", "a", now())
            seen[accounts[2].directory] = ("b", "b", now())
        }
        for _ in 0..<2 {
            _ = begun()
            proceed.signal()
        }
        wait { state(1)?.limits != nil && state(2)?.limits != nil }
        suite.expect(state(1)?.identity == login("a") && state(2)?.identity == login("b"),
                     "the race fixture checks both secondary accounts")
        service.refresh(force: true)
        suite.expect(begun() && state(1)?.checking == true && state(2)?.checking == true,
                     "the race fixture runs one check and queues the other")
        let pro = AgentPlan(name: "Pro", monthlyPrice: 20)
        suite.expect(state(2)?.plan?.name == "Max", "the race fixture's queued account shows its plan before the switch")
        service.loginChanged(to: .init(identity: login("b2"), observed: now(), plan: pro), for: accounts[2].id)
        suite.expect(state(2)?.identity == login("b2") && state(2)?.limits == nil && state(2)?.plan == pro,
                     "a login seen while its account waits for a check shows at once with its plan and drops the previous allowance")
        service.loginChanged(to: .init(identity: login("a2"), observed: now()), for: accounts[1].id)
        suite.expect(state(1)?.identity == login("a2") && state(1)?.limits == nil,
                     "a login seen while its account's check runs shows at once and drops the previous allowance")
        // The running check read the previous login before the switch.
        lock.withLock {
            seen[accounts[1].directory] = ("a", "a", 0)
            seen[accounts[2].directory] = ("b2", "b2", now())
        }
        proceed.signal()
        _ = begun()
        wait { state(1)?.checking == true && state(2)?.checking == true }
        suite.expect(state(1)?.identity == login("a2") && state(1)?.limits == nil && state(1)?.failure == nil,
                     "a check that read the previous login neither restores it nor counts as a failure")
        lock.withLock { seen[accounts[1].directory] = ("a2", "a2", now()) }
        proceed.signal()
        _ = begun()
        proceed.signal()
        wait { state(1)?.limits != nil && state(2)?.limits != nil }
        suite.expect(state(1)?.identity == login("a2") && state(1)?.limits != nil
                        && state(2)?.identity == login("b2") && state(2)?.limits != nil
                        && lock.withLock { calls.filter { $0 == accounts[1].directory }.count } == 3,
                     "the account whose check read the previous login is checked again for the new one")
        lock.withLock { switching = true }
        service.refresh(id: accounts[1].id, force: true)
        _ = begun()
        lock.withLock { seen[accounts[1].directory] = ("a3", "a3", now()) }
        proceed.signal()
        suite.expect(begun() && state(1)?.identity == login("a3") && state(1)?.failure == nil && state(1)?.failures == 0,
                     "a check that fails because someone signed in again while it ran is checked again, not held back as a failure")
        proceed.signal()
        wait { state(1)?.limits != nil }
        suite.expect(state(1)?.identity == login("a3") && state(1)?.limits != nil,
                     "the new login's allowance follows the repeated check")
        func failures(after login: String) -> Int? {
            lock.withLock { failing = true; seen[accounts[1].directory] = (login, login, now()) }
            service.refresh(id: accounts[1].id, force: true)
            _ = begun()
            proceed.signal()
            wait { state(1)?.checking == false }
            return state(1)?.failures
        }
        suite.expect(failures(after: "a3") == 1 && failures(after: "a4") == 1,
                     "a check that finds another login does not add to the previous login's failures")
        service.refresh(id: accounts[1].id, force: true)
        _ = begun()
        service.loginChanged(to: .init(identity: login("a5"), observed: now()), for: accounts[1].id)
        suite.expect(state(1)?.failures == 0 && state(1)?.failure == nil,
                     "a login seen while a check runs sets aside the previous login's failures")
        lock.withLock { failing = false; seen[accounts[1].directory] = ("a5", "a5", now()) }
        proceed.signal()
        wait { state(1)?.checking == false && state(1)?.limits != nil }
        // An automatic check spoiled after the page closes waits for it.
        lock.withLock { switching = true; seen[accounts[1].directory] = ("a7", "a7", now()) }
        service.loginChanged(to: .init(identity: login("a6"), observed: now()), for: accounts[1].id)
        _ = begun()
        service.pageDidDisappear()
        let asked = lock.withLock { calls.count }
        proceed.signal()
        wait { state(1)?.checking == false && state(1)?.identity == login("a7") }
        _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.1))
        suite.expect(state(1)?.checking == false && lock.withLock { calls.count } == asked && state(1)?.attempted == nil,
                     "an automatic check a login switch spoiled after the page closed waits for the page to open again")
    }

    private static func wait(until condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(3)
        while !condition(), Date() < deadline { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
    }

    private static func lifecycle(_ suite: TestSuite, accounts: [ClaudeMonitoredAccount]) {
        let domain = "com.vorssaint.tests.multiple-claude.\(UUID())"
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        for (key, value) in Defaults.registeredDefaults where key.hasPrefix("notch") { defaults.set(value, forKey: key) }
        for feature in AppFeature.allCases { defaults.set(true, forKey: feature.availabilityKey) }
        defaults.set(true, forKey: DefaultsKey.notchEnabled)
        defaults.set(true, forKey: DefaultsKey.notchAgentsEnabled)
        defaults.set(ClaudeMonitoredAccount.encode(accounts), forKey: DefaultsKey.notchAgentsClaudeAccounts)
        let lock = NSLock()
        var calls = 0
        var identity = "work"
        var fail = false
        let service = ClaudeProfileLimitsService(defaults: defaults) { _, _ in
            let (name, failure) = lock.withLock { calls += 1; return (identity, fail) }
            let account = ClaudeAccountProfile.Identity(account: name, email: nil, organization: "shared")
            let limits = AgentLimits(provider: .claude, windows: [.init(id: "claude.fh", kind: .session,
                minutes: 300, scope: nil, usedPercent: 24, resetsAt: Date().addingTimeInterval(300))], observedAt: Date(), source: .account)
            return .init(metadata: .init(identity: account), result: failure ? .failure(.unreachable)
                : .success(.init(limits: limits, identity: account)))
        }
        defer { service.pause() }
        service.pageDidAppear(preview: true)
        suite.expect(service.timer == nil && lock.withLock { calls } == 0,
                     "a settings preview never starts an additional account request")
        service.pageDidAppear()
        wait { service.states.first?.limits != nil }
        suite.expect(service.states.count == 1 && service.states[0].id == accounts[1].id
                        && service.states[0].limits?.windows.first?.usedPercent == 24,
                     "the additional-account reader checks the work account while the primary keeps its existing reader")
        service.refresh()
        suite.expect(lock.withLock { calls } == 1, "reopening or refreshing does not bypass account polling cadence")
        var renamed = accounts
        renamed[1].name = "Company"
        defaults.set(ClaudeMonitoredAccount.encode(renamed), forKey: DefaultsKey.notchAgentsClaudeAccounts)
        service.synchronize()
        suite.expect(service.states[0].account.name == "Company" && service.states[0].limits != nil,
                     "renaming an account preserves its limits and retry timer")
        lock.withLock { identity = "replacement"; fail = true }
        service.refresh(force: true)
        wait { service.states.first?.failure != nil }
        suite.expect(service.states[0].limits == nil && service.states[0].identity?.account == "replacement",
                     "a failed check after login replacement cannot retain the previous user's allowance")
        service.setOnline(false)
        service.refresh(force: true)
        suite.expect(lock.withLock { calls } == 2 && service.states.allSatisfy { !$0.checking },
                     "offline accounts do not start requests even on a manual refresh")
        service.pageDidDisappear()
        suite.expect(service.timer == nil, "the additional-account timer stops when the AI page leaves")
        lock.withLock { identity = "work"; fail = false }
        service.setOnline(true)
        service.refresh(force: true)
        wait { service.states.first?.limits != nil }
        service.pageDidDisappear()
        let switched = ClaudeAccountProfile.Identity(account: "switched", email: "new@example.invalid", organization: "shared")
        service.loginChanged(to: .init(identity: switched, observed: ProcessInfo.processInfo.systemUptime), for: renamed[1].id)
        suite.expect(service.states[0].limits == nil && service.states[0].identity == switched,
                     "a login the usage reader sees in a folder drops the previous login's allowance and email")
        service.loginChanged(to: .init(identity: ClaudeAccountProfile.Identity(account: "work", email: nil, organization: nil),
                                       observed: 0), for: renamed[1].id)
        suite.expect(service.states[0].identity == switched,
                     "an older sighting of the folder's login cannot replace a newer one")
        let entered = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0)
        let late = ClaudeProfileLimitsService(defaults: defaults) { _, _ in
            entered.signal()
            _ = release.wait(timeout: .now() + 3)
            return .init(metadata: .init(), result: .failure(.outdated))
        }
        late.pageDidAppear()
        suite.expect(entered.wait(timeout: .now() + 2) == .success, "the removal fixture starts a pending check")
        defaults.set(ClaudeMonitoredAccount.encode([accounts[0]]), forKey: DefaultsKey.notchAgentsClaudeAccounts)
        late.synchronize()
        release.signal()
        _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        suite.expect(late.states.isEmpty && late.timer == nil,
                     "removing a checking profile rejects its late result and stops the last additional-account timer")
        late.pause()

        let third = ClaudeMonitoredAccount(directory: accounts[1].directory + "-queued", name: "Queued")
        defaults.set(ClaudeMonitoredAccount.encode(accounts + [third]), forKey: DefaultsKey.notchAgentsClaudeAccounts)
        let queuedEntered = DispatchSemaphore(value: 0), queuedRelease = DispatchSemaphore(value: 0)
        let queued = ClaudeProfileLimitsService(defaults: defaults) { profile, _ in
            if profile.id == accounts[1].id {
                queuedEntered.signal()
                _ = queuedRelease.wait(timeout: .now() + 3)
                return .init(metadata: .init(), result: .failure(.outdated))
            }
            let limits = AgentLimits(provider: .claude, windows: [.init(id: "claude.fh", kind: .session,
                minutes: 300, scope: nil, usedPercent: 42, resetsAt: Date().addingTimeInterval(300))], observedAt: Date(), source: .account)
            return .init(metadata: .init(), result: .success(.init(limits: limits, identity: nil)))
        }
        defer { queuedRelease.signal(); queued.pause() }
        queued.synchronize()
        queued.refresh(force: true)
        suite.expect(queuedEntered.wait(timeout: .now() + 2) == .success
                        && queued.states.map(\.id) == [accounts[1].id, third.id]
                        && queued.states.allSatisfy(\.checking) && queued.timer == nil,
                     "a manual limits check starts the second Claude account and queues the third while the AI page is closed")
        defaults.set(ClaudeMonitoredAccount.encode([accounts[0], third]), forKey: DefaultsKey.notchAgentsClaudeAccounts)
        queued.synchronize()
        queuedRelease.signal()
        wait { queued.states.first?.limits != nil }
        suite.expect(queued.states.count == 1 && queued.states.first?.id == third.id
                        && queued.states.first?.limits?.windows.first?.usedPercent == 42
                        && queued.states.first?.checking == false && queued.timer == nil,
                     "removing a running Claude account advances the queued manual check while the AI page stays closed")

        wait { service.states.allSatisfy { !$0.checking } }
        let made = lock.withLock { calls }
        defaults.set(false, forKey: DefaultsKey.notchAgentsClaude)
        service.synchronize()
        service.refresh(force: true)
        suite.expect(lock.withLock { calls } == made, "turning Claude off prevents additional-account requests")
    }
}
