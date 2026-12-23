// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation
import SQLite3

enum AgentAntigravityServerTests {
    enum NotchAgentSupport {
        static let defaultLimitThreshold = 80.0
        static func limitThreshold() -> Double? { defaultLimitThreshold }
        static var used = true
        static func limitsInUse(pageShown: Bool) -> Bool { used || pageShown }
    }

    class Fixture {
        var running = true
        var paused = false
        var online = true
        var providers: [AgentProvider] = [.antigravity]
        var pageVisible = false
        var antigravityAccountRequest: AgentAntigravityServer.Request?
        var antigravityAccountAttempted = Date.distantPast
        var antigravityAccountFailure: AgentAntigravityServer.Failure?
        var antigravityAccountUnreachable = 0
        var claudeAccountUnreachable = 0
        var antigravityAccountLimits: AgentLimits?
        var home = FileManager.default.temporaryDirectory
        var enabled: Set<AgentProvider> = [.antigravity]
        let store = AgentUsageStore()
        var previousLimits: [AgentProvider: AgentLimits] = [:]
        var warned: [String: (provider: AgentProvider, window: AgentLimitWindow)] = [:]
        var clock = Date.distantPast
        var events: [String] = []

        func report(_ event: AgentUsageEvent) {
            let time = ISO8601DateFormatter().string(from: clock)
            switch event {
            case .limitWarning(_, let window): events.append("warning \(window.id) \(time)")
            case .limitReset(_, let window): events.append("reset \(window.id) \(time)")
            default: events.append("other \(time)")
            }
        }
    }

    static func run(_ suite: TestSuite) {
        parsing(suite)
        checks(suite)
        alerts(suite)
        processRunner(suite)
        discovery(suite)
        workspaceLookup(suite)
        stepUsage(suite)
        iconTemplate(suite)
    }

    private static func parsing(_ suite: TestSuite) {
        let now = AgentTimestamp.parse("2026-11-15T10:00:00Z")!
        let sample: [String: Any] = [
            "status": "SUCCESS",
            "command": [
                "name": "usage",
                "data": [
                    "groups": [
                        [
                            "name": "Claude and GPT models",
                            "buckets": [
                                [
                                    "id": "3p-weekly",
                                    "window": "weekly",
                                    "remaining_fraction": 0,
                                    "reset_time": "2026-11-19T13:49:36Z"
                                ],
                                [
                                    "id": "3p-5h",
                                    "window": "5h",
                                    "disabled": true,
                                    "remaining_fraction": 1
                                ]
                            ]
                        ],
                        [
                            "name": "Gemini Models",
                            "buckets": [
                                [
                                    "id": "gemini-weekly",
                                    "window": "weekly",
                                    "remaining_fraction": 0.98,
                                    "reset_time": "2026-11-21T06:26:21Z"
                                ],
                                [
                                    "id": "gemini-5h",
                                    "window": "5h",
                                    "remaining_fraction": 0.95,
                                    "reset_time": "2026-11-15T11:46:12Z"
                                ]
                            ]
                        ],
                        [
                            "name": "Gemini 4 Argon",
                            "buckets": [
                                [
                                    "id": "gemini-argon-wtu-weekly",
                                    "window": "weekly",
                                    "remaining_fraction": 1,
                                    "reset_time": "2026-11-22T06:47:37Z"
                                ],
                                [
                                    "id": "expired-bucket",
                                    "window": "weekly",
                                    "remaining_fraction": 0.5,
                                    "reset_time": "2026-11-15T09:00:00Z"
                                ]
                            ]
                        ]
                    ]
                ]
            ]
        ]

        let limits = AgentAntigravityServer.limits(sample, observed: now)
        suite.expect(limits?.provider == .antigravity && limits?.source == .account && limits?.observedAt == now,
                     "parsed Antigravity limits carry account source and observation time")
        suite.expect(limits?.windows.map(\.id) == [
            "antigravity.gemini-weekly",
            "antigravity.gemini-5h",
            "antigravity.3p-weekly",
            "antigravity.gemini-argon-wtu-weekly"
        ], "primary Gemini pool sorts first, disabled buckets and expired windows are excluded")
        suite.expect(limits?.windows.prefix(2).allSatisfy { $0.scope == nil } == true
                        && limits?.windows[2].scope == "Claude/GPT"
                        && limits?.windows[3].scope == "Gemini 4 Argon",
                     "primary pool leaves scope nil for limit focus while secondary pools keep distinct scopes")
        suite.expectClose(limits?.windows[0].usedPercent ?? -1, 2.0,
                          "remaining_fraction maps to usedPercent", tol: 0.0001)
        suite.expectClose(limits?.windows[1].usedPercent ?? -1, 5.0,
                          "session remaining_fraction maps to usedPercent", tol: 0.0001)
        suite.expect(limits?.windows[2].usedPercent == 100 && limits?.windows[3].usedPercent == 0,
                     "zero and full remaining fractions clamp cleanly to 100 and 0 percent used")

        // agy 1.5.20 reports a pool that has not been used yet with the Unix epoch as its reset time
        let untouchedSample: [String: Any] = [
            "status": "SUCCESS",
            "command": [
                "name": "usage",
                "data": [
                    "groups": [
                        [
                            "name": "Gemini Models",
                            "buckets": [
                                [
                                    "id": "gemini-5h",
                                    "window": "5h",
                                    "remaining_fraction": 0.83,
                                    "reset_time": "2026-11-15T11:46:12Z"
                                ]
                            ]
                        ],
                        [
                            "name": "Claude and GPT models",
                            "buckets": [
                                [
                                    "id": "3p-weekly",
                                    "window": "weekly",
                                    "remaining_fraction": 1,
                                    "reset_time": "1970-01-01T00:00:00Z"
                                ],
                                [
                                    "id": "3p-5h",
                                    "window": "5h",
                                    "remaining_fraction": 1,
                                    "reset_time": "1970-01-01T00:00:00Z"
                                ],
                                [
                                    "id": "3p-5h-omitted",
                                    "window": "5h",
                                    "remaining_fraction": 1
                                ],
                                [
                                    "id": "stale-5h",
                                    "window": "5h",
                                    "remaining_fraction": 0.4,
                                    "reset_time": "2026-11-15T09:00:00Z"
                                ]
                            ]
                        ]
                    ]
                ]
            ]
        ]
        let untouched = AgentAntigravityServer.limits(untouchedSample, observed: now)
        let untouchedPool = untouched?.windows.filter { $0.scope == "Claude/GPT" } ?? []
        suite.expect(untouchedPool.map(\.id) == ["antigravity.3p-weekly", "antigravity.3p-5h", "antigravity.3p-5h-omitted"]
                        && untouchedPool.allSatisfy { $0.usedPercent == 0 && $0.resetsAt == nil },
                     "an unused pool with an epoch or omitted reset shows zero use without a reset time")
        suite.expect(untouched?.windows.contains(where: { $0.id == "antigravity.stale-5h" }) == false,
                     "a real reset time in the past still drops the stale window")

        let exhaustedSample: [String: Any] = [
            "status": "SUCCESS",
            "command": ["name": "usage", "data": ["groups": [[
                "name": "Gemini Models",
                "buckets": [
                    ["id": "gemini-5h", "window": "5h", "remaining_fraction": 0,
                     "reset_time": "2026-11-15T11:46:12Z"],
                    ["id": "gemini-credits", "window": "weekly", "remaining_amount": 3,
                     "reset_time": "2026-11-15T11:46:12Z"],
                    ["id": "gemini-weekly", "window": "weekly", "remaining_fraction": "full",
                     "reset_time": "2026-11-15T11:46:12Z"]
                ]
            ]]]]
        ]
        let exhausted = AgentAntigravityServer.limits(exhaustedSample, observed: now)
        suite.expect(exhausted?.windows.map(\.id) == ["antigravity.gemini-5h"]
                        && exhausted?.windows.first?.usedPercent == 100,
                     "an explicit zero fraction shows fully used; an amount-only bucket and a malformed fraction are skipped")
        suite.expect(AgentAntigravityServer.current(untouched, now: now.addingTimeInterval(60))?
                        .windows.filter { $0.scope == "Claude/GPT" }.count == 3,
                     "an unused pool survives the next refresh check instead of expiring at once")

        // Oversized hour/day counts that fit in Int but overflow minutes must not trap
        let overflowSample: [String: Any] = [
            "status": "SUCCESS",
            "command": [
                "name": "usage",
                "data": [
                    "groups": [
                        [
                            "name": "Gemini Models",
                            "buckets": [
                                [
                                    "id": "huge-hours",
                                    "window": "\(Int.max / 60 + 1)h",
                                    "remaining_fraction": 0.5
                                ],
                                [
                                    "id": "max-hours",
                                    "window": "\(Int.max)h",
                                    "remaining_fraction": 0.25
                                ],
                                [
                                    "id": "huge-days",
                                    "window": "\(Int.max / 1440 + 1)d",
                                    "remaining_fraction": 0.75
                                ],
                                [
                                    "id": "max-days",
                                    "window": "\(Int.max)d",
                                    "remaining_fraction": 0.1
                                ],
                                [
                                    "id": "valid-5h",
                                    "window": "5h",
                                    "remaining_fraction": 0.8
                                ]
                            ]
                        ]
                    ]
                ]
            ]
        ]
        let overflowLimits = AgentAntigravityServer.limits(overflowSample, observed: now)
        suite.expect(overflowLimits?.windows.count == 5
                        && overflowLimits?.windows.prefix(4).allSatisfy { $0.kind == .other && $0.minutes == nil } == true
                        && overflowLimits?.windows.last?.id == "antigravity.valid-5h"
                        && overflowLimits?.windows.last?.kind == .session
                        && overflowLimits?.windows.last?.minutes == 300,
                     "oversized hour and day windows drop their duration instead of overflowing and preserve sibling readings")

        let afterSession = AgentTimestamp.parse("2026-11-15T12:00:00Z")!
        suite.expect(AgentAntigravityServer.current(limits, now: afterSession)?.windows.contains(where: { $0.id == "antigravity.gemini-5h" }) == false
                        && AgentAntigravityServer.current(limits, now: AgentTimestamp.parse("2026-11-23T00:00:00Z")!) == nil,
                     "expired Antigravity windows drop independently without inventing zero usage")

        suite.expect(AgentAntigravityServer.parseVersion("1.5.9\n").map { $0 == (1, 5, 9) } == true
                        && AgentAntigravityServer.parseVersion("agy v1.1.11-beta.1").map { $0 == (1, 1, 11) } == true
                        && !AgentAntigravityServer.supportsUsageCommand(Data("1.1.10\n".utf8))
                        && !AgentAntigravityServer.supportsUsageCommand(Data("unknown".utf8))
                        && AgentAntigravityServer.supportsUsageCommand(Data("1.1.11\n".utf8))
                        && AgentAntigravityServer.supportsUsageCommand(Data("1.5.9\n".utf8)),
                     "version gating requires agy >= 1.1.11 before issuing /usage")

        suite.expect(AgentAntigravityServer.interval(after: nil, pageVisible: true) == 60
                        && AgentAntigravityServer.interval(after: nil, pageVisible: false) == 300
                        && [0, 1, 2, 3, 4, 9].map { AgentAntigravityServer.interval(after: .unreachable, repeated: $0, pageVisible: true) }
                            == [300, 300, 600, 1_200, 1_800, 1_800]
                        && [AgentAntigravityServer.Failure.missing, .needsSignIn, .outdated].allSatisfy {
                            AgentAntigravityServer.interval(after: $0, pageVisible: true) == 1_800 },
                     "Antigravity polling matches the minute visible, five-minute background, and exponential failure schedule")

        // stderr shares the pipe: agy's Go log lines, some with braces, can
        // come before the one-line JSON result.
        let result = #"{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-5h","window":"5h","remaining_fraction":0.5,"reset_time":"2026-11-15T11:46:12Z"}]}]}}}"#
        let noisy = "I1115 16:18:16.873900 51 server.go:2543] Starting language server {pid: 10517}\n"
            + "E1115 16:18:16.874020 51 server.go:2457] crash reporter: {dir: unset}\n" + result + "\n"
        let parsed = AgentAntigravityServer.parseUsageResult(Data(noisy.utf8), status: 0, observed: now)
        suite.expect((try? parsed.get().windows.map(\.id)) == ["antigravity.gemini-5h"],
                     "log lines with braces before the JSON result do not hide the usage reading")
    }

    private static func checks(_ suite: TestSuite) {
        defer { NotchAgentSupport.used = true }
        let host = Host()
        var now = Date(timeIntervalSince1970: 2_000_000)
        func wait() -> TimeInterval {
            (1...180).map { TimeInterval($0) * 60 }.first { host.antigravityLimitsDue(at: now + $0, pageShows: false) } ?? -1
        }
        var waits: [TimeInterval] = []
        for _ in 0..<5 {
            host.antigravityAccountAttempted = now
            host.noteAntigravityCheck(.unreachable)
            waits.append(wait())
            now += waits.last ?? 0
        }
        suite.expect(waits == [300, 600, 1_200, 1_800, 1_800],
                     "failing Antigravity CLI checks back off down to half an hour")

        host.antigravityAccountAttempted = now
        host.noteAntigravityCheck(.unreachable)
        host.networkChanged(online: false)
        let offline = !host.antigravityLimitsDue(at: now + 86_400, pageShows: true)
        host.networkChanged(online: true)
        suite.expect(offline && wait() == 300,
                     "Antigravity CLI is not polled offline and resets backoff when back online")

        NotchAgentSupport.used = false
        let unused = !host.antigravityLimitsDue(at: now + 86_400, pageShows: false)
        let shown = host.antigravityLimitsDue(at: now + 86_400, pageShows: true)
        host.pageVisible = true
        suite.expect(unused && shown && host.antigravityLimitsDue(at: now + 86_400, pageShows: false),
                     "Antigravity CLI runs only when limits are shown or alerted on")
    }

    private static func alerts(_ suite: TestSuite) {
        let host = Host()
        host.store.reportsTransitions = true
        let t0 = AgentTimestamp.parse("2026-11-15T09:00:00Z")!
        let t1 = AgentTimestamp.parse("2026-11-15T10:00:00Z")!
        let r5h = "2026-11-15T13:00:00Z"
        let r7d = "2026-11-21T06:26:21Z"
        func reading(sessionUsed: Double, at observed: Date) -> AgentLimits {
            AgentLimits(
                provider: .antigravity,
                windows: [
                    AgentLimitWindow(id: "antigravity.gemini-5h", kind: .session, minutes: 300, scope: nil,
                                     usedPercent: sessionUsed, resetsAt: AgentTimestamp.parse(r5h)),
                    AgentLimitWindow(id: "antigravity.gemini-weekly", kind: .weekly, minutes: 10_080, scope: nil,
                                     usedPercent: 10, resetsAt: AgentTimestamp.parse(r7d))
                ],
                observedAt: observed, source: .account
            )
        }
        host.clock = t0
        host.antigravityAccountLimits = reading(sessionUsed: 20, at: t0)
        host.refreshStoredAntigravityLimits(now: t0)
        host.checkLimits()
        host.clock = t1
        host.antigravityAccountLimits = reading(sessionUsed: 85, at: t1)
        host.refreshStoredAntigravityLimits(now: t1)
        host.checkLimits()
        let tReset = AgentTimestamp.parse("2026-11-15T13:05:00Z")!
        host.clock = tReset
        host.refreshStoredAntigravityLimits(now: tReset)
        host.reportRenewals(now: tReset)
        suite.expect(host.events == [
            "warning antigravity.gemini-5h 2026-11-15T10:00:00Z",
            "reset antigravity.gemini-5h 2026-11-15T13:05:00Z"
        ], "Antigravity limits feed the shared threshold warning and renewal notifications")
    }

    private static func processRunner(_ suite: TestSuite) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "vorssaint-agy-server-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let marker = folder.appending(path: "prompt-invoked")
            let tool = folder.appending(path: "agy")
            let script = """
            #!/bin/sh
            if [ "$1" = "--version" ]; then
              if [ "$FAKE_MODE" = "old" ]; then
                echo "1.1.10"
              elif [ "$FAKE_MODE" = "badver" ]; then
                echo "dev"
              else
                echo "1.5.9"
              fi
              exit 0
            fi
            touch "\(marker.path)"
            case "$FAKE_MODE" in
              ok)
                cat <<'JSON'
            {"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-5h","window":"5h","remaining_fraction":0.75,"reset_time":"2099-01-01T00:00:00Z"}]}]}}}
            JSON
                exit 0
                ;;
              signedOut)
                echo '{"status":"ERROR","message":"User must sign in before running /usage"}'
                exit 1
                ;;
              authWord)
                echo '{"status":"ERROR","message":"re-auth required for CLI"}'
                exit 1
                ;;
              authority)
                echo '{"status":"ERROR","message":"certificate authority check failed"}'
                exit 1
                ;;
              silent)
                sleep 10
                exit 0
                ;;
              *)
                echo "network timeout" >&2
                exit 1
                ;;
            esac
            """
            try Data(script.utf8).write(to: tool)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)

            func run(_ mode: String, timeout: TimeInterval = 2) -> Result<AgentLimits, AgentAntigravityServer.Failure> {
                AgentAntigravityServer.Request().run(
                    tool, home: folder,
                    environment: ["PATH": "/usr/bin:/bin", "HOME": folder.path, "FAKE_MODE": mode],
                    timeout: timeout
                )
            }

            let ok = run("ok")
            suite.expect((try? ok.get().windows.first?.usedPercent) == 25,
                         "valid agy 1.5.9 /usage JSON produces Antigravity limit windows")

            try? FileManager.default.removeItem(at: marker)
            let oldResult = run("old")
            let badVerResult = run("badver")
            suite.expect(oldResult == .failure(.outdated) && badVerResult == .failure(.outdated)
                            && !FileManager.default.fileExists(atPath: marker.path),
                         "outdated or unparseable agy versions fail cleanly without ever invoking /usage")

            suite.expect(run("signedOut") == .failure(.needsSignIn)
                            && run("authWord") == .failure(.needsSignIn)
                            && run("authority") == .failure(.unreachable)
                            && run("fail") == .failure(.unreachable),
                         "signed-out, auth-token, authority-error, and unreachable agy invocations return distinct failure states")

            let cancelReq = AgentAntigravityServer.Request()
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { cancelReq.cancel() }
            let start = Date()
            let cancelled = cancelReq.run(tool, home: folder,
                                          environment: ["PATH": "/usr/bin:/bin", "HOME": folder.path, "FAKE_MODE": "silent"],
                                          timeout: 10)
            suite.expect(cancelled == .failure(.unreachable) && Date().timeIntervalSince(start) < 4,
                         "cancelling an in-flight agy check terminates it promptly")

            let versionCountFile = folder.appending(path: "version-count")
            let cachedTool = folder.appending(path: "agy-cached")
            let cachedScript = """
            #!/bin/sh
            if [ "$1" = "--version" ]; then
              echo x >> "\(versionCountFile.path)"
              echo "1.5.31"
              exit 0
            fi
            echo '{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-5h","window":"5h","remaining_fraction":0.8,"reset_time":"2099-01-01T00:00:00Z"}]}]}}}'
            """
            try Data(cachedScript.utf8).write(to: cachedTool)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cachedTool.path)
            let cache = AgentAntigravityServer.VersionCache()
            let firstCached = AgentAntigravityServer.Request().run(
                cachedTool, home: folder, environment: ["PATH": "/usr/bin:/bin", "HOME": folder.path],
                timeout: 2, versionCache: cache
            )
            let secondCached = AgentAntigravityServer.Request().run(
                cachedTool, home: folder, environment: ["PATH": "/usr/bin:/bin", "HOME": folder.path],
                timeout: 2, versionCache: cache
            )
            let countBeforeUpdate = (try? String(contentsOf: versionCountFile, encoding: .utf8))?
                .split(separator: "\n").count ?? 0
            try Data((cachedScript + "\n# updated\n").utf8).write(to: cachedTool)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cachedTool.path)
            let thirdCached = AgentAntigravityServer.Request().run(
                cachedTool, home: folder, environment: ["PATH": "/usr/bin:/bin", "HOME": folder.path],
                timeout: 2, versionCache: cache
            )
            let countAfterUpdate = (try? String(contentsOf: versionCountFile, encoding: .utf8))?
                .split(separator: "\n").count ?? 0
            suite.expect((try? firstCached.get().windows.count) == 1
                            && (try? secondCached.get().windows.count) == 1
                            && (try? thirdCached.get().windows.count) == 1
                            && countBeforeUpdate == 1 && countAfterUpdate == 2,
                         "VersionCache avoids re-spawning --version until the agy binary changes")
        } catch {
            suite.expect(false, "Antigravity CLI runner fixture: \(error)")
        }
    }

    private static func discovery(_ suite: TestSuite) {
        let home = FileManager.default.temporaryDirectory.appending(path: "vorssaint-agy-discovery-\(UUID())")
        defer { try? FileManager.default.removeItem(at: home) }
        do {
            for rel in [".local/bin/agy", ".antigravity/bin/agy", ".gemini/bin/agy"] {
                let file = home.appending(path: rel)
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data("#!/bin/sh\nexit 0\n".utf8).write(to: file)
                try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
            }
            let found = AgentAntigravityServer.candidates(home: home).map(\.path)
                .filter { $0.hasPrefix(home.path + "/") && FileManager.default.isExecutableFile(atPath: $0) }
                .map { String($0.dropFirst(home.path.count + 1)) }
            suite.expect(found == [".local/bin/agy", ".antigravity/bin/agy", ".gemini/bin/agy"],
                         "Antigravity CLI discovery prefers the standalone CLI over the app's ~/.gemini/bin copy")

            let allPaths = AgentAntigravityServer.candidates(home: home).map(\.path)
            let brewIndex = allPaths.firstIndex(of: "/opt/homebrew/bin/agy")
            let geminiIndex = allPaths.firstIndex(of: home.appending(path: ".gemini/bin/agy").path)
            suite.expect(brewIndex != nil && geminiIndex != nil && brewIndex! < geminiIndex!,
                         "Homebrew agy is preferred ahead of the app's bundled ~/.gemini/bin copy")

            // World-writable directories or binaries are rejected.
            let unsafeHome = FileManager.default.temporaryDirectory.appending(path: "vorssaint-agy-unsafe-\(UUID())")
            defer { try? FileManager.default.removeItem(at: unsafeHome) }
            let unsafeDir = unsafeHome.appending(path: ".local/bin")
            let unsafeTool = unsafeDir.appending(path: "agy")
            try FileManager.default.createDirectory(at: unsafeDir, withIntermediateDirectories: true)
            try Data("#!/bin/sh\nexit 0\n".utf8).write(to: unsafeTool)
            try FileManager.default.setAttributes([.posixPermissions: 0o777], ofItemAtPath: unsafeTool.path)
            suite.expect(AgentAntigravityServer.executable(home: unsafeHome, searchPath: nil)?.path != unsafeTool.path,
                         "world-writable agy binaries are rejected")

            let env = AgentAntigravityServer.environment(
                ["PATH": "/usr/bin", "AGY_ACCOUNT": "override", "GEMINI_API_KEY": "secret", "HTTPS_PROXY": "http://proxy"],
                executable: home.appending(path: ".local/bin/agy"), home: home
            )
            suite.expect(env["AGY_ACCOUNT"] == nil && env["GEMINI_API_KEY"] == nil && env["HTTPS_PROXY"] == "http://proxy",
                         "inherited AGY_* and GEMINI_* overrides are stripped while network settings remain")
        } catch {
            suite.expect(false, "Antigravity discovery fixture: \(error)")
        }
    }

    private static func workspaceLookup(_ suite: TestSuite) {
        let base = FileManager.default.temporaryDirectory.appending(path: "vorssaint-agy-ws-\(UUID())")
        defer { try? FileManager.default.removeItem(at: base) }
        do {
            let brain = base.appending(path: "brain", directoryHint: .isDirectory)
            let logsDir = brain.appending(path: "conv-abc/.system_generated/logs", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: logsDir, withIntermediateDirectories: true)
            let transcript = logsDir.appending(path: "transcript.jsonl")
            try Data().write(to: transcript)

            let dbPath = base.appending(path: "conversation_summaries.db").path
            var db: OpaquePointer?
            guard sqlite3_open_v2(dbPath, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK else {
                suite.expect(false, "could not create temporary conversation_summaries.db")
                return
            }
            // agy keeps the database in WAL mode and removes the -wal and -shm
            // files when it exits. Apple's SQLite keeps them, so remove them here.
            let setupSQL = """
                PRAGMA journal_mode = WAL;
                CREATE TABLE conversation_summaries (
                    conversation_id TEXT PRIMARY KEY,
                    workspace_uris TEXT NOT NULL
                );
                INSERT INTO conversation_summaries (conversation_id, workspace_uris)
                VALUES ('conv-abc', '["file:///Users/example/Personal%20Projects"]');
                INSERT INTO conversation_summaries (conversation_id, workspace_uris)
                VALUES ('conv-empty', '[]');
                """
            let rc = sqlite3_exec(db, setupSQL, nil, nil, nil)
            sqlite3_close(db)
            guard rc == SQLITE_OK else {
                suite.expect(false, "could not seed temporary conversation_summaries.db")
                return
            }
            try? FileManager.default.removeItem(atPath: dbPath + "-wal")
            try? FileManager.default.removeItem(atPath: dbPath + "-shm")

            let roots = [AgentLogRoot(provider: .antigravity, url: brain)]
            let cursor = AgentLogCursor(path: transcript.path, provider: .antigravity, roots: roots)
            suite.expect(cursor.state.project == "Personal Projects" && cursor.state.namedWorkspace,
                         "Antigravity cursor adopts workspace folder name from sibling conversation_summaries.db")

            let emptyTranscript = brain.appending(path: "conv-empty/.system_generated/logs/transcript.jsonl")
            let emptyCursor = AgentLogCursor(path: emptyTranscript.path, provider: .antigravity, roots: roots)
            suite.expect(emptyCursor.state.project.isEmpty && !emptyCursor.state.namedWorkspace,
                         "empty workspace_uris in conversation_summaries.db leaves project empty")
        } catch {
            suite.expect(false, "Antigravity workspace lookup fixture: \(error)")
        }
    }

    private static func stepUsage(_ suite: TestSuite) {
        func varint(_ value: UInt64) -> [UInt8] {
            value < 0x80 ? [UInt8(value)] : [UInt8(value & 0x7F) | 0x80] + varint(value >> 7)
        }
        func number(_ field: UInt64, _ value: UInt64) -> [UInt8] { varint(field << 3) + varint(value) }
        func bytes(_ field: UInt64, _ value: [UInt8]) -> [UInt8] { varint(field << 3 | 2) + varint(UInt64(value.count)) + value }
        func step(_ usage: [UInt8]) -> Data { Data(bytes(1, number(1, 1_787_000_000)) + bytes(9, usage) + number(3, 2)) }
        let counters = number(1, 1298) + number(2, 2690) + number(3, 195) + number(5, 10_985) + number(6, 3)
            + bytes(7, Array("example".utf8)) + number(9, 127) + number(10, 68)
        let expected = AgentTokens(input: 2690, cacheRead: 10_985, output: 195)
        func read(_ data: Data) -> AgentTokens? { AntigravityStepUsage.tokens(in: data) }
        suite.expect(read(step(counters)) == expected, "a step's own counters are read")
        let refused: [(String, Data)] = [
            ("no counters", step(number(1, 1298))), ("no usage", Data(number(3, 2))), ("nothing", Data()),
            ("a cut message", step(counters).dropLast(3)), ("two usages", step(counters) + step(counters)),
            ("a repeated counter", step(counters + number(2, 1))), ("an unknown counter", step(counters + number(4, 7))),
            ("an oversized counter", step(number(2, 1_000_000_001))), ("an overflowing counter", step(number(2, .max))),
            ("a varint too long", step([0x10] + [UInt8](repeating: 0xFF, count: 10))),
            ("a length past the end", Data([0x4A, 0xFF, 0xFF, 0xFF, 0xFF, 0x0F])),
            ("a counter that is not a number", step(bytes(2, [1]))),
            ("an output its parts do not add up to", step(number(2, 10) + number(3, 5) + number(9, 1) + number(10, 1)))
        ]
        for (name, data) in refused { suite.expect(read(data) == nil, "\(name) leaves a step's usage unknown") }

        let base = FileManager.default.temporaryDirectory.appending(path: "vorssaint-agy-steps-\(UUID())")
        defer { try? FileManager.default.removeItem(at: base) }
        let transcript = base.appending(path: "brain/conv-abc/.system_generated/logs/transcript.jsonl").path
        let path = AntigravityStepUsage.databasePath(for: transcript)
        suite.expect(path == base.appending(path: "conversations/conv-abc.db").path
                        && AntigravityStepUsage.databasePath(for: "/tmp/other/transcript.jsonl") == nil,
                     "a transcript names its conversation's database")
        func response(_ index: Int, tokens: String = "") -> Data {
            Data(#"{"step_index":\#(index),"type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-08-27T10:00:0\#(index)Z"\#(tokens)}"#.utf8)
        }
        func usage(_ line: Data) -> AgentUsageRecord? {
            var state = AgentLogState(session: "conv-abc")
            let reader = AntigravityReader(steps: AntigravityStepUsage(transcript: transcript))
            for case .usage(_, let record, _) in reader.parse(line, state: &state, now: Date()) { return record }
            return nil
        }
        suite.expect(usage(response(1))?.tokens.total == 0, "a missing database leaves the usage unknown")
        do {
            try FileManager.default.createDirectory(at: base.appending(path: "conversations"), withIntermediateDirectories: true)
        } catch {
            suite.expect(false, "Antigravity step fixture: \(error)")
            return
        }
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        let blob = step(counters).map { String(format: "%02x", $0) }.joined()
        // Left open in its write-ahead log, as while Antigravity runs.
        guard let path, sqlite3_open_v2(path, &database, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK,
              sqlite3_exec(database, """
                PRAGMA journal_mode=WAL;
                CREATE TABLE steps (idx integer PRIMARY KEY, step_type integer NOT NULL, metadata blob);
                INSERT INTO steps VALUES (1, 15, x'\(blob)'), (2, 14, x'\(blob)'), (3, 15, NULL);
                """, nil, nil, nil) == SQLITE_OK else {
            suite.expect(false, "the Antigravity step fixture creates a database")
            return
        }
        suite.expect(usage(response(1))?.tokens == expected && usage(response(1))?.cost == nil,
                     "a response without counters takes its own step's, and a model without a price stays unpriced")
        suite.expect(usage(response(1, tokens: #","input_tokens":5,"output_tokens":6"#))?.tokens == AgentTokens(input: 5, output: 6),
                     "a transcript's own counters come first")
        suite.expect([2, 3, 4].allSatisfy { usage(response($0))?.tokens.total == 0 },
                     "another kind of step, one without a description and a missing one stay unknown")

        // The system's SQLite leaves the log behind; others remove it.
        sqlite3_close(database)
        database = nil
        for suffix in ["-wal", "-shm"] { try? FileManager.default.removeItem(atPath: path + suffix) }
        suite.expect(!FileManager.default.fileExists(atPath: path + "-wal") && usage(response(1))?.tokens == expected
                        && !FileManager.default.fileExists(atPath: path + "-wal"),
                     "a finished conversation's closed database is read without leaving a file beside it")
        do {
            try FileManager.default.createDirectory(at: URL(fileURLWithPath: transcript).deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try (response(1) + Data("\n".utf8)).write(to: URL(fileURLWithPath: transcript))
        } catch {
            suite.expect(false, "Antigravity transcript fixture: \(error)")
        }
        let host = AgentUsageReadTests.Host()
        host.watchedRoots = [AgentLogRoot(provider: .antigravity, url: base.appending(path: "brain", directoryHint: .isDirectory))]
        host.read(transcript, provider: .antigravity)
        suite.expect(host.store.records.map(\.tokens) == [expected], "reading a transcript looks up its missing counters")
    }

    private static func iconTemplate(_ suite: TestSuite) {
        func makeIcon(drawForeground: Bool) -> NSImage {
            let image = NSImage(size: NSSize(width: 64, height: 64))
            image.lockFocus()
            NSColor.white.setFill()
            NSRect(x: 4, y: 4, width: 56, height: 56).fill()
            if drawForeground {
                NSColor(srgbRed: 0.26, green: 0.52, blue: 0.96, alpha: 1).setFill()
                NSRect(x: 20, y: 18, width: 24, height: 28).fill()
            }
            image.unlockFocus()
            return image
        }
        let extracted = AgentMarks.extractLightBackgroundTemplate(from: makeIcon(drawForeground: true), renderSize: 64)
        let empty = AgentMarks.extractLightBackgroundTemplate(from: makeIcon(drawForeground: false), renderSize: 64)
        suite.expect(extracted?.isTemplate == true && (extracted?.size.width ?? 0) > 0 && empty == nil,
                     "Antigravity light-squircle icon extracts into a monochrome template and ignores blank icons")
    }
}
