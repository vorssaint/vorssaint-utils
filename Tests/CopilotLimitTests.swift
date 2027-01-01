// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum CopilotLimitTests {
    enum NotchAgentSupport {
        static let defaultLimitThreshold = 80.0
        static func limitThreshold() -> Double? { defaultLimitThreshold }
        /// Whether anything but the page's Limits card uses the limits.
        static var used = true
        static func limitsInUse(pageShown: Bool) -> Bool { used || pageShown }
    }

    class Fixture {
        var running = true
        var paused = false
        var online = true
        var pageVisible = false
        var providers: [AgentProvider] = [.copilot]
        var copilotRequest: BoundedProcessCancellation?
        var copilotCheck = AgentCopilotServer.Check()
        var claudeAccountUnreachable = 0
        var copilotPlan: AgentPlan?
        var copilotLogin: String?
        let store = AgentUsageStore()
        var previousLimits: [AgentProvider: AgentLimits] = [:]
        var warned: [String: (provider: AgentProvider, window: AgentLimitWindow)] = [:]
        var events: [String] = []

        func report(_ event: AgentUsageEvent) {
            switch event {
            case .limitWarning(_, let window): events.append("warning \(window.id)")
            case .limitReset(_, let window): events.append("reset \(window.id)")
            default: events.append("other")
            }
        }
    }

    private static let now = AgentTimestamp.parse("2026-12-27T12:00:00Z")!
    private static let renewal = "2027-01-01T00:00:00.000Z"

    private static func quota(_ entitlement: Any, left: Any? = nil, used: Any? = nil, unlimited: Bool = false,
                              resets: String? = renewal) -> [String: Any] {
        var quota: [String: Any] = ["isUnlimitedEntitlement": unlimited, "entitlementRequests": entitlement, "overage": 0]
        quota["remainingPercentage"] = left
        quota["usedRequests"] = used
        quota["resetDate"] = resets
        return quota
    }

    private static func window(_ quotas: [String: Any]) -> AgentLimitWindow? {
        AgentCopilotServer.limits(["quotaSnapshots": quotas], observed: now)?.windows.first
    }

    static func run(_ suite: TestSuite) {
        answers(suite)
        schedule(suite)
        conversations(suite)
        service(suite)
        page(suite)
    }

    private static func answers(_ suite: TestSuite) {
        // As an Enterprise seat billed in credits answers.
        let seat = AgentCopilotServer.limits(["quotaSnapshots": [
            "chat": quota(0, left: 100, used: 0, unlimited: true, resets: nil),
            "completions": quota(0, left: 100, used: 0, unlimited: true, resets: nil),
            "premium_interactions": quota(4_000, left: 27.5, used: 2_900)]], observed: now)
        suite.expect(seat?.provider == .copilot && seat?.source == .account && seat?.observedAt == now
                        && seat?.windows.count == 1 && seat?.windows.first?.kind == .monthly
                        && abs((seat?.windows.first?.usedPercent ?? 0) - 72.5) < 0.001
                        && seat?.windows.first?.resetsAt == AgentTimestamp.parse(renewal)
                        && seat?.windows.first?.minutes == 31 * 1_440,
                     "a paid Copilot plan shows its premium allowance over the month it renews in")
        // As Copilot Free answers: an empty premium placeholder beside chat.
        let free = window(["premium_interactions": quota(0, left: 0, used: 0, resets: nil),
                           "chat": quota(200, left: 75, used: 50), "completions": quota(2_000, left: 10, used: 1_800)])
        suite.expect(free?.id == "copilot.chat" && free?.usedPercent == 25,
                     "Copilot Free shows its chat allowance, never the empty premium one or inline completions")
        suite.expect(window(["premium_interactions": quota(0, left: 100, used: 0)]) == nil
                        && window(["premium_interactions": quota(300, left: 100, unlimited: true),
                                   "chat": quota(-1, left: 100)]) == nil
                        && window(["completions": quota(2_000, left: 50)]) == nil && window([:]) == nil
                        && AgentCopilotServer.limits([:], observed: now) == nil,
                     "an unlimited or empty Copilot quota never becomes a full allowance")
        suite.expect(window(["premium_interactions": quota(300, used: 75)])?.usedPercent == 25
                        && window(["premium_interactions": quota(300, left: true)]) == nil
                        && window(["premium_interactions": quota(300)]) == nil,
                     "a missing share is worked out from the count, and an unreadable one shows nothing")
        suite.expect(window(["premium_interactions": quota(300, left: -20)])?.usedPercent == 100
                        && window(["premium_interactions": quota(300, left: 120)])?.usedPercent == 0,
                     "Copilot percentages outside 0 to 100 are clamped")
        let undated = window(["premium_interactions": quota(300, left: 50, resets: nil)])
        let passed = window(["premium_interactions": quota(300, left: 50, resets: "2026-12-01T00:00:00Z")])
        suite.expect(undated?.usedPercent == 50 && undated?.resetsAt == nil && undated?.minutes == nil
                        && passed?.usedPercent == 50 && passed?.resetsAt == nil,
                     "an allowance without a coming renewal keeps its share and promises no date")

        func plan(_ sku: String?, _ plan: String?) -> String? {
            var user: [String: Any] = [:]
            user["access_type_sku"] = sku
            user["copilot_plan"] = plan
            return AgentCopilotServer.plan(user)?.name
        }
        suite.expect(plan("free_limited_copilot", "individual") == "Free" && plan("free_educational_quota", "individual") == "Student"
                        && plan("monthly_subscriber_quota", "individual") == "Pro" && plan(nil, "individual_pro") == "Pro+"
                        && plan(nil, "individual_max") == "Max" && plan(nil, "business") == "Business"
                        && plan("copilot_enterprise_seat_quota", "enterprise") == "Enterprise"
                        && plan(nil, "something_new") == nil && AgentCopilotServer.plan(nil) == nil,
                     "a Copilot Free account, which GitHub also calls individual, is not named Pro, and an unknown plan has no name")
    }

    private static func schedule(_ suite: TestSuite) {
        var check = AgentCopilotServer.Check()
        let first = check.isDue(at: now)
        check.begin(at: now)
        check.end(.success(.init(limits: nil, plan: nil, login: nil)))
        suite.expect(first && check.unmetered && !check.isDue(at: now.addingTimeInterval(299))
                        && check.isDue(at: now.addingTimeInterval(300)),
                     "Copilot is asked every five minutes")
        let waits = (0..<5).map { _ -> TimeInterval in
            check.end(.failure(.unreachable))
            return check.interval
        }
        check.backOnline()
        suite.expect(waits == [300, 600, 1_200, 1_800, 1_800] && check.interval == 300 && !check.unmetered,
                     "a Copilot tool that never answers is asked less and less often until the Mac is back online")
        suite.expect([AgentCopilotServer.Failure.missing, .needsSignIn, .outdated].allSatisfy {
            check.end(.failure($0))
            return check.interval == 1_800
        }, "a failure only the person can fix is asked about every half hour")
        check.begin(at: now)
        check.cancel()
        suite.expect(check.isDue(at: now), "a check stopped on purpose may start again at once")
    }

    private static func conversations(_ suite: TestSuite) {
        let child = AgentCopilotServer.environment([
            "PATH": "/usr/bin", "GH_TOKEN": "a", "GITHUB_TOKEN": "b", "COPILOT_GITHUB_TOKEN": "c", "COPILOT_HOME": "/other",
            "COPILOT_PROVIDER_BASE_URL": "https://example.invalid", "COPILOT_AUTO_UPDATE": "true", "GH_HOST": "a.ghe.com",
            "COPILOT_GH_HOST": "b.ghe.com", "HTTPS_PROXY": "http://proxy.invalid"])
        suite.expect(child == ["PATH": "/usr/bin", "COPILOT_AUTO_UPDATE": "false", "GH_HOST": "a.ghe.com",
                               "COPILOT_GH_HOST": "b.ghe.com", "HTTPS_PROXY": "http://proxy.invalid"],
                     "a check uses the sign-in Copilot keeps, never a token or profile the app was opened with, and never updates it")

        let home = FileManager.default.temporaryDirectory.appending(path: "vorssaint-copilot-limit-\(UUID())")
        defer { try? FileManager.default.removeItem(at: home) }
        do {
            let bin = home.appending(path: ".local/bin")
            try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
            let tool = bin.appending(path: "copilot")
            try Data(standIn.utf8).write(to: tool)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
            suite.expect(AgentCopilotServer.executable(home: home) == tool
                            && AgentCopilotServer.candidates(home: home, searchPath: "/custom:relative").map(\.path)
                                .contains("/custom/copilot")
                            && AgentCopilotServer.candidates(home: home).last?.path
                                == home.path + "/.local/share/gh/copilot/copilot",
                         "Copilot's tool is found where its installer puts it, and last where gh downloads it")

            func run(_ mode: String, timeout: TimeInterval = 5,
                     cancellation: BoundedProcessCancellation = .init()) -> Result<AgentCopilotServer.Summary, AgentCopilotServer.Failure> {
                AgentCopilotServer.ask(tool, environment: ["PATH": "/usr/bin:/bin", "HOME": home.path, "STAND_IN": mode,
                                                           "GH_TOKEN": "nested"],
                                       cancellation: cancellation, timeout: timeout)
            }
            let base = ["PATH": "/usr/bin:/bin", "HOME": home.path, "STAND_IN": "ok"]
            let unused = AgentCopilotServer.check(home: home, searchPath: nil, base: base, cancellation: .init())
            let launched = FileManager.default.fileExists(atPath: home.appending(path: "logs").path)
            try FileManager.default.createDirectory(at: home.appending(path: ".copilot"), withIntermediateDirectories: true)
            suite.expect(unused == .failure(.needsSignIn) && !launched,
                         "a Copilot tool that never ran on this Mac is not started")

            let checked = try? AgentCopilotServer.check(home: home, searchPath: nil, base: base, cancellation: .init()).get()
            suite.expect(checked?.limits?.windows.first?.usedPercent == 61 && checked?.plan?.name == "Enterprise"
                            && checked?.login == "octocat-é",
                         "a check reads the allowance, plan and account between other messages, in measured bytes")
            let logs = try String(contentsOf: home.appending(path: "logs"), encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            suite.expect(logs.hasPrefix(FileManager.default.temporaryDirectory.path) && !logs.contains("/.copilot")
                            && !FileManager.default.fileExists(atPath: logs),
                         "a check keeps its log out of Copilot's own folder and leaves none behind")
            let nameless = try? run("nameless").get()
            suite.expect(nameless?.limits?.windows.first?.usedPercent == 61 && nameless?.plan == nil && nameless?.login == nil,
                         "a tool that cannot name the account still gives its allowance")
            suite.expect(run("signedOut") == .failure(.needsSignIn) && run("old") == .failure(.outdated)
                            && run("broken") == .failure(.unreachable) && run("exit") == .failure(.unreachable),
                         "a signed-out, old, failing or closed Copilot tool have distinct outcomes")
            let began = Date()
            suite.expect(run("silent", timeout: 0.3) == .failure(.unreachable)
                            && run("unmeasured", timeout: 10) == .failure(.unreachable)
                            && Date().timeIntervalSince(began) < 5,
                         "a silent tool, or one whose messages have no length, cannot hold a check")
            let cancellation = BoundedProcessCancellation()
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) { cancellation.cancel() }
            let cancelling = Date()
            suite.expect(run("silent", timeout: 10, cancellation: cancellation) == .failure(.unreachable)
                            && Date().timeIntervalSince(cancelling) < 4,
                         "locking the Mac or turning Copilot off stops a check under way")
        } catch { suite.expect(false, "Copilot CLI fixture: \(error)") }
    }

    /// The production service methods over what the account answers.
    private static func service(_ suite: TestSuite) {
        func answer(_ used: Double, login: String? = "a", resets: Date = now.addingTimeInterval(86_400))
            -> Result<AgentCopilotServer.Summary, AgentCopilotServer.Failure> {
            .success(.init(limits: AgentLimits(provider: .copilot, windows: [
                AgentLimitWindow(id: "copilot.premium_interactions", kind: .monthly, minutes: 44_640, scope: nil,
                                 usedPercent: used, resetsAt: resets)], observedAt: now, source: .account),
                           plan: AgentPlan(name: "Pro", monthlyPrice: nil), login: login))
        }
        func apply(_ host: Host, _ results: Result<AgentCopilotServer.Summary, AgentCopilotServer.Failure>...) {
            for result in results {
                host.applyCopilot(result)
                host.checkLimits()
            }
        }
        func host() -> Host {
            let host = Host()
            host.store.reportsTransitions = true
            return host
        }
        let warning = host()
        apply(warning, answer(70), answer(85), .failure(.unreachable), answer(86))
        suite.expect(warning.events == ["warning copilot.premium_interactions"]
                        && warning.store.limits[.copilot]?.windows.first?.usedPercent == 86,
                     "a Copilot month that nears its end warns once")
        let kept = host()
        apply(kept, answer(40), .failure(.unreachable))
        suite.expect(kept.store.limits[.copilot] != nil && kept.copilotPlan?.name == "Pro",
                     "a check without an answer keeps the last reading")
        let settled: [Result<AgentCopilotServer.Summary, AgentCopilotServer.Failure>] = [
            .failure(.needsSignIn), .failure(.missing), .success(.init(limits: nil, plan: nil, login: "a"))]
        suite.expect(settled.allSatisfy {
            let host = host()
            apply(host, answer(40), $0)
            return host.store.limits[.copilot] == nil && host.copilotPlan == nil
        }, "signing out, removing the tool or a plan without a limit clears the reading")
        let switched = host()
        apply(switched, answer(70), answer(90, login: "b"), answer(91, login: "b"), answer(5))
        suite.expect(switched.events.isEmpty, "another Copilot account's reading is neither a warning nor a renewal")

        let due = host()
        let idle = due.copilotLimitsDue(at: now, pageShows: false)
        due.online = false
        let offline = due.copilotLimitsDue(at: now, pageShows: false)
        due.online = true
        due.paused = true
        let paused = due.copilotLimitsDue(at: now, pageShows: false)
        due.paused = false
        due.providers = [.claude]
        let off = due.copilotLimitsDue(at: now, pageShows: false)
        due.providers = [.copilot]
        due.copilotRequest = BoundedProcessCancellation()
        let busy = due.copilotLimitsDue(at: now, pageShows: false)
        due.copilotRequest = nil
        suite.expect(idle && !offline && !paused && !off && !busy,
                     "Copilot is not asked while offline, paused, turned off or already checking")
        NotchAgentSupport.used = false
        defer { NotchAgentSupport.used = true }
        suite.expect(!due.copilotLimitsDue(at: now, pageShows: false) && due.copilotLimitsDue(at: now, pageShows: true),
                     "Copilot is not asked while nothing shows or alerts on the limits, and the page's Limits card counts")
        for _ in 0..<3 { due.copilotCheck.end(.failure(.unreachable)) }
        due.networkChanged(online: false)
        due.networkChanged(online: true)
        suite.expect(due.copilotCheck.interval == 300, "back online the wait for Copilot starts over")
    }

    private static func page(_ suite: TestSuite) {
        typealias Support = Vorssaint_NotchAgentSupport
        let domain = "vorss.tests.copilot-limit"
        let defaults = UserDefaults(suiteName: domain)!
        defaults.removePersistentDomain(forName: domain)
        defer { defaults.removePersistentDomain(forName: domain) }
        let store = AgentUsageStore()
        let empty = store.snapshot(plans: [:], providers: [.copilot], now: now)
        store.setLimits(AgentLimits(provider: .copilot, windows: [
            AgentLimitWindow(id: "copilot.chat", kind: .monthly, minutes: 44_640, scope: nil, usedPercent: 61,
                             resetsAt: now.addingTimeInterval(4.5 * 86_400))], observedAt: now, source: .account))
        let snapshot = store.snapshot(plans: [:], providers: [.copilot], now: now)
        let card = NotchAgentTile(card: .limits, provider: .copilot)
        func providers(_ snapshot: AgentUsageSnapshot) -> [AgentProvider] {
            Support.pageProviders(snapshot: snapshot, hasCodexAccounts: false, hasClaudeAccount: false, in: defaults)
        }
        suite.expect(providers(empty).isEmpty && providers(snapshot) == [.copilot]
                        && Support.tiles(cards: [.limits], providers: [.copilot], snapshot: snapshot) == [card]
                        && Support.tiles(cards: [.limits], providers: [.copilot], snapshot: empty).isEmpty,
                     "Copilot's limit shows with no agent running and no log on this Mac, and takes no room without a reading")
        let limits = snapshot.limits[.copilot]
        suite.expect(!Support.limitsAreStale(limits, provider: .copilot, account: false, now: now.addingTimeInterval(20 * 60))
                        && Support.limitsAreStale(limits, provider: .copilot, account: false, now: now.addingTimeInterval(31 * 60)),
                     "a Copilot reading dims after missed checks")
        suite.expect(Support.focusedLimit(limits, focus: .weekly, now: now)?.kind == .monthly
                        && Support.restingLimit(snapshot, focus: .session, now: now)?.provider == .copilot,
                     "the closed island shows the month when Copilot has no session or week")
        let failures: [AgentCopilotServer.Failure] = [.missing, .needsSignIn, .outdated, .unreachable]
        suite.expect(AppLanguage.allCases.allSatisfy { language in
            let text = FeatureStrings.copilotLimit(language)
            return Set(failures.map(text.reason) + [text.unmetered]).count == failures.count + 1
        }, "Settings says in every language why Copilot's limit is missing")
    }

    /// Speaks the tool's protocol: a header with the body's length, an empty
    /// line, then the body with no line break after it.
    private static let standIn = #"""
    #!/bin/sh
    export LC_ALL=C
    [ -z "$GH_TOKEN" ] && [ "$COPILOT_AUTO_UPDATE" = false ] || exit 2
    [ "$1 $2 $3 $4 $5 $6" = "--headless --stdio --no-auto-update --log-level none --log-dir" ] || exit 2
    printf '%s\n' "$7" > "$HOME/logs"
    mkdir -p "$7"
    [ "$STAND_IN" = exit ] && exit 0
    say() { printf 'Content-Length: %s\r\n\r\n%s' "${#1}" "$1"; }
    while IFS= read -r header; do
      length=$(printf '%s' "$header" | tr -dc 0-9)
      IFS= read -r blank
      body=$(dd bs=1 count="$length" 2>/dev/null)
      [ "$STAND_IN" = silent ] && continue
      [ "$STAND_IN" = unmeasured ] && { printf 'Content-Type: json\r\n\r\n{}'; continue; }
      case "$body" in
        *'"method":"account.getQuota"'*)
          case "$STAND_IN" in
            signedOut) say '{"jsonrpc":"2.0","id":1,"error":{"code":-32603,"message":"Request account.getQuota failed with message: Not authenticated. Please authenticate first."}}' ;;
            old) say '{"jsonrpc":"2.0","id":1,"error":{"code":-32601,"message":"Unhandled method account.getQuota"}}' ;;
            broken) say '{"jsonrpc":"2.0","id":1,"error":{"code":-32603,"message":"fetch failed"}}' ;;
            *) say '{"jsonrpc":"2.0","method":"notice","params":{"text":"é"}}'
               say '{"jsonrpc":"2.0","id":9,"result":{}}'
               say '{"jsonrpc":"2.0","id":1,"result":{"quotaSnapshots":{"premium_interactions":{"isUnlimitedEntitlement":false,"entitlementRequests":1000,"usedRequests":610,"remainingPercentage":39,"resetDate":"2099-01-01T00:00:00.000Z"}}}}' ;;
          esac ;;
        *'"method":"account.getCurrentAuth"'*)
          if [ "$STAND_IN" = nameless ]; then say '{"jsonrpc":"2.0","id":2,"error":{"code":-32601,"message":"Unhandled method"}}'
          else say '{"jsonrpc":"2.0","id":2,"result":{"authInfo":{"login":"octocat-é","copilotUser":{"access_type_sku":"copilot_enterprise_seat_quota","copilot_plan":"enterprise"}}}}'; fi ;;
        *) exit 4 ;;
      esac
    done
    """#
}

/// The production rules, beside the stand-in the service fixture uses.
private typealias Vorssaint_NotchAgentSupport = NotchAgentSupport
