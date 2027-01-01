// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Codex account reads and banked resets, executable discovery, and whole
/// conversations with a stand-in server.
enum AgentCodexResetTests {
    static func run(_ suite: TestSuite) {
        answers(suite)
        activityAnswers(suite)
        activityWindow(suite)
        profileStreak(suite)
        discovery(suite)
        profileDiscovery(suite)
        conversations(suite)
    }

    private static func json(_ text: String) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] ?? [:]
    }

    // MARK: Answers

    private static func answers(_ suite: TestSuite) {
        let now = Date(timeIntervalSince1970: 1_790_629_708)
        // Shaped like a real answer, with the account left out.
        let read = json("""
        {"ordinaryUsageAllowed":true,
         "rateLimits":{"limitId":"codex","primary":{"usedPercent":89,"windowDurationMins":10080,"resetsAt":1791046700},"secondary":null},
         "rateLimitsByLimitId":{
           "codex":{"limitId":"codex","primary":{"usedPercent":89,"windowDurationMins":10080,"resetsAt":1791046700},
                    "secondary":{"usedPercent":12,"windowDurationMins":300,"resetsAt":1790640000}},
           "codex_other":{"limitId":"codex_other","primary":{"usedPercent":99,"windowDurationMins":10080}}},
         "rateLimitResetCredits":{"availableCount":3,"credits":[
           {"id":"late","resetType":"codexRateLimits","status":"available","grantedAt":1790109494,"expiresAt":1792701494,
            "title":"Full reset","description":"One free reset."},
           {"id":"soon","resetType":"codexRateLimits","status":"available","grantedAt":1788581960,"expiresAt":1791173960},
           {"id":"spent","status":"redeemed","expiresAt":1792701494},
           {"id":"gone","status":"available","expiresAt":1790000000}]},
         "accountId":null,"rateLimitUpsell":null}
        """)
        let summary = AgentCodexServer.summary(read, now: now)
        suite.expect(summary?.available == 3 && summary?.resets.map(\.id) == ["soon", "late"]
                        && summary?.nextExpiry == Date(timeIntervalSince1970: 1_791_173_960),
                     "resets list soonest to expire first, without used or expired ones, beside the account's count")
        let windows = summary?.limits?.windows
        suite.expect(summary?.limits?.source == .account && summary?.limits?.observedAt == now
                        && windows?.map(\.id) == ["codex.300", "codex.10080"] && windows?.map(\.kind) == [.session, .weekly]
                        && windows?.last?.usedPercent == 89
                        && windows?.last?.resetsAt == Date(timeIntervalSince1970: 1_791_046_700),
                     "the same answer's main allowance reads as the log's windows, and a model's own is left out")

        let single = AgentCodexServer.limits(json(#"{"rateLimits":{"limitId":null,"primary":{"usedPercent":5,"windowDurationMins":300}}}"#),
                                             observed: now)
        let other = AgentCodexServer.limits(json(#"{"rateLimits":{"limitId":"codex_other","primary":{"usedPercent":5}}}"#),
                                            observed: now)
        suite.expect(single?.windows.first?.id == "codex.300" && other == nil,
                     "an older answer's single allowance counts only when it is the main one")

        let business = AgentCodexServer.limits(json(#"{"rateLimits":{"limitId":"codex","primary":null,"secondary":null,"individualLimit":{"limit":"2500","used":"73.16","remainingPercent":97,"resetsAt":1793491201}}}"#),
                                               observed: now)
        suite.expect(business?.windows.map(\.id) == ["codex.individual"]
                        && business?.windows.first?.usedPercent == 3
                        && business?.windows.first?.resetsAt == Date(timeIntervalSince1970: 1793491201),
                     "a Business account's individual allowance is used when its legacy windows are empty")

        let countOnly = AgentCodexServer.summary(json(#"{"rateLimitResetCredits":{"availableCount":2,"credits":null}}"#), now: now)
        let none = AgentCodexServer.summary(json(#"{"rateLimitResetCredits":null}"#), now: now)
        suite.expect(countOnly?.available == 2 && countOnly?.resets.isEmpty == true && countOnly?.nextExpiry == nil
                        && none?.available == 0 && none?.limits == nil,
                     "a count without its list, or no resets at all, still reads")
        suite.expect(AgentCodexServer.summary(json(#"{"rateLimits":{}}"#), now: now) == nil,
                     "a Codex that does not report resets reads as one to update")

        suite.expect(AgentCodexServer.outcome(json(#"{"outcome":"reset"}"#)) == .reset
                        && AgentCodexServer.outcome(json(#"{"outcome":"nothingToReset"}"#)) == .nothingToReset
                        && AgentCodexServer.outcome(json(#"{"outcome":"alreadyRedeemed"}"#)) == .alreadyRedeemed
                        && AgentCodexServer.outcome(json(#"{"outcome":"somethingNew"}"#)) == nil,
                     "each outcome of a use reads, and an unknown one is not taken as done")
        suite.expect(AgentCodexServer.failure(json(#"{"code":-32600,"message":"Invalid request: unknown variant `account/rateLimitResetCredit/consume`, expected one of `initialize`"}"#)) == .outdated
                        && AgentCodexServer.failure(json(#"{"code":-32601,"message":"no"}"#)) == .outdated
                        && AgentCodexServer.failure(json(#"{"code":-32600,"message":"codex account authentication required to read rate limits"}"#)) == .needsSignIn
                        && AgentCodexServer.failure(json(#"{"code":-32603,"message":"backend error"}"#)) == .refused
                        && AgentCodexServer.failure(nil) == .refused,
                     "a question the server does not know asks for an update, a signed-out account for a sign-in, and any other answer is a refusal")
        suite.expect(AgentCodexServer.signInFailure(json(#"{"account":{"type":"chatgpt","planType":"pro"}}"#)) == nil
                        && AgentCodexServer.signInFailure(json(#"{"account":{"type":"apiKey"}}"#)) == .needsSignIn
                        && AgentCodexServer.signInFailure(json(#"{"account":{"type":"amazonBedrock"}}"#)) == .needsSignIn
                        && AgentCodexServer.signInFailure(json(#"{"account":null,"requiresOpenaiAuth":true}"#)) == .needsSignIn,
                     "only a plan's sign-in has resets")

        let store = AgentUsageStore()
        store.updateLimits(AgentLimits(provider: .codex, windows: [], observedAt: now, source: .account))
        store.apply([.limits(AgentLimits(provider: .codex, windows: [], observedAt: now.addingTimeInterval(-60),
                                         source: .sessionLog))],
                    file: "log", provider: .codex, tracksTurns: true, modified: now)
        let kept = store.limits[.codex]?.source
        store.apply([.limits(AgentLimits(provider: .codex, windows: [], observedAt: now.addingTimeInterval(60),
                                         source: .sessionLog))],
                    file: "log", provider: .codex, tracksTurns: true, modified: now)
        suite.expect(kept == .account && store.limits[.codex]?.source == .sessionLog,
                     "a log read late never replaces the account's newer reading, and a newer log line does")
    }

    private static func activityAnswers(_ suite: TestSuite) {
        let activity = AgentCodexServer.activity(json("""
        {"dailyUsageBuckets":[
           {"startDate":"2028-02-29","tokens":9007199254740993},
           {"startDate":"2026-12-27","tokens":2100000000},
           {"startDate":"2026-12-26","tokens":0},
           {"startDate":"2026-12-27","tokens":2100000000}
        ]}
        """))
        suite.expect(activity?.days == [
            .init(date: "2026-12-26", tokens: 0),
            .init(date: "2026-12-27", tokens: 2_100_000_000),
            .init(date: "2028-02-29", tokens: 9_007_199_254_740_993),
        ], "the profile preserves civil dates and exact token counts, sorted once without identical duplicates")
        suite.expect(AgentCodexServer.activity(json(#"{"dailyUsageBuckets":[]}"#))?.days == []
                        && AgentCodexServer.activity(json(#"{"dailyUsageBuckets":null}"#)) == nil
                        && AgentCodexServer.activity(json(#"{"summary":{}}"#)) == nil,
                     "an explicit empty history is different from unavailable daily buckets")
        let invalid = [
            #"{"startDate":"2026-02-29","tokens":100}"#,
            #"{"startDate":"2026-12-27T00:00:00Z","tokens":100}"#,
            #"{"startDate":"2026-2-09","tokens":100}"#,
            #"{"startDate":"2026-12-27","tokens":-1}"#,
            #"{"startDate":"2026-12-27","tokens":1.5}"#,
            #"{"startDate":"2026-12-27","tokens":true}"#,
            #"{"startDate":"2026-12-27","tokens":"50"}"#,
            #"{"startDate":"2026-12-27","tokens":9223372036854775808}"#,
            #"{"startDate":"2026-12-26","tokens":9223372036854775807},{"startDate":"2026-12-27","tokens":1}"#,
            #"{"startDate":"2026-12-27","tokens":40},{"startDate":"2026-12-27","tokens":50}"#,
        ]
        suite.expect(invalid.allSatisfy { AgentCodexServer.activity(json("{\"dailyUsageBuckets\":[\($0)]}")) == nil },
                     "malformed counts, dates and conflicting bucket duplicates cannot masquerade as an exact total")
    }

    private static func activityWindow(_ suite: TestSuite) {
        let west = TimeZone(secondsFromGMT: -8 * 3_600)!
        let today = DateComponents(calendar: Calendar(identifier: .gregorian), timeZone: west,
                                   year: 2026, month: 12, day: 31).date!
        let first = CodexAccountTokenActivity.Day(date: "2026-12-31", tokens: 24)
        let remote = CodexAccountTokenActivity.Day(date: "2027-01-01", tokens: 17)
        let outlier = CodexAccountTokenActivity.Day(date: "2099-12-31", tokens: 52)
        let current = CodexAccountTokenActivity(days: [first, .init(date: remote.date, tokens: 0), outlier])
            .activitySnapshot(now: today, timeZone: west)
        suite.expect(current.days.last?.start == today && current.historyTotal.tokens.total == 24,
                     "an empty tomorrow and a distant future bucket cannot displace current profile activity")
        let ahead = CodexAccountTokenActivity(days: [first, remote, outlier])
            .activitySnapshot(now: today, timeZone: west)
        suite.expect(ahead.days.last?.start == today.addingTimeInterval(86_400)
                        && ahead.days.last?.total.tokens.total == 17 && ahead.historyTotal.tokens.total == 41,
                     "the profile may already have activity on the next civil day across a year boundary")
    }

    private static func profileStreak(_ suite: TestSuite) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let today = calendar.date(from: DateComponents(year: 2027, month: 1, day: 1))!
        let style = Date.ISO8601FormatStyle(timeZone: calendar.timeZone).year().month().day()
        // Cross a year boundary and the fall clock change without assuming 24-hour days.
        let days = (0..<145).map { offset in
            let date = calendar.date(byAdding: .day, value: -offset, to: today)!
            return CodexAccountTokenActivity.Day(date: style.format(date), tokens: 1)
        }
        func chart(_ input: [CodexAccountTokenActivity.Day]) -> AgentUsageSnapshot {
            CodexAccountTokenActivity(days: input).activitySnapshot(now: today, timeZone: calendar.timeZone)
        }
        let full = chart(days)
        suite.expect(full.profileStreakDays == 145 && full.days.count == 91 && full.historyTotal.tokens.total == 91,
                     "a streak inferred from all available dates does not widen the chart or increase its total")
        var gap = days
        gap.remove(at: 109)
        suite.expect(chart(gap).profileStreakDays == 109, "a missing date outside the chart breaks the run")
        gap[92] = .init(date: gap[92].date, tokens: 0)
        suite.expect(chart(gap).profileStreakDays == 92, "an explicit zero outside the chart breaks the run")
        suite.expect(chart(Array(days.dropFirst())).profileStreakDays == 144
                     && chart(Array(days.dropFirst(2))).profileStreakDays == 0,
                     "only today can be skipped at the end of a streak")
        let ahead = days + [.init(date: "2027-01-02", tokens: 1), .init(date: "2099-12-31", tokens: 1)]
        suite.expect(chart(ahead).profileStreakDays == 146, "the fallback uses the chart’s bounded profile date")

        func fromServer(_ value: String) -> Int? {
            let result = json("""
            {"summary":{"currentStreakDays":\(value),"longestStreakDays":230},
             "dailyUsageBuckets":[{"startDate":"2027-01-01","tokens":6}]}
            """)
            return AgentCodexServer.activity(result)?.activitySnapshot(now: today, timeZone: calendar.timeZone)
                .profileStreakDays
        }
        suite.expect(fromServer("145") == 145 && fromServer("0") == 0,
                     "the current streak, including zero, takes priority over history and the record")
        suite.expect(["null", "-1", "true", "5.5", #""145""#, "9223372036854775808"].allSatisfy { fromServer($0) == 1 },
                     "a missing or invalid optional streak still allows a daily fallback")
    }

    // MARK: Discovery

    private static func discovery(_ suite: TestSuite) {
        let home = URL(fileURLWithPath: "/Users/someone", isDirectory: true)
        let app = URL(fileURLWithPath: "/Applications/Agent.app", isDirectory: true)
        suite.expect(AgentCodexServer.candidates(apps: [app], home: home, searchPath: "/shell/bin:relative:/more").map(\.path)
                        == ["/Applications/Agent.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
                            "/Applications/Agent.app/Contents/Resources/codex-cli/bin/codex",
                            "/Applications/Agent.app/Contents/Resources/codex",
                            "/Users/someone/.local/bin/codex", "/opt/homebrew/bin/codex", "/usr/local/bin/codex",
                            "/shell/bin/codex", "/more/codex"],
                     "the desktop app's copy comes first, including the nested CLI app, before the installers' folders and the shell's")

        let root = FileManager.default.temporaryDirectory.appending(path: "vorss-codex-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let fakeHome = root.appending(path: "home")
        let fakeApp = root.appending(path: "Agent.app")
        let installed = fakeHome.appending(path: ".local/bin/codex")
        let bundled = fakeApp.appending(path: "Contents/Resources/codex-cli/bin/codex")
        func tool(_ url: URL, executable: Bool = true) {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: url.path, contents: Data("#!/bin/sh\n".utf8),
                                           attributes: [.posixPermissions: executable ? 0o755 : 0o644])
        }
        tool(installed)
        // A folder where the earlier layout kept the tool is not the tool.
        try? FileManager.default.createDirectory(at: fakeApp.appending(path: "Contents/Resources/codex"),
                                                 withIntermediateDirectories: true)
        tool(bundled, executable: false)
        suite.expect(AgentCodexServer.executable(apps: [fakeApp], home: fakeHome) == installed,
                     "a folder or a file that cannot run is passed over for the next place")
        tool(bundled)
        suite.expect(AgentCodexServer.executable(apps: [fakeApp], home: fakeHome) == bundled,
                     "the desktop app's own copy wins over an installed one")
        let nested = fakeApp.appending(path: "Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex")
        tool(nested)
        suite.expect(AgentCodexServer.executable(apps: [fakeApp], home: fakeHome) == nested,
                     "the current desktop app's nested CLI is found before legacy copies")

        let environment = AgentCodexServer.environment(for: URL(fileURLWithPath: "/tool/bin/codex"), searchPath: nil,
                                                       base: ["PATH": "/usr/bin:/bin", "HOME": "/Users/someone"])
        let shell = AgentCodexServer.environment(for: URL(fileURLWithPath: "/tool/bin/codex"), searchPath: "/a:/b",
                                                 base: ["PATH": "/usr/bin:/bin"])
        suite.expect(environment["PATH"] == "/tool/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
                        && environment["HOME"] == "/Users/someone" && shell["PATH"] == "/tool/bin:/a:/b:/usr/bin:/bin",
                     "the tool runs with its own folder and the usual ones on its PATH, which finds node for npm's copy")
    }

    // MARK: Conversations

    private static func profileDiscovery(_ suite: TestSuite) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "vorss-codex-path-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let home = folder.appending(path: "home", directoryHint: .isDirectory)
        let bin = folder.appending(path: "custom-bin", directoryHint: .isDirectory)
        let dependencies = folder.appending(path: "dependencies", directoryHint: .isDirectory)
        let codex = bin.appending(path: "codex")
        let probe = dependencies.appending(path: "vorss-profile-dependency")
        for directory in [bin, dependencies] {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let fakeCodex = #"""
            #!/bin/sh
            [ "$CODEX_HOME" = "${0%/*/*}/home/.codex" ] && command -v vorss-profile-dependency >/dev/null || exit 2
            while IFS= read -r line; do
              case "$line" in
                *'"method":"initialize"'*) printf '%s\n' '{"id":1,"result":{}}' ;;
                *'"method":"account/usage/read"'*) printf '%s\n' '{"id":2,"result":{"dailyUsageBuckets":[]}}' ;;
              esac
            done
            """#
        guard FileManager.default.createFile(atPath: codex.path, contents: Data(fakeCodex.utf8),
                                             attributes: [.posixPermissions: 0o755]),
              FileManager.default.createFile(atPath: probe.path, contents: Data("#!/bin/sh\n".utf8),
                                             attributes: [.posixPermissions: 0o755]) else {
            suite.expect(false, "the custom-PATH Codex fixture is written")
            return
        }

        // Resolve only the fixture so an installed Codex cannot be run by this test.
        func discover(_ apps: [URL], _ home: URL, _ path: String?) -> URL? {
            AgentCodexServer.candidates(apps: apps, home: home, searchPath: path).first { $0 == codex }
        }
        var expectedPath = "\(bin.path):\(dependencies.path)"
        var shellReads = 0
        func loginPath() -> String? {
            shellReads += 1
            return expectedPath
        }
        let initial = AgentCodexServer.readProfileActivity(apps: [], home: home, shellPath: nil,
                                                          cancellation: BoundedProcessCancellation(),
                                                          loginPath: loginPath, findExecutable: discover)
        suite.expect(initial.reading == .failure(.missing) && shellReads == 0,
                     "opening profile activity does not start the login shell")
        let retried = AgentCodexServer.readProfileActivity(apps: [], home: home, shellPath: nil, retryAfter: .missing,
                                                          cancellation: BoundedProcessCancellation(),
                                                          loginPath: loginPath, findExecutable: discover)
        suite.expect((try? retried.reading.get())?.days == [] && retried.shellPath == expectedPath && shellReads == 1,
                     "retry finds the CLI and its dependency using the login shell's PATH and the default Codex home")
        let refreshed = AgentCodexServer.readProfileActivity(apps: [], home: home, shellPath: retried.shellPath,
                                                            cancellation: BoundedProcessCancellation(),
                                                            loginPath: loginPath, findExecutable: discover)
        suite.expect((try? refreshed.reading.get())?.days == [] && shellReads == 1,
                     "refresh can reuse a previously discovered PATH without running the shell again")
        let cancelled = BoundedProcessCancellation()
        cancelled.cancel()
        let skipped = AgentCodexServer.readProfileActivity(apps: [], home: home, shellPath: nil, retryAfter: .missing,
                                                          cancellation: cancelled, loginPath: loginPath, findExecutable: discover)
        suite.expect(skipped.reading == .failure(.unreachable) && shellReads == 1,
                     "cancelling a profile retry before discovery also skips the login shell")

        // A version manager can move a dependency while the CLI itself stays in place.
        let moved = folder.appending(path: "new-dependencies", directoryHint: .isDirectory)
        do {
            try FileManager.default.moveItem(at: dependencies, to: moved)
        } catch {
            suite.expect(false, "the fixture dependency can move to a new directory")
            return
        }
        expectedPath = "\(bin.path):\(moved.path)"
        let stale = AgentCodexServer.readProfileActivity(apps: [], home: home, shellPath: refreshed.shellPath,
                                                        cancellation: BoundedProcessCancellation(),
                                                        loginPath: loginPath, findExecutable: discover)
        suite.expect(stale.reading == .failure(.unreachable) && shellReads == 1,
                     "a cached PATH can locate Codex but miss a moved dependency without running the shell")
        let recovered = AgentCodexServer.readProfileActivity(apps: [], home: home, shellPath: stale.shellPath,
                                                            retryAfter: .unreachable,
                                                            cancellation: BoundedProcessCancellation(),
                                                            loginPath: loginPath, findExecutable: discover)
        suite.expect((try? recovered.reading.get())?.days == [] && recovered.shellPath == expectedPath && shellReads == 2,
                     "retry after a failed launch refreshes a previously cached login PATH")
    }

    /// Answers each question by its method, with a notification, a request
    /// of its own and a line that is not JSON along the way, the way the real
    /// server can interleave them. `STAND_IN` picks the account it plays. It
    /// runs only as the server started without Codex's plugins.
    private static let standIn = #"""
        #!/bin/sh
        [ "$#" = 3 ] && [ "$1" = "-c" ] && [ "$2" = "features.plugins=false" ] && [ "$3" = "app-server" ] || exit 2
        [ "$STAND_IN" = "exits" ] && exit 0
        while IFS= read -r line; do
          [ "$STAND_IN" = "silent" ] && continue
          case "$line" in
            *'"method":"initialize"'*)
              printf '%s\n' '{"method":"remoteControl/status/changed","params":{}}' '{"id":1,"result":{"userAgent":"stand-in"}}' ;;
            *'"method":"account/read"'*)
              if [ "$STAND_IN" = "signedOut" ]; then
                printf '%s\n' '{"id":2,"result":{"account":null,"requiresOpenaiAuth":true}}'
              else
                printf '%s\n' '{"id":7,"method":"account/chatgptAuthTokens/refresh","params":{}}' '{"id":2,"result":{"account":{"type":"chatgpt","planType":"pro"}}}'
              fi ;;
            *'"method":"account/rateLimits/read"'*)
              if [ "$STAND_IN" = "old" ]; then
                printf '%s\n' '{"id":3,"result":{"rateLimits":{"limitId":"codex"}}}'
              else
                printf '%s\n' 'not json' '{"method":"account/rateLimits/updated","params":{}}' \
                  '{"id":3,"result":{"rateLimitsByLimitId":{"codex":{"primary":{"usedPercent":0,"windowDurationMins":10080,"resetsAt":4102444800}}},"rateLimitResetCredits":{"availableCount":1,"credits":[{"id":"only","status":"available","expiresAt":4102444800}]}}}'
              fi ;;
            *'"method":"account/usage/read"'*)
              case "$STAND_IN" in
                profile)
                  printf '%s\n' '{"method":"account/rateLimits/updated","params":{}}' \
                    '{"id":2,"result":{"summary":{},"dailyUsageBuckets":[{"startDate":"2026-12-27","tokens":2100000000}]}}' ;;
                profileEmpty)
                  printf '%s\n' '{"id":2,"result":{"summary":{},"dailyUsageBuckets":[]}}' ;;
                profileUnavailable)
                  printf '%s\n' '{"id":2,"result":{"summary":{},"dailyUsageBuckets":null}}' ;;
                profileMalformed)
                  printf '%s\n' '{"id":2,"result":{"dailyUsageBuckets":[{"startDate":"2026-12-31","tokens":false}]}}' ;;
                signedOut)
                  printf '%s\n' '{"id":2,"error":{"code":-32600,"message":"ChatGPT authentication required to read token usage"}}' ;;
                *)
                  printf '%s\n' '{"id":2,"error":{"code":-32601,"message":"Method not found"}}' ;;
              esac ;;
            *'"method":"account/rateLimitResetCredit/consume"'*)
              case "$line" in
                *'"idempotencyKey":"use-1"'*'"creditId":"only"'* | *'"creditId":"only"'*'"idempotencyKey":"use-1"'*)
                  printf '%s\n' '{"id":2,"result":{"outcome":"reset"}}' ;;
                *) printf '%s\n' '{"id":2,"error":{"code":-32600,"message":"unexpected attempt"}}' ;;
              esac ;;
          esac
        done
        """#

    private static func conversations(_ suite: TestSuite) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "vorss-codex-server-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let server = folder.appending(path: "codex")
        guard FileManager.default.createFile(atPath: server.path, contents: Data(standIn.utf8),
                                             attributes: [.posixPermissions: 0o755]) else {
            suite.expect(false, "the stand-in server is written")
            return
        }
        func environment(_ mode: String) -> [String: String] {
            AgentCodexServer.environment(for: server, searchPath: nil,
                                         base: ["PATH": "/usr/bin:/bin", "STAND_IN": mode])
        }

        let quiet = AgentCodexConversation(server, environment: environment("plan"), timeout: 5)
        let introduced = quiet?.start()
        quiet?.end()
        suite.expect(introduced.map { if case .success = $0 { return true }; return false } == true,
                     "a conversation starts Codex's server with its plugins off")

        let checked = AgentCodexServer.check(server, environment: environment("plan"))
        let summary = try? checked.get()
        suite.expect(summary?.available == 1 && summary?.resets.first?.id == "only"
                        && summary?.limits?.windows.first?.usedPercent == 0,
                     "a check introduces the app, asks for the account and then its resets, past other messages")
        suite.expect(AgentCodexServer.check(server, environment: environment("signedOut")) == .failure(.needsSignIn)
                        && AgentCodexServer.check(server, environment: environment("old")) == .failure(.outdated),
                     "a signed-out account and a Codex without resets say so")

        let profile = AgentCodexServer.readActivity(server, environment: environment("profile"))
        suite.expect((try? profile.get())?.days == [.init(date: "2026-12-27", tokens: 2_100_000_000)]
                        && (try? AgentCodexServer.readActivity(server, environment: environment("profileEmpty")).get())?.days == [],
                     "a profile read asks for daily account usage and accepts an explicitly empty history")
        suite.expect(AgentCodexServer.readActivity(server, environment: environment("profileUnavailable")) == .failure(.unreachable)
                        && AgentCodexServer.readActivity(server, environment: environment("profileMalformed")) == .failure(.unreachable)
                        && AgentCodexServer.readActivity(server, environment: environment("signedOut")) == .failure(.needsSignIn)
                        && AgentCodexServer.readActivity(server, environment: environment("old")) == .failure(.outdated),
                     "the profile distinguishes unavailable or invalid data from sign-in and compatibility errors")
        let cancelled = BoundedProcessCancellation()
        cancelled.cancel()
        suite.expect(AgentCodexServer.readActivity(server, environment: environment("silent"),
                                                   cancellation: cancelled) == .failure(.unreachable),
                     "a cancelled profile read does not wait for the server")

        let used = AgentCodexServer.redeem(server, environment: environment("plan"), credit: "only", key: "use-1")
        suite.expect(used.outcome == .success(.reset) && used.summary?.available == 1,
                     "a use names its reset and its attempt, and reads the account again")
        let refused = AgentCodexServer.redeem(server, environment: environment("plan"), credit: nil, key: "use-2")
        suite.expect(refused.outcome == .failure(.refused) && refused.summary != nil,
                     "a use answered with an error reads as one, and the account is still read")

        let started = Date()
        let silent = AgentCodexConversation(server, environment: environment("silent"), timeout: 0.5)
        let unanswered = silent?.start()
        silent?.end()
        let exited = AgentCodexConversation(server, environment: environment("exits"), timeout: 5)
        let ended = exited?.start()
        exited?.end()
        suite.expect(unanswered.map { if case .failure(.unreachable) = $0 { return true }; return false } == true
                        && ended.map { if case .failure(.unreachable) = $0 { return true }; return false } == true
                        && Date().timeIntervalSince(started) < 4,
                     "a server that never answers costs the conversation's time, and one that exits ends it at once")
        suite.expect(AgentCodexConversation(folder.appending(path: "missing"), environment: [:], timeout: 1) == nil,
                     "a tool that cannot start gives no conversation")
    }
}
