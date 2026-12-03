// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum AgentMeterSessionTests {
    static func run(_ suite: TestSuite) {
        cursorLog(suite)
        cursorUsage(suite)
        meterDetail(suite)
    }

    private static func meterDetail(_ suite: TestSuite) {
        let now = Date()
        let live = [AgentLiveSession(id: "1", provider: .cursor, started: now.addingTimeInterval(-30),
                                     lastActivity: now, model: "", project: "demo-app", tokens: AgentTokens(), cost: 0)]
        let limits = AgentLimits(provider: .cursor, windows: [
            AgentLimitWindow(id: "plan", kind: .weekly, minutes: nil, scope: nil, usedPercent: 45,
                             resetsAt: now.addingTimeInterval(3_600))
        ], observedAt: now, source: .account)
        let text = NotchAgentSupport.meterDetail(provider: .cursor, live: live, waiting: true,
                                                 reason: "Ship it?", limits: limits, now: now)
        let strings = FeatureStrings.notchAgents(.enUS)
        suite.expect(text.contains("Cursor") && text.contains(strings.waitingReason("Ship it?"))
                        && text.contains("demo-app") && text.contains("used") && text.contains("resets"),
                     "hover text carries state, reason, project, plan use and reset")
        suite.expect(NotchAgentSupport.meterDetail(provider: .claude, live: [], waiting: true, reason: nil)
                        .contains(strings.waitingForYou),
                     "waiting without a reason still says so")
    }

    private static func cursorLog(_ suite: TestSuite) {
        let reader = CursorReader()
        var state = AgentLogState()
        state.session = "chat"
        state.project = "demo-app"
        let user = Data(#"{"role":"user","message":{"content":[{"type":"text","text":"hi"}]}}"#.utf8)
        let ask = Data(#"{"role":"assistant","message":{"content":[{"type":"tool_use","name":"AskQuestion","input":{"title":"Ship it?"}}]}}"#.utf8)
        let ended = Data(#"{"type":"turn_ended","status":"success"}"#.utf8)
        let began = reader.parse(user, state: &state, now: Date())
        suite.expect(began.contains { if case .turnBegan = $0 { return true }; return false }
                        && !state.cursorWaiting && state.cursorWaitingReason == nil,
                     "a user line opens a turn and is not waiting")
        _ = reader.parse(ask, state: &state, now: Date())
        suite.expect(state.cursorWaiting && state.turnOpen && state.cursorWaitingReason == "Ship it?",
                     "AskQuestion waits while the turn is open and keeps its title")
        let paused = reader.parse(ended, state: &state, now: Date())
        suite.expect(state.cursorWaiting && state.turnOpen
                        && !paused.contains { if case .turnEnded = $0 { return true }; return false },
                     "Cursor ending its turn on a question does not end the turn")
        let reply = Data(#"{"role":"user","message":{"content":[{"type":"text","text":"go"}]}}"#.utf8)
        let answered = reader.parse(reply, state: &state, now: Date())
        suite.expect(!state.cursorWaiting && state.turnOpen && state.cursorWaitingReason == nil
                        && !answered.contains { if case .turnBegan = $0 { return true }; return false },
                     "the person's answer carries the same turn on")

        // Waiting detection leaves the existing reader's results alone.
        var done = AgentLogState()
        let answer = Data(#"{"role":"assistant","message":{"content":[{"type":"text","text":"done"}]}}"#.utf8)
        _ = reader.parse(user, state: &done, now: Date())
        _ = reader.parse(answer, state: &done, now: Date())
        let finished = reader.parse(ended, state: &done, now: Date())
        suite.expect(!done.cursorWaiting && !done.turnOpen
                        && finished.contains { if case .turnEnded(_, true, _) = $0 { return true }; return false },
                     "a successful turn still ends as completed")

        var metered = AgentLogState()
        metered.session = "chat"
        let usage = Data(#"{"role":"assistant","timestamp":"2026-11-18T00:00:01Z","message":{"model":"fixture-unpriced","content":[{"type":"tool_use","name":"AskQuestion","input":{"title":"Ship it?"}}],"usage":{"message_id":"m1","input_tokens":10,"output_tokens":5}}}"#.utf8)
        let entries = reader.parse(usage, state: &metered, now: AgentTimestamp.parse("2026-11-18T00:00:02Z")!)
        suite.expect(metered.cursorWaiting && entries.contains { if case .usage = $0 { return true }; return false },
                     "a question reply still reports the tokens it used")
    }

    private static func cursorUsage(_ suite: TestSuite) {
        let now = AgentTimestamp.parse("2026-10-06T12:00:00.000Z")!
        let json = Data("""
        {"billingCycleStart":"2026-09-20T00:00:00.000Z","billingCycleEnd":"2026-10-20T00:00:00.000Z",\
        "membershipType":"pro","individualUsage":{"plan":{"used":4500,"limit":10000,"totalPercentUsed":45.2,\
        "autoPercentUsed":40,"apiPercentUsed":50},"onDemand":{"used":200,"limit":1000}}}
        """.utf8)
        let reading = AgentCursorAccountUsage.reading(from: json, now: now)
        suite.expect(reading?.limits.provider == .cursor && reading?.limits.source == .account
                        && reading?.planName == "Pro",
                     "Cursor's usage summary becomes an account reading with the plan name")
        suite.expect(reading?.limits.windows.count == 2
                        && abs((reading?.limits.windows.first?.usedPercent ?? 0) - 45.2) < 0.01
                        && reading?.limits.windows.first?.resetsAt == AgentTimestamp.parse("2026-10-20T00:00:00.000Z"),
                     "the plan window carries the used percent and billing-cycle end")
        suite.expect(AgentCursorAccountUsage.reading(from: Data("{}".utf8), now: now) == nil,
                     "an empty summary is not a reading")

        // sub = auth0|user_abc, exp far in the future
        let header = Data(#"{"alg":"none"}"#.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .trimmingCharacters(in: CharacterSet(charactersIn: "="))
        let payloadJSON = #"{"sub":"auth0|user_abc","exp":4102444800}"#
        var payload = Data(payloadJSON.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        while payload.last == "=" { payload.removeLast() }
        let token = "\(header).\(payload).sig"
        let session = AgentCursorAccountUsage.Session(accessToken: token, userID: "user_abc",
                                                      expiresAt: Date(timeIntervalSince1970: 4_102_444_800))
        suite.expect(session.isUsable && session.cookieHeader.contains("user_abc%3A%3A"),
                     "the app session builds the cookie Cursor's API expects")

        func login(_ id: String) -> AgentCursorAccountUsage.Session {
            AgentCursorAccountUsage.Session(accessToken: "t", userID: id,
                                            expiresAt: Date(timeIntervalSince1970: 4_102_444_800))
        }
        var identity = AgentCursorAccountUsage.Identity()
        suite.expect(identity.observe(login("a")) && identity.accountID == "a",
                     "first sight of an account starts a clean reading")
        suite.expect(!identity.observe(login("a")), "the same account keeps its reading")
        suite.expect(identity.accepts(requestedFor: "a", current: login("a")),
                     "a reply for the signed-in account is applied")
        suite.expect(!identity.accepts(requestedFor: "a", current: login("b")),
                     "a reply asked for the previous account is ignored after a switch")
        suite.expect(!identity.accepts(requestedFor: "a", current: nil),
                     "a reply is ignored once the app has signed out")
        suite.expect(identity.observe(login("b")) && identity.accountID == "b"
                        && !identity.accepts(requestedFor: "a", current: login("b")),
                     "switching accounts drops the old reading and refuses the old account's reply")
        suite.expect(identity.observe(nil) && identity.accountID == nil && !identity.observe(nil),
                     "signing out drops the reading once")
        identity.reset()
        suite.expect(identity.accountID == nil, "turning the option off forgets the account")
        let domain = "com.vorssaint.tests.cursor-plan.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        suite.expect(!NotchAgentSupport.cursorPlanEnabled(in: defaults),
                     "Cursor plan lookup is off until the person turns it on")
        defaults.set(true, forKey: DefaultsKey.notchAgentsCursorPlan)
        suite.expect(NotchAgentSupport.cursorPlanEnabled(in: defaults), "the person's yes enables the lookup")
    }
}
