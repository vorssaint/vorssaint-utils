// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum AgentAccountsTests {
    static func run(_ suite: TestSuite) {
        ledger(suite)
        persistence(suite)
        shades(suite)
        periods(suite)
        tiles(suite)
        folders(suite)
        strings(suite)
    }

    private static func strings(_ suite: TestSuite) {
        for language in AppLanguage.allCases {
            let text = FeatureStrings.agentAccounts(language)
            let all = Mirror(reflecting: text).children.compactMap { $0.value as? String }
            suite.expect(all.count == 17 && all.allSatisfy { !$0.isEmpty }, "account text is complete in \(language.rawValue)")
            suite.expect(text.foundMany.contains("%d") && text.signedOutFormat.contains("%@"),
                         "account text keeps its placeholders in \(language.rawValue)")
            suite.expect(text.found(1) == text.foundOne && text.found(3).contains("3")
                            && text.signedOut("2h").contains("2h"), "account text fills in its numbers in \(language.rawValue)")
        }
    }

    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private static func limits(_ provider: AgentProvider, used: Double, resets: Date?) -> AgentLimits {
        AgentLimits(provider: provider, windows: [
            AgentLimitWindow(id: "session", kind: .session, minutes: 300, scope: nil, usedPercent: used, resetsAt: resets),
        ], observedAt: now, source: .account)
    }

    private static func ledger(_ suite: TestSuite) {
        var ledger = AgentAccountLedger()
        ledger.remember(provider: .claude, id: "abcd", label: "abcd@example.com", plan: "Pro",
                        limits: limits(.claude, used: 56, resets: now.addingTimeInterval(3600)), lastSeen: now)
        suite.expect(ledger.accounts.count == 1 && ledger.accounts[0].windows.first?.usedPercent == 56,
                     "an account that signs out keeps the percentage it had used")
        suite.expect(ledger.accounts[0].limits(at: now)?.windows.first?.usedPercent == 56,
                     "its window still counts while its renewal is ahead")
        suite.expect(ledger.accounts[0].limits(at: now.addingTimeInterval(3601)) == nil,
                     "a window whose renewal passed is unknown, never a fresh allowance")

        ledger.remember(provider: .claude, id: "abcd", label: "abcd@example.com", plan: "Pro",
                        limits: limits(.claude, used: 70, resets: now.addingTimeInterval(7200)), lastSeen: now)
        suite.expect(ledger.accounts.count == 1 && ledger.accounts[0].windows.first?.usedPercent == 70,
                     "signing the same account out again replaces its entry instead of piling up")

        ledger.remember(provider: .claude, id: "xyz", label: "xyz@example.com", plan: nil, limits: nil, lastSeen: now)
        suite.expect(ledger.accounts.map(\.id) == ["xyz", "abcd"], "the newest account to leave comes first")
        suite.expect(ledger.accounts[0].windows.isEmpty && ledger.accounts[0].limits(at: now) == nil,
                     "an account left with no reading is still named")

        suite.expect(ledger.signedOut(.claude, excluding: ["xyz"]).map(\.id) == ["abcd"],
                     "the account signed in right now never shows twice")
        suite.expect(ledger.signedOut(.codex, excluding: []).isEmpty, "accounts stay with their agent")

        ledger.remember(provider: .codex, id: "abcd", label: "abcd@example.com", plan: nil, limits: nil, lastSeen: now)
        suite.expect(ledger.accounts.count == 3, "the same address under another agent is a separate account")

        ledger.remember(provider: .claude, id: "", label: "nobody", plan: nil, limits: nil, lastSeen: now)
        ledger.remember(provider: .claude, id: "blank", label: " \n ", plan: nil, limits: nil, lastSeen: now)
        suite.expect(ledger.accounts.count == 3, "an account with no identifier or no name is never kept")

        for index in 0..<30 {
            ledger.remember(provider: .claude, id: "id\(index)", label: "a\(index)@example.com", plan: nil, limits: nil, lastSeen: now)
        }
        suite.expect(ledger.accounts.count == AgentAccountLedger.maximum, "the memory is bounded")

        ledger.forget(provider: .claude, id: "id29")
        suite.expect(!ledger.accounts.contains { $0.id == "id29" }, "a forgotten account is gone")
        ledger.forgetAll()
        suite.expect(ledger.accounts.isEmpty, "forgetting all empties the memory")

        suite.expect(AgentAccountLedger.clean("a\u{0007}b\n") == "ab", "control characters never reach a label")
        suite.expect(AgentAccountLedger.clean(String(repeating: "x", count: 500)).count == AgentAccountLedger.maximumLabel,
                     "a label is bounded")
    }

    private static func persistence(_ suite: TestSuite) {
        var original = AgentAccountLedger()
        original.remember(provider: .claude, id: "abcd", label: "abcd@example.com", plan: "Max 5x",
                          limits: limits(.claude, used: 56, resets: now.addingTimeInterval(3600)), lastSeen: now)
        let data = (try? JSONEncoder().encode(original)) ?? Data()
        suite.expect(AgentAccountLedger.decode(data) == original, "the ledger survives the disk")
        suite.expect(AgentAccountLedger.decode(Data("not json".utf8)).accounts.isEmpty, "a damaged file reads as empty")
        suite.expect(AgentAccountLedger.decode(Data(count: 300 * 1024)).accounts.isEmpty, "an oversized file is ignored")

        let manager = FileManager.default
        let directory = manager.temporaryDirectory.appendingPathComponent("agent-accounts-" + UUID().uuidString)
        defer { try? manager.removeItem(at: directory) }
        let domain = "vorss.tests.agent-accounts"
        UserDefaults.standard.removePersistentDomain(forName: domain)
        let defaults = UserDefaults(suiteName: domain)!
        defer { UserDefaults.standard.removePersistentDomain(forName: domain) }
        defaults.set(true, forKey: DefaultsKey.notchAgentsRememberAccounts)
        let memory = AgentAccountMemory(directory: directory, defaults: defaults)
        memory.remember(provider: .claude, id: "abcd", label: "abcd@example.com", plan: nil, limits: nil, lastSeen: now)
        suite.expect(memory.signedOut(.claude, excluding: []).count == 1, "the memory shows what it kept")
        let file = directory.appendingPathComponent("agent-accounts.json")
        let deadline = Date().addingTimeInterval(3)
        while !manager.fileExists(atPath: file.path), Date() < deadline { Thread.sleep(forTimeInterval: 0.02) }
        suite.expect(manager.fileExists(atPath: file.path), "the account is written to the app's own folder")
        let mode = (try? manager.attributesOfItem(atPath: file.path))?[.posixPermissions] as? NSNumber
        suite.expect(mode?.intValue == 0o600, "the file is private to the person")
        let reloaded = AgentAccountMemory(directory: directory, defaults: defaults)
        suite.expect(reloaded.signedOut(.claude, excluding: []).map(\.id) == ["abcd"], "a new launch finds the account again")

        defaults.set(false, forKey: DefaultsKey.notchAgentsRememberAccounts)
        suite.expect(reloaded.signedOut(.claude, excluding: []).isEmpty, "with the option off nothing is shown")
        reloaded.remember(provider: .claude, id: "other", label: "other@example.com", plan: nil, limits: nil, lastSeen: now)
        suite.expect(reloaded.ledger.accounts.map(\.id) == ["abcd"], "with the option off nothing new is kept")
        reloaded.synchronize()
        let gone = Date().addingTimeInterval(3)
        while manager.fileExists(atPath: file.path), Date() < gone { Thread.sleep(forTimeInterval: 0.02) }
        suite.expect(!manager.fileExists(atPath: file.path) && reloaded.ledger.accounts.isEmpty,
                     "turning the option off deletes what was kept")
    }

    private static func shades(_ suite: TestSuite) {
        let base = (r: 0.85, g: 0.47, b: 0.34)
        let first = AgentAccountShade.mixed(base, index: 0)
        suite.expect(first.r == base.r && first.g == base.g && first.b == base.b, "the first account wears the agent's own color")
        let lighter = AgentAccountShade.mixed(base, index: 1)
        let darker = AgentAccountShade.mixed(base, index: 2)
        suite.expect(lighter.r > base.r && lighter.g > base.g && lighter.b > base.b, "the second account is a lighter shade")
        suite.expect(darker.r < base.r && darker.g < base.g && darker.b < base.b, "the third account is a darker shade")
        var seen = Set<String>()
        for index in 0..<AgentAccountShade.steps.count {
            let color = AgentAccountShade.mixed(base, index: index)
            seen.insert(String(format: "%.3f/%.3f/%.3f", color.r, color.g, color.b))
            suite.expect((0...1).contains(color.r) && (0...1).contains(color.g) && (0...1).contains(color.b),
                         "shade \(index) stays a valid color")
        }
        suite.expect(seen.count == AgentAccountShade.steps.count, "every account in a stack has its own shade")
        suite.expect(AgentAccountShade.step(-3) == 0 && AgentAccountShade.step(AgentAccountShade.steps.count) == 0,
                     "a position outside the table wraps instead of crashing")
    }

    private static func tiles(_ suite: TestSuite) {
        let alone = NotchAgentSupport.tiles(cards: [.limits], providers: [.claude, .codex])
        suite.expect(alone.count == 2 && alone.allSatisfy { $0.pages.isEmpty && $0.accountID == nil },
                     "one account per agent is unchanged: no pages, no account id")

        let stacked = NotchAgentSupport.tiles(cards: [.limits], providers: [.claude],
                                              claudeExtra: ["extra:/a"], remembered: [.claude: ["memory:old"]])
        suite.expect(stacked.count == 1 && stacked[0].pages == ["", "extra:/a", "memory:old"] && stacked[0].accountID == nil,
                     "live, extra and signed-out Claude accounts are the pages of one card, in order")

        let three = NotchAgentSupport.tiles(cards: [.limits], providers: [.claude, .codex],
                                            codexAccounts: ["h1", "h2", "h3"], claudeAccount: "/work",
                                            claudeExtra: ["extra:/a", "extra:/b"])
        suite.expect(three.map(\.pages) == [["/work", "extra:/a", "extra:/b"], ["h1", "h2", "h3"]],
                     "three accounts of Claude and of Codex give three pages on each agent's one card")
        suite.expect(NotchAgentSupport.height(of: [three[0]]) == NotchAgentSupport.accountCardHeight,
                     "a card with pages makes room for the account's name and time")

        let codex = NotchAgentSupport.tiles(cards: [.limits], providers: [.codex], remembered: [.codex: ["memory:gone"]])
        suite.expect(codex.count == 1 && codex[0].pages == ["", "memory:gone"],
                     "a Codex account that signed out becomes a second page beside the live one")
        suite.expect(Set(stacked.map(\.id)).count == stacked.count, "every card has its own identity")
    }

    private static func periods(_ suite: TestSuite) {
        var ledger = AgentAccountLedger()
        let t0 = now, t1 = now.addingTimeInterval(3_600), t2 = now.addingTimeInterval(7_200)
        ledger.begin(provider: .claude, account: "a", label: "a@example.com", at: t0)
        ledger.begin(provider: .claude, account: "a", label: "a@example.com", at: t1)
        suite.expect(ledger.periods.count == 1 && ledger.periods[0].from == .distantPast,
                     "the first account met owns everything written before it, and seeing it again changes nothing")
        ledger.begin(provider: .claude, account: "b", label: "b@example.com", at: t1)
        ledger.begin(provider: .claude, account: "c", label: "c@example.com", at: t2)
        suite.expect(ledger.logins(for: .claude).map(\.key) == ["a", "b", "c"], "logins read in the order they appeared")
        suite.expect(ledger.account(for: .claude, at: t0.addingTimeInterval(-86_400)) == "a"
                        && ledger.account(for: .claude, at: t1.addingTimeInterval(1)) == "b"
                        && ledger.account(for: .claude, at: t2.addingTimeInterval(1)) == "c"
                        && ledger.account(for: .codex, at: t1) == nil,
                     "a moment belongs to the login that was signed in then")
        ledger.begin(provider: .claude, account: "a", label: "a@example.com", at: t2.addingTimeInterval(60))
        suite.expect(ledger.logins(for: .claude).count == 3
                        && ledger.account(for: .claude, at: t2.addingTimeInterval(120)) == "a",
                     "signing back in to an account returns the usage after that to it")

        let decoded = AgentAccountLedger.decode((try? JSONEncoder().encode(ledger)) ?? Data())
        suite.expect(decoded.periods == ledger.periods, "periods survive the disk")
        let old = AgentAccountLedger.decode(Data(#"{"accounts":[]}"#.utf8))
        suite.expect(old.periods.isEmpty, "a file from before periods still reads")

        // The split of usage between logins.
        let calendar = Calendar(identifier: .gregorian)
        let day = calendar.startOfDay(for: now)
        let days = (0..<3).map { AgentBucket(start: calendar.date(byAdding: .day, value: $0 - 2, to: day) ?? day) }
        let hours = (0..<24).map { AgentBucket(start: day.addingTimeInterval(Double($0) * 3_600)) }
        func record(_ date: Date, cost: Double) -> AgentUsageRecord {
            AgentUsageRecord(provider: .claude, date: date, model: "m", project: "p", session: "s",
                             tokens: AgentTokens(input: 10, output: 5), cost: cost, savings: 0)
        }
        var two = AgentAccountLedger()
        two.begin(provider: .claude, account: "a", label: "a@example.com", at: day)
        two.begin(provider: .claude, account: "b", label: "b@example.com", at: day.addingTimeInterval(12 * 3_600))
        let records = [record(day.addingTimeInterval(3_600), cost: 1), record(day.addingTimeInterval(2 * 3_600), cost: 2),
                       record(day.addingTimeInterval(13 * 3_600), cost: 4), record(day.addingTimeInterval(-86_400 + 60), cost: 8)]
        let split = AgentAccountSplit.build(provider: .claude, records: records, ledger: two, days: days, hours: hours)
        suite.expect(split?.accounts.map(\.key) == ["a", "b"], "the split names each login")
        suite.expect(split?.days[2].map(\.cost) == [3, 4], "today's use is told apart by the login signed in at the time")
        suite.expect(split?.days[1].map(\.cost) == [8, 0], "an earlier day belongs to the first login")
        suite.expect(split?.hours[1].map(\.cost) == [1, 0] && split?.hours[13].map(\.cost) == [0, 4],
                     "the hours of today are told apart too")
        suite.expect(split?.periods[.today]?.map(\.cost) == [3, 4] && split?.periods[.week]?.map(\.cost) == [11, 4],
                     "each period adds up its own days")
        suite.expect(AgentAccountSplit.build(provider: .claude, records: records, ledger: AgentAccountLedger(),
                                             days: days, hours: hours) == nil,
                     "an agent with no logins noted, or with one, is not split")
        suite.expect(AgentAccountSplit.build(provider: .codex, records: records, ledger: two, days: days, hours: hours) == nil,
                     "an agent whose logins were never noted is not split")
    }

    private static func folders(_ suite: TestSuite) {
        let encoded = ClaudeExtraAccountsService.encode([ClaudeAccountProfile(directory: "/Users/x/.claude-work"),
                                                        ClaudeAccountProfile(directory: "/Users/x/.claude-lab")])
        let decoded = ClaudeExtraAccountsService.decode(encoded)
        suite.expect(decoded.map(\.directory) == ["/Users/x/.claude-work", "/Users/x/.claude-lab"], "saved folders round trip")
        suite.expect(ClaudeExtraAccountsService.decode("garbage").isEmpty, "a damaged setting reads as no folders")
        suite.expect(ClaudeExtraAccountsService.decode(#"["relative","/a","/a"]"#).map(\.directory) == ["/a"],
                     "only absolute, distinct folders are kept")
        let many = ClaudeExtraAccountsService.encode((0..<20).map { ClaudeAccountProfile(directory: "/f\($0)") })
        suite.expect(ClaudeExtraAccountsService.decode(many).count == ClaudeExtraAccountsService.maximum, "the folders are bounded")

        var state = ClaudeExtraAccountState(profile: ClaudeAccountProfile(directory: "/a"))
        suite.expect(state.isDue(at: now), "a folder never checked is due")
        state.attempted = now
        suite.expect(!state.isDue(at: now.addingTimeInterval(10)) && state.isDue(at: now.addingTimeInterval(3_600)),
                     "a folder is asked again after a while, not every moment")
        state.limits = limits(.claude, used: 40, resets: now.addingTimeInterval(60))
        suite.expect(state.currentLimits(at: now) != nil && state.currentLimits(at: now.addingTimeInterval(61)) == nil,
                     "an expired window is unknown")
    }
}
