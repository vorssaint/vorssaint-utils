// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import SQLite3

enum AntigravityAgentTests {
    static func run(_ suite: TestSuite) {
        quotaParsingAndSorting(suite)
        edgeCasesAndErrors(suite)
        environmentIsolation(suite)
        discoveryAndPageVisibility(suite)
        databaseLiveTurnsAndAttention(suite)
    }

    private static func quotaParsingAndSorting(_ suite: TestSuite) {
        let observed = Date(timeIntervalSince1970: 1_798_500_000)
        let sessionReset = observed.addingTimeInterval(2 * 3600 + 7 * 60)
        let weeklyReset = observed.addingTimeInterval(6 * 86_400 + 16 * 3600)
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]

        let json = """
        {
          "command": {
            "data": {
              "plan_name": "Google AI Pro",
              "groups": [
                {
                  "name": "Claude and GPT models",
                  "buckets": [
                    { "id": "3p-5h", "remaining_fraction": 0.9, "reset_time": "\(iso.string(from: sessionReset))", "disabled": false },
                    { "id": "3p-weekly", "remaining_fraction": 1.0, "reset_time": "1970-01-01T00:00:00Z", "disabled": false }
                  ]
                },
                {
                  "name": "Gemini Models",
                  "buckets": [
                    { "id": "gemini-weekly", "remaining_fraction": 0.78, "reset_time": "\(iso.string(from: weeklyReset))", "disabled": false },
                    { "id": "gemini-5h", "remaining_fraction": 0.11, "reset_time": "\(iso.string(from: sessionReset))", "disabled": false }
                  ]
                }
              ]
            }
          }
        }
        """

        switch AgentAntigravityServer.parseOutput(stdout: Data(json.utf8), observed: observed) {
        case .failure(let failure):
            suite.expect(false, "expected Antigravity quota summary, got \(failure)")
        case .success(let summary):
            suite.expect(summary.plan?.name == "Pro",
                         "Google AI Pro plan shortens to a compact badge")
            suite.expect(summary.limits.provider == .antigravity && summary.limits.source == .account,
                         "Antigravity limits use the account source")
            let windows = summary.limits.windows
            suite.expect(windows.count == 4, "all four quota buckets are parsed")

            if windows.count == 4 {
                suite.expect(windows[0].id == "antigravity.gemini-5h"
                                && windows[0].kind == .session
                                && windows[0].minutes == 300
                                && windows[0].scope == nil
                                && abs(windows[0].usedPercent - 89) < 0.001
                                && windows[0].resetsAt == sessionReset,
                             "gemini-5h maps to the primary Session window")
                suite.expect(windows[1].id == "antigravity.gemini-weekly"
                                && windows[1].kind == .weekly
                                && windows[1].minutes == 10_080
                                && windows[1].scope == nil
                                && abs(windows[1].usedPercent - 22) < 0.001
                                && windows[1].resetsAt == weeklyReset,
                             "gemini-weekly maps to the primary Week window")
                suite.expect(windows[2].id == "antigravity.3p-5h" && windows[2].scope == "3P",
                             "third-party buckets keep their 3P scope after native pools")
                suite.expect(windows[3].id == "antigravity.3p-weekly" && windows[3].resetsAt == nil
                                && windows[3].usedPercent == 0,
                             "epoch reset_time on unused 100% buckets is omitted")
            }

            let afterSessionReset = sessionReset.addingTimeInterval(1)
            let current = AgentAntigravityServer.current(summary.limits, now: afterSessionReset)
            suite.expect(current?.windows.map(\.id) == ["antigravity.gemini-weekly", "antigravity.3p-weekly"],
                         "passed quota windows expire without inventing zero usage")
        }
    }

    private static func edgeCasesAndErrors(_ suite: TestSuite) {
        let observed = Date(timeIntervalSince1970: 1_798_500_000)

        // Disabled bucket reports 100% used even if remaining_fraction is still high.
        let disabledJSON = """
        { "buckets": [ { "id": "gemini-5h", "remaining_fraction": 0.99, "disabled": true } ] }
        """
        if case .success(let summary) = AgentAntigravityServer.parseOutput(stdout: Data(disabledJSON.utf8), observed: observed),
           let window = summary.limits.windows.first {
            suite.expect(window.usedPercent == 100,
                         "disabled Antigravity quota buckets report 100% used")
        } else {
            suite.expect(false, "expected disabled flat bucket JSON to parse")
        }

        // Error classifications.
        let signedOut = Data("Error: Please sign in to view account usage. Launch the CLI without arguments to sign in.".utf8)
        suite.expect(AgentAntigravityServer.parseOutput(stdout: Data(), stderr: signedOut, observed: observed)
                        == .failure(.needsSignIn),
                     "signed-out agy usage message classifies as .needsSignIn")
        let outdated = Data("Error: unknown command \"usage\" for \"agy\"".utf8)
        suite.expect(AgentAntigravityServer.parseOutput(stdout: Data(), stderr: outdated, observed: observed)
                        == .failure(.outdated),
                     "older agy without usage subcommand classifies as .outdated")
        suite.expect(AgentAntigravityServer.parseOutput(stdout: Data("not json".utf8), observed: observed)
                        == .failure(.unreachable),
                     "malformed output classifies as .unreachable")

        suite.expect(AgentAntigravityServer.interval(after: nil, pageVisible: true) == 60
                        && AgentAntigravityServer.interval(after: nil, pageVisible: false) == 300
                        && AgentAntigravityServer.interval(after: .needsSignIn, pageVisible: true) == 1800
                        && AgentAntigravityServer.interval(after: .unreachable, repeated: 2, pageVisible: true) == 600,
                     "Antigravity check intervals follow visibility and exponential backoff")

        let realPayload = """
        {
          "conversation_id": "",
          "status": "SUCCESS",
          "response": "Gemini Models\\tWeekly Limit Remaining\\t87%\\t2027-01-05T05:55:28Z\\n",
          "duration_seconds": 0,
          "num_turns": 0,
          "command": {
            "name": "usage",
            "data": {
              "groups": [
                {
                  "name": "Gemini Models",
                  "buckets": [
                    {
                      "id": "custom-long",
                      "name": "Weekly Limit Remaining",
                      "window": "weekly",
                      "remaining_fraction": 0.8743737936019897,
                      "reset_time": "2027-01-05T05:55:28Z"
                    },
                    {
                      "id": "custom-short",
                      "name": "Five Hour Limit Remaining",
                      "window": "5h",
                      "remaining_fraction": 0.5243873596191406,
                      "reset_time": "2026-12-29T10:55:28Z"
                    }
                  ]
                }
              ]
            }
          }
        }
        """
        if case .success(let summary) = AgentAntigravityServer.parseOutput(stdout: Data(realPayload.utf8), observed: observed) {
            let ws = summary.limits.windows
            suite.expect(ws.count == 2 && ws[0].kind == .session && ws[1].kind == .weekly
                            && ws[0].minutes == 300 && ws[1].minutes == 10_080
                            && abs(ws[0].usedPercent - (1 - 0.5243873596191406) * 100) < 0.001,
                         "explicit bucket.window maps session and weekly limits even with custom bucket ids")
        } else {
            suite.expect(false, "expected real agy usage --json shape to parse")
        }
    }

    private static func environmentIsolation(_ suite: TestSuite) {
        let home = URL(fileURLWithPath: "/Users/me", isDirectory: true)
        let dirty: [String: String] = [
            "HOME": "/Users/me",
            "PATH": "/usr/bin:/bin",
            "HTTPS_PROXY": "http://127.0.0.1:8080",
            "AGY_CLI_FORCE_FILE_TOKEN_STORAGE": "1",
            "AGY_ACP_FORCE_FILE_STORAGE": "1",
            "GEMINI_HOME": "/tmp/isolated-gemini",
            "ANTIGRAVITY_LS_ADDRESS": "127.0.0.1:1234",
            "ANTIGRAVITY_CSRF_TOKEN": "secret",
        ]
        let clean = AgentAntigravityServer.environment(dirty, home: home)
        suite.expect(clean["HOME"] == "/Users/me"
                        && clean["HTTPS_PROXY"] == "http://127.0.0.1:8080"
                        && clean["AGY_CLI_DISABLE_AUTO_UPDATE"] == "1"
                        && clean["NO_COLOR"] == "1"
                        && clean["AGY_CLI_FORCE_FILE_TOKEN_STORAGE"] == nil
                        && clean["AGY_ACP_FORCE_FILE_STORAGE"] == nil
                        && clean["GEMINI_HOME"] == nil
                        && clean["ANTIGRAVITY_LS_ADDRESS"] == nil
                        && clean["ANTIGRAVITY_CSRF_TOKEN"] == nil,
                     "Antigravity environment strips agent harness overrides while keeping HOME, proxy and opt-outs")
    }

    private static func discoveryAndPageVisibility(_ suite: TestSuite) {
        let home = URL(fileURLWithPath: "/tmp/antigravity-home-check", isDirectory: true)
        let roots = AgentLogRoot.all(home: home)
        suite.expect(roots.contains { $0.provider == .antigravity && $0.url.path.hasSuffix("/.gemini/antigravity-cli") },
                     "AgentLogRoot.all registers ~/.gemini/antigravity-cli")
        let root = AgentLogRoot(provider: .antigravity, url: home.appending(path: ".gemini/antigravity-cli"))
        suite.expect(!root.accepts(root.url.appending(path: "history.jsonl").path),
                     "Antigravity root never treats history.jsonl as a token log")

        let suiteName = "vorssaint-antigravity-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        var snapshot = AgentUsageSnapshot(loaded: true)
        suite.expect(!NotchAgentSupport.pageProviders(snapshot: snapshot, hasCodexAccounts: false,
                                                      hasClaudeAccount: false, in: defaults).contains(.antigravity),
                     "Antigravity stays hidden when neither installed nor reporting limits")
        suite.expect(NotchAgentSupport.pageProviders(snapshot: snapshot, hasCodexAccounts: false,
                                                     hasClaudeAccount: false, hasAntigravityAccount: true,
                                                     in: defaults).contains(.antigravity),
                     "an installed Antigravity CLI shows on the AI Agents page without JSONL history")
        snapshot.limits[.antigravity] = AgentLimits(
            provider: .antigravity,
            windows: [AgentLimitWindow(id: "antigravity.gemini-5h", kind: .session, minutes: 300,
                                       scope: nil, usedPercent: 12, resetsAt: nil)],
            observedAt: Date(), source: .account)
        suite.expect(NotchAgentSupport.pageProviders(snapshot: snapshot, hasCodexAccounts: false,
                                                     hasClaudeAccount: false, in: defaults).contains(.antigravity),
                     "cached Antigravity limits keep the card visible on the AI Agents page")
        defaults.set(false, forKey: DefaultsKey.notchAgentsAntigravity)
        suite.expect(!NotchAgentSupport.pageProviders(snapshot: snapshot, hasCodexAccounts: false,
                                                      hasClaudeAccount: false, hasAntigravityAccount: true,
                                                      in: defaults).contains(.antigravity),
                     "disabling Antigravity hides it even when installed and holding cached limits")
    }

    private static func databaseLiveTurnsAndAttention(_ suite: TestSuite) {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent("vorssaint-agy-db-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: temp) }
        try? fm.createDirectory(at: temp, withIntermediateDirectories: true)
        let dbURL = temp.appending(path: AgentAntigravityDBReader.database)

        var db: OpaquePointer?
        suite.expect(sqlite3_open(dbURL.path, &db) == SQLITE_OK, "creates temporary Antigravity summaries DB")
        defer { sqlite3_close(db) }
        let create = """
        CREATE TABLE conversation_summaries (
            conversation_id TEXT PRIMARY KEY,
            title TEXT NOT NULL DEFAULT "",
            preview TEXT NOT NULL DEFAULT "",
            status TEXT NOT NULL DEFAULT "",
            not_fully_idle INTEGER NOT NULL DEFAULT 0,
            killed INTEGER NOT NULL DEFAULT 0,
            has_waiting_steps INTEGER NOT NULL DEFAULT 0,
            parent_conversation_id TEXT NOT NULL DEFAULT "",
            nesting_depth INTEGER NOT NULL DEFAULT 0,
            workspace_uris TEXT NOT NULL DEFAULT "",
            last_user_input_time TEXT NOT NULL DEFAULT "",
            last_modified_time TEXT NOT NULL DEFAULT ""
        );
        """
        suite.expect(sqlite3_exec(db, create, nil, nil, nil) == SQLITE_OK, "creates conversation_summaries table")

        func exec(_ sql: String) {
            suite.expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK, "executes fixture SQL")
        }

        exec("""
        INSERT INTO conversation_summaries VALUES
          ('conv-root', 'secret title', 'secret preview', 'CASCADE_RUN_STATUS_RUNNING', 1, 0, 1, '', 0,
           '["file:///Users/me/Projects/vorssaint-utils"]', '2026-12-29 07:54:57.868299+00:00', '2026-12-29 07:55:12.575112+00:00'),
          ('conv-epoch', 'empty', '', 'CASCADE_RUN_STATUS_IDLE', 0, 0, 0, '', 0,
           '["file:///Users/me/Projects/vorssaint-utils"]', '0001-01-01 00:00:00+00:00', '0001-01-01 00:00:00+00:00'),
          ('conv-sub', 'sub', 'sub', 'CASCADE_RUN_STATUS_RUNNING', 1, 0, 0, 'conv-root', 1,
           '["file:///Users/me/Projects/vorssaint-utils"]', '2026-12-28 23:40:05', '2026-12-28 23:40:25'),
          ('conv-killed', 'dead', 'dead', 'CASCADE_RUN_STATUS_RUNNING', 1, 1, 0, '', 0,
           '["file:///Users/me/Projects/other"]', '2026-12-28 23:40:00', '2026-12-28 23:40:10');
        """)

        let rows = AgentAntigravityDBReader.readRows(at: dbURL.path, since: .distantPast) ?? []
        suite.expect(rows.count == 2
                        && rows.contains { $0.id == "conv-root" && $0.project == "vorssaint-utils"
                            && $0.hasWaitingSteps && $0.notFullyIdle
                            && ($0.started?.timeIntervalSince1970 ?? 0) > 1_798_500_000 }
                        && rows.contains { $0.id == "conv-epoch" && !$0.notFullyIdle },
                     "DB reader parses real microsecond+offset timestamps, skips subagents and killed sessions")

        var previous: [String: AgentAntigravityDBReader.SessionState] = [:]
        let store = AgentUsageStore()
        store.reportsTransitions = true
        let now = AgentAntigravityDBReader.parseDate("2026-12-29 07:55:12.575112+00:00")!
        for update in AgentAntigravityDBReader.events(for: rows, previous: &previous, now: now) {
            _ = store.apply(update.entries, file: "\(dbURL.path)#\(update.session)",
                            provider: .antigravity, tracksTurns: true, modified: now, now: now)
        }
        let turnKey = "\(dbURL.path)#conv-root"
        suite.expect(store.turns[turnKey]?.project == "vorssaint-utils",
                     "a running Antigravity conversation opens a live turn with its project name")

        // Transition to idle finishes the turn.
        exec("UPDATE conversation_summaries SET status = 'CASCADE_RUN_STATUS_IDLE', not_fully_idle = 0, has_waiting_steps = 0, last_modified_time = '2026-12-29 07:56:12.000000+00:00' WHERE conversation_id = 'conv-root';")
        let idleRows = AgentAntigravityDBReader.readRows(at: dbURL.path, since: .distantPast) ?? []
        var finishEvents: [AgentUsageEvent] = []
        for update in AgentAntigravityDBReader.events(for: idleRows, previous: &previous, now: now.addingTimeInterval(60)) {
            finishEvents += store.apply(update.entries, file: "\(dbURL.path)#\(update.session)",
                                        provider: .antigravity, tracksTurns: true, modified: now.addingTimeInterval(60),
                                        now: now.addingTimeInterval(60))
        }
        suite.expect(store.turns[turnKey] == nil && !previous["conv-root"]!.open,
                     "idle transition closes the Antigravity live turn")
        suite.expect(finishEvents.contains {
            if case .finished(provider: .antigravity, _, _, _, project: "vorssaint-utils") = $0 { return true }
            return false
        }, "idle transition emits a finished event")
        suite.expect(AgentLogReader.isLog("/tmp/\(AgentAntigravityDBReader.database)")
                        && AgentLogReader.isLog("/tmp/\(AgentAntigravityDBReader.database)-wal"),
                     "file watcher recognizes conversation_summaries.db and its WAL")
    }
}
