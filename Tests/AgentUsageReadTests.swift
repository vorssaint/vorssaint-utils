// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import SQLite3

typealias AgentUsageProductionLogReader = AgentLogReader
typealias AgentUsageReadProductionArchive = AgentUsageArchive

/// Runs the service's production startup/read methods, parser, cursor and store. The
/// reader wrapper only observes when a complete line is handed to the service.
enum AgentUsageReadTests {
    enum AgentLogReader {
        static var beforeLine: (() -> Void)?
        static func isLog(_ path: String) -> Bool { AgentUsageProductionLogReader.isLog(path) }
        static func discover(_ roots: [AgentLogRoot], since horizon: Date) -> [(path: String, provider: AgentProvider)] {
            AgentUsageProductionLogReader.discover(roots, since: horizon)
        }
        static func copilotHistoryLine(_ buffer: Data, range: Range<Int>) -> Bool {
            AgentUsageProductionLogReader.copilotHistoryLine(buffer, range: range)
        }
        static func readCopilotHistory(_ cursor: AgentLogCursor, shouldContinue: () -> Bool,
                                       line: (Data) -> Void) {
            AgentUsageProductionLogReader.readCopilotHistory(cursor, shouldContinue: shouldContinue) {
                beforeLine?()
                line($0)
            }
        }
        static func readCursor(_ cursor: AgentLogCursor, into store: AgentUsageStore, now: Date,
                               since horizon: Date = .distantPast, shouldContinue: () -> Bool, report: (AgentUsageEvent) -> Void) -> Bool {
            AgentUsageProductionLogReader.readCursor(cursor, into: store, now: now, since: horizon,
                                                    shouldContinue: shouldContinue, report: report)
        }
        static func readAppended(_ cursor: AgentLogCursor, since horizon: Date = .distantPast, shouldContinue: () -> Bool,
                                 including: ((Data, Range<Int>) -> Bool)? = nil,
                                 line: (Data) -> Void) {
            AgentUsageProductionLogReader.readAppended(cursor, since: horizon, shouldContinue: shouldContinue,
                                                        including: including) {
                beforeLine?()
                line($0)
            }
        }
    }

    enum AgentUsageArchive {
        static func load() -> AgentUsageReadProductionArchive.Contents? { nil }
        static func resume(_ contents: AgentUsageReadProductionArchive.Contents, logs: Set<String>, since horizon: Date,
                           cursorRoot: URL?, shouldContinue: () -> Bool) -> AgentUsageReadProductionArchive.Resumed? {
            AgentUsageReadProductionArchive.resume(contents, logs: logs, since: horizon, cursorRoot: cursorRoot,
                                                  shouldContinue: shouldContinue)
        }
    }

    final class Cancellation {
        var isCancelled = false
    }

    /// Run startup's serial work inline so every delivered line can inspect
    /// publication state, without timers, file watchers or main-queue races.
    struct Queue {
        func async(execute work: () -> Void) { work() }
    }

    enum NotchAgentSupport {
        static let idleTurn: TimeInterval = 120
        static func dailyBudget() -> Double? { nil }
    }

    class Fixture {
        static let horizon = TimeInterval(AgentUsageSnapshot.dayCount) * 86_400
        let queue = Queue()
        var home = FileManager.default.temporaryDirectory
        var readerSession = 1
        var watchedRoots: [AgentLogRoot] = []
        var readerCancellation: Cancellation? = Cancellation()
        var cursors: [String: AgentLogCursor] = [:]
        var store = AgentUsageStore()
        var enabled: Set<AgentProvider> = []
        var readerClaudeProfile = ClaudeAccountProfile()
        var antigravityIndex = AgentAntigravityIndex()
        var previousLimits: [AgentProvider: AgentLimits] = [:]
        var budgetDay: Date?
        var snapshot = AgentUsageSnapshot()
        var publications: [AgentUsageSnapshot] = []
        var events: [AgentUsageEvent] = []
        var savedMark: Int?
        func saveProgress() {}
        func startTimer() {}
        func loadPrices() {}
        func closeEndedTurns(_ roots: [AgentLogRoot], atLaunch: Bool) {}
        func readClaudePlan() {}
        func readClaudeApp(now: Date) {}
        func refreshStoredAntigravityLimits(now: Date) {}
        func watch(_ roots: [AgentLogRoot]) { watchedRoots = roots }
        func startPolling() {}
        func syncPolling() {}
        func watchNetwork() {}
        func publish() {
            snapshot = store.snapshot(plans: [:], providers: enabled, now: Date())
            publications.append(snapshot)
        }
        func report(_ event: AgentUsageEvent) { events.append(event) }
        func checkLimits() {}
        func schedulePublish() {}
    }

    static func run(_ suite: TestSuite) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "vorss-streaming-\(UUID().uuidString)")
        defer {
            AgentLogReader.beforeLine = nil
            try? FileManager.default.removeItem(at: folder)
        }
        do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        catch { suite.expect(false, "the streaming fixture creates its folder: \(error)"); return }
        let now = Date()
        let timestamp = now.timeIntervalSince1970
        // A Codex conversation resumed after days of silence: its log was last
        // read long ago and Codex keeps it open, so no file event arrives.
        // The sweep's window reaches it; a day-long one never did.
        do {
            let host = Host()
            let resumed = folder.appending(path: "resumed-codex.jsonl")
            let start = [#"{"type":"session_meta","timestamp":"\#(ISO8601DateFormatter().string(from: now))","payload":{"id":"r","cwd":"/tmp/example"}}"#,
                         #"{"type":"event_msg","timestamp":"\#(ISO8601DateFormatter().string(from: now))","payload":{"type":"task_complete","duration_ms":1000}}"#]
            try (start.joined(separator: "\n") + "\n").write(to: resumed, atomically: true, encoding: .utf8)
            host.read(resumed.path, provider: .codex)
            host.cursors[resumed.path]?.modified = now.addingTimeInterval(-6 * 86_400)
            let handle = try FileHandle(forWritingTo: resumed)
            try handle.seekToEnd()
            try handle.write(contentsOf: Data((#"{"type":"event_msg","timestamp":"\#(ISO8601DateFormatter().string(from: now))","payload":{"type":"task_started"}}"# + "\n").utf8))
            try handle.close()
            suite.expect(!host.pollOpenLogs(within: 86_400) && host.store.turns.isEmpty,
                         "a day-long window misses a log quiet for days that grew again")
            suite.expect(host.pollOpenLogs(within: AgentUsageProductionLogReader.sweepWindow)
                            && host.store.turns[resumed.path]?.provider == .codex,
                         "the slow sweep reads a log quiet for days that grew again, and its Codex turn shows")
        } catch {
            suite.expect(false, "the resumed-log fixture writes: \(error)")
        }
        let cases: [(AgentProvider, [String])] = [
            (.claude, [
                #"{"type":"user","timestamp":\#(timestamp),"sessionId":"s","message":{"content":"work"}}"#,
                #"{"type":"assistant","timestamp":\#(timestamp),"sessionId":"s","requestId":"r","message":{"id":"m","model":"claude-opus-5-5","stop_reason":"tool_use","usage":{"input_tokens":10,"output_tokens":2}}}"#,
                #"{"type":"assistant","timestamp":\#(timestamp),"sessionId":"s","requestId":"r","message":{"id":"m","model":"claude-opus-5-5","stop_reason":"tool_use","usage":{"input_tokens":10,"output_tokens":5}}}"#,
                #"{"type":"assistant","timestamp":\#(timestamp),"sessionId":"s","requestId":"r2","message":{"id":"m2","model":"claude-opus-5-5","stop_reason":"end_turn","usage":{"input_tokens":3,"output_tokens":7}}}"#
            ]),
            (.codex, [
                #"{"type":"session_meta","timestamp":\#(timestamp),"payload":{"id":"s","cwd":"/tmp/example"}}"#,
                #"{"type":"turn_context","timestamp":\#(timestamp),"payload":{"model":"gpt-5.2-codex"}}"#,
                #"{"type":"event_msg","timestamp":\#(timestamp),"payload":{"type":"task_started"}}"#,
                #"{"type":"token_usage_record","timestamp":\#(timestamp),"payload":{"response_id":"r","usage":{"input_tokens":10,"output_tokens":2}}}"#,
                #"{"type":"token_usage_record","timestamp":\#(timestamp),"payload":{"response_id":"r","usage":{"input_tokens":10,"output_tokens":5}}}"#,
                #"{"type":"event_msg","timestamp":\#(timestamp),"payload":{"type":"token_count","rate_limits":{"plan_type":"pro","primary":{"used_percent":42,"window_minutes":300}}}}"#,
                #"{"type":"event_msg","timestamp":\#(timestamp),"payload":{"type":"task_complete","duration_ms":20000}}"#
            ]),
            (.copilot, [
                #"{"id":"start","timestamp":\#(timestamp),"type":"session.start","data":{"sessionId":"s","selectedModel":"gpt-6-sol","context":{"cwd":"/tmp/example"}}}"#,
                #"{"id":"turn","timestamp":\#(timestamp),"type":"user.message","data":{"turnId":"0","content":"private"}}"#,
                #"{"id":"message","timestamp":\#(timestamp),"type":"assistant.message","data":{"model":"gpt-6-sol","content":"private"}}"#,
                #"{"id":"checkpoint","timestamp":\#(timestamp),"type":"session.usage_checkpoint","data":{"totalPremiumRequests":1}}"#,
                #"{"id":"end","timestamp":\#(timestamp),"type":"assistant.turn_end","data":{"turnId":"0"}}"#,
                #"{"id":"usage","timestamp":\#(timestamp),"type":"session.shutdown","data":{"modelMetrics":{"gpt-6-sol":{"requests":{"count":1},"tokenDetails":{"input":{"tokenCount":10},"cache_read":{"tokenCount":20},"cache_write":{"tokenCount":0},"output":{"tokenCount":5}},"usage":{"reasoningTokens":2}}}}}"#,
                #"{"id":"final-checkpoint","timestamp":\#(timestamp),"type":"session.usage_checkpoint","data":{}}"#
            ]),
            (.antigravity, [
                #"{"step_index":0,"type":"USER_INPUT","status":"DONE","created_at":"\#(ISO8601DateFormatter().string(from: now))","content":"<USER_REQUEST>work</USER_REQUEST>"}"#,
                #"{"step_index":1,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"\#(ISO8601DateFormatter().string(from: now))","model":"gemini-4-neon-high","input_tokens":100,"cache_read_tokens":50,"output_tokens":20,"tool_calls":[{"id":"c1","name":"run_command"}]}"#,
                #"{"step_index":2,"type":"CHECKPOINT","status":"DONE","created_at":"\#(ISO8601DateFormatter().string(from: now))","input_tokens":80,"cache_read_tokens":40,"output_tokens":10}"#,
                #"{"step_index":3,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"\#(ISO8601DateFormatter().string(from: now))","model":"gemini-4-neon-high","input_tokens":120,"cache_read_tokens":60,"output_tokens":30}"#
            ])
        ]
        for (provider, lines) in cases {
            // A canonical filename, not a Codex side-thread filename.
            let file = folder.appending(path: "\(provider.rawValue).jsonl")
            do { try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: file) }
            catch { suite.expect(false, "the streaming fixture writes its log: \(error)"); continue }

            let cursor = AgentLogCursor(path: file.path, provider: provider)
            var entries: [AgentLogEntry] = []
            let consume: (Data) -> Void = { line in
                switch provider {
                case .claude: entries += AgentLogParser.parseClaude(line, state: &cursor.state, now: now)
                case .codex: entries += AgentLogParser.parseCodex(line, state: &cursor.state, now: now)
                case .opencode: entries += AgentLogParser.parseOpenCode(line, state: &cursor.state, now: now)
                case .copilot: entries += AgentLogParser.parseCopilot(line, state: &cursor.state, now: now)
                case .cursor: entries += AgentLogParser.parseCursor(line, state: &cursor.state, now: now)
                case .antigravity: entries += AgentLogParser.parseAntigravity(line, state: &cursor.state, now: now)
                }
            }
            if provider == .copilot {
                AgentUsageProductionLogReader.readCopilotHistory(cursor, line: consume)
            } else {
                AgentUsageProductionLogReader.readAppended(cursor, line: consume)
            }
            let reference = AgentUsageStore()
            reference.reportsTransitions = true
            let expectedEvents = reference.apply(entries, file: file.path, provider: provider,
                                                 tracksTurns: cursor.tracksTurns, parent: cursor.parent,
                                                 modified: cursor.modified, now: now)
            let host = Host()
            host.store.reportsTransitions = true
            var counts: [Int] = []
            AgentLogReader.beforeLine = { counts.append(host.store.records.count) }
            suite.expect(host.read(file.path, provider: provider), "a \(provider.rawValue) log reports parsed entries")
            AgentLogReader.beforeLine = nil
            suite.expect(counts.contains(where: { $0 > 0 }),
                         "\(provider.rawValue) records are applied before the rest of the log is read")
            suite.expect(host.store.records == reference.records && host.store.turns == reference.turns
                            && host.store.waiting == reference.waiting && host.store.limits == reference.limits
                            && host.store.codexPlan == reference.codexPlan && host.events == expectedEvents,
                         "streaming \(provider.rawValue) preserves duplicate merging, usage, turns, limits, plans and event order")
            suite.expect((provider == .copilot || !expectedEvents.isEmpty)
                            && host.cursors[file.path]?.state == cursor.state,
                         "\(provider.rawValue) retains the same parser context without replaying historical finishes")
            suite.expect(!host.read(file.path, provider: provider) && host.events == expectedEvents,
                         "an unchanged \(provider.rawValue) file neither changes the store nor replays events")
            host.readerCancellation?.isCancelled = true
            suite.expect(!host.read(file.path, provider: provider), "a cancelled reading consumes no more entries")
        }
        startup(suite, folder: folder.appending(path: "home"), cases: cases)
        codexThreads(suite, folder: folder)
        cursorPolling(suite, folder: folder, now: now)
        antigravityIndexOnFirstRead(suite, folder: folder, now: now)

        let openFile = folder.appending(path: "copilot-open.jsonl")
        let openLines = [
            #"{"id":"start","timestamp":"2026-09-27T15:00:00.000Z","type":"session.start","data":{"sessionId":"open","selectedModel":"gpt-6-sol","context":{"cwd":"/tmp/open-project"}}}"#,
            #"{"id":"turn","timestamp":"2026-09-27T15:01:00.000Z","type":"user.message","data":{"content":"still working"}}"#,
            #"{"id":"iteration","timestamp":"2026-09-27T15:01:01.000Z","type":"assistant.turn_start","data":{"turnId":"0"}}"#,
            #"{"id":"reply","timestamp":"2026-09-27T15:01:30.000Z","type":"assistant.message","data":{"model":"gpt-6-sol","content":"in progress","toolRequests":[{"name":"read_file","toolCallId":"tool"}]}}"#,
            #"{"id":"checkpoint","timestamp":"2026-09-27T15:01:45.000Z","type":"session.usage_checkpoint","data":{"totalPremiumRequests":0}}"#,
            #"{"id":"intermediate-end","timestamp":"2026-09-27T15:01:46.000Z","type":"assistant.turn_end","data":{"turnId":"0"}}"#,
            #"{"id":"next-iteration","timestamp":"2026-09-27T15:01:47.000Z","type":"assistant.turn_start","data":{"turnId":"1"}}"#
        ]
        try? Data((openLines.joined(separator: "\n") + "\n").utf8).write(to: openFile)
        let openHost = Host()
        suite.expect(openHost.read(openFile.path, provider: .copilot)
                        && openHost.store.turns[openFile.path]?.project == "open-project"
                        && openHost.store.turns[openFile.path]?.model == "gpt-6-sol"
                        && openHost.cursors[openFile.path]?.state.turnOpen == true
                        && openHost.store.records.count == 1,
                     "startup restores ongoing Copilot work after a checkpoint and an intermediate tool turn-end")
        if let handle = try? FileHandle(forWritingTo: openFile) {
            _ = try? handle.seekToEnd()
            let end = [
                #"{"id":"final","timestamp":"2026-09-27T15:01:59.000Z","type":"assistant.message","data":{"content":"done"}}"#,
                #"{"id":"end","timestamp":"2026-09-27T15:02:00.000Z","type":"assistant.turn_end","data":{"turnId":"1"}}"#
            ]
            try? handle.write(contentsOf: Data((end.joined(separator: "\n") + "\n").utf8))
            try? handle.close()
        }
        openHost.store.reportsTransitions = true
        suite.expect(openHost.read(openFile.path, provider: .copilot)
                        && openHost.cursors[openFile.path]?.state.turnOpen == false
                        && openHost.store.turns[openFile.path] == nil,
                     "the restored Copilot turn finishes when its root assistant turn-end arrives")

        // Exercise the production watcher callback, not only discovery.
        let root = folder.appending(path: "session-state")
        let session = root.appending(path: "demo")
        let workspace = session.appending(path: "workspace/nested")
        try? FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        let real = session.appending(path: "events.jsonl")
        let nested = workspace.appending(path: "events.jsonl")
        let arbitrary = session.appending(path: "data.jsonl")
        let bytes = Data((openLines.joined(separator: "\n") + "\n").utf8)
        for file in [real, nested, arbitrary] { try? bytes.write(to: file) }
        let watcher = Host()
        watcher.watchedRoots = [AgentLogRoot(provider: .copilot, url: root)]
        watcher.filesChanged([nested.path, arbitrary.path, real.path], rescan: false)
        suite.expect(Set(watcher.cursors.keys) == [real.path] && watcher.store.records.count == 1,
                     "Copilot file watching admits only each session's event log and never its workspace JSONL")
        watcher.filesChanged([], rescan: true)
        suite.expect(Set(watcher.cursors.keys) == [real.path] && watcher.store.records.count == 1,
                     "Copilot rescans use the same path boundary and do not duplicate live activity")
    }

    private static func cursorPolling(_ suite: TestSuite, folder: URL, now: Date) {
        let host = Host()
        let providers: Set<AgentProvider> = [.claude, .cursor]
        let claude = folder.appending(path: "claude.jsonl")
        _ = host.read(claude.path, provider: .claude)
        let before = host.store.snapshot(plans: [:], providers: providers, now: now)
        let projects = AgentLogRoot.canonical(folder).appending(path: ".cursor/projects", directoryHint: .isDirectory)
        let directory = projects.appending(path: "demo/agent-transcripts")
        let file = directory.appending(path: "session.jsonl")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let root = AgentLogRoot(provider: .cursor, url: AgentLogRoot.canonical(projects))
            let prompt = Data((#"{"role":"user","message":{"content":[]}}"# + "\n").utf8)
            try prompt.write(to: file)
            try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-10)], ofItemAtPath: file.path)
            host.enabled = providers
            suite.expect(host.read(file.path, provider: .cursor, cursorRoot: root.url)
                            && host.store.live.contains { $0.provider == .cursor },
                         "startup can read a Cursor prompt under its explicit root before the watcher starts")
            host.watch([root])
            // Replace the row in place, preserving its byte length and inode.
            let bytes = Data((#"{"type":"turn_ended","status":"success"}"# + "\n").utf8)
            suite.expect(bytes.count == prompt.count, "the polling fixture preserves the transcript size")
            let handle = try FileHandle(forWritingTo: file)
            defer { try? handle.close() }
            try handle.write(contentsOf: bytes)
            try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: file.path)
            suite.expect(host.pollOpenLogs(within: 60) && !host.store.live.contains { $0.provider == .cursor },
                         "polling sees a same-size Cursor rewrite without a file event")
            let after = host.store.snapshot(plans: [:], providers: providers, now: now, cursorProjectsFound: true)
            suite.expect(before.usage(.today).total.tokens.total > 0 && before.periods == after.periods
                            && before.days == after.days && before.hours == after.hours,
                         "Cursor activity leaves the other agents' totals, chart units and rankings unchanged")
            let outside = folder.appending(path: "empty-fixture.jsonl")
            try Data().write(to: outside)
            let linked = directory.appending(path: "linked.jsonl")
            try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: outside)
            host.filesChanged([linked.path], rescan: false)
            suite.expect(host.cursors[linked.path] == nil && host.store.live.isEmpty,
                         "a file event for a linked transcript leaves no session or cursor")
            try handle.seekToEnd()
            try handle.write(contentsOf: prompt)
            host.filesChanged([file.path], rescan: false)
            suite.expect(host.store.live.contains { $0.provider == .cursor },
                         "the same watcher continues to admit regular Cursor transcripts")
            host.watch([])
            _ = host.pollOpenLogs(within: 60)
            suite.expect(host.cursors[file.path] == nil && !host.store.live.contains { $0.provider == .cursor }
                            && host.events.isEmpty,
                         "polling drops an active session whose root is no longer watched without issuing a finish")
        } catch {
            suite.expect(false, "could not prepare the Cursor polling fixture: \(error)")
        }
    }

    private static func codexThreads(_ suite: TestSuite, folder: URL) {
        let now = Date().timeIntervalSince1970
        let host = Host()
        host.store.reportsTransitions = true
        func write(_ name: String, _ lines: [String], append: Bool = false, into target: Host? = nil) -> URL {
            let file = folder.appending(path: name)
            let data = Data((lines.joined(separator: "\n") + "\n").utf8)
            if append, let handle = try? FileHandle(forWritingTo: file) {
                handle.seekToEndOfFile()
                handle.write(data)
                try? handle.close()
            } else { try? data.write(to: file) }
            _ = (target ?? host).read(file.path, provider: .codex)
            return file
        }
        // Editing an earlier message reverts the thread: its turn stops, and
        // the thread goes on in a log named after it and a new rollout.
        let thread = "01a14017-9c92-7862-8f2a-2019293313fe"
        let original = write("rollout-2026-10-16T10-00-00-\(thread).jsonl", [
            #"{"type":"session_meta","timestamp":\#(now - 30),"payload":{"id":"\#(thread)","source":"vscode"}}"#,
            #"{"type":"event_msg","timestamp":\#(now - 29),"payload":{"type":"task_started"}}"#
        ])
        suite.expect(host.store.live.count == 1, "a new Codex main thread is live")
        _ = write(original.lastPathComponent, [
            #"{"type":"event_msg","timestamp":\#(now - 20),"payload":{"type":"turn_aborted"}}"#
        ], append: true)
        let reverted = write("rollout-2026-10-16T10-20-00-\(thread)_01a14099-0000-7000-8000-000000000001.jsonl", [
            #"{"type":"session_meta","timestamp":\#(now - 10),"payload":{"id":"\#(thread)","source":"vscode"}}"#,
            #"{"type":"event_msg","timestamp":\#(now - 9),"payload":{"type":"task_started"}}"#,
            #"{"type":"token_usage_record","timestamp":\#(now - 8),"payload":{"response_id":"revert-response","usage":{"input_tokens":10,"output_tokens":4}}}"#,
            #"{"type":"event_msg","timestamp":\#(now - 8),"payload":{"type":"token_count","rate_limits":{"plan_type":"plus","primary":{"used_percent":35,"window_minutes":300}}}}"#
        ])
        suite.expect(host.store.live.count == 1 && host.store.live.first?.id == reverted.path
                        && host.store.live.first?.tokens.total == 14 && host.store.records.count == 1
                        && host.store.limits[.codex] != nil && host.events.isEmpty,
                     "a reverted Codex thread goes on in its underscored log with its live turn, usage and limits")
        // Subagents, Guardian reviews and memory tasks have ordinary log
        // names, and a child can copy its parent's history, metadata included.
        let children = [("spawned", #"{"subagent":{"thread_spawn":{"parent_thread_id":"\#(thread)","depth":1}}}"#),
                        ("guardian", #"{"subagent":{"other":"guardian"}}"#),
                        ("compact", #"{"subagent":"compact"}"#),
                        ("memory", #"{"internal":"memory_consolidation"}"#)]
        for (index, (kind, source)) in children.enumerated() {
            let file = write("child\(index).jsonl", [
                #"{"type":"session_meta","timestamp":\#(now),"payload":{"id":"child-\#(index)","source":\#(source)}}"#,
                #"{"type":"session_meta","timestamp":\#(now),"payload":{"id":"\#(thread)","source":"vscode"}}"#,
                #"{"type":"event_msg","timestamp":\#(now),"payload":{"type":"task_started"}}"#
            ])
            suite.expect(host.cursors[file.path]?.tracksTurns == false
                            && host.cursors[file.path]?.state.session == "child-\(index)" && host.store.live.count == 1,
                         "a Codex \(kind) log keeps its own metadata and owns no turn when its parent's is copied after it")
        }
        // A subagent's responses count toward its thread's turn and keep it
        // working while the thread only waits on it.
        host.store.closeIdleTurns(now: Date(timeIntervalSince1970: now + 600), after: 120)
        suite.expect(host.store.live.isEmpty, "a quiet Codex thread stops showing as working")
        _ = write("worker.jsonl", [
            #"{"type":"session_meta","timestamp":\#(now + 580),"payload":{"id":"worker","session_id":"\#(thread)","parent_thread_id":"\#(thread)","source":{"subagent":{"thread_spawn":{"parent_thread_id":"\#(thread)","depth":1}}}}}"#,
            #"{"type":"event_msg","timestamp":\#(now + 580),"payload":{"type":"task_started"}}"#,
            #"{"type":"token_usage_record","timestamp":\#(now + 590),"payload":{"response_id":"worker-response","usage":{"input_tokens":6,"output_tokens":1}}}"#
        ])
        suite.expect(host.store.live.count == 1 && host.store.live.first?.id == reverted.path
                        && host.store.live.first?.tokens.total == 21,
                     "a Codex subagent's responses count toward its thread's turn and keep it working while the thread waits")
        let saved = AgentUsageReadProductionArchive.Contents(providers: [.codex], store: host.store.saved,
                                                             cursors: host.cursors.values.map(\.saved))
        let encoded = AgentUsageReadProductionArchive.encode(saved, build: "codex-thread-test")
        let decoded = AgentUsageReadProductionArchive.decode(encoded, build: "codex-thread-test")
        suite.expect(decoded == saved, "Codex thread identity survives an archive round trip")
        if let decoded {
            let restored = AgentUsageReadProductionArchive.resume(decoded, logs: Set(host.cursors.keys), since: .distantPast)
            suite.expect(restored.cursors[reverted.path]?.tracksTurns == true
                            && restored.cursors[folder.appending(path: "child0.jsonl").path]?.tracksTurns == false,
                         "restored Codex cursors preserve main and subagent identity without rereading metadata")
            let restoredHost = Host()
            restoredHost.cursors = restored.cursors
            restoredHost.store = restored.store
            _ = write("worker.jsonl", [
                #"{"type":"token_usage_record","timestamp":\#(now + 595),"payload":{"response_id":"worker-response-2","usage":{"input_tokens":2,"output_tokens":1}}}"#
            ], append: true, into: restoredHost)
            suite.expect(restoredHost.store.live.first?.id == reverted.path && restoredHost.store.live.first?.tokens.total == 24,
                         "a restored Codex subagent finds its thread's log again")
            _ = write("child0.jsonl", [
                #"{"type":"session_meta","timestamp":\#(now),"payload":{"id":"\#(thread)","source":"vscode"}}"#,
                #"{"type":"event_msg","timestamp":\#(now),"payload":{"type":"task_started"}}"#,
                #"{"type":"token_usage_record","timestamp":\#(now),"payload":{"response_id":"child-response","usage":{"input_tokens":3,"output_tokens":2}}}"#
            ], append: true, into: restoredHost)
            _ = write(reverted.lastPathComponent, [
                #"{"type":"event_msg","timestamp":\#(now),"payload":{"type":"task_complete"}}"#
            ], append: true, into: restoredHost)
            suite.expect(restoredHost.store.live.isEmpty && restoredHost.store.records.count == 4,
                         "after cache restore a child adds usage without a turn and the reverted thread's task finishes")
        }
        _ = write(reverted.lastPathComponent, [
            #"{"type":"event_msg","timestamp":\#(now),"payload":{"type":"task_complete","duration_ms":9000}}"#
        ], append: true)
        suite.expect(host.store.live.isEmpty && host.events.count == 1,
                     "the reverted thread's task ends exactly once and clears the running indicator")
        // A subagent can be read before its thread's log, and that log can move.
        let early = Host()
        let other = "01a14099-2222-7000-8000-000000000003"
        _ = write("early-child.jsonl", [
            #"{"type":"session_meta","timestamp":\#(now),"payload":{"id":"early-child","session_id":"\#(other)","source":{"subagent":{"other":"guardian"}}}}"#,
            #"{"type":"token_usage_record","timestamp":\#(now),"payload":{"response_id":"early-1","usage":{"input_tokens":1,"output_tokens":1}}}"#
        ], into: early)
        let otherLog = write("rollout-2026-10-16T11-00-00-\(other).jsonl", [
            #"{"type":"session_meta","timestamp":\#(now - 5),"payload":{"id":"\#(other)","source":"vscode"}}"#,
            #"{"type":"event_msg","timestamp":\#(now - 5),"payload":{"type":"task_started"}}"#
        ], into: early)
        _ = write("early-child.jsonl", [
            #"{"type":"token_usage_record","timestamp":\#(now + 1),"payload":{"response_id":"early-2","usage":{"input_tokens":2,"output_tokens":2}}}"#
        ], append: true, into: early)
        suite.expect(early.store.live.first?.id == otherLog.path && early.store.live.first?.tokens.total == 4,
                     "a Codex subagent read before its thread's log counts toward it once that log is read")
        let moved = folder.appending(path: "moved-\(otherLog.lastPathComponent)")
        try? FileManager.default.moveItem(at: otherLog, to: moved)
        _ = early.read(otherLog.path, provider: .codex)
        _ = early.read(moved.path, provider: .codex)
        _ = write("early-child.jsonl", [
            #"{"type":"token_usage_record","timestamp":\#(now + 2),"payload":{"response_id":"early-3","usage":{"input_tokens":3,"output_tokens":3}}}"#
        ], append: true, into: early)
        suite.expect(early.store.live.first?.id == moved.path && early.store.live.first?.tokens.total == 6,
                     "a Codex subagent follows its thread's log when the log moves")
        // Logs from before per-response records report running totals, which
        // a child's copy of its parent's history repeats.
        let totals = Host()
        let parentTotals = #"{"type":"event_msg","timestamp":\#(now),"payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":100,"output_tokens":10},"last_token_usage":{"input_tokens":100,"output_tokens":10}}}}"#
        _ = write("totals-parent.jsonl", [
            #"{"type":"session_meta","timestamp":\#(now),"payload":{"id":"totals-parent","source":"cli"}}"#,
            parentTotals
        ], into: totals)
        _ = write("totals-child.jsonl", [
            #"{"type":"session_meta","timestamp":\#(now),"payload":{"id":"totals-child","source":{"subagent":"review"}}}"#,
            #"{"type":"session_meta","timestamp":\#(now),"payload":{"id":"totals-parent","source":"cli"}}"#,
            parentTotals,
            #"{"type":"event_msg","timestamp":\#(now),"payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":130,"output_tokens":15},"last_token_usage":{"input_tokens":30,"output_tokens":5}}}}"#
        ], into: totals)
        suite.expect(totals.store.records.count == 2 && totals.store.records.map(\.tokens.total).reduce(0, +) == 145
                        && totals.cursors[folder.appending(path: "totals-child.jsonl").path]?.state.session == "totals-child",
                     "a Codex child's copy of its parent's running totals is not counted again")
        let legacy = AgentLogCursor(path: folder.appending(path: "legacy_main.jsonl").path, provider: .codex)
        _ = AgentLogParser.parseCodex(Data(#"{"type":"session_meta","payload":{"id":"legacy"}}"#.utf8),
                                      state: &legacy.state, now: Date())
        let custom = AgentLogCursor(path: folder.appending(path: "custom_client.jsonl").path, provider: .codex)
        _ = AgentLogParser.parseCodex(Data(#"{"type":"session_meta","payload":{"id":"custom","source":{"custom":"editor"}}}"#.utf8),
                                      state: &custom.state, now: Date())
        suite.expect(legacy.tracksTurns && custom.tracksTurns,
                     "Codex threads with no source or a custom client own their turns whatever the file name")
    }

    private static func startup(_ suite: TestSuite, folder: URL, cases: [(AgentProvider, [String])]) {
        defer { AgentLogReader.beforeLine = nil }
        for (provider, lines) in cases {
            guard let root = AgentLogRoot.all(home: folder).first(where: { $0.provider == provider }) else {
                suite.expect(false, "the startup fixture has a root for \(provider)")
                return
            }
            let relative = provider == .antigravity ? "session/.system_generated/logs/transcript.jsonl" : "session/events.jsonl"
            let file = root.url.appending(path: relative)
            do {
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: file)
            } catch { suite.expect(false, "the startup fixture writes its log: \(error)"); return }
        }
        let host = Host()
        host.home = folder
        // A changed provider selection resets the displayed snapshot before
        // starting a fresh pass, just as stop()/syncWithPreferences() do.
        for (index, item) in cases.enumerated() {
            let provider = item.0
            host.snapshot = AgentUsageSnapshot()
            host.publications.removeAll()
            var readings: [(loaded: Bool, publications: Int, records: Int)] = []
            AgentLogReader.beforeLine = {
                readings.append((host.snapshot.loaded, host.publications.count, host.store.records.count))
            }
            host.start(session: index + 1, providers: [provider], cancellation: Cancellation())
            suite.expect(!readings.isEmpty && readings.allSatisfy { !$0.loaded && $0.publications == 0 },
                         "\(provider) startup stays in Reading usage until the entire history pass finishes")
            suite.expect(readings.contains { $0.records > 0 },
                         "\(provider) startup still streams records into the store while the page is loading")
            suite.expect(host.publications.count == 1 && host.snapshot.loaded
                            && host.snapshot.seen == [provider] && !host.store.records.isEmpty,
                         "\(provider) startup publishes populated history once, without an empty summary-cache baseline")
        }

        let cancelled = Host()
        cancelled.home = folder
        let cancellation = Cancellation()
        var cancelledDuringRead = false
        AgentLogReader.beforeLine = {
            if !cancelled.store.records.isEmpty {
                cancellation.isCancelled = true
                cancelledDuringRead = true
            }
        }
        cancelled.start(session: 1, providers: [.copilot], cancellation: cancellation)
        suite.expect(cancelledDuringRead && !cancelled.snapshot.loaded && cancelled.publications.isEmpty,
                     "cancelling during the initial pass never publishes partial history as loaded")
        AgentLogReader.beforeLine = nil
        let stopped = Host()
        stopped.home = folder
        stopped.start(session: 2, providers: [.copilot], cancellation: cancellation)
        suite.expect(!stopped.snapshot.loaded && stopped.publications.isEmpty && stopped.store.records.isEmpty,
                     "an already cancelled startup cannot publish an empty loaded snapshot")

        let empty = Host()
        empty.home = folder.appending(path: "empty-home")
        empty.start(session: 1, providers: Set(AgentProvider.allCases), cancellation: Cancellation())
        suite.expect(empty.publications.count == 1 && empty.snapshot.loaded && empty.snapshot.seen.isEmpty,
                     "a completed pass with genuinely no history leaves the loading state")
    }

    /// Index metadata (workspace project and parent conversation) must survive
    /// `cursor.startOver` on the very first read of an Antigravity transcript.
    private static func antigravityIndexOnFirstRead(_ suite: TestSuite, folder: URL, now: Date) {
        let dataDir = folder.appending(path: "agy-first-read/.gemini/antigravity-cli")
        let brain = dataDir.appending(path: "brain")
        let parentID = "11111111-1111-4111-8111-111111111111"
        let childID = "22222222-2222-4222-8222-222222222222"
        let parentFile = brain.appending(path: "\(parentID)/.system_generated/logs/transcript.jsonl")
        let childFile = brain.appending(path: "\(childID)/.system_generated/logs/transcript.jsonl")
        do {
            try FileManager.default.createDirectory(at: parentFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: childFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            let dbPath = dataDir.appending(path: "conversation_summaries.db").path
            var db: OpaquePointer?
            guard sqlite3_open(dbPath, &db) == SQLITE_OK, let db else {
                suite.expect(false, "opens temporary Antigravity index DB")
                return
            }
            defer { sqlite3_close(db) }
            let sql = """
            CREATE TABLE conversation_summaries (conversation_id TEXT PRIMARY KEY, workspace_uris TEXT, parent_conversation_id TEXT);
            INSERT INTO conversation_summaries VALUES
              ('\(parentID)', '["file:///Users/me/code/live-proj"]', ''),
              ('\(childID)', '["file:///Users/me/code/live-proj"]', '\(parentID)');
            """
            suite.expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK, "seeds Antigravity index fixture")
            let ts = ISO8601DateFormatter().string(from: now)
            let parentLines = [
                #"{"step_index":0,"type":"USER_INPUT","status":"DONE","created_at":"\#(ts)","content":"<USER_REQUEST>go</USER_REQUEST>"}"#,
                #"{"step_index":1,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"\#(ts)","model":"gemini-4-neon-high","input_tokens":100,"output_tokens":40,"tool_calls":[{"id":"t1","name":"invoke_subagent"}]}"#,
            ]
            let childLines = [
                #"{"step_index":0,"type":"USER_INPUT","status":"DONE","created_at":"\#(ts)","content":"<USER_REQUEST>subtask</USER_REQUEST>"}"#,
                #"{"step_index":1,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"\#(ts)","model":"gemini-4-neon-high","input_tokens":50,"output_tokens":20}"#,
            ]
            try Data((parentLines.joined(separator: "\n") + "\n").utf8).write(to: parentFile)
            try Data((childLines.joined(separator: "\n") + "\n").utf8).write(to: childFile)
            let host = Host()
            suite.expect(host.read(parentFile.path, provider: .antigravity)
                            && host.read(childFile.path, provider: .antigravity),
                         "first-read Antigravity transcripts parse cleanly")
            suite.expect(host.store.records.allSatisfy { $0.project == "live-proj" }
                            && host.store.live.count == 1
                            && host.store.live.first?.id == parentFile.path
                            && host.store.live.first?.project == "live-proj"
                            && host.store.live.first?.tokens.total == 210,
                         "index project and DB-only subagent parent survive initial cursor startOver and roll up into parent turn")

            // Reverse order: reading the subagent before its parent establishes the
            // parent turn first so subagent tokens still roll up into live totals.
            let reverse = Host()
            suite.expect(reverse.read(childFile.path, provider: .antigravity),
                         "reverse-order Antigravity subagent read establishes its parent first")
            _ = reverse.read(parentFile.path, provider: .antigravity)
            suite.expect(reverse.store.records.allSatisfy { $0.project == "live-proj" }
                            && reverse.store.live.count == 1
                            && reverse.store.live.first?.id == parentFile.path
                            && reverse.store.live.first?.tokens.total == 210,
                         "reverse-order Antigravity subagent read rolls all 210 tokens into the parent live turn")

            // Cold start with subagent mtimes earlier than the still-running parent
            // (both DB-only and step-0 SYSTEM_MESSAGE sender= subagents).
            let senderChildID = "33333333-3333-4333-8333-333333333333"
            let senderChildFile = brain.appending(path: "\(senderChildID)/.system_generated/logs/transcript.jsonl")
            try FileManager.default.createDirectory(at: senderChildFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            let senderChildLines = [
                #"{"step_index":0,"type":"SYSTEM_MESSAGE","status":"DONE","created_at":"\#(ts)","content":"<SYSTEM_MESSAGE>\n[Message] timestamp=\#(ts) sender=\#(parentID)\n</SYSTEM_MESSAGE>"}"#,
                #"{"step_index":1,"type":"USER_INPUT","status":"DONE","created_at":"\#(ts)","content":"<USER_REQUEST>sender child</USER_REQUEST>"}"#,
                #"{"step_index":2,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"\#(ts)","model":"gemini-4-neon-high","input_tokens":30,"output_tokens":10}"#,
            ]
            try Data((senderChildLines.joined(separator: "\n") + "\n").utf8).write(to: senderChildFile)
            try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-30)], ofItemAtPath: childFile.path)
            try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-20)], ofItemAtPath: senderChildFile.path)
            try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: parentFile.path)

            let homeDir = folder.appending(path: "agy-first-read")
            let discovered = AgentLogReader.discover(AgentLogRoot.all(home: homeDir, providers: [.antigravity]),
                                                     since: now.addingTimeInterval(-3600))
            let canonicalParent = AgentLogRoot.canonical(parentFile).path
            let canonicalChild = AgentLogRoot.canonical(childFile).path
            if let parentIndex = discovered.firstIndex(where: { $0.path == canonicalParent }),
               let childIndex = discovered.firstIndex(where: { $0.path == canonicalChild }) {
                suite.expect(parentIndex < childIndex,
                             "discover orders known Antigravity DB subagents after their parent even when modified earlier")
            } else {
                suite.expect(false, "discover finds both parent and DB subagent Antigravity transcripts")
            }

            let cold = Host()
            cold.home = homeDir
            cold.start(session: 1, providers: [.antigravity], cancellation: Cancellation())
            suite.expect(cold.store.live.count == 1
                            && cold.store.live.first?.id == canonicalParent
                            && cold.store.live.first?.tokens.total == 250,
                         "cold start attaches both DB-only and step-0 sender Antigravity subagents modified earlier than their parent")
            // Finish the parent turn and verify the completion alert carries the combined tokens.
            let finalLine = #"{"step_index":2,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"\#(ts)","model":"gemini-4-neon-high","input_tokens":20,"output_tokens":10}"#
            let handle = try FileHandle(forWritingTo: parentFile)
            try handle.seekToEnd()
            try handle.write(contentsOf: Data((finalLine + "\n").utf8))
            try handle.close()
            _ = cold.read(canonicalParent, provider: .antigravity)
            if case .finished(let provider, _, _, let tokens, let project) = cold.events.last {
                suite.expect(provider == .antigravity && tokens == 280 && project == "live-proj",
                             "parent finish alert includes tokens from subagents discovered earlier than the parent")
            } else {
                suite.expect(false, "parent completion emits a finished alert with combined subagent tokens")
            }

            // Same-batch watcher completion: running parent finishes in the same
            // filesChanged batch as a brand-new step-0 sender child (parent path first).
            let batchHome = folder.appending(path: "agy-batch-complete")
            let batchBrain = batchHome.appending(path: ".gemini/antigravity-cli/brain")
            let batchParentID = "44444444-4444-4444-8444-444444444444"
            let batchChildID = "55555555-5555-4555-8555-555555555555"
            let batchParentFile = batchBrain.appending(path: "\(batchParentID)/.system_generated/logs/transcript.jsonl")
            let batchChildFile = batchBrain.appending(path: "\(batchChildID)/.system_generated/logs/transcript.jsonl")
            try FileManager.default.createDirectory(at: batchParentFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: batchChildFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data((parentLines.joined(separator: "\n") + "\n").utf8).write(to: batchParentFile)
            let batchHost = Host()
            batchHost.home = batchHome
            batchHost.start(session: 1, providers: [.antigravity], cancellation: Cancellation())
            let canonicalBatchParent = AgentLogRoot.canonical(batchParentFile).path
            suite.expect(batchHost.store.live.count == 1 && batchHost.store.live.first?.tokens.total == 140,
                         "batch completion fixture opens parent turn with 140 tokens")
            let batchChildLines = [
                #"{"step_index":0,"type":"SYSTEM_MESSAGE","status":"DONE","created_at":"\#(ts)","content":"<SYSTEM_MESSAGE>\n[Message] timestamp=\#(ts) sender=\#(batchParentID)\n</SYSTEM_MESSAGE>"}"#,
                #"{"step_index":1,"type":"USER_INPUT","status":"DONE","created_at":"\#(ts)","content":"<USER_REQUEST>last child</USER_REQUEST>"}"#,
                #"{"step_index":2,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"\#(ts)","model":"gemini-4-neon-high","input_tokens":50,"output_tokens":20}"#,
            ]
            try Data((batchChildLines.joined(separator: "\n") + "\n").utf8).write(to: batchChildFile)
            let batchParentHandle = try FileHandle(forWritingTo: batchParentFile)
            try batchParentHandle.seekToEnd()
            try batchParentHandle.write(contentsOf: Data((finalLine + "\n").utf8))
            try batchParentHandle.close()
            let canonicalBatchChild = AgentLogRoot.canonical(batchChildFile).path
            // Deliver parent BEFORE child in the same watcher batch.
            batchHost.filesChanged([canonicalBatchParent, canonicalBatchChild], rescan: false)
            if case .finished(let provider, _, _, let tokens, _) = batchHost.events.last {
                suite.expect(provider == .antigravity && tokens == 240
                                && batchHost.store.records.map(\.tokens.total).reduce(0, +) == 240,
                             "same-batch watcher completion applies pending child usage before closing the parent turn")
            } else {
                suite.expect(false, "same-batch completion emits a finished alert carrying child usage")
            }

            // Direct parent read (e.g. pollOpenLogs hitting parent before a known child)
            // also flushes unread child usage before emitting `.finished`.
            let pollHandleParent = try FileHandle(forWritingTo: batchParentFile)
            try pollHandleParent.seekToEnd()
            try pollHandleParent.write(contentsOf: Data(([
                #"{"step_index":3,"type":"USER_INPUT","status":"DONE","created_at":"\#(ts)","content":"<USER_REQUEST>turn 2</USER_REQUEST>"}"#,
                #"{"step_index":4,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"\#(ts)","model":"gemini-4-neon-high","input_tokens":100,"output_tokens":40,"tool_calls":[{"id":"t2","name":"invoke_subagent"}]}"#,
            ].joined(separator: "\n") + "\n").utf8))
            try pollHandleParent.close()
            _ = batchHost.read(canonicalBatchParent, provider: .antigravity)
            let pollHandleChild = try FileHandle(forWritingTo: batchChildFile)
            try pollHandleChild.seekToEnd()
            try pollHandleChild.write(contentsOf: Data((#"{"step_index":3,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"\#(ts)","model":"gemini-4-neon-high","input_tokens":50,"output_tokens":20}"# + "\n").utf8))
            try pollHandleChild.close()
            let pollHandleParentEnd = try FileHandle(forWritingTo: batchParentFile)
            try pollHandleParentEnd.seekToEnd()
            try pollHandleParentEnd.write(contentsOf: Data((#"{"step_index":5,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"\#(ts)","model":"gemini-4-neon-high","input_tokens":20,"output_tokens":10}"# + "\n").utf8))
            try pollHandleParentEnd.close()
            batchHost.events.removeAll()
            _ = batchHost.read(canonicalBatchParent, provider: .antigravity)
            if case .finished(let provider, _, _, let tokens, _) = batchHost.events.last {
                suite.expect(provider == .antigravity && tokens == 240,
                             "direct parent read flushes unread child subagent tokens before closing the parent turn")
            } else {
                suite.expect(false, "direct parent read emits a finished alert carrying flushed child tokens")
            }

            // Symlinked brain/ outside Antigravity data directory: start() preserves
            // the original data directory so DB project and parent rollup work end to end.
            let symHome = folder.appending(path: "agy-sym-home")
            let symDataDir = symHome.appending(path: ".gemini/antigravity-cli")
            let externalBrain = folder.appending(path: "agy-external-brain")
            let symParentFile = externalBrain.appending(path: "\(parentID)/.system_generated/logs/transcript.jsonl")
            let symChildFile = externalBrain.appending(path: "\(childID)/.system_generated/logs/transcript.jsonl")
            try FileManager.default.createDirectory(at: symParentFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: symChildFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: symDataDir, withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(at: symDataDir.appending(path: "brain"), withDestinationURL: externalBrain)
            try Data((parentLines.joined(separator: "\n") + "\n").utf8).write(to: symParentFile)
            try Data((childLines.joined(separator: "\n") + "\n").utf8).write(to: symChildFile)
            try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-30)], ofItemAtPath: symChildFile.path)
            try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: symParentFile.path)
            let symDBPath = symDataDir.appending(path: "conversation_summaries.db").path
            var symDB: OpaquePointer?
            guard sqlite3_open(symDBPath, &symDB) == SQLITE_OK, let symDB else {
                suite.expect(false, "opens symlinked brain fixture DB")
                return
            }
            defer { sqlite3_close(symDB) }
            let symSQL = """
            CREATE TABLE conversation_summaries (conversation_id TEXT PRIMARY KEY, workspace_uris TEXT, parent_conversation_id TEXT);
            INSERT INTO conversation_summaries VALUES
              ('\(parentID)', '["file:///Users/me/code/symlink-proj"]', ''),
              ('\(childID)', '["file:///Users/me/code/symlink-proj"]', '\(parentID)');
            """
            suite.expect(sqlite3_exec(symDB, symSQL, nil, nil, nil) == SQLITE_OK, "seeds symlinked Antigravity DB")
            let symHost = Host()
            symHost.home = symHome
            symHost.start(session: 1, providers: [.antigravity], cancellation: Cancellation())
            let canonicalSymParent = AgentLogRoot.canonical(symParentFile).path
            suite.expect(symHost.store.records.allSatisfy { $0.project == "symlink-proj" }
                            && symHost.store.live.count == 1
                            && symHost.store.live.first?.id == canonicalSymParent
                            && symHost.store.live.first?.project == "symlink-proj"
                            && symHost.store.live.first?.tokens.total == 210,
                         "symlinked brain preserves data directory for project attribution and DB-only subagent rollup")

            // Turn-boundary isolation across pause/resume: Turn A closes and Turn B
            // opens between reads while Turn B's child already has usage. Turn A
            // must finish with 170 tokens and Turn B must keep all 210 live tokens
            // in incremental watcher batches, rescans, and direct completion reads.
            let iso = ISO8601DateFormatter()
            let tAStart = iso.string(from: now.addingTimeInterval(-60))
            let tAWork = iso.string(from: now.addingTimeInterval(-55))
            let tAChild = iso.string(from: now.addingTimeInterval(-50))
            let tAEnd = iso.string(from: now.addingTimeInterval(-40))
            let tBStart = iso.string(from: now.addingTimeInterval(-30))
            let tBWork = iso.string(from: now.addingTimeInterval(-25))
            let tBChild = iso.string(from: now.addingTimeInterval(-20))

            for mode in ["incremental", "rescan", "direct"] {
                let boundHome = folder.appending(path: "agy-turn-bound-\(mode)")
                let boundBrain = boundHome.appending(path: ".gemini/antigravity-cli/brain")
                let pID = "66666666-6666-4666-8666-666666666666"
                let cID = "77777777-7777-4777-8777-777777777777"
                let pFile = boundBrain.appending(path: "\(pID)/.system_generated/logs/transcript.jsonl")
                let cFile = boundBrain.appending(path: "\(cID)/.system_generated/logs/transcript.jsonl")
                try FileManager.default.createDirectory(at: pFile.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.createDirectory(at: cFile.deletingLastPathComponent(), withIntermediateDirectories: true)
                let turnAOpen = [
                    #"{"step_index":0,"type":"USER_INPUT","status":"DONE","created_at":"\#(tAStart)","content":"<USER_REQUEST>turn A</USER_REQUEST>"}"#,
                    #"{"step_index":1,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"\#(tAWork)","model":"gemini-4-neon-high","input_tokens":100,"output_tokens":40,"tool_calls":[{"id":"ta","name":"run_command"}]}"#,
                ]
                try Data((turnAOpen.joined(separator: "\n") + "\n").utf8).write(to: pFile)
                let boundHost = Host()
                boundHost.home = boundHome
                boundHost.start(session: 1, providers: [.antigravity], cancellation: Cancellation())
                let canonP = AgentLogRoot.canonical(pFile).path

                // For the direct-read mode, seed the child cursor before turn A ends
                // and append BOTH a turn-A step (tAChild) and a turn-B step (tBChild)
                // into the same child transcript to verify split-by-boundary flushing.
                let turnAChildTokens: Int
                if mode == "direct" {
                    let seedChild = [
                        #"{"step_index":0,"type":"SYSTEM_MESSAGE","status":"DONE","created_at":"\#(tAWork)","content":"<SYSTEM_MESSAGE>\n[Message] timestamp=\#(tAWork) sender=\#(pID)\n</SYSTEM_MESSAGE>"}"#,
                    ]
                    try Data((seedChild.joined(separator: "\n") + "\n").utf8).write(to: cFile)
                    let canonCSeed = AgentLogRoot.canonical(cFile).path
                    _ = boundHost.read(canonCSeed, provider: .antigravity)
                    let ch = try FileHandle(forWritingTo: cFile)
                    try ch.seekToEnd()
                    try ch.write(contentsOf: Data(([
                        #"{"step_index":1,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"\#(tAChild)","model":"gemini-4-neon-high","input_tokens":50,"output_tokens":20}"#,
                        #"{"step_index":2,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"\#(tBChild)","model":"gemini-4-neon-high","input_tokens":50,"output_tokens":20}"#,
                    ].joined(separator: "\n") + "\n").utf8))
                    try ch.close()
                    turnAChildTokens = 70
                } else {
                    let childBOnly = [
                        #"{"step_index":0,"type":"SYSTEM_MESSAGE","status":"DONE","created_at":"\#(tBStart)","content":"<SYSTEM_MESSAGE>\n[Message] timestamp=\#(tBStart) sender=\#(pID)\n</SYSTEM_MESSAGE>"}"#,
                        #"{"step_index":1,"type":"USER_INPUT","status":"DONE","created_at":"\#(tBStart)","content":"<USER_REQUEST>turn B child</USER_REQUEST>"}"#,
                        #"{"step_index":2,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"\#(tBChild)","model":"gemini-4-neon-high","input_tokens":50,"output_tokens":20}"#,
                    ]
                    try Data((childBOnly.joined(separator: "\n") + "\n").utf8).write(to: cFile)
                    turnAChildTokens = 0
                }
                let ph = try FileHandle(forWritingTo: pFile)
                try ph.seekToEnd()
                try ph.write(contentsOf: Data(([
                    #"{"step_index":2,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"\#(tAEnd)","model":"gemini-4-neon-high","input_tokens":20,"output_tokens":10}"#,
                    #"{"step_index":3,"type":"USER_INPUT","status":"DONE","created_at":"\#(tBStart)","content":"<USER_REQUEST>turn B</USER_REQUEST>"}"#,
                    #"{"step_index":4,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"\#(tBWork)","model":"gemini-4-neon-high","input_tokens":100,"output_tokens":40,"tool_calls":[{"id":"tb","name":"invoke_subagent"}]}"#,
                ].joined(separator: "\n") + "\n").utf8))
                try ph.close()

                let canonC = AgentLogRoot.canonical(cFile).path
                boundHost.events.removeAll()
                switch mode {
                case "incremental":
                    boundHost.filesChanged([canonP, canonC], rescan: false)
                case "rescan":
                    boundHost.filesChanged([], rescan: true)
                default:
                    _ = boundHost.read(canonP, provider: .antigravity)
                }

                let expectedA = 170 + turnAChildTokens
                let expectedB = 210
                if case .finished(let provider, _, _, let tokens, _) = boundHost.events.last {
                    suite.expect(provider == .antigravity && tokens == expectedA
                                    && boundHost.store.live.count == 1
                                    && boundHost.store.live.first?.id == canonP
                                    && boundHost.store.live.first?.tokens.total == expectedB,
                                 "Antigravity \(mode) keeps Turn B child usage out of closing Turn A (\(tokens) vs \(expectedA), live \(boundHost.store.live.first?.tokens.total ?? -1) vs \(expectedB))")
                } else {
                    suite.expect(false, "Antigravity \(mode) emits finished for Turn A while keeping Turn B open")
                }
            }

            // Canceling a watcher batch after child usage is deferred (as stop(keepingProgress: true)
            // does) drops the affected child cursor so an archive round-trip replays those records
            // cleanly rather than losing them behind an advanced saved offset.
            let cancelHome = folder.appending(path: "agy-cancel-archive")
            let cancelBrain = cancelHome.appending(path: ".gemini/antigravity-cli/brain")
            let cpID = "88888888-8888-4888-8888-888888888888"
            let ccID = "99999999-9999-4999-8999-999999999999"
            let cpFile = cancelBrain.appending(path: "\(cpID)/.system_generated/logs/transcript.jsonl")
            let ccFile = cancelBrain.appending(path: "\(ccID)/.system_generated/logs/transcript.jsonl")
            try FileManager.default.createDirectory(at: cpFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: ccFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(([
                #"{"step_index":0,"type":"USER_INPUT","status":"DONE","created_at":"\#(tAStart)","content":"<USER_REQUEST>cancel test</USER_REQUEST>"}"#,
                #"{"step_index":1,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"\#(tAWork)","model":"gemini-4-neon-high","input_tokens":100,"output_tokens":40,"tool_calls":[{"id":"tc","name":"invoke_subagent"}]}"#,
            ].joined(separator: "\n") + "\n").utf8).write(to: cpFile)
            let cancelHost = Host()
            cancelHost.home = cancelHome
            let cancelToken = Cancellation()
            cancelHost.start(session: 1, providers: [.antigravity], cancellation: cancelToken)
            try Data(([
                #"{"step_index":0,"type":"SYSTEM_MESSAGE","status":"DONE","created_at":"\#(tAChild)","content":"<SYSTEM_MESSAGE>\n[Message] timestamp=\#(tAChild) sender=\#(cpID)\n</SYSTEM_MESSAGE>"}"#,
                #"{"step_index":1,"type":"USER_INPUT","status":"DONE","created_at":"\#(tAChild)","content":"<USER_REQUEST>child work</USER_REQUEST>"}"#,
                #"{"step_index":2,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"\#(tAChild)","model":"gemini-4-neon-high","input_tokens":50,"output_tokens":20}"#,
            ].joined(separator: "\n") + "\n").utf8).write(to: ccFile)
            let cph = try FileHandle(forWritingTo: cpFile)
            try cph.seekToEnd()
            try cph.write(contentsOf: Data((#"{"step_index":2,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"\#(tAEnd)","model":"gemini-4-neon-high","input_tokens":20,"output_tokens":10}"# + "\n").utf8))
            try cph.close()
            let canonCP = AgentLogRoot.canonical(cpFile).path
            let canonCC = AgentLogRoot.canonical(ccFile).path
            var childLinesSeen = 0
            AgentLogReader.beforeLine = {
                childLinesSeen += 1
                // Cancel after the child's 3 lines have been read and deferred,
                // before the queued parent transcript in the same batch runs.
                if childLinesSeen >= 3 { cancelToken.isCancelled = true }
            }
            cancelHost.filesChanged([canonCP, canonCC], rescan: false)
            AgentLogReader.beforeLine = nil
            suite.expect(cancelHost.cursors[canonCC] == nil && cancelHost.antigravityIndex.deferredSourceFiles.isEmpty,
                         "canceling a batch after deferring child usage clears the deferred queue and drops the child cursor for replay")
            // Archive round-trip: restore saved progress and replay remaining logs.
            let archived = AgentUsageReadProductionArchive.Contents(
                providers: [.antigravity], store: cancelHost.store.saved,
                cursors: cancelHost.cursors.values.map(\.saved))
            let encoded = AgentUsageReadProductionArchive.encode(archived, build: "agy-cancel-roundtrip")
            let decoded = AgentUsageReadProductionArchive.decode(encoded, build: "agy-cancel-roundtrip")
            if let decoded {
                let resumed = AgentUsageReadProductionArchive.resume(
                    decoded, logs: Set([canonCP, canonCC]), since: now.addingTimeInterval(-3600))
                let nextHost = Host()
                nextHost.home = cancelHome
                nextHost.watchedRoots = cancelHost.watchedRoots
                nextHost.antigravityIndex.register(roots: cancelHost.watchedRoots)
                nextHost.store = resumed.store
                nextHost.cursors = resumed.cursors
                _ = nextHost.read(canonCP, provider: .antigravity)
                _ = nextHost.read(canonCC, provider: .antigravity)
                let totalHistory = nextHost.store.records.map(\.tokens.total).reduce(0, +)
                suite.expect(totalHistory == 240,
                             "archive round-trip after a canceled Antigravity batch replays deferred child usage (total \(totalHistory) vs 240)")
            } else {
                suite.expect(false, "encodes and decodes archive after canceled Antigravity batch")
            }

            // Canceling a batch after deferring a second response from a child
            // whose first response already contributed to the still-open parent
            // must roll the child cursor back to its committed offset (not drop
            // it), avoiding record pruning and double-counting on replay.
            let rollbackHome = folder.appending(path: "agy-cancel-rollback")
            let rollbackBrain = rollbackHome.appending(path: ".gemini/antigravity-cli/brain")
            let rpID = "aaaaaaaa-0000-4000-8000-000000000001"
            let rcID = "bbbbbbbb-0000-4000-8000-000000000002"
            let rpFile = rollbackBrain.appending(path: "\(rpID)/.system_generated/logs/transcript.jsonl")
            let rcFile = rollbackBrain.appending(path: "\(rcID)/.system_generated/logs/transcript.jsonl")
            try FileManager.default.createDirectory(at: rpFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: rcFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(([
                #"{"step_index":0,"type":"USER_INPUT","status":"DONE","created_at":"\#(tAStart)","content":"<USER_REQUEST>rollback test</USER_REQUEST>"}"#,
                #"{"step_index":1,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"\#(tAWork)","model":"gemini-4-neon-high","input_tokens":100,"output_tokens":40,"tool_calls":[{"id":"tr","name":"invoke_subagent"}]}"#,
            ].joined(separator: "\n") + "\n").utf8).write(to: rpFile)
            try Data(([
                #"{"step_index":0,"type":"SYSTEM_MESSAGE","status":"DONE","created_at":"\#(tAChild)","content":"<SYSTEM_MESSAGE>\n[Message] timestamp=\#(tAChild) sender=\#(rpID)\n</SYSTEM_MESSAGE>"}"#,
                #"{"step_index":1,"type":"USER_INPUT","status":"DONE","created_at":"\#(tAChild)","content":"<USER_REQUEST>child part 1</USER_REQUEST>"}"#,
                #"{"step_index":2,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"\#(tAChild)","model":"gemini-4-neon-high","input_tokens":50,"output_tokens":20}"#,
            ].joined(separator: "\n") + "\n").utf8).write(to: rcFile)
            let rbHost = Host()
            rbHost.home = rollbackHome
            let rbToken = Cancellation()
            rbHost.start(session: 1, providers: [.antigravity], cancellation: rbToken)
            let canonRP = AgentLogRoot.canonical(rpFile).path
            let canonRC = AgentLogRoot.canonical(rcFile).path
            let committedChildOffset = rbHost.cursors[canonRC]?.offset ?? 0
            suite.expect(committedChildOffset > 0 && rbHost.store.live.first?.tokens.total == 210,
                         "rollback fixture commits parent (140) + child response 1 (70) = 210 live tokens")
            // Append child response 2 (70) and a mid-turn parent step while parent stays open.
            let rch = try FileHandle(forWritingTo: rcFile)
            try rch.seekToEnd()
            try rch.write(contentsOf: Data((#"{"step_index":3,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"\#(tAEnd)","model":"gemini-4-neon-high","input_tokens":50,"output_tokens":20}"# + "\n").utf8))
            try rch.close()
            let rph = try FileHandle(forWritingTo: rpFile)
            try rph.seekToEnd()
            try rph.write(contentsOf: Data((#"{"step_index":2,"type":"GENERIC","status":"DONE","created_at":"\#(tAEnd)","content":"working"}"# + "\n").utf8))
            try rph.close()
            AgentLogReader.beforeLine = { rbToken.isCancelled = true }
            rbHost.filesChanged([canonRP, canonRC], rescan: false)
            AgentLogReader.beforeLine = nil
            suite.expect(rbHost.cursors[canonRC]?.offset == committedChildOffset
                            && rbHost.antigravityIndex.deferredSourceFiles.isEmpty,
                         "canceling after deferring response 2 rolls the child cursor back to its committed offset")
            let rbArchived = AgentUsageReadProductionArchive.Contents(
                providers: [.antigravity], store: rbHost.store.saved,
                cursors: rbHost.cursors.values.map(\.saved))
            let rbEncoded = AgentUsageReadProductionArchive.encode(rbArchived, build: "agy-rollback-roundtrip")
            let rbDecoded = AgentUsageReadProductionArchive.decode(rbEncoded, build: "agy-rollback-roundtrip")
            if let rbDecoded {
                let rbResumed = AgentUsageReadProductionArchive.resume(
                    rbDecoded, logs: Set([canonRP, canonRC]), since: now.addingTimeInterval(-3600))
                let restoredHost = Host()
                restoredHost.home = rollbackHome
                restoredHost.watchedRoots = rbHost.watchedRoots
                restoredHost.antigravityIndex.register(roots: rbHost.watchedRoots)
                restoredHost.store = rbResumed.store
                restoredHost.store.reportsTransitions = true
                restoredHost.cursors = rbResumed.cursors
                _ = restoredHost.read(canonRP, provider: .antigravity)
                _ = restoredHost.read(canonRC, provider: .antigravity)
                suite.expect(restoredHost.store.live.count == 1
                                && restoredHost.store.live.first?.tokens.total == 280,
                             "restoring and replaying after rollback counts 280 live tokens without duplicating response 1 (got \(restoredHost.store.live.first?.tokens.total ?? -1))")
                let rphEnd = try FileHandle(forWritingTo: rpFile)
                try rphEnd.seekToEnd()
                try rphEnd.write(contentsOf: Data((#"{"step_index":3,"type":"PLANNER_RESPONSE","status":"DONE","created_at":"\#(tBStart)","model":"gemini-4-neon-high","input_tokens":20,"output_tokens":10}"# + "\n").utf8))
                try rphEnd.close()
                _ = restoredHost.read(canonRP, provider: .antigravity)
                if case .finished(let provider, _, _, let tokens, _) = restoredHost.events.last {
                    let historyTotal = restoredHost.store.records.map(\.tokens.total).reduce(0, +)
                    suite.expect(provider == .antigravity && tokens == 310 && historyTotal == 310,
                                 "subsequent final response reports 310 finished and history tokens (got finished=\(tokens), history=\(historyTotal))")
                } else {
                    suite.expect(false, "subsequent final response after rollback emits finished alert")
                }
            } else {
                suite.expect(false, "encodes and decodes archive after child rollback")
            }
        } catch {
            suite.expect(false, "Antigravity first-read index fixture failed: \(error)")
        }
    }
}
