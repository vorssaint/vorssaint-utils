// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

enum ClaudeAllTimeUsageTests {
    static func run(_ suite: TestSuite) {
        display(suite)
        let manager = FileManager.default
        let home = manager.temporaryDirectory.appending(path: "vorssaint-claude-stats-\(UUID())")
        defer { try? manager.removeItem(at: home) }
        let personal = ClaudeAccountProfile()
        let work = ClaudeAccountProfile(directory: home.appending(path: ".claude-work").path)
        let cache = personal.configurationURL(home: home).appending(path: "stats-cache.json")
        let other = work.configurationURL(home: home).appending(path: "stats-cache.json")
        func read(_ profile: ClaudeAccountProfile) -> ClaudeAllTimeUsage? {
            profile.readStatsCache(home: home)?.usage
        }
        do {
            for folder in [home, personal.configurationURL(home: home), work.configurationURL(home: home)] {
                try manager.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            }
            suite.expect(read(personal) == nil, "missing Claude stats are hidden")
            let json = """
            {
              "firstSessionDate": "2026-02-01T12:30:00.123Z",
              "dailyModelTokens": [{"tokensByModel": {"a": 1000}}],
              "modelUsage": {
                "a": {"inputTokens": 11, "outputTokens": 22, "cacheReadInputTokens": 176400000000,
                      "cacheCreationInputTokens": 4, "webSearchRequests": 100},
                "b": {"inputTokens": 14, "outputTokens": 3, "cacheCreationInputTokens": 5}
              }
            }
            """
            try Data(json.utf8).write(to: cache)
            let date = AgentTimestamp.parse("2026-02-01T12:30:00.123Z")
            suite.expect(date != nil && read(personal) == ClaudeAllTimeUsage(input: 25, output: 25,
                         cacheRead: 176_400_000_000, cacheWrite: 9, total: 176_400_000_059, firstSessionDate: date),
                         "Claude sums model counters exactly once without logs or login metadata")

            let host = AgentClaudeServerTests.Host()
            host.home = home
            host.readClaudePlan()
            suite.expect(host.claudeStats == nil, "the service skips the cache by default")
            host.readsClaudeAllTime = true
            host.readClaudePlan()
            suite.expect(host.claudeStats?.usage?.total == 176_400_000_059, "totals load without a change to the plan")
            try Data("{".utf8).write(to: cache, options: .atomic)
            host.readClaudePlan()
            suite.expect(host.claudeStats?.usage == nil, "a broken rewrite clears the previous reading")
            try Data(json.utf8).write(to: cache, options: .atomic)
            host.readClaudePlan()
            suite.expect(host.claudeStats?.usage?.input == 25, "a repaired cache recovers without restarting")
            host.readsClaudeAllTime = false
            host.readClaudeAllTime()
            suite.expect(host.claudeStats == nil, "turning the setting off releases the reading")

            try Data("{}".utf8).write(to: work.profileURL(home: home))
            suite.expect(read(work) == nil, "an empty Claude profile never borrows the default cache")
            try Data(#"{"firstSessionDate":"2026-03-15","modelUsage":{"a":{"inputTokens":12}}}"#.utf8).write(to: other)
            let calendar = Calendar(identifier: .gregorian)
            let day = calendar.date(from: DateComponents(year: 2026, month: 3, day: 15))
            let selected = read(work)
            suite.expect(selected?.total == 12 && selected?.firstSessionDate == day, "selected profile preserves the local day")
            let cached = work.readStatsCache(home: home)
            suite.expect(work.readStatsCache(home: home, reusing: cached)?.usage == selected,
                         "an unchanged Claude cache can reuse its reading")
            let modified = try other.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate!
            try Data(#"{"modelUsage":{"a":{"inputTokens":13}}}"#.utf8).write(to: other, options: .atomic)
            try manager.setAttributes([.modificationDate: modified], ofItemAtPath: other.path)
            let replacement = work.readStatsCache(home: home, reusing: cached)
            suite.expect(replacement?.usage?.total == 13, "a replacement with the old timestamp updates the total")
            try manager.setAttributes([.posixPermissions: 0o666], ofItemAtPath: other.path)
            suite.expect(work.readStatsCache(home: home, reusing: replacement) == nil, "a cached result needs safe permissions")
            try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: other.path)
            suite.expect(read(work)?.total == 13, "a readable replacement recovers")
            try manager.removeItem(at: work.profileURL(home: home))
            suite.expect(work.readStatsCache(home: home, reusing: replacement) == nil,
                         "a removed profile marker invalidates the selected cache")

            for invalid in ["", "{", "{}", #"{"modelUsage":{}}"#, #"{"modelUsage":{"a":{"costUSD":1}}}"#,
                            #"{"modelUsage":{"a":{"inputTokens":1},"b":{"outputTokens":-1}}}"#,
                            #"{"modelUsage":{"a":{"inputTokens":false}}}"#, #"{"modelUsage":{"a":{"outputTokens":1.5}}}"#,
                            #"{"modelUsage":{"a":{"cacheReadInputTokens":9223372036854775808}}}"#,
                            #"{"modelUsage":{"a":{"inputTokens":9223372036854775807},"b":{"cacheCreationInputTokens":1}}}"#] {
                try Data(invalid.utf8).write(to: cache)
                suite.expect(read(personal) == nil, "invalid Claude stats are hidden: \(invalid)")
            }
            try Data(#"{"modelUsage":{"a":{"cacheReadInputTokens":9223372036854775807}}}"#.utf8).write(to: cache)
            let maximum = read(personal)
            suite.expect(maximum?.total == Int64.max && maximum?.firstSessionDate == nil, "large totals need no start date")
            try manager.setAttributes([.posixPermissions: 0o666], ofItemAtPath: cache.path)
            suite.expect(read(personal) == nil, "writable-by-others Claude stats are rejected")
            try manager.removeItem(at: cache)
            try Data((json + String(repeating: " ", count: 4 << 20)).utf8).write(to: cache)
            suite.expect(read(personal) == nil, "oversized Claude stats are rejected even when valid")
            try manager.removeItem(at: cache)
            try manager.createSymbolicLink(at: cache, withDestinationURL: other)
            suite.expect(read(personal) == nil, "a stats symlink cannot cross profiles")
            try manager.removeItem(at: cache)
            try manager.linkItem(at: other, to: cache)
            suite.expect(read(personal) == nil, "a hard-linked stats file cannot cross profiles")
            try manager.removeItem(at: cache)
            suite.expect(mkfifo(cache.path, 0o600) == 0 && read(personal) == nil, "a stats pipe never blocks a read")
        } catch { suite.expect(false, "Claude all-time stats: \(error)") }
    }

    private static func display(_ suite: TestSuite) {
        let domain = "com.vorssaint.tests.claude-all-time.\(UUID())"
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        suite.expect(!NotchAgentSupport.showsClaudeAllTime(in: defaults), "the local Claude cache is opt-in")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.notchAgentsClaudeAllTime),
                     "the Claude all-time choice travels with settings backups")
        defaults.set(true, forKey: DefaultsKey.notchAgentsClaudeAllTime)
        suite.expect(NotchAgentSupport.showsClaudeAllTime(in: defaults), "the Claude cache can be enabled")
        defaults.set("activity", forKey: DefaultsKey.notchAgentsHiddenCards)
        suite.expect(!NotchAgentSupport.showsClaudeAllTime(in: defaults), "hiding Activity stops reading the cache")
        defaults.removeObject(forKey: DefaultsKey.notchAgentsHiddenCards)
        defaults.set(false, forKey: DefaultsKey.notchAgentsClaude)
        suite.expect(!NotchAgentSupport.showsClaudeAllTime(in: defaults), "disabling Claude stops reading the cache")

        var snapshot = AgentUsageSnapshot()
        let recent = NotchAgentTile(card: .activity, provider: nil)
        let lifetime = NotchAgentTile(card: .activity, provider: .claude)
        func tiles(_ providers: [AgentProvider], cards: [NotchAgentCard] = [.activity]) -> [NotchAgentTile] {
            NotchAgentSupport.tiles(cards: cards, providers: providers, snapshot: snapshot)
        }
        suite.expect(tiles([.claude]) == [recent] && tiles([]).isEmpty, "no cache leaves the existing chart alone")
        snapshot.claudeAllTime = ClaudeAllTimeUsage(input: 1, output: 1, cacheRead: 196, cacheWrite: 2,
                                                   total: 200, firstSessionDate: nil)
        suite.expect(tiles([], cards: NotchAgentCard.allCases) == [lifetime], "the cache needs no remaining log")
        suite.expect(tiles([.cursor]) == [lifetime], "a Cursor transcript without tokens doesn't hide Claude's total")
        suite.expect(tiles([], cards: [.limits, .spend]).isEmpty, "the extra card follows Activity visibility")
        let rows = NotchAgentSupport.rows(tiles([.claude, .codex]), width: 515)
        suite.expect(rows == [[recent], [lifetime]] && recent.id != lifetime.id
                        && NotchAgentSupport.contentHeight(rows) == 2 * NotchAgentSupport.chartHeight + NotchAgentSupport.spacing,
                     "the profile and log figures have distinct rows and identities")
        suite.expect(snapshot.historyTotal.tokens.total == 0 && snapshot.seen.isEmpty,
                     "cache counters never become local activity")
        for language in AppLanguage.allCases {
            let copy = ClaudeAllTimeStrings.localized(language)
            suite.expect(ClaudeAllTimeStrings.supportedCodes.contains(language.rawValue) && copy.since("DATE").contains("DATE")
                         && copy.caption.contains("stats-cache.json") && !copy.cacheReads.isEmpty && !copy.allTime.isEmpty,
                         "Claude all-time copy and start date are available in \(language.rawValue)")
        }
    }
}
