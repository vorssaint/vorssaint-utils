// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum AgentUsageSummaryCacheTests {
    static func run(_ suite: TestSuite) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        // The day before the spring DST transition, including future entries.
        var now = AgentTimestamp.parse("2026-03-07T23:55:00Z")!
        let cache = AgentUsageSummaryCache()
        var records: [AgentUsageRecord] = (0..<6_000).map { index -> AgentUsageRecord in
            let provider: AgentProvider = index % 2 == 0 ? .claude : .codex
            let date = now.addingTimeInterval(-Double(index) * 1_400 + 900)
            let model = index % 2 == 0 ? "claude-opus-5-5" : "gpt-6-sol"
            let tokens = AgentTokens(input: index + 1, output: 10)
            let cost: Double? = index % 13 == 0 ? nil : Double(index % 11) / 8
            return AgentUsageRecord(provider: provider, date: date, model: model, project: "p\(index % 7)",
                                    session: "s", tokens: tokens, cost: cost, savings: 0.125)
        }
        var providers = Set(AgentProvider.allCases)
        var live: [AgentLiveSession] = []
        var limits: [AgentProvider: AgentLimits] = [:]
        var plans: [AgentProvider: AgentPlan] = [:]
        func check(_ message: String) {
            let actual = cache.snapshot(records: records, limits: limits, live: live, plans: plans,
                                        providers: providers, now: now, calendar: calendar)
            let expected = AgentUsageSummary.snapshot(records: records, limits: limits, live: live, plans: plans,
                                                       providers: providers, now: now, calendar: calendar)
            suite.expect(actual == expected, message)
        }
        check("cached history matches every field of the full summary")
        suite.expect(cache.accumulatedRecords == records.count, "the first snapshot accumulates history once")
        live = [AgentLiveSession(id: "live", provider: .codex, started: now, lastActivity: now,
                                 model: "gpt-6-sol", project: "p", tokens: AgentTokens(), cost: 0)]
        check("live sessions update without changing historical usage")
        suite.expect(cache.accumulatedRecords == 0, "live-only publications accumulate no historical records")
        limits[.codex] = AgentLimits(provider: .codex, windows: [], observedAt: now, source: .sessionLog)
        plans[.codex] = AgentPlan(name: "Pro", monthlyPrice: 200)
        check("plan and limit changes update independently from historical totals")
        suite.expect(cache.accumulatedRecords == 0, "metadata-only publications accumulate no historical records")
        let appended = AgentUsageRecord(provider: .cursor, date: now, model: "gpt-6-sol", project: "new",
            session: "s", tokens: AgentTokens(input: 50, output: 10), cost: 0.25, savings: 0.125)
        records.append(appended)
        cache.recordChanged(at: records.count - 1, previous: nil)
        check("an appended response updates all periods, buckets and breakdowns")
        suite.expect(cache.accumulatedRecords == 1, "one appended response does not rescan the history")
        for _ in 0..<3 {
            let position = records.count - 1
            cache.recordChanged(at: position, previous: records[position])
            records[position].tokens.output += 5
            records[position].cost! += 0.125
        }
        check("several streamed corrections use the original response exactly once")
        suite.expect(cache.accumulatedRecords == 1, "a streamed response only accumulates one delta")
        // A response can be appended and revised within the same publication.
        cache.recordChanged(at: records.count, previous: nil)
        records.append(appended)
        cache.recordChanged(at: records.count - 1, previous: appended)
        records[records.count - 1].tokens.output += 1
        check("a response appended and revised before publication is not subtracted twice")
        let late = AgentUsageRecord(provider: .claude, date: now.addingTimeInterval(-20 * 86_400),
            model: "unknown", project: "late", session: "s", tokens: AgentTokens(output: 5), cost: nil, savings: 0)
        cache.recordChanged(at: records.count, previous: nil)
        records.append(late)
        check("a newly discovered old response updates history without entering sliding windows")
        // Exercise an unpriced response becoming priced through a correction.
        cache.recordChanged(at: 13, previous: records[13])
        records[13].cost = 0.5
        records[13].tokens.output += 2
        check("streaming updates unpriced counts and model sort weights")
        now = now.addingTimeInterval(3_600)
        check("sliding windows expire and future responses become current without a history scan")
        suite.expect(cache.accumulatedRecords == 0, "clock-only updates leave historical totals cached")
        live = []
        providers = [.claude]
        check("disabling a provider removes its usage, limits and live sessions")
        providers = Set(AgentProvider.allCases)
        check("reenabling a provider rebuilds its historical totals")
        now = now.addingTimeInterval(86_400)
        check("midnight across DST rebuilds daily and hourly boundaries")
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        check("a time-zone change rebuilds the date buckets")
        now = now.addingTimeInterval(-90_000)
        check("a backwards clock restores entries that left the sliding windows")
        records.removeFirst(20)
        cache.invalidate()
        check("pruning rebuilds positions and totals without stale recent entries")
        for index in records.indices { records[index].cost = 0.5 }
        cache.invalidate()
        check("repricing rebuilds cost, savings and unpriced totals")
        storeIntegration(suite, now: now, calendar: calendar)
    }

    private static func storeIntegration(_ suite: TestSuite, now: Date, calendar: Calendar) {
        let store = AgentUsageStore()
        let providers = Set(AgentProvider.allCases)
        @discardableResult func check(_ message: String, activity: [CursorTranscriptActivity] = []) -> AgentUsageSnapshot {
            let actual = store.snapshot(plans: [:], providers: providers, now: now, calendar: calendar, cursorActivity: activity)
            var expected = AgentUsageSummary.snapshot(records: store.records, limits: store.limits, live: store.live,
                                                       plans: [:], providers: providers, now: now, calendar: calendar)
            expected.includeCursorActivity(activity)
            suite.expect(actual == expected, message)
            return actual
        }
        check("the store starts with a valid empty summary")
        func apply(output: Int, key: String, age: TimeInterval = 0, provider: AgentProvider = .codex,
                   project: String = "project") {
            let tokens = AgentTokens(input: 100, output: output)
            let billable = AgentBillable(tokens: tokens)
            let price = AgentPricing.cost(billable, model: "gpt-6-sol")
            let record = AgentUsageRecord(provider: provider, date: now.addingTimeInterval(-age), model: "gpt-6-sol",
                project: project, session: "s", tokens: tokens, cost: price.cost, savings: price.savings)
            store.apply([.usage(key: key, record: record, billable: billable)], file: provider.rawValue, provider: provider,
                        tracksTurns: false, modified: now, now: now)
        }
        apply(output: 5, key: "first")
        check("store insertion invalidates the cached summary")
        apply(output: 15, key: "first")
        check("streamed update matches full summary")
        // Unmetered Antigravity reply (no tokens, no cost), then merged with tokens and price.
        let unmeteredRecord = AgentUsageRecord(provider: .antigravity, date: now, model: "claude-opus-5-5",
                                               project: "project", session: "s", tokens: AgentTokens(),
                                               cost: nil, savings: 0)
        store.apply([.usage(key: "antigravity:s:1", record: unmeteredRecord, billable: AgentBillable())],
                    file: "agy", provider: .antigravity, tracksTurns: false, modified: now, now: now)
        let withUnmetered = check("an unmetered Antigravity reply matches full summary in the cache")
        suite.expect(withUnmetered.usage(.today).byProvider[.antigravity]?.unmetered == 1
                        && withUnmetered.usage(.today).byProvider[.antigravity]?.hasPartialCost == true
                        && withUnmetered.usage(.today).fullyPriced,
                     "cached summary tracks unmetered replies as partial cost without breaking dollar weighting")
        let measuredTokens = AgentTokens(input: 100, output: 20)
        let measuredBillable = AgentBillable(tokens: measuredTokens)
        let measuredPrice = AgentPricing.cost(measuredBillable, model: "claude-opus-5-5")
        let measuredRecord = AgentUsageRecord(provider: .antigravity, date: now, model: "claude-opus-5-5",
                                              project: "project", session: "s", tokens: measuredTokens,
                                              cost: measuredPrice.cost, savings: measuredPrice.savings)
        store.apply([.usage(key: "antigravity:s:1", record: measuredRecord, billable: measuredBillable)],
                    file: "agy", provider: .antigravity, tracksTurns: false, modified: now, now: now)
        let afterMerge = check("merging tokens onto an unmetered Antigravity reply clears unmetered in the cache")
        suite.expect(afterMerge.usage(.today).byProvider[.antigravity]?.unmetered == 0
                        && afterMerge.usage(.today).byProvider[.antigravity]?.hasPartialCost == false,
                     "cached summary clears unmetered once the response gains priced tokens")
        apply(output: 15, key: "first")
        check("store streaming and duplicate records preserve summary totals")
        apply(output: 5, key: "old", age: 80 * 86_400)
        check("late historical responses update their own date buckets")
        store.reprice()
        check("store repricing invalidates every cached total")
        store.dropRecords(before: now.addingTimeInterval(-86_400))
        check("store pruning invalidates cached record positions")
        apply(output: 4, key: "other", project: "other")
        apply(output: 7, key: "cursor-transcript:1:s:one", provider: .cursor)
        let clean = check("measured Cursor and Codex replies give the same complete costs on both summary paths").usage(.today)
        suite.expect(!clean.total.hasPartialCost, "measured Cursor usage alone does not imply a missing counter")
        let minute = Int(now.timeIntervalSince1970 / 60)
        let source = CursorTranscriptActivity(project: "project", minutes: IndexSet(integer: minute),
                                              modelMinutes: ["gpt-6-sol": minute])
        let mixed = check("cached Cursor coverage matches a full summary in every bucket and breakdown", activity: [source]).usage(.today)
        suite.expect(mixed.fullyPriced && mixed.total.hasPartialCost
                     && mixed.models.first { $0.provider == .cursor }?.totals.hasPartialCost == true
                     && mixed.models.first { $0.provider == .codex }?.totals.hasPartialCost == false
                     && mixed.projects.first { $0.name == "project" }?.totals.hasPartialCost == true
                     && mixed.projects.first { $0.name == "other" }?.totals.hasPartialCost == false,
                     "only the Cursor model and the project it shares with Codex show a minimum")
        store.forgetUsage(files: [AgentProvider.cursor.rawValue])
        let remaining = check("removing the last Cursor source clears coverage flags in the cache").usage(.today)
        suite.expect(!remaining.total.hasPartialCost && remaining.projects.allSatisfy { !$0.totals.hasPartialCost },
                     "the remaining priced projects keep exact costs after the Cursor source disappears")
    }
}
