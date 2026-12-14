// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

typealias AgentCursorServiceProductionAccount = AgentCursorAccount

/// The production service methods run against a controllable desktop and reader.
enum AgentCursorServiceTests {
    enum NSRunningApplication {
        static var open = true
        static func runningApplications(withBundleIdentifier: String) -> [Int] { open ? [1] : [] }
    }

    enum AgentCursorAccount {
        typealias Failure = AgentCursorServiceProductionAccount.Failure
        typealias Reading = AgentCursorServiceProductionAccount.Reading
        static let interval = AgentCursorServiceProductionAccount.interval
        static func session() -> URLSession { AgentCursorServiceProductionAccount.session() }
        private static let lock = NSLock()
        private static var result: Result<Reading, Failure> = .failure(.unavailable)
        private static var blocked = false
        private static var count = 0
        static var calls: Int { lock.withLock { count } }
        static func configure(_ value: Result<Reading, Failure>, blocked: Bool = false) {
            lock.withLock { result = value; self.blocked = blocked }
        }
        static func read(home: URL, since: Date, now: Date, transport: AgentCursorServiceProductionAccount.Transport,
                         onAccount: (String) -> Void) async throws -> Reading {
            let value = lock.withLock { count += 1; return result }
            if case .success(let reading) = value { onAccount(reading.account) }
            while lock.withLock({ blocked }) { try await Task.sleep(nanoseconds: 1_000_000) }
            try Task.checkCancellation()
            return try value.get()
        }
    }

    class Fixture {
        static let horizon: TimeInterval = 91 * 86_400
        var running = true
        var paused = false
        var providers: [AgentProvider] = [.cursor]
        var enabled: Set<AgentProvider> = [.cursor]
        var session = 1
        var readerSession = 1
        let home = FileManager.default.temporaryDirectory
        let queue = DispatchQueue.main
        var cursorAccountEnabled = false
        var cursorRequest: Task<Void, Never>?
        var cursorGeneration = 0
        var cursorAttempted = Date.distantPast
        var cursorChecking = false
        var cursorFailure: AgentCursorAccount.Failure?
        var cursorAccount: String?
        var cursorPlan: AgentPlan?
        var store = AgentUsageStore()
        var previousLimits: [AgentProvider: AgentLimits] = [:]
        var warned: [String: (provider: AgentProvider, window: AgentLimitWindow)] = [:]
        var published = 0
        func publish() { published += 1 }
        func checkLimits() {}
    }

    private static func wait(_ predicate: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(3)
        while !predicate(), Date() < deadline {
            _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.005))
        }
        return predicate()
    }

    private static func feedCursorTranscript(into store: AgentUsageStore, project: String, session: String,
                                             lines: [String], now: Date) -> AgentLogState {
        let path = "/Users/demo/.cursor/projects/Users-demo-\(project)/agent-transcripts/\(session)/\(session).jsonl"
        var state = AgentLogState()
        CursorReader.adopt(path: path, into: &state)
        for line in lines {
            let entries = CursorReader().parse(Data(line.utf8), state: &state, now: now)
            store.apply(entries, file: path, provider: .cursor, tracksTurns: true, modified: now, now: now)
        }
        return state
    }

    private static func store(_ suite: TestSuite) {
        let store = AgentUsageStore(), now = Date()
        let cursor = AgentUsageRecord(provider: .cursor, date: now, model: "unknown", project: "", session: "",
                                      tokens: AgentTokens(input: 10), cost: 2, savings: 0, reportedCost: true)
        let claude = AgentUsageRecord(provider: .claude, date: now, model: "unknown", project: "local", session: "s",
                                      tokens: AgentTokens(input: 3), cost: nil, savings: 0)
        store.apply([.usage(key: "claude", record: claude, billable: AgentBillable(tokens: claude.tokens))],
                    file: "claude.log", provider: .claude, tracksTurns: false, modified: now)
        store.replaceCursorAccountUsage([cursor, cursor])
        var snapshot = store.snapshot(plans: [:], providers: [.cursor, .claude], now: now)
        suite.expect(snapshot.usage(.today).byProvider[.cursor]?.requests == 2
                     && snapshot.usage(.today).byProvider[.cursor]?.cost == 4,
                     "a Cursor export reaches the widget totals without merging identical requests")
        store.replaceCursorAccountUsage([cursor])
        snapshot = store.snapshot(plans: [:], providers: [.cursor, .claude], now: now)
        suite.expect(snapshot.usage(.today).byProvider[.cursor]?.tokens.input == 10
                     && snapshot.usage(.today).byProvider[.claude]?.tokens.input == 3,
                     "a replacement updates cached widget totals and preserves local agent records")
        store.reprice()
        suite.expect(store.effectiveRecords.first(where: { $0.provider == .cursor })?.cost == 2,
                     "Cursor's reported API value survives a price-list update")
        store.setLimits(AgentLimits(provider: .cursor, windows: [], observedAt: now, source: .account))
        suite.expect(store.saved.records.map(\.record.provider) == [.claude]
                     && store.saved.limits.allSatisfy { $0.provider != .cursor },
                     "Cursor account history and limits never enter the on-disk log archive")
        store.dropRecords(before: now.addingTimeInterval(60))
        suite.expect(store.cursorAccountUsage.isEmpty && store.records.isEmpty,
                     "pruning old history drops aged-out Cursor account export rows as well")
        store.apply([.usage(key: "claude", record: claude, billable: AgentBillable(tokens: claude.tokens))],
                    file: "claude.log", provider: .claude, tracksTurns: false, modified: now)
        store.replaceCursorAccountUsage([cursor])
        store.replaceCursorAccountUsage([])
        suite.expect(store.effectiveRecords.map(\.provider) == [.claude], "clearing a Cursor account preserves other providers")
    }

    private static func reconciliation(_ suite: TestSuite) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let base = AgentTimestamp.parse("2026-11-18T10:00:32Z")!
        let now = AgentTimestamp.parse("2026-11-18T10:20:00Z")!
        let store = AgentUsageStore()

        // Local Cursor transcript in project "myapp" with one metered reply (including reasoning tokens),
        // one unmetered reply, and an active live turn.
        let localState = feedCursorTranscript(into: store, project: "myapp", session: "sess-1", lines: [
            #"{"role":"user","message":{"content":[{"type":"text","text":"<timestamp>2026-11-18T10:00:00Z</timestamp>\n<user_query>ship it</user_query>"}]}}"#,
            #"{"role":"assistant","timestamp":"2026-11-18T10:00:32Z","message":{"id":"r1","model":"gpt-5.2","usage":{"input_tokens":100,"cache_creation_input_tokens":50,"cache_read_input_tokens":200,"output_tokens":1000,"output_tokens_details":{"thinking_tokens":200}}}}"#,
            #"{"role":"assistant","timestamp":"2026-11-18T10:02:00Z","message":{"id":"r2","model":"gpt-5.2"}}"#
        ], now: now)
        // A second local Cursor transcript in another project "legacy" (older local record not in the export),
        // plus one with an empty model and one using a dated model snapshot alias.
        _ = feedCursorTranscript(into: store, project: "legacy", session: "sess-2", lines: [
            #"{"role":"assistant","timestamp":"2026-11-18T09:00:00Z","message":{"id":"old1","model":"gpt-5.2","usage":{"input_tokens":50,"output_tokens":500}}}"#,
            #"{"role":"assistant","timestamp":"2026-11-18T10:05:00Z","message":{"id":"nomodel","usage":{"input_tokens":40,"output_tokens":60}}}"#,
            #"{"role":"assistant","timestamp":"2026-11-18T10:08:00Z","message":{"id":"alias","model":"claude-sonnet-4-5-20250929","usage":{"input_tokens":75,"output_tokens":25}}}"#,
            #"{"type":"turn_ended","status":"success"}"#
        ], now: now)
        let localOnlySnapshot = store.snapshot(plans: [:], providers: [.cursor], now: now, calendar: calendar,
                                               cursorProjectsFound: true,
                                               cursorActivity: [store.transcriptActivity(for: localState)],
                                               cursorLastActivity: localState.cursorLastActivity)
        let localSavedBefore = store.saved
        let localLegacyCost = store.records.first { $0.session == "sess-2" && $0.tokens.output == 500 }?.cost ?? 0
        suite.expect(store.records.count == 4 && localSavedBefore.records.count == 4 && localLegacyCost > 0
                     && store.live.count == 1 && store.live.first?.project == "myapp",
                     "local Cursor transcripts keep records, live turns, project attribution and archive entries")

        // Account export contains:
        // 1. Overlapping response for r1 (15s later, no reasoning field, reported cost $0.25)
        // 2. Identical second request at the same time (must NOT be dropped; 1:1 matching keeps it)
        // 3. Separate request with same tokens 10 minutes later (outside 120s window; must NOT merge)
        // 4. Overlapping response for nomodel (supplies model "gpt-5.2" and reported cost $0.03)
        // 5. Overlapping response for alias ("claude-sonnet-4-5" matches "claude-sonnet-4-5-20250929", reported cost $0.04)
        // 6. Account-only response from another machine (reported cost $0.10)
        let overlapR1 = AgentUsageRecord(provider: .cursor, date: base.addingTimeInterval(15), model: "gpt-5.2",
                                         project: "", session: "",
                                         tokens: AgentTokens(input: 100, cacheWrite: 50, cacheRead: 200, output: 1000),
                                         cost: 0.25, savings: 0, reportedCost: true)
        let duplicateR1 = overlapR1
        let laterSameTokens = AgentUsageRecord(provider: .cursor, date: base.addingTimeInterval(600), model: "gpt-5.2",
                                               project: "", session: "",
                                               tokens: AgentTokens(input: 100, cacheWrite: 50, cacheRead: 200, output: 1000),
                                               cost: 0.25, savings: 0, reportedCost: true)
        let overlapNoModel = AgentUsageRecord(provider: .cursor, date: AgentTimestamp.parse("2026-11-18T10:05:05Z")!,
                                              model: "gpt-5.2", project: "", session: "",
                                              tokens: AgentTokens(input: 40, output: 60),
                                              cost: 0.03, savings: 0, reportedCost: true)
        let overlapAlias = AgentUsageRecord(provider: .cursor, date: AgentTimestamp.parse("2026-11-18T10:08:03Z")!,
                                            model: "claude-sonnet-4-5", project: "", session: "",
                                            tokens: AgentTokens(input: 75, output: 25),
                                            cost: 0.04, savings: 0, reportedCost: true)
        let remoteOnly = AgentUsageRecord(provider: .cursor, date: AgentTimestamp.parse("2026-11-18T10:15:00Z")!,
                                          model: "claude-opus-4-6", project: "", session: "",
                                          tokens: AgentTokens(input: 300, output: 150),
                                          cost: 0.10, savings: 0, reportedCost: true)
        store.replaceCursorAccountUsage([overlapR1, duplicateR1, laterSameTokens, overlapNoModel, overlapAlias, remoteOnly])

        let reconciled = store.effectiveRecords
        // 4 local records (3 matched + 1 local-only legacy) + 3 unmatched account rows (duplicateR1, laterSameTokens, remoteOnly) = 7
        suite.expect(reconciled.count == 7, "overlapping responses reconcile 1:1 without dropping distinct requests or local-only history")
        let mergedR1 = reconciled.first { $0.session == "sess-1" }
        suite.expect(mergedR1?.project == "myapp" && mergedR1?.cost == 0.25 && mergedR1?.reportedCost == true
                     && mergedR1?.tokens.reasoning == 200 && (mergedR1?.savings ?? 0) > 0,
                     "an overlapping response adopts reported API value while preserving local project, reasoning tokens and cache savings")
        let mergedNoModel = reconciled.first { $0.session == "sess-2" && $0.tokens.input == 40 }
        suite.expect(mergedNoModel?.project == "legacy" && mergedNoModel?.model == "gpt-5.2" && mergedNoModel?.cost == 0.03,
                     "a local response missing a model adopts the account export's model and reported cost while keeping project attribution")
        let mergedAlias = reconciled.first { $0.session == "sess-2" && $0.tokens.input == 75 }
        suite.expect(mergedAlias?.project == "legacy" && mergedAlias?.cost == 0.04 && mergedAlias?.reportedCost == true,
                     "a dated model snapshot in a local transcript reconciles with the account export's canonical model name")

        let mergedSnapshot = store.snapshot(plans: [:], providers: [.cursor], now: now, calendar: calendar,
                                            cursorProjectsFound: true,
                                            cursorActivity: [store.transcriptActivity(for: localState)],
                                            cursorLastActivity: localState.cursorLastActivity)
        let today = mergedSnapshot.usage(.today)
        let expectedTokens = (100 + 50 + 200 + 1000) * 3 + (50 + 500) + (40 + 60) + (75 + 25) + (300 + 150)
        let expectedCost = 0.25 * 3 + localLegacyCost + 0.03 + 0.04 + 0.10
        suite.expect(today.byProvider[.cursor]?.requests == 7
                     && today.byProvider[.cursor]?.tokens.total == expectedTokens,
                     "reconciled snapshot totals count overlapping responses once without double-counting tokens")
        suite.expectClose(today.byProvider[.cursor]?.cost ?? -1, expectedCost,
                          "reconciled snapshot cost charges each overlapping response once at its reported API value", tol: 0.000001)
        suite.expect(today.projects.first { $0.id == "myapp" }?.totals.tokens.total == 1350
                     && today.projects.first { $0.id == "myapp" }?.totals.hasPartialCost == true
                     && today.projects.first { $0.id == "legacy" }?.totals.requests == 3,
                     "refreshing the account export preserves local project attribution and unmetered local activity")
        suite.expect(mergedSnapshot.live.count == 1 && mergedSnapshot.live.first?.project == "myapp"
                     && mergedSnapshot.lastActivity[.cursor] == localState.cursorLastActivity,
                     "refreshing the account export preserves local Cursor live turns and last activity")
        suite.expect(store.saved == localSavedBefore,
                     "archived records remain strictly local Cursor transcripts and never include account export rows")

        // Clearing the account export (sign-out or turning off opt-in) restores exact local-only totals.
        store.replaceCursorAccountUsage([])
        let afterSignOut = store.snapshot(plans: [:], providers: [.cursor], now: now, calendar: calendar,
                                          cursorProjectsFound: true,
                                          cursorActivity: [store.transcriptActivity(for: localState)],
                                          cursorLastActivity: localState.cursorLastActivity)
        suite.expect(afterSignOut == localOnlySnapshot && store.saved == localSavedBefore,
                     "clearing the account export restores local Cursor totals, project attribution, activity and archive state intact")
        let restored = AgentUsageStore(saved: store.saved)
        suite.expect(restored.records.count == 4 && restored.records.allSatisfy { $0.provider == .cursor && !$0.reportedCost },
                     "restoring from the archive preserves local Cursor transcript records without account export rows")
    }

    static func run(_ suite: TestSuite) {
        store(suite)
        reconciliation(suite)
        let now = AgentTimestamp.parse("2026-11-18T10:10:00Z")!
        let localDate = AgentTimestamp.parse("2026-11-18T10:00:32Z")!
        let overlappingRecord = AgentUsageRecord(provider: .cursor, date: localDate.addingTimeInterval(5), model: "gpt-5.2",
                                                 project: "", session: "",
                                                 tokens: AgentTokens(input: 100, output: 1000),
                                                 cost: 0.30, savings: 0, reportedCost: true)
        let accountOnlyRecord = AgentUsageRecord(provider: .cursor, date: now.addingTimeInterval(-60), model: "gpt-5.2",
                                                 project: "", session: "",
                                                 tokens: AgentTokens(input: 20, output: 80),
                                                 cost: 0.05, savings: 0, reportedCost: true)
        let window = AgentLimitWindow(id: "cursor.plan", kind: .other, minutes: 43200, scope: nil,
                                      usedPercent: 25, resetsAt: now.addingTimeInterval(86400))
        let limits = AgentLimits(provider: .cursor, windows: [window], observedAt: now, source: .account)
        func reading(_ account: String, records: [AgentUsageRecord]? = [overlappingRecord, accountOnlyRecord]) -> AgentCursorAccount.Reading {
            AgentCursorAccount.Reading(account: account,
                summary: AgentCursorUsage.Summary(limits: limits, plan: AgentPlan(name: "Pro", monthlyPrice: nil)), records: records)
        }
        let host = Host()
        defer { host.cancelCursorUsage(); NSRunningApplication.open = true }

        // Seed a local Cursor transcript record and active turn to ensure every service transition keeps them intact.
        let localState = feedCursorTranscript(into: host.store, project: "workspace", session: "local-sess", lines: [
            #"{"role":"user","message":{"content":[{"type":"text","text":"<timestamp>2026-11-18T10:00:00Z</timestamp>\n<user_query>hi</user_query>"}]}}"#,
            #"{"role":"assistant","timestamp":"2026-11-18T10:00:32Z","message":{"id":"m1","model":"gpt-5.2","usage":{"input_tokens":100,"output_tokens":1000}}}"#,
            #"{"role":"assistant","timestamp":"2026-11-18T10:01:00Z","message":{"id":"m2","model":"gpt-5.2"}}"#
        ], now: now)
        let localArchive = host.store.saved

        // 1. Default / upgrade opt-in behavior: Cursor local tracking enabled, account opt-in OFF.
        let before = AgentCursorAccount.calls
        NSRunningApplication.open = true
        host.providers = [.cursor]
        host.cursorAccountEnabled = false
        host.refreshCursorUsage(now: now)
        suite.expect(AgentCursorAccount.calls == before && !host.cursorChecking && host.cursorFailure == nil
                     && host.store.records.count == 1 && host.store.live.count == 1,
                     "default local Cursor tracking starts no SQLite token read or cursor.com request while keeping local transcripts")

        // Opt-in ON: closed app still avoids credential reads and network checks.
        host.cursorAccountEnabled = true
        NSRunningApplication.open = false
        host.refreshCursorUsage(now: now)
        suite.expect(host.cursorFailure == .closed && !host.cursorChecking && AgentCursorAccount.calls == before,
                     "a closed desktop app starts no credential read or network check")
        NSRunningApplication.open = true
        host.paused = true
        host.refreshCursorUsage(now: now)
        host.paused = false
        host.providers = []
        host.refreshCursorUsage(now: now)
        suite.expect(AgentCursorAccount.calls == before, "paused or disabled tracking starts no Cursor work")

        // 2. Opt-in ON + completed fetch with overlapping response + account-only response.
        host.providers = [.cursor]
        AgentCursorAccount.configure(.success(reading("one")))
        host.refreshCursorUsage(now: now)
        suite.expect(wait { !host.cursorChecking && host.store.cursorAccountUsage.count == 2 },
                     "a completed check reaches the production store")
        suite.expect(host.cursorAccount == "one" && host.cursorPlan?.name == "Pro" && host.store.limits[.cursor] == limits
                     && host.store.effectiveRecords.count == 2
                     && host.store.effectiveRecords.first { $0.session == "local-sess" }?.project == "workspace"
                     && host.store.effectiveRecords.first { $0.session == "local-sess" }?.cost == 0.30
                     && host.store.live.count == 1 && host.store.saved == localArchive,
                     "account refresh reconciles overlapping responses without double-charging and preserves local turns, project attribution and archive")
        host.refreshCursorUsage(now: now.addingTimeInterval(10))
        suite.expect(AgentCursorAccount.calls == before + 1, "opening the widget cannot bypass the refresh cadence")

        // 3. Incomplete export for same account preserves both previous complete export AND local transcripts/activity.
        AgentCursorAccount.configure(.success(reading("one", records: nil)))
        host.refreshCursorUsage(now: now.addingTimeInterval(301))
        suite.expect(wait { !host.cursorChecking }, "an incomplete history check settles")
        let incompleteSnap = host.store.snapshot(plans: [:], providers: [.cursor], now: now,
                                                 cursorProjectsFound: true,
                                                 cursorActivity: [host.store.transcriptActivity(for: localState)],
                                                 cursorLastActivity: localState.cursorLastActivity)
        suite.expect(host.cursorFailure == .incomplete && host.store.cursorAccountUsage.count == 2
                     && host.store.effectiveRecords.count == 2
                     && incompleteSnap.usage(.today).projects.first?.id == "workspace"
                     && incompleteSnap.usage(.today).projects.first?.totals.hasPartialCost == true
                     && host.store.live.count == 1,
                     "incomplete same-account history preserves the last complete export alongside local Cursor records, project attribution and activity")

        // Account switch clears old account export/limits/plan while keeping local Cursor transcripts intact.
        AgentCursorAccount.configure(.success(reading("two", records: nil)), blocked: true)
        host.refreshCursorUsage(now: now.addingTimeInterval(602))
        suite.expect(wait { host.cursorAccount == "two" }, "account changes are delivered before a slow export completes")
        suite.expect(host.store.cursorAccountUsage.isEmpty && host.store.limits[.cursor] == nil && host.cursorPlan == nil
                     && host.store.records.count == 1 && host.store.live.count == 1 && host.store.saved == localArchive,
                     "switching accounts clears old account totals, limits and plan while preserving local Cursor transcripts")
        host.cancelCursorUsage()
        host.paused = true
        AgentCursorAccount.configure(.success(reading("two")))
        _ = wait { host.cursorRequest == nil }
        suite.expect(host.store.cursorAccountUsage.isEmpty && !host.cursorChecking,
                     "a cancelled check cannot repopulate paused usage")

        // 4. Sign-out with local transcripts still enabled clears account export & limits, keeping local transcripts intact.
        host.paused = false
        host.cursorAttempted = .distantPast
        host.store.replaceCursorAccountUsage([overlappingRecord, accountOnlyRecord])
        host.store.setLimits(limits)
        host.cursorPlan = AgentPlan(name: "Pro", monthlyPrice: nil)
        AgentCursorAccount.configure(.failure(.needsSignIn))
        host.refreshCursorUsage(now: now)
        suite.expect(wait { !host.cursorChecking && host.store.cursorAccountUsage.isEmpty },
                     "sign-out clears previously displayed account usage")
        let signedOutSnap = host.store.snapshot(plans: [:], providers: [.cursor], now: now,
                                                cursorProjectsFound: true,
                                                cursorActivity: [host.store.transcriptActivity(for: localState)],
                                                cursorLastActivity: localState.cursorLastActivity)
        suite.expect(host.cursorFailure == .needsSignIn && host.store.limits[.cursor] == nil && host.cursorPlan == nil
                     && host.store.records.count == 1 && host.store.effectiveRecords.count == 1
                     && signedOutSnap.usage(.today).projects.first?.id == "workspace"
                     && signedOutSnap.live.count == 1 && signedOutSnap.lastActivity[.cursor] == localState.cursorLastActivity
                     && host.store.saved == localArchive,
                     "sign-out clears account export and limits while preserving local Cursor records, project attribution, activity and archive")

        // 5. Turning the account opt-in OFF cancels an active check and clears account state while preserving local transcripts.
        host.cursorAttempted = .distantPast
        host.store.replaceCursorAccountUsage([overlappingRecord, accountOnlyRecord])
        host.store.setLimits(limits)
        host.cursorPlan = AgentPlan(name: "Pro", monthlyPrice: nil)
        AgentCursorAccount.configure(.success(reading("two")), blocked: true)
        host.refreshCursorUsage(now: now)
        suite.expect(wait { host.cursorAccount == "two" }, "an active check starts before opt-in is turned off")
        host.syncCursorAccount(enabled: false)
        AgentCursorAccount.configure(.success(reading("two")))
        suite.expect(wait { !host.cursorChecking && host.cursorRequest == nil && host.store.cursorAccountUsage.isEmpty },
                     "turning off the Cursor account opt-in cancels in-flight work and clears account export rows")
        suite.expect(!host.cursorAccountEnabled && host.cursorFailure == nil && host.store.limits[.cursor] == nil
                     && host.cursorPlan == nil && host.store.records.count == 1 && host.store.live.count == 1
                     && host.store.saved == localArchive,
                     "turning off the Cursor account opt-in preserves local Cursor transcripts, turns and archive")

        // Closing Cursor while opted in cancels an active check and reports the desktop requirement.
        host.cursorAttempted = .distantPast
        AgentCursorAccount.configure(.success(reading("two")), blocked: true)
        host.syncCursorAccount(enabled: true)
        suite.expect(wait { host.cursorAccount == "two" }, "the next desktop session starts checking")
        NSRunningApplication.open = false
        host.refreshCursorUsage(now: now)
        AgentCursorAccount.configure(.success(reading("two")))
        suite.expect(!host.cursorChecking && host.cursorFailure == .closed && host.cursorRequest == nil,
                     "closing Cursor cancels an active check and exposes the desktop requirement")
    }
}
