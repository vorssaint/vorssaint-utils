// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Progress saved by one launch and picked up by the next must leave the
/// store exactly as reading every log from its start would.
enum AgentUsageArchiveTests {
    private static let build = "1.0-1"

    private static func codex(_ time: String, _ json: String) -> String {
        #"{"timestamp":"\#(time)","type":\#(json)}"#
    }

    private static let firstHalf = [
        codex("2026-09-22T14:44:23.000Z", #""session_meta","payload":{"id":"s9","cwd":"/Users/me/code/web"}"#),
        codex("2026-09-22T14:44:24.000Z", #""turn_context","payload":{"model":"gpt-6-astra","cwd":"/Users/me/code/web","service_tier":"fast"}"#),
        codex("2026-09-22T14:44:25.000Z", #""event_msg","payload":{"type":"task_started"}"#),
        codex("2026-09-22T14:44:53.000Z", #""token_usage_record","payload":{"response_id":"r1","usage":{"input_tokens":300,"cached_input_tokens":200,"output_tokens":15,"reasoning_output_tokens":4}}"#),
        codex("2026-09-22T14:44:54.000Z", #""event_msg","payload":{"type":"token_count","info":null,"rate_limits":{"limit_id":"codex","primary":{"used_percent":12.5,"window_minutes":300,"resets_at":1790100000},"secondary":null,"plan_type":"pro"}}"#)
    ]

    private static let secondHalf = [
        codex("2026-09-22T14:50:00.000Z", #""token_usage_record","payload":{"response_id":"r2","usage":{"input_tokens":400,"cached_input_tokens":300,"output_tokens":20}}"#),
        // A duplicate of an earlier response only raises what it counted.
        codex("2026-09-22T14:50:01.000Z", #""token_usage_record","payload":{"response_id":"r1","usage":{"input_tokens":300,"cached_input_tokens":200,"output_tokens":18,"reasoning_output_tokens":4}}"#),
        codex("2026-09-22T14:52:00.000Z", #""event_msg","payload":{"type":"task_complete","duration_ms":20000}"#)
    ]

    static func run(_ suite: TestSuite) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "vorss-archive-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        catch { suite.expect(false, "the archive fixture creates its folder: \(error)"); return }
        let log = folder.appending(path: "rollout.jsonl")
        let now = AgentTimestamp.parse("2026-09-22T15:00:00.000Z")!

        func read(_ cursor: AgentLogCursor, into store: AgentUsageStore) {
            AgentLogReader.readAppended(cursor) { line in
                let entries = AgentLogParser.parseCodex(line, state: &cursor.state, now: now)
                store.apply(entries, file: cursor.path, provider: .codex, tracksTurns: cursor.tracksTurns,
                            parent: cursor.parent, modified: cursor.modified, now: now)
            }
        }
        func write(_ lines: [String], ending: String = "\n") {
            try? Data((lines.joined(separator: "\n") + ending).utf8).write(to: log)
        }

        // One launch reads the first half, with the next line half written.
        let partial = #"{"timestamp":"2026-09-22T14:49:59.000Z","type":"event_msg","payload":{"type":"task_star"#
        write(firstHalf + [partial], ending: "")
        let first = AgentUsageStore()
        let cursor = AgentLogCursor(path: log.path, provider: .codex)
        read(cursor, into: first)
        suite.expect(!cursor.pending.isEmpty && cursor.saved.offset == cursor.offset - UInt64(cursor.pending.count),
                     "progress is saved at the start of a line still being written")
        let contents = AgentUsageArchive.Contents(providers: [.codex], store: first.saved, cursors: [cursor.saved])
        let data = AgentUsageArchive.encode(contents, build: build)
        let decoded = AgentUsageArchive.decode(data, build: build)
        suite.expect(decoded == contents, "saved progress reads back as it was written")
        var sourced = contents
        sourced.store.limits = [AgentLimits.Source.sessionLog, .claudeApp, .account].map {
            AgentLimits(provider: .codex, windows: [AgentLimitWindow(id: "test", kind: .session, minutes: 300,
                scope: nil, usedPercent: 90, resetsAt: now.addingTimeInterval(18_000),
                estimatedResetsAt: now.addingTimeInterval(9_000))], observedAt: now, source: $0)
        }
        suite.expect(AgentUsageArchive.decode(AgentUsageArchive.encode(sourced, build: build), build: build) == sourced,
                     "limits keep their source and preserve the estimate separately from the expiry deadline")
        suite.expect(!first.saved.records.isEmpty && !first.saved.limits.isEmpty && first.saved.codexPlan != nil
                        && !first.saved.turns.isEmpty && cursor.state.serviceTier == .fast && !cursor.state.model.isEmpty,
                     "the fixture saves records, limits, a plan, an open turn and parser context")

        // The next launch picks up there while the agent keeps writing.
        write(firstHalf + secondHalf)
        let resumed = AgentUsageStore(saved: decoded?.store ?? .init())
        let restored = decoded?.cursors.first.flatMap { AgentLogCursor(saved: $0) }
        var resumedLines = 0
        if let restored {
            AgentLogReader.readAppended(restored) { line in
                resumedLines += 1
                let entries = AgentLogParser.parseCodex(line, state: &restored.state, now: now)
                resumed.apply(entries, file: restored.path, provider: .codex, tracksTurns: restored.tracksTurns,
                              parent: restored.parent, modified: restored.modified, now: now)
            }
        }
        let fresh = AgentUsageStore()
        let freshCursor = AgentLogCursor(path: log.path, provider: .codex)
        read(freshCursor, into: fresh)
        suite.expect(resumedLines == secondHalf.count, "a resumed launch reads only what was written since")
        suite.expect(resumed.saved == fresh.saved && restored?.state == freshCursor.state
                        && restored?.offset == freshCursor.offset,
                     "resuming leaves the same records, limits, turns and context as reading from the start")

        // A log replaced meanwhile is read again whole; nothing counts twice.
        let identity = restored?.identity
        try? Data(((firstHalf + secondHalf).joined(separator: "\n") + "\n").utf8).write(to: log, options: .atomic)
        var replacedLines = 0
        if let restored {
            AgentLogReader.readAppended(restored) { line in
                replacedLines += 1
                let entries = AgentLogParser.parseCodex(line, state: &restored.state, now: now)
                resumed.apply(entries, file: restored.path, provider: .codex, tracksTurns: restored.tracksTurns,
                              parent: restored.parent, modified: restored.modified, now: now)
            }
        }
        suite.expect(restored?.identity != identity && replacedLines == firstHalf.count + secondHalf.count
                        && resumed.saved.records == fresh.saved.records,
                     "a replaced log read again from its start merges into what was already counted")

        suite.expect(AgentUsageArchive.decode(data, build: "1.0-2") == nil,
                     "progress another build saved is not used")
        let damaged = [Data(), data.prefix(4), data.prefix(data.count / 2), data.dropLast(), data + Data([0])]
        suite.expect(damaged.allSatisfy { AgentUsageArchive.decode($0, build: build) == nil },
                     "a short, cut or padded file reads as nothing")
        // One changed bit can turn a count of 1 into -2 and still decode.
        var flipped = data
        var accepted: [Int] = []
        for position in 4..<flipped.count {
            for bit in 0..<8 {
                flipped[position] ^= 1 << bit
                if AgentUsageArchive.decode(flipped, build: build) != nil { accepted.append(position) }
                flipped[position] ^= 1 << bit
            }
        }
        suite.expect(accepted.isEmpty && AgentUsageArchive.decode(flipped, build: build) == contents,
                     "every changed bit is rejected rather than restored as other counts")
        var negative = contents
        if let first = negative.store.records.first {
            var record = first.record
            record.tokens.output = -2
            negative.store.records[0] = .init(key: first.key, record: record, billable: first.billable,
                                            sources: first.sources)
        }
        suite.expect(AgentUsageArchive.decode(AgentUsageArchive.encode(negative, build: build), build: build) == nil,
                     "a negative count is rejected even under a valid checksum, as the parser rejects it")

        // A log cut short and written again in place keeps its inode but
        // not its contents, and here grows past where reading stopped. The
        // next launch counts only what it holds now, as a fresh read would.
        func inode() -> UInt64 {
            var info = stat()
            return stat(log.path, &info) == 0 ? UInt64(info.st_ino) : 0
        }
        func readFresh(_ paths: [URL]) -> (store: AgentUsageStore, cursors: [AgentLogCursor]) {
            let store = AgentUsageStore()
            let cursors = paths.map { AgentLogCursor(path: $0.path, provider: .codex) }
            cursors.forEach { read($0, into: store) }
            return (store, cursors)
        }
        func saving(_ read: (store: AgentUsageStore, cursors: [AgentLogCursor])) -> AgentUsageArchive.Contents {
            AgentUsageArchive.Contents(providers: [.codex], store: read.store.saved, cursors: read.cursors.map(\.saved))
        }
        let beforeCutoff = "2027-03-01T07:59:59Z"
        let afterCutoff = "2027-03-01T08:00:00Z"
        let promotion = [
            codex(beforeCutoff, #""turn_context","payload":{"model":"gpt-6.2-sol","service_tier":"ultrafast"}"#),
            codex(beforeCutoff, #""event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":10000}}}"#),
            codex("invalid", #""token_usage_record","payload":{"response_id":"undated","usage":{"input_tokens":10000}}"#)
        ]
        write(promotion)
        let promotionData = AgentUsageArchive.encode(saving(readFresh([log])), build: build)
        if let saved = AgentUsageArchive.decode(promotionData, build: build) {
            let resumed = AgentUsageArchive.resume(saved, logs: [log.path], since: .distantPast)
            if let cursor = resumed.cursors[log.path] {
                let later = codex(afterCutoff, #""token_usage_record","payload":{"response_id":"later","usage":{"input_tokens":10000}}"#)
                var copyState = AgentLogState(model: "gpt-6.2-sol")
                let copy = AgentLogParser.parseCodex(Data(later.utf8), state: &copyState, now: now)
                resumed.store.apply(copy, file: "copy", provider: .codex, tracksTurns: false, modified: now)
                // A later copy can carry an earlier valid timestamp across the pricing boundary.
                // Replaying files in either order must use the first observed response time.
                let earlierCopy = later.replacingOccurrences(of: afterCutoff, with: beforeCutoff)
                let fullRate = later.replacingOccurrences(of: "\"later\"", with: "\"full-rate\"")
                write(promotion + [later, earlierCopy, fullRate])
                read(cursor, into: resumed.store)
                resumed.store.reprice()
                let records = resumed.store.records
                suite.expect(cursor.state.serviceTier == .ultrafast && records.count == 4,
                             "resuming preserves the thread tier and counts a duplicate response once")
                suite.expect(records.map(\.cost) == [0.06, nil, 0.06, 0.12],
                             "restored 10K Sol requests keep the event-date rate and undated requests stay unpriced")
                let reversedStore = AgentUsageStore()
                for event in [earlierCopy, later] {
                    let parsed = AgentLogParser.parseCodex(Data(event.utf8), state: &copyState, now: now)
                    reversedStore.apply(parsed, file: "copy", provider: .codex, tracksTurns: false, modified: now)
                }
                copyState.serviceTier = .ultrafast
                let explicit = AgentLogParser.parseCodex(Data(later.utf8), state: &copyState, now: now)
                reversedStore.apply(explicit, file: "original", provider: .codex, tracksTurns: false, modified: now)
                suite.expect(reversedStore.records.map(\.cost) == [0.06],
                             "the original and copied response use the same tariff in either file order")
            } else {
                suite.expect(false, "the Ultrafast log resumes from its saved cursor")
            }
        } else {
            suite.expect(false, "the archive preserves Ultrafast responses")
        }
        write(firstHalf + secondHalf)
        let original = saving(readFresh([log]))
        let inodeBefore = inode()
        let unchanged = AgentUsageArchive.resume(original, logs: [log.path], since: .distantPast)
        suite.expect(unchanged.cursors[log.path] != nil && unchanged.unchanged,
                     "an unchanged log resumes, with nothing left to save")
        let rewritten = (firstHalf + secondHalf + secondHalf)
            .map { $0.replacingOccurrences(of: #""response_id":"r"#, with: #""response_id":"x"#) }
        if let handle = try? FileHandle(forWritingTo: log) {
            try? handle.truncate(atOffset: 0)
            try? handle.write(contentsOf: Data((rewritten.joined(separator: "\n") + "\n").utf8))
            try? handle.close()
        }
        let afterRewrite = AgentUsageArchive.resume(original, logs: [log.path], since: .distantPast)
        let again = afterRewrite.cursors[log.path] ?? AgentLogCursor(path: log.path, provider: .codex)
        read(again, into: afterRewrite.store)
        let rewrittenFresh = readFresh([log])
        suite.expect(inode() == inodeBefore && afterRewrite.cursors.isEmpty
                        && afterRewrite.store.saved == rewrittenFresh.store.saved
                        && again.state == rewrittenFresh.cursors.first?.state,
                     "a log rewritten in place on the same inode counts only what it holds now, with fresh context")

        // A session resumed into a new log repeats a response the old one
        // holds, here with a smaller count, as when copied mid-stream. With
        // the old log deleted while the app was closed, what the new one holds
        // stays at its own count and what only the old one gave goes.
        write(firstHalf + secondHalf)
        let other = folder.appending(path: "rollout-resumed.jsonl")
        let copied = secondHalf[0].replacingOccurrences(of: #""output_tokens":20"#, with: #""output_tokens":5"#)
        try? Data(((Array(firstHalf.prefix(3)) + [copied, secondHalf[2]]).joined(separator: "\n") + "\n").utf8)
            .write(to: other)
        let both = saving(readFresh([log, other]))
        try? FileManager.default.removeItem(at: log)
        let afterDelete = AgentUsageArchive.resume(both, logs: [other.path], since: .distantPast)
        let reread = afterDelete.cursors[other.path] ?? AgentLogCursor(path: other.path, provider: .codex)
        read(reread, into: afterDelete.store)
        let onlyOther = readFresh([other])
        let resumedAfterDelete = afterDelete.store.saved
        suite.expect(both.store.records.count == 2 && !afterDelete.unchanged && afterDelete.cursors.isEmpty
                        && resumedAfterDelete.records == onlyOther.store.saved.records
                        && resumedAfterDelete.turns == onlyOther.store.saved.turns
                        && resumedAfterDelete.waiting == onlyOther.store.saved.waiting,
                     "a deleted log takes back what only it held, and a log sharing a response is read again for its own count")
        // Limits and the plan describe the account when they were read, not
        // the log; the latest reading stays rather than an older one.
        suite.expect(resumedAfterDelete.limits == both.store.limits && resumedAfterDelete.codexPlan == both.store.codexPlan
                        && resumedAfterDelete.codexPlan != nil,
                     "the account's latest limits and plan stay when the log they came in is deleted")
        let gone = AgentUsageArchive.resume(contents, logs: [], since: .distantPast)
        suite.expect(!contents.store.turns.isEmpty && !gone.unchanged && gone.store.saved.records.isEmpty
                        && gone.store.saved.turns.isEmpty && gone.store.saved.waiting.isEmpty,
                     "a log gone takes its open turn with it, since nothing polls it any more")

        // Cut short and written again while the app runs, here past where
        // reading stopped: neither its inode nor its size shows it. It is read
        // again from its start at once. What its old contents gave stays
        // counted until the next launch, so its progress is not saved, and
        // that launch counts only what the log holds then.
        write(firstHalf + secondHalf)
        let live = readFresh([log])
        let liveInode = inode()
        if let handle = try? FileHandle(forWritingTo: log) {
            try? handle.truncate(atOffset: 0)
            try? handle.write(contentsOf: Data((rewritten.joined(separator: "\n") + "\n").utf8))
            try? handle.close()
        }
        var liveLines = 0
        if let liveCursor = live.cursors.first {
            AgentLogReader.readAppended(liveCursor) { line in
                liveLines += 1
                let entries = AgentLogParser.parseCodex(line, state: &liveCursor.state, now: now)
                live.store.apply(entries, file: liveCursor.path, provider: .codex, tracksTurns: liveCursor.tracksTurns,
                                 parent: liveCursor.parent, modified: liveCursor.modified, now: now)
            }
        }
        let savedWhileLive = AgentUsageArchive.Contents(providers: [.codex], store: live.store.saved,
                                                        cursors: live.cursors.filter { !$0.restarted }.map(\.saved))
        let relaunch = AgentUsageArchive.resume(savedWhileLive, logs: [log.path], since: .distantPast)
        let relaunchCursor = relaunch.cursors[log.path] ?? AgentLogCursor(path: log.path, provider: .codex)
        read(relaunchCursor, into: relaunch.store)
        let rewrittenNow = readFresh([log])
        suite.expect(inode() == liveInode && live.cursors.first?.restarted == true && liveLines == rewritten.count
                        && relaunch.cursors.isEmpty && relaunch.store.saved == rewrittenNow.store.saved,
                     "a log written again in place while the app runs is read again at once, and the next launch counts only what it holds")

        openCode(suite, now: now)
        currentMainFormat8AndAntigravity(suite, now: now)

        // Developer builds keep the version of their release, and each one
        // may parse differently.
        let release: [String: Any] = ["CFBundleShortVersionString": "3.5", "CFBundleVersion": "120"]
        var developer = release
        developer["VorssaintBuildCommit"] = "abc1234 · 2026-10-01 09:00"
        var rebuilt = release
        rebuilt["VorssaintBuildCommit"] = "abc1234-dirty · 2026-10-01 09:05"
        suite.expect(AgentUsageArchive.build(info: release) == "3.5-120"
                        && AgentUsageArchive.build(info: developer) != AgentUsageArchive.build(info: release)
                        && AgentUsageArchive.build(info: developer) != AgentUsageArchive.build(info: rebuilt),
                     "a developer build keeps its progress apart from its release's and from another developer build's")

        // Opening a FIFO for reading waits for a writer, and a stop waits for
        // the usage queue: a FIFO named like a log must never be opened that way.
        let fifo = folder.appending(path: "pipe.jsonl")
        if mkfifo(fifo.path, 0o600) == 0 {
            let done = DispatchSemaphore(value: 0)
            var fingerprint: UInt64? = 1
            DispatchQueue.global().async {
                fingerprint = AgentLogReader.fingerprint(fifo.path, upTo: 0)
                done.signal()
            }
            let returned = done.wait(timeout: .now() + 2) == .success
            if !returned {
                // Lets a blocked open return so the run can go on.
                let writer = open(fifo.path, O_WRONLY | O_NONBLOCK)
                if writer >= 0 { close(writer) }
                _ = done.wait(timeout: .now() + 2)
            }
            suite.expect(returned && fingerprint == nil, "a fifo named like a log is skipped instead of waited on")
        } else {
            suite.expect(false, "the archive fixture creates a fifo")
        }

        // The layout lists every stored property by hand. One added later
        // must find its place there, or the archive would drop it without a
        // word while the restored cursors skip the lines that set it. A
        // property that is not kept between launches is listed here too, as
        // is everything only OpenCode sets, since nothing of it is saved.
        func labels(_ value: Any) -> [String] { Mirror(reflecting: value).children.compactMap(\.label) }
        let sample = first.saved
        guard let sampleRecord = sample.records.first, let sampleLimits = sample.limits.first,
              let sampleWindow = sampleLimits.windows.first, let sampleTurn = sample.turns.first else {
            suite.expect(false, "the archive fixture holds a record, limits with a window and an open turn")
            return
        }
        let layouts: [(name: String, stored: [String], written: [String])] = [
            ("AgentUsageArchive.Contents", labels(contents), ["providers", "store", "cursors"]),
            ("AgentUsageStore", labels(first),
             ["records", "billables", "sources", "index", "cursorCopies", "cursorUsageRevisions", "cursorUsageGeneration",
              "summary", "limits", "codexPlan", "codexPlanObserved", "turns", "waiting", "registered", "settled", "replies", "reportsTransitions"]),
            ("AgentUsageStore.Saved", labels(sample),
             ["records", "limits", "codexPlan", "codexPlanObserved", "turns", "waiting"]),
            ("AgentUsageStore.Saved.Record", labels(sampleRecord), ["key", "record", "billable", "sources"]),
            ("AgentUsageRecord", labels(sampleRecord.record),
             ["provider", "date", "model", "project", "session", "requests", "tokens", "cost", "savings", "reportedCost"]),
            ("AgentBillable", labels(sampleRecord.billable),
             ["tokens", "isAggregate", "longCacheWrite", "serviceTier", "hasEventTimestamp", "assumesStandardTier", "domestic", "webSearches"]),
            ("AgentTokens", labels(sampleRecord.record.tokens), ["input", "cacheWrite", "cacheRead", "output", "reasoning"]),
            ("AgentLimits", labels(sampleLimits), ["provider", "windows", "observedAt", "source"]),
            ("AgentLimitWindow", labels(sampleWindow), ["id", "kind", "minutes", "scope", "usedPercent", "resetsAt", "estimatedResetsAt"]),
            ("AgentLiveSession", labels(sampleTurn),
             ["id", "provider", "started", "lastActivity", "model", "project", "tokens", "cost"]),
            ("AgentLogCursor", labels(cursor),
             ["path", "provider", "cursorAccess", "claudeParent", "antigravitySession", "openCode", "offset", "identity",
              "pending", "discarding", "state", "cursorPromptFingerprint", "cursorPrefix", "coverageStore",
              "cachedCoverage", "needsUsageReplay", "modified", "restarted", "codexParentLog", "codexParentSearch",
              "fingerprinted"]),
            ("AgentLogCursor.Saved", labels(cursor.saved),
             ["path", "provider", "offset", "identity", "discarding", "modified", "state", "fingerprint", "cursorSample"]),
            ("CursorUnmeteredResponse", labels(CursorUnmeteredResponse()), ["minute", "model", "undatedThrough"]),
            ("AgentLogState", labels(cursor.state),
             ["session", "project", "model", "turnOpen", "sawUsageRecords", "lastTotal", "serviceTier",
              "codexSubagent", "codexHeaderRead", "codexRoot", "codexTotalsSession",
              "copilotTotals", "copilotRequests", "copilotRequestModels", "copilotReportedRequests",
              "copilotTurnID", "copilotFinalResponse", "cursorPromptCount", "cursorPromptTimestamp", "cursorLastActivity",
              "cursorUnmeteredMinutes", "cursorUnmeteredModelMinutes", "cursorUndatedResponseThrough",
              "cursorUnmeteredResponses", "cursorEarliestUnmeteredResponse",
              "parentSession", "openCodeSessions", "runningCommands",
              "antigravityNamedWorkspace", "antigravitySubagent", "antigravityRoot", "antigravityModels"])
        ]
        for layout in layouts {
            suite.expect(layout.stored == layout.written,
                         "every stored property of \(layout.name) has its place in the archive's layout or is listed as not kept")
        }
    }

    /// OpenCode's database is read again at each launch. Nothing from it is
    /// saved, and a launch that resumes the other logs counts it once, as a
    /// fresh read would.
    private static func openCode(_ suite: TestSuite, now: Date) {
        guard let (folder, database) = NotchAgentTests.openCodeDatabase("""
        INSERT INTO session VALUES ('s_k', '/Users/me/code/web', NULL, 1790088000000, 1790088000000);
        INSERT INTO message VALUES ('u1', 's_k', 1790088000000, 1790088000000, '{"role":"user","time":{"created":1790088000000}}');
        INSERT INTO message VALUES ('a1', 's_k', 1790088001000, 1790088009000, '{"role":"assistant","parentID":"u1","modelID":"stealth/ox-alpha","cost":0.004,"tokens":{"input":100,"output":20,"reasoning":5,"cache":{"read":40,"write":10}},"finish":"stop","time":{"created":1790088001000,"completed":1790088009000}}');
        INSERT INTO message VALUES ('u2', 's_k', 1790088100000, 1790088100000, '{"role":"user","time":{"created":1790088100000}}');
        INSERT INTO message VALUES ('a2', 's_k', 1790088101000, 1790088105000, '{"role":"assistant","parentID":"u2","modelID":"stealth/ox-alpha","cost":0.001,"tokens":{"input":50,"output":5},"time":{"created":1790088101000}}');
        """) else {
            suite.expect(false, "the archive's OpenCode database opens")
            return
        }
        defer { try? FileManager.default.removeItem(at: folder) }
        let log = folder.appending(path: "rollout.jsonl")
        try? Data(((firstHalf + secondHalf).joined(separator: "\n") + "\n").utf8).write(to: log)

        // Each launch reads the log and the database as the service does,
        // with OpenCode's turns kept by database and session.
        func launch(_ store: AgentUsageStore, resuming saved: [String: AgentLogCursor] = [:]) -> [AgentLogCursor] {
            [(log.path, AgentProvider.codex), (database, .opencode)].map { path, provider in
                let cursor = saved[path] ?? AgentLogCursor(path: path, provider: provider)
                AgentLogReader.readAppended(cursor) { line in
                    if provider == .opencode {
                        let entries = AgentLogParser.parseOpenCode(line, state: &cursor.state, now: now)
                        store.apply(entries, file: "\(path)#\(cursor.state.session)", provider: provider,
                                    tracksTurns: true, modified: cursor.modified, now: now)
                    } else {
                        let entries = AgentLogParser.parseCodex(line, state: &cursor.state, now: now)
                        store.apply(entries, file: path, provider: provider, tracksTurns: cursor.tracksTurns,
                                    parent: cursor.parent, modified: cursor.modified, now: now)
                    }
                }
                return cursor
            }
        }
        func saving(_ store: AgentUsageStore, _ cursors: [AgentLogCursor]) -> AgentUsageArchive.Contents {
            AgentUsageArchive.Contents(providers: [.codex, .opencode], store: store.saved,
                                       cursors: cursors.filter { $0.provider != .opencode }.map(\.saved))
        }

        let first = AgentUsageStore()
        let contents = saving(first, launch(first))
        suite.expect(first.records.filter { $0.provider == .opencode }.count == 2
                        && first.turns["\(database)#s_k"] != nil
                        && !contents.store.records.contains { $0.record.provider == .opencode }
                        && !(contents.store.turns + contents.store.waiting).contains { $0.provider == .opencode },
                     "nothing OpenCode gave is saved, not even the turn of a reply still being written")

        // The reply completes while the app is closed.
        NotchAgentTests.openCodeExec(database, """
        UPDATE message SET time_updated = 1790088110000, data = '{"role":"assistant","parentID":"u2","modelID":"stealth/ox-alpha","cost":0.003,"tokens":{"input":60,"output":8},"finish":"stop","time":{"created":1790088101000,"completed":1790088110000}}' WHERE id = 'a2';
        """)
        let decoded = AgentUsageArchive.decode(AgentUsageArchive.encode(contents, build: build), build: build)
        let resumed = decoded.map { AgentUsageArchive.resume($0, logs: [log.path, database], since: .distantPast) }
        suite.expect(resumed?.unchanged == true && resumed?.cursors.keys.sorted() == [log.path],
                     "a launch with OpenCode on resumes the other logs and keeps what was saved as it was")
        let store = resumed?.store ?? AgentUsageStore()
        let again = launch(store, resuming: resumed?.cursors ?? [:])
        let fresh = AgentUsageStore()
        _ = launch(fresh)
        let replies = store.records.filter { $0.provider == .opencode }
        suite.expect(store.records == fresh.records && store.turns == fresh.turns && replies.count == 2
                        && abs(replies.compactMap(\.cost).reduce(0, +) - 0.007) < 0.000001
                        && replies.allSatisfy(\.reportedCost),
                     "the database read again counts each reply once, at the cost OpenCode recorded, as a fresh read does")
        suite.expect(saving(store, again) == contents, "with only OpenCode read again, the next save holds what the last one did")
    }

    /// Current main writes format 8 with provider-scoped Cursor state and no
    /// Antigravity bytes in non-Antigravity cursors. Opening such an archive
    /// keeps surviving logs and account limits while cleaning up historical
    /// usage whose source transcripts are no longer present, and format 8 also
    /// preserves Antigravity state for Antigravity cursors.
    private static func currentMainFormat8AndAntigravity(_ suite: TestSuite, now: Date) {
        let folder = AgentLogRoot.canonical(FileManager.default.temporaryDirectory)
            .appending(path: "vorss-archive-f8-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let keptLog = folder.appending(path: "kept-codex.jsonl")
        let missingLog = folder.appending(path: "removed-codex.jsonl")
        let cursorRoot = folder.appending(path: ".cursor/projects", directoryHint: .isDirectory)
        let cursorLog = cursorRoot.appending(path: "Users-me-app/agent-transcripts/c1/c1.jsonl")
        let brain = folder.appending(path: ".gemini/antigravity/brain", directoryHint: .isDirectory)
        let rootID = "11111111-1111-4111-8111-111111111111"
        let childID = "22222222-2222-4222-8222-222222222222"
        let agRoot = brain.appending(path: "\(rootID)/.system_generated/logs/transcript.jsonl")
        let agChild = brain.appending(path: "\(childID)/.system_generated/logs/transcript.jsonl")
        do {
            try FileManager.default.createDirectory(at: cursorLog.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: agRoot.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: agChild.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data((firstHalf.joined(separator: "\n") + "\n").utf8).write(to: keptLog)
            let goneLines = [
                codex("2026-09-22T14:10:00.000Z", #""session_meta","payload":{"id":"s-gone","cwd":"/Users/me/code/old"}"#),
                codex("2026-09-22T14:10:01.000Z", #""turn_context","payload":{"model":"gpt-6-astra","cwd":"/Users/me/code/old"}"#),
                codex("2026-09-22T14:10:05.000Z", #""token_usage_record","payload":{"response_id":"r-gone","usage":{"input_tokens":400,"output_tokens":20}}"#)
            ]
            try Data((goneLines.joined(separator: "\n") + "\n").utf8).write(to: missingLog)
            let cursorLine = #"{"role":"user","message":{"content":[{"type":"text","text":"<timestamp>Wednesday, Nov 18, 2026, 6:00 PM (UTC+0)</timestamp>\n<user_query>hi</user_query>"}]}}"# + "\n"
            try Data(cursorLine.utf8).write(to: cursorLog)
            let agRootLines = [
                #"{"step_index":0,"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE","created_at":"2026-11-10T10:00:00Z","content":"<USER_REQUEST>\nwork\n</USER_REQUEST>\n<ADDITIONAL_METADATA>\nActive Workspaces:\n- /Users/me/app\n</ADDITIONAL_METADATA>\n<USER_SETTINGS_CHANGE>\nThe user changed setting `Model Selection` from None to Gemini 4 Carbon (High). No need to comment.\n</USER_SETTINGS_CHANGE>"}"#,
                #"{"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-11-10T10:00:05Z","input_tokens":500,"output_tokens":100}"#
            ]
            try Data((agRootLines.joined(separator: "\n") + "\n").utf8).write(to: agRoot)
            let agChildLines = [
                #"{"step_index":0,"source":"SYSTEM","type":"SYSTEM_MESSAGE","status":"DONE","created_at":"2026-11-10T10:00:10Z","content":"<SYSTEM_MESSAGE>\n[Message] timestamp=2026-11-10T10:00:10Z sender=\#(rootID) priority=HIGH content=sub"}"#,
                #"{"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-11-10T10:00:15Z","input_tokens":300,"output_tokens":60}"#
            ]
            try Data((agChildLines.joined(separator: "\n") + "\n").utf8).write(to: agChild)
        } catch {
            suite.expect(false, "the format-8 compatibility fixture writes: \(error)")
            return
        }

        // Build an archive with only current-main providers (Codex + Cursor, no Antigravity cursors).
        let store = AgentUsageStore()
        var cursors: [AgentLogCursor] = []
        for url in [keptLog, missingLog] {
            let cursor = AgentLogCursor(path: url.path, provider: .codex)
            AgentLogReader.readAppended(cursor) { line in
                let entries = AgentLogParser.parseCodex(line, state: &cursor.state, now: now)
                store.apply(entries, file: cursor.path, provider: .codex, tracksTurns: cursor.tracksTurns,
                            parent: cursor.parent, modified: cursor.modified, now: now)
            }
            cursors.append(cursor)
        }
        let cursorCursor = AgentLogCursor(path: cursorLog.path, provider: .cursor, cursorRoot: cursorRoot)
        _ = AgentLogReader.readCursor(cursorCursor, into: store, now: now, since: .distantPast,
                                      shouldContinue: { true }, report: { _ in })
        cursors.append(cursorCursor)
        let mainArchiveContents = AgentUsageArchive.Contents(
            providers: [.codex, .cursor], store: store.saved, cursors: cursors.map(\.saved))
        let mainBytes = AgentUsageArchive.encode(mainArchiveContents, build: build)

        // Format header byte sits right after the 4-byte "VAUA" magic (zigzag-encoded 8 -> 16).
        // Recompute the trailing FNV-1a checksum so decode actually exercises the format check.
        suite.expect(mainBytes.count > 13 && mainBytes[4] == 16,
                     "the archive stays on current main's format 8")
        for wrongFormat: UInt8 in [12, 14, 18] { // zigzag(6), zigzag(7), zigzag(9)
            var mutated = mainBytes
            mutated[4] = wrongFormat
            let payload = mutated.dropFirst(4).dropLast(8)
            var hash: UInt64 = 0xCBF2_9CE4_8422_2325
            for byte in payload { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01B3 }
            var sumBytes = Data()
            withUnsafeBytes(of: hash.littleEndian) { sumBytes.append(contentsOf: $0) }
            mutated.replaceSubrange((mutated.count - 8)..<mutated.count, with: sumBytes)
            suite.expect(AgentUsageArchive.decode(mutated, build: build) == nil,
                         "mismatched archive formats with valid checksums are rejected")
        }

        // Remove the historical source transcript before opening the current-main archive.
        try? FileManager.default.removeItem(at: missingLog)
        let decodedMain = AgentUsageArchive.decode(mainBytes, build: build)
        suite.expect(decodedMain == mainArchiveContents,
                     "a current-main format-8 archive with Codex and Cursor decodes intact")
        if let decodedMain {
            let resumed = AgentUsageArchive.resume(decodedMain, logs: [keptLog.path, cursorLog.path],
                                                   since: .distantPast, cursorRoot: cursorRoot)
            suite.expect(!resumed.unchanged
                            && resumed.cursors.keys.sorted() == [cursorLog.path, keptLog.path].sorted()
                            && resumed.cursors[cursorLog.path]?.state.cursorPromptCount == 1
                            && resumed.store.records.count == 1
                            && resumed.store.records.first?.session == "s9"
                            && resumed.store.limits == store.limits
                            && resumed.store.codexPlan == store.codexPlan,
                         "resuming a current-main archive keeps surviving Codex/Cursor state and account limits when a historical transcript is gone")

            // Add Antigravity root and subagent cursors into the same format-8 archive.
            let rootCursor = AgentLogCursor(path: agRoot.path, provider: .antigravity)
            let childCursor = AgentLogCursor(path: agChild.path, provider: .antigravity)
            for cursor in [rootCursor, childCursor] {
                AgentLogReader.readAppended(cursor) { line in
                    let entries = AgentLogParser.parseAntigravity(line, state: &cursor.state, now: now)
                    resumed.store.apply(entries, file: cursor.path, provider: .antigravity,
                                        tracksTurns: cursor.tracksTurns, parent: cursor.parent,
                                        modified: cursor.modified, now: now)
                }
            }
            let combined = AgentUsageArchive.Contents(
                providers: [.codex, .cursor, .antigravity],
                store: resumed.store.saved,
                cursors: (Array(resumed.cursors.values) + [rootCursor, childCursor]).map(\.saved))
            let combinedDecoded = AgentUsageArchive.decode(AgentUsageArchive.encode(combined, build: build), build: build)
            let savedRoot = combinedDecoded?.cursors.first { $0.path == agRoot.path }?.state
            let savedChild = combinedDecoded?.cursors.first { $0.path == agChild.path }?.state
            suite.expect(combinedDecoded == combined
                            && savedRoot?.antigravityNamedWorkspace == "app"
                            && savedRoot?.antigravityModels.count == 1
                            && savedChild?.antigravitySubagent == true
                            && savedChild?.antigravityRoot == rootID,
                         "format 8 round-trips Antigravity workspace, model history and subagent state beside Cursor and Codex")
            if let combinedDecoded {
                try? FileManager.default.removeItem(at: agChild)
                let afterChildGone = AgentUsageArchive.resume(combinedDecoded,
                                                              logs: [keptLog.path, cursorLog.path, agRoot.path],
                                                              since: .distantPast, cursorRoot: cursorRoot)
                suite.expect(!afterChildGone.unchanged
                                && afterChildGone.cursors.keys.sorted() == [agRoot.path, cursorLog.path, keptLog.path].sorted()
                                && afterChildGone.store.records.count == 2,
                             "an Antigravity transcript removed on disk is dropped on resume without disturbing surviving Cursor/Codex logs")
            }
        }
    }
}

/// The production settle method against a recording archive: turning the
/// section off and quitting at once must still remove saved progress.
enum AgentUsageArchiveSettleTests {
    enum AgentUsageArchive {
        static var removed = 0
        static func remove() { removed += 1 }
    }

    class Fixture {
        let queue = DispatchQueue(label: "com.vorssaint.agent-usage.settle-test")
        var saved = 0
        func saveProgress() { saved += 1 }
    }

    static func run(_ suite: TestSuite) {
        defer { AgentUsageArchive.removed = 0 }
        let host = Host()
        // A first read still going when the section is turned off.
        let reading = DispatchSemaphore(value: 0)
        host.queue.async {
            reading.signal()
            Thread.sleep(forTimeInterval: 0.2)
        }
        reading.wait()
        host.settleArchive(keeping: false)
        suite.expect(AgentUsageArchive.removed == 1 && host.saved == 0,
                     "turning the section off removes saved progress before stopping returns, behind a read in progress")
        host.settleArchive(keeping: true)
        suite.expect(AgentUsageArchive.removed == 1 && host.saved == 1,
                     "quitting with the section on saves progress before stopping returns")
    }
}

typealias AgentUsageProductionArchive = AgentUsageArchive

/// The production save method against a recording archive.
enum AgentUsageArchiveSaveTests {
    enum AgentUsageArchive {
        typealias Contents = AgentUsageProductionArchive.Contents
        static var saved: [Contents] = []
        static func save(_ contents: Contents) -> Bool {
            saved.append(contents)
            return true
        }
    }

    class Fixture {
        var readerSession = 1
        var lastSave = Date.distantPast
        var savedMark: Int?
        var enabled: Set<AgentProvider> = [.claude]
        var store = AgentUsageStore()
        var cursors: [String: AgentLogCursor] = [:]
    }

    static func run(_ suite: TestSuite) {
        defer { AgentUsageArchive.saved = [] }
        // A provider turned off with the section still on: the reading that
        // follows has nothing yet, and still replaces the old file.
        let host = Host()
        host.saveProgress()
        suite.expect(AgentUsageArchive.saved.count == 1 && AgentUsageArchive.saved.first?.providers == [.claude]
                        && AgentUsageArchive.saved.first?.store.records.isEmpty == true,
                     "the first save of a reading replaces the file even with nothing read, dropping agents now off")
        host.saveProgress()
        suite.expect(AgentUsageArchive.saved.count == 1, "a save with nothing new since writes nothing")

        // A log replaced while the app ran still counts what its old contents
        // gave, so it is left out and the next launch reads it as rewritten.
        let folder = FileManager.default.temporaryDirectory.appending(path: "vorss-archive-save-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let keptLog = folder.appending(path: "kept.jsonl")
        let replacedLog = folder.appending(path: "replaced.jsonl")
        try? Data("{}\n".utf8).write(to: keptLog)
        try? Data("{}\n".utf8).write(to: replacedLog)
        let kept = AgentLogCursor(path: keptLog.path, provider: .codex)
        let replaced = AgentLogCursor(path: replacedLog.path, provider: .codex)
        AgentLogReader.readAppended(kept) { _ in }
        host.cursors[kept.path] = kept
        host.saveProgress()
        suite.expect(AgentUsageArchive.saved.count == 2, "a save after reading moved on writes again")
        AgentLogReader.readAppended(replaced) { _ in }
        try? Data("{}\n{}\n".utf8).write(to: replacedLog, options: .atomic)
        AgentLogReader.readAppended(replaced) { _ in }
        // OpenCode's database is read again at each launch, so neither where
        // its reading stopped nor what it gave is saved.
        let database = AgentLogCursor(path: folder.appending(path: "opencode.db").path, provider: .opencode)
        database.offset = 9
        let reply = AgentUsageRecord(provider: .opencode, date: Date(), model: "stealth/ox-alpha", project: "web",
                                     session: "s", tokens: AgentTokens(input: 10), cost: 0.01, savings: 0,
                                     reportedCost: true)
        host.store.apply([.usage(key: "opencode:s:a", record: reply, billable: AgentBillable(tokens: reply.tokens))],
                         file: "\(database.path)#s", provider: .opencode, tracksTurns: true, modified: Date())
        host.cursors = [keptLog.path: kept, replacedLog.path: replaced, database.path: database]
        host.saveProgress()
        suite.expect(replaced.restarted && !kept.restarted
                        && AgentUsageArchive.saved.last?.cursors.map(\.path) == [keptLog.path],
                     "a log replaced or written again while the app ran is left out of saved progress, as is OpenCode's database")
        suite.expect(host.store.records.count == 1 && AgentUsageArchive.saved.last?.store.records.isEmpty == true,
                     "what OpenCode's database gave stays out of saved progress")
    }
}
