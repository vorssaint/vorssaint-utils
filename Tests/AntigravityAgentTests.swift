// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation
import SQLite3

enum AntigravityAgentTests {
    static func run(_ suite: TestSuite) {
        serverLimitsParsing(suite)
        serverFailureClassification(suite)
        serverWindowExpiryAndBackoff(suite)
        serverDiscoveryAndEnvironment(suite)
        serverRequestExecution(suite)
        readerSQLiteSessions(suite)
        supportAndPreferences(suite)
    }

    private static func serverLimitsParsing(_ suite: TestSuite) {
        let observed = AgentTimestamp.parse("2026-12-09T11:00:00Z")!
        let json = """
        {
          "status": "SUCCESS",
          "command": {
            "name": "usage",
            "data": {
              "groups": [
                {
                  "name": "Gemini Models",
                  "buckets": [
                    {
                      "id": "gemini-weekly",
                      "window": "weekly",
                      "remaining_fraction": 0.91,
                      "reset_time": "2026-12-14T10:07:55Z"
                    },
                    {
                      "id": "gemini-5h",
                      "window": "5h",
                      "remaining_fraction": 0.75,
                      "reset_time": "2026-12-09T15:59:22Z"
                    }
                  ]
                }
              ]
            }
          }
        }
        """.data(using: .utf8)!

        guard case .success(let limits) = AgentAntigravityServer.limits(json, observed: observed) else {
            suite.expect(false, "valid agy usage JSON should parse into AgentLimits")
            return
        }
        suite.expect(limits.provider == .antigravity && limits.source == .account,
                     "parsed Antigravity limits carry provider and .account source")
        suite.expect(limits.windows.count == 2, "parsed Antigravity limits include both 5h and weekly windows")
        if limits.windows.count == 2 {
            let session = limits.windows[0]
            let weekly = limits.windows[1]
            suite.expect(session.kind == .session && session.minutes == 300 && session.scope == nil,
                         "5h bucket maps to .session with 300 minutes and nil scope for single group")
            suite.expectClose(session.usedPercent, 25.0, "5h usedPercent is 100 * (1 - remaining_fraction)", tol: 0.01)
            suite.expect(weekly.kind == .weekly && weekly.minutes == 10_080 && weekly.scope == nil,
                         "weekly bucket maps to .weekly with 10_080 minutes")
            suite.expectClose(weekly.usedPercent, 9.0, "weekly usedPercent is 100 * (1 - remaining_fraction)", tol: 0.01)
        }

        // Line-by-line JSON fallback when CLI preamble appears before JSON.
        let prefixed = Data("Loading {spinner}...\n".utf8) + json
        if case .success(let parsedPrefixed) = AgentAntigravityServer.limits(prefixed, observed: observed) {
            suite.expect(parsedPrefixed.windows.count == 2,
                         "line-by-line JSON fallback ignores preamble lines containing '{'")
        } else {
            suite.expect(false, "prefixed JSON should parse via line-by-line fallback")
        }

        // Edge cases: non-string reset_time, boolean remaining_fraction, out-of-range remaining_fraction, null reset_time.
        let edgeJSON = """
        {
          "status": "success",
          "command": {
            "name": "usage",
            "data": {
              "groups": [
                {
                  "name": "Group A",
                  "buckets": [
                    {"id": "a-5h", "window": "5h", "remaining_fraction": 0.5, "reset_time": "2026-12-09T12:00:00Z"},
                    {"id": "a-expired", "window": "weekly", "remaining_fraction": 0.1, "reset_time": "2026-12-09T10:00:00Z"},
                    {"id": "a-nonstring-reset", "window": "weekly", "remaining_fraction": 0.2, "reset_time": 123456},
                    {"id": "a-bool-frac", "window": "5h", "remaining_fraction": true, "reset_time": null},
                    {"id": "a-corrupt-frac", "window": "5h", "remaining_fraction": -5.0, "reset_time": null}
                  ]
                },
                {
                  "name": "Group B",
                  "buckets": [
                    {"id": "", "window": "custom", "remaining_fraction": 1.005, "reset_time": null}
                  ]
                }
              ]
            }
          }
        }
        """.data(using: .utf8)!
        if case .success(let multi) = AgentAntigravityServer.limits(edgeJSON, observed: observed) {
            suite.expect(multi.windows.count == 2
                            && multi.windows.map(\.scope) == ["Group A", "Group B"]
                            && multi.windows[0].id == "antigravity.a-5h"
                            && abs(multi.windows[0].usedPercent - 50) < 0.01
                            && multi.windows[1].id == "antigravity.Group B.custom"
                            && multi.windows[1].kind == .other
                            && multi.windows[1].usedPercent == 0,
                         "multi-group usage preserves scopes, IDs, and drops invalid/expired buckets")
        } else {
            suite.expect(false, "multi-group agy usage JSON should parse")
        }
    }

    private static func serverFailureClassification(_ suite: TestSuite) {
        suite.expect(AgentAntigravityServer.classify("unknown flag: --auth") == .outdated,
                     "outdated CLI flags take precedence over auth substring matches")
        suite.expect(AgentAntigravityServer.classify("Please sign in first") == .needsSignIn,
                     "sign-in prompt classifies as .needsSignIn")
        suite.expect(AgentAntigravityServer.classify("Error: unauthenticated") == .needsSignIn,
                     "unauthenticated error classifies as .needsSignIn")
        suite.expect(AgentAntigravityServer.classify("certificate authority mismatch") == .unreachable
                        && AgentAntigravityServer.classify("author: unknown") == .unreachable,
                     "unrelated substrings like 'authority' or 'author' do not misclassify as .needsSignIn")
        suite.expect(AgentAntigravityServer.classify("unknown command \"usage\"") == .outdated,
                     "unknown command classifies as .outdated")
        suite.expect(AgentAntigravityServer.classify("connection timed out") == .unreachable,
                     "generic error classifies as .unreachable")

        let errorJSON = #"{"status":"ERROR","error":"Not logged in. Run agy login."}"#.data(using: .utf8)!
        if case .failure(let failure) = AgentAntigravityServer.limits(errorJSON, observed: Date()) {
            suite.expect(failure == .needsSignIn, "JSON error status classifies auth failures as .needsSignIn")
        } else {
            suite.expect(false, "error JSON should fail")
        }

        let msgJSON = #"{"status":"FAILED","message":"unknown flag: --json"}"#.data(using: .utf8)!
        if case .failure(let failure) = AgentAntigravityServer.limits(msgJSON, observed: Date()) {
            suite.expect(failure == .outdated, "JSON message field classifies outdated CLI as .outdated")
        } else {
            suite.expect(false, "message JSON should fail")
        }

        let emptyGroups = #"{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[]}}}"#.data(using: .utf8)!
        if case .failure(let failure) = AgentAntigravityServer.limits(emptyGroups, observed: Date()) {
            suite.expect(failure == .unreachable, "empty groups payload returns .unreachable")
        } else {
            suite.expect(false, "empty groups should fail")
        }
    }

    private static func serverWindowExpiryAndBackoff(_ suite: TestSuite) {
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        let limits = AgentLimits(provider: .antigravity, windows: [
            AgentLimitWindow(id: "antigravity.5h", kind: .session, minutes: 300, scope: nil,
                             usedPercent: 20, resetsAt: t0.addingTimeInterval(600)),
            AgentLimitWindow(id: "antigravity.weekly", kind: .weekly, minutes: 10_080, scope: nil,
                             usedPercent: 10, resetsAt: t0.addingTimeInterval(3600))
        ], observedAt: t0, source: .account)

        suite.expect(AgentAntigravityServer.current(nil, now: t0) == nil, "nil limits stay nil")
        suite.expect(AgentAntigravityServer.current(limits, now: t0.addingTimeInterval(300))?.windows.count == 2,
                     "both windows remain valid before reset")
        suite.expect(AgentAntigravityServer.current(limits, now: t0.addingTimeInterval(600))?.windows.count == 1,
                     "expired 5h window is dropped at its reset time")
        suite.expect(AgentAntigravityServer.current(limits, now: t0.addingTimeInterval(3600)) == nil,
                     "reading becomes nil once all windows have expired")

        let nominal = AgentLimits(provider: .antigravity, windows: [
            AgentLimitWindow(id: "ag-nom-5h", kind: .session, minutes: 300, scope: nil, usedPercent: 10, resetsAt: nil)
        ], observedAt: t0, source: .account)
        suite.expect(AgentAntigravityServer.current(nominal, now: t0.addingTimeInterval(300 * 60 - 1)) != nil
                        && AgentAntigravityServer.current(nominal, now: t0.addingTimeInterval(300 * 60)) == nil,
                     "window without resetsAt expires after nominal session duration")

        suite.expect(AgentAntigravityServer.interval(after: nil, pageVisible: true) == 60
                        && AgentAntigravityServer.interval(after: nil, pageVisible: false) == 300,
                     "success intervals match pageVisible/background cadence")
        suite.expect(AgentAntigravityServer.interval(after: .needsSignIn, pageVisible: true) == 1800
                        && AgentAntigravityServer.interval(after: .missing, pageVisible: true) == 1800
                        && AgentAntigravityServer.interval(after: .outdated, pageVisible: true) == 1800,
                     "settled failures back off to 30 minutes")
        suite.expect(AgentAntigravityServer.interval(after: .unreachable, repeated: 2, pageVisible: true) == 600
                        && AgentAntigravityServer.interval(after: .unreachable, repeated: 5, pageVisible: true) == 1800,
                     "unreachable backs off exponentially and caps at 30 minutes")
    }

    private static func serverDiscoveryAndEnvironment(_ suite: TestSuite) {
        let home = URL(fileURLWithPath: "/Users/test", isDirectory: true)
        let candidates = AgentAntigravityServer.candidates(home: home, searchPath: "/custom/bin:relative/bin:/a/../b")
        suite.expect(candidates.first?.path == "/Users/test/.local/bin/agy"
                        && candidates.contains { $0.path == "/opt/homebrew/bin/agy" }
                        && candidates.contains { $0.path == "/custom/bin/agy" }
                        && !candidates.contains { $0.path.contains("relative/bin") }
                        && !candidates.contains { $0.path == "/b/agy" },
                     "candidates include default, Homebrew, and clean absolute PATH entries")

        let certFile = FileManager.default.temporaryDirectory.appending(path: "agy-cert-\(UUID().uuidString).pem")
        try? Data("cert".utf8).write(to: certFile)
        defer { try? FileManager.default.removeItem(at: certFile) }

        let env = AgentAntigravityServer.environment([
            "PATH": "/usr/bin:.:relative/bin",
            "HTTPS_PROXY": "http://proxy:8080",
            "SSL_CERT_FILE": "relative.pem",
            "NODE_EXTRA_CA_CERTS": certFile.path,
            "ANTHROPIC_API_KEY": "secret",
            "SECRET_TOKEN": "secret"
        ], home: home, executable: URL(fileURLWithPath: "/Users/test/.local/bin/agy"))
        suite.expect(env["HOME"] == "/Users/test" && env["HTTPS_PROXY"] == "http://proxy:8080"
                        && env["SSL_CERT_FILE"] == nil && env["NODE_EXTRA_CA_CERTS"] == certFile.path
                        && env["NO_COLOR"] == "1" && env["ANTHROPIC_API_KEY"] == nil && env["SECRET_TOKEN"] == nil
                        && (env["PATH"]?.hasPrefix("/Users/test/.local/bin:") == true)
                        && !(env["PATH"]?.split(separator: ":").contains(".") ?? true),
                     "environment keeps only allowlisted variables, readable cert paths, and clean PATH")
    }

    private static func serverRequestExecution(_ suite: TestSuite) {
        let tempDir = FileManager.default.temporaryDirectory.appending(path: "antigravity-exec-\(UUID().uuidString)", directoryHint: .isDirectory)
        let binDir = tempDir.appending(path: ".local/bin", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true)
        chmod(tempDir.path, 0o755)
        chmod(tempDir.appending(path: ".local").path, 0o755)
        chmod(binDir.path, 0o755)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let script = binDir.appending(path: "agy")
        let body = """
        #!/bin/sh
        echo "spinner on stderr" >&2
        echo '{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini","buckets":[{"id":"g5h","window":"5h","remaining_fraction":0.8,"reset_time":null}]}]}}}'
        """
        try? body.write(to: script, atomically: true, encoding: .utf8)
        chmod(script.path, 0o755)

        let found = AgentAntigravityServer.executable(home: tempDir, searchPath: nil)
        suite.expect(found?.path == script.resolvingSymlinksInPath().path,
                     "executable finds valid 0755 agy binary in .local/bin")

        if let found {
            let result = AgentAntigravityServer.Request().run(found, home: tempDir, environment: [:])
            if case .success(let limits) = result {
                suite.expect(limits.windows.count == 1 && abs(limits.windows[0].usedPercent - 20) < 0.01,
                             "Request.run parses stdout JSON when stderr has preamble")
            } else {
                suite.expect(false, "Request.run should succeed on mock agy script")
            }

            // Stale proxy retry: script fails with proxyconnect when HTTPS_PROXY is set, succeeds without it.
            let proxyScript = binDir.appending(path: "agy-proxy-test")
            let proxyBody = """
            #!/bin/sh
            if [ -n "$HTTPS_PROXY" ]; then
              echo "Error: proxyconnect tcp: dial tcp 127.0.0.1:50028: connect: connection refused" >&2
              exit 1
            fi
            echo '{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini","buckets":[{"id":"g5h","window":"5h","remaining_fraction":0.9,"reset_time":null}]}]}}}'
            """
            try? proxyBody.write(to: proxyScript, atomically: true, encoding: .utf8)
            chmod(proxyScript.path, 0o755)
            let proxyResult = AgentAntigravityServer.Request().run(proxyScript, home: tempDir,
                                                                   environment: ["HTTPS_PROXY": "http://127.0.0.1:50028"])
            if case .success(let limits) = proxyResult {
                suite.expect(limits.windows.count == 1 && abs(limits.windows[0].usedPercent - 10) < 0.01,
                             "Request.run retries directly when an inherited proxy refuses connection")
            } else {
                suite.expect(false, "Request.run should recover from stale proxy")
            }

            // World-writable directory must be rejected (check resolved path != tempDir script).
            chmod(binDir.path, 0o777)
            let afterChmod = AgentAntigravityServer.executable(home: tempDir, searchPath: nil)
            suite.expect(afterChmod?.path != found.path,
                         "executable rejects binaries in world-writable directories")
            chmod(binDir.path, 0o755)
        }
    }

    private static func readerSQLiteSessions(_ suite: TestSuite) {
        suite.expect(AgentAntigravityReader.read(at: "/nonexistent/antigravity/db.db") == AgentAntigravityReader.Summary(),
                     "missing SQLite database returns empty summary")
        suite.expect(AgentAntigravityReader.projectName(from: "") == ""
                        && AgentAntigravityReader.projectName(from: "[]") == ""
                        && AgentAntigravityReader.projectName(from: "{bad") == ""
                        && AgentAntigravityReader.projectName(from: "[123]") == ""
                        && AgentAntigravityReader.projectName(from: "[\"/Users/test/plain-dir\"]") == "plain-dir",
                     "projectName handles empty, malformed, and plain-path workspace_uris safely")

        let tempDir = FileManager.default.temporaryDirectory.appending(path: "antigravity-test-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbPath = tempDir.appending(path: "conversation_summaries.db").path
        var db: OpaquePointer?
        guard sqlite3_open(dbPath, &db) == SQLITE_OK else {
            suite.expect(false, "failed to create temporary SQLite database")
            return
        }
        defer { sqlite3_close(db) }

        let schema = """
        CREATE TABLE conversation_summaries (
            conversation_id TEXT PRIMARY KEY,
            title TEXT NOT NULL DEFAULT "",
            last_modified_time TEXT NOT NULL,
            workspace_uris TEXT NOT NULL,
            status TEXT NOT NULL DEFAULT "",
            parent_conversation_id TEXT NOT NULL DEFAULT "",
            not_fully_idle INTEGER NOT NULL DEFAULT 0,
            killed INTEGER NOT NULL DEFAULT 0,
            last_user_input_time TEXT NOT NULL
        );
        """
        sqlite3_exec(db, schema, nil, nil, nil)
        let insert = """
        INSERT INTO conversation_summaries VALUES
        ('conv-running', 'Secret Title', '2026-12-09 11:00:00.000000+00:00', '["file:///Users/test/git/my-repo"]', 'CASCADE_RUN_STATUS_RUNNING', '', 1, 0, '2026-12-09 10:58:00.000000+00:00'),
        ('conv-not-idle', 'Active', '2026-12-09 11:00:02.000000+00:00', '["file:///Users/test/git/other-repo"]', 'CASCADE_RUN_STATUS_IDLE', '', 1, 0, '2026-12-09 10:59:00.000000+00:00'),
        ('conv-subagent', 'Subagent', '2026-12-09 11:00:10.000000+00:00', '["file:///Users/test/git/my-repo"]', 'CASCADE_RUN_STATUS_RUNNING', 'conv-running', 1, 0, '2026-12-09 10:59:00.000000+00:00'),
        ('conv-idle', 'Old', '2026-12-09 10:00:00.000000+00:00', '["file:///Users/test/git/other"]', 'CASCADE_RUN_STATUS_IDLE', '', 0, 0, '2026-12-09 09:55:00.000000+00:00'),
        ('conv-killed', 'Killed', '2026-12-09 11:00:05.000000+00:00', '["file:///Users/test/git/killed"]', 'CASCADE_RUN_STATUS_RUNNING', '', 1, 1, '2026-12-09 10:59:00.000000+00:00');
        """
        sqlite3_exec(db, insert, nil, nil, nil)

        let now = AgentTimestamp.parse("2026-12-09T11:01:00Z")!
        let summary = AgentAntigravityReader.read(at: dbPath, since: now.addingTimeInterval(-86_400), now: now)
        suite.expect(summary.live.count == 2 && summary.live.first?.id == "antigravity:conv-not-idle",
                     "running and not_fully_idle root conversations are reported sorted newest first")
        if let live = summary.live.last {
            suite.expect(live.id == "antigravity:conv-running"
                            && live.provider == .antigravity
                            && live.project == "my-repo"
                            && live.started == AgentTimestamp.parse("2026-12-09T10:58:00Z"),
                         "live session extracts project name and user input start time")
        }
        suite.expect(summary.lastActivity == AgentTimestamp.parse("2026-12-09T11:00:10Z"),
                     "lastActivity tracks newest modified timestamp within horizon")

        // Check modified(_:) picks up newer -wal file.
        let walURL = tempDir.appending(path: "conversation_summaries.db-wal")
        try? Data("wal".utf8).write(to: walURL)
        let future = Date().addingTimeInterval(60)
        try? FileManager.default.setAttributes([.modificationDate: future], ofItemAtPath: walURL.path)
        let mod = AgentAntigravityReader.modified(dbPath)
        suite.expect(mod != nil && abs((mod ?? .distantPast).timeIntervalSince(future)) < 2,
                     "modified(_:) tracks newer -wal timestamp")

        // Minimal schema resilience (missing optional columns).
        let minDBPath = tempDir.appending(path: "minimal.db").path
        var minDB: OpaquePointer?
        if sqlite3_open(minDBPath, &minDB) == SQLITE_OK {
            sqlite3_exec(minDB, "CREATE TABLE conversation_summaries (conversation_id TEXT, last_modified_time TEXT);", nil, nil, nil)
            sqlite3_exec(minDB, "INSERT INTO conversation_summaries VALUES ('c1', '2026-12-09T11:00:00Z');", nil, nil, nil)
            sqlite3_close(minDB)
            let minSummary = AgentAntigravityReader.read(at: minDBPath, since: now.addingTimeInterval(-86_400), now: now)
            suite.expect(minSummary.live.isEmpty && minSummary.lastActivity == AgentTimestamp.parse("2026-12-09T11:00:00Z"),
                         "minimal schema without optional columns still reads lastActivity safely")
        }
    }

    private static func supportAndPreferences(_ suite: TestSuite) {
        suite.expect(Defaults.registeredDefaults[DefaultsKey.notchAgentsAntigravity] as? Bool == true,
                     "Antigravity provider toggle defaults to true")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.notchAgentsAntigravity),
                     "Antigravity provider toggle is included in settings backup")
        suite.expect(AgentProvider.antigravity.reportsLimits,
                     "Antigravity reports quota limits")

        let domain = "com.vorssaint.tests.antigravity"
        let defaults = UserDefaults(suiteName: domain)!
        defaults.removePersistentDomain(forName: domain)
        defer { defaults.removePersistentDomain(forName: domain) }
        for (key, value) in Defaults.registeredDefaults where key.hasPrefix("notch") { defaults.set(value, forKey: key) }

        let emptySnapshot = AgentUsageSnapshot()
        let visibleWithDetection = NotchAgentSupport.pageProviders(snapshot: emptySnapshot, hasCodexAccounts: false,
                                                                   hasClaudeAccount: false, hasAntigravity: true, in: defaults)
        suite.expect(visibleWithDetection == [.antigravity],
                     "detected Antigravity appears on the AI page even before first usage")

        var limitsSnapshot = AgentUsageSnapshot()
        let now = Date(timeIntervalSince1970: 2_000_000)
        limitsSnapshot.limits[.antigravity] = AgentLimits(provider: .antigravity, windows: [
            AgentLimitWindow(id: "ag-5h", kind: .session, minutes: 300, scope: nil, usedPercent: 25, resetsAt: now.addingTimeInterval(600))
        ], observedAt: now, source: .account)
        suite.expect(NotchAgentSupport.pageProviders(snapshot: limitsSnapshot, hasCodexAccounts: false,
                                                     hasClaudeAccount: false, hasAntigravity: false, in: defaults) == [.antigravity],
                     "Antigravity appears on AI page when limits are present")

        let tiles = NotchAgentSupport.tiles(cards: NotchAgentCard.allCases, providers: [.antigravity], snapshot: emptySnapshot)
        suite.expect(tiles.map(\.card) == [.limits, .live],
                     "Antigravity-only page shows Limits and Live cards without empty spend/token charts")
        suite.expect(NotchAgentSupport.height(of: [tiles[0]]) == NotchAgentSupport.accountCardHeight,
                     "Antigravity limits card uses accountCardHeight for its status caption")

        let mixedUnmetered = NotchAgentSupport.tiles(cards: NotchAgentCard.allCases, providers: [.cursor, .antigravity], snapshot: emptySnapshot)
        suite.expect(mixedUnmetered.map(\.card) == [.limits, .live],
                     "Cursor + Antigravity without token data suppresses empty spend/token charts")

        // AgentUsageStore.snapshot merges antigravityLive and antigravityLastActivity.
        let store = AgentUsageStore()
        let agLive = AgentLiveSession(id: "ag:1", provider: .antigravity, started: now.addingTimeInterval(-120),
                                      lastActivity: now, model: "", project: "repo", tokens: AgentTokens(), cost: 0)
        let merged = store.snapshot(plans: [:], providers: [.claude, .antigravity], now: now,
                                    antigravityLive: [agLive], antigravityLastActivity: now)
        suite.expect(merged.seen.contains(.antigravity) && merged.live == [agLive] && merged.lastActivity[.antigravity] == now,
                     "AgentUsageStore.snapshot merges Antigravity live sessions and lastActivity")
        suite.expect(merged.hasPartialCost(.today),
                     "Antigravity-only activity without token records marks cost as partial")

        // stripReading mixes Claude + Antigravity cleanly.
        var mixedLive = merged
        mixedLive.live.append(AgentLiveSession(id: "claude:1", provider: .claude, started: now.addingTimeInterval(-60),
                                               lastActivity: now, model: "claude-opus-5-5", project: "repo",
                                               tokens: AgentTokens(input: 100, output: 50), cost: 1.25))
        suite.expect(NotchAgentSupport.stripReading(mixedLive, readout: .cost, display: .remaining, now: now) == "≥ " + AgentFormat.cost(1.25)
                        && NotchAgentSupport.stripReading(mixedLive, readout: .tokens, display: .remaining, now: now) == "≥ " + AgentFormat.tokens(50),
                     "stripReading treats Antigravity as unmetered alongside Claude")

        defaults.set(false, forKey: DefaultsKey.notchAgentsAntigravity)
        suite.expect(!NotchAgentSupport.providers(in: defaults).contains(.antigravity)
                        && NotchAgentSupport.pageProviders(snapshot: limitsSnapshot, hasCodexAccounts: false,
                                                           hasClaudeAccount: false, hasAntigravity: true, in: defaults).isEmpty,
                     "disabling Antigravity removes it from active and page providers")
    }
}
