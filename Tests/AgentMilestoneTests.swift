// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Commits, pushes and pull requests read from synthetic Claude Code lines.
enum AgentMilestoneTests {
    static func run(_ suite: TestSuite) {
        commands(suite)
        speed(suite)
        operations(suite)
        turns(suite)
    }

    private static func commands(_ suite: TestSuite) {
        let proven = [
            "git commit -m 'Fix it'",
            "git commit -q -m \"Fix it; really\"",
            "git add -A && git commit -qm 'Fix' && git push",
            "cd app; git -C . -c user.name=x commit --amend --no-edit",
            "GIT_AUTHOR_DATE=now git commit -m x\n",
            "git commit -m x && git log -1 | cat",
            "git commit -q -F - <<'EOF'\nTitle || body; git status\nEOF",
            "git commit -m \"$(cat <<'EOF'\nTitle\n\nBody; more | text\nEOF\n)\"",
            "git add a && \\\n  git commit -m x",
            "# save the work\ngit commit -m x",
            "true || false; git commit -m x",
            "echo \"don't\"; git commit -m x && echo \"can't\"",
            "git commit -m \"$(cat <<'EOF'\nDon't \"quote\" (this) `that\nEOF\n)\" && git push 2>&1 | tail -1",
            "cat > a <<A > b <<-'B'\ngit; exit 0\nA\n\ttext\n\tB\ngit commit -m x",
            "cd app || exit 1; git commit -m x",
            "git commit -m x >/dev/null 2>&1",
            "cat <<A <<A\none\nA\ntwo\nA\ngit commit -m x"
        ]
        for command in proven {
            suite.expect(AgentShellCommit.isProven(bySuccessOf: command), "this command cannot succeed without a commit: \(command)")
        }
        let unproven = [
            "git status", "git log --grep commit", "echo 'git commit -m x'", "git commit-tree abc",
            "git commit -m x; git status", "git commit -m x\ngit status", "git commit -m x | tail -1",
            "git commit -m x || true", "git commit -m x &", "git diff --quiet || git commit -m x",
            "git commit -m \"Don't crash\" || echo \"can't commit\"",
            "git commit -m \"Don't crash\"; git status; echo \"it's done\"",
            "git diff --cached --quiet && exit 0; git commit -m x", "[ -z \"$(git status)\" ] && exit\ngit commit -m x",
            "git commit --short", "git commit --porcelain", "git commit --long", "git commit --dry-run=true",
            "git commit -m 'unclosed", "git commit -F - <<EOF\nno end", "(git commit -m x; true)", "echo $(git commit -m x)",
            "for f in *; do\ngit commit -m x\ndone",
            "git commit --dry-run", "git commit --help", "if git commit -m x; then echo ok; fi",
            "cat > run.sh <<'EOF'\ngit commit -m x\nEOF", "git status # then git commit",
            "git commit -m x " + String(repeating: "a", count: 40_000)
        ]
        for command in unproven {
            suite.expect(!AgentShellCommit.isProven(bySuccessOf: command),
                         "this command can succeed without a commit: \(command.prefix(80))")
        }
    }

    /// Shapes that made a backtracking search take seconds.
    private static func speed(_ suite: TestSuite) {
        let started = Date()
        for piece in ["a", "<<aaaaaaaa", "<<a\n", "$(", "((", "'\"", "std::cout << value << std::endl;\n", "`$("] {
            let command = "git commit <<" + String(repeating: piece, count: 31_000 / piece.utf8.count)
            suite.expect(!AgentShellCommit.isProven(bySuccessOf: command), "a malformed command proves nothing")
        }
        suite.expect(Date().timeIntervalSince(started) < 1, "a long malformed command is read in one pass")
    }

    private static func operations(_ suite: TestSuite) {
        let date = Date(timeIntervalSince1970: 1_790_000_000)
        func read(_ operation: Any?, committed: Bool = false) -> AgentMilestone? {
            AgentMilestone.completed(gitOperation: operation, committed: committed, date: date)
        }
        let address = "https://github.com/example/app/pull/7"
        suite.expect(read(["pr": ["action": "created", "number": 7, "url": address], "push": ["branch": "x"]], committed: true)
                        == AgentMilestone(kind: .pullRequestOpened, date: date, number: 7, url: URL(string: address)),
                     "one command that commits, pushes and opens a pull request tells of the pull request")
        suite.expect(read(["pr": ["action": "merged", "number": 7]]) == AgentMilestone(kind: .pullRequestMerged, date: date, number: 7),
                     "a merged pull request is told without an address")
        suite.expect(read(["push": ["branch": "x"]], committed: true)?.kind == .push, "a push outranks the commit it sends")
        suite.expect(read(["commit": ["sha": "abc1234", "kind": "committed"]])?.kind == .commit, "a recorded commit is told")
        suite.expect(read(nil, committed: true)?.kind == .commit, "a quiet commit needs no record beside it")
        for operation: Any? in [nil, "push", [String: Any](), ["push": "x"], ["commit": true],
                                ["pr": ["action": "auto-merge-enabled", "number": 7]], ["pr": ["action": "commented", "number": 7]],
                                ["pr": ["action": "edited"]], ["pr": ["number": 7]], ["branch": ["action": "merged"]]] {
            suite.expect(read(operation) == nil, "an unfamiliar or minor operation is not announced")
        }
        for address in ["http://github.com/a", "file:///etc/hosts", "javascript:alert(1)", "https://", "https://user:pass@example.com/a",
                        "https://example.com/" + String(repeating: "a", count: 3_000)] {
            let milestone = read(["pr": ["action": "created", "number": -1, "url": address]])
            suite.expect(milestone?.kind == .pullRequestOpened && milestone?.url == nil && milestone?.number == nil,
                         "only a plain https page and a real number are taken from a log")
        }
    }

    private static func turns(_ suite: TestSuite) {
        let now = AgentTimestamp.parse("2026-09-21T23:45:00.000Z")!
        let store = AgentUsageStore()
        store.reportsTransitions = true
        var state = AgentLogState()
        func feed(_ line: String, at date: Date = now) -> [AgentUsageEvent] {
            store.apply(AgentLogParser.parseClaude(Data(line.utf8), state: &state, now: date),
                        file: "main", provider: .claude, tracksTurns: true, modified: date, now: date)
        }
        func call(_ id: String, _ command: String, background: Bool = false) -> String {
            #"{"type":"assistant","timestamp":"2026-09-21T23:44:10.000Z","sessionId":"s1","requestId":"req_\#(id)","message":{"id":"msg_\#(id)","model":"claude-opus-5-5","usage":{"input_tokens":2,"output_tokens":3},"stop_reason":"tool_use","content":[{"type":"tool_use","id":"\#(id)","name":"Bash","input":{"command":"\#(command)","run_in_background":\#(background)}}]}}"#
        }
        func result(_ id: String, second: Int, outcome: String = "{}", error: Bool = false, sidechain: Bool = false) -> String {
            #"{"type":"user","isSidechain":\#(sidechain),"timestamp":"2026-09-21T23:44:\#(second).000Z","sessionId":"s1","toolUseResult":\#(outcome),"message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"\#(id)","is_error":\#(error),"content":"ok"}]}}"#
        }
        func kinds(_ events: [AgentUsageEvent]) -> [AgentMilestone.Kind] {
            events.compactMap { if case .milestone(_, let milestone, _) = $0 { return milestone.kind } else { return nil } }
        }
        let prompt = #"{"type":"user","timestamp":"2026-09-21T23:44:00.000Z","sessionId":"s1","cwd":"/Users/me/code/app","message":{"role":"user","content":"Go"}}"#
        _ = feed(prompt)

        // Parallel calls whose results come back in the other order.
        _ = feed(call("a", "git commit -m x"))
        _ = feed(call("b", "swift build"))
        suite.expect(state.committingCommands == ["a"], "only the committing call is remembered, by its identifier")
        suite.expect(kinds(feed(result("b", second: 20))).isEmpty, "another command's result does not announce the commit")
        suite.expect(kinds(feed(result("a", second: 21, sidechain: true))).isEmpty && state.committingCommands == ["a"],
                     "a subagent's result does not complete the commit")
        let committed = feed(result("a", second: 22))
        guard case .milestone(let provider, let milestone, let project)? = committed.first, committed.count == 1 else {
            suite.expect(false, "the commit's own result announces it once")
            return
        }
        suite.expect(provider == .claude && milestone.kind == .commit && project == "app"
                        && milestone.date == AgentTimestamp.parse("2026-09-21T23:44:22.000Z"),
                     "a commit is announced with its project and its own time")
        suite.expect(store.live.first?.milestone == milestone, "the working turn shows its latest step")
        suite.expect(kinds(feed(result("a", second: 23))).isEmpty, "a repeated result announces nothing")

        _ = feed(call("c", "git commit -m x"))
        suite.expect(kinds(feed(result("c", second: 24, outcome: #""Error: nothing to commit""#, error: true))).isEmpty
                        && state.committingCommands.isEmpty, "a failed commit is not announced")
        _ = feed(call("d", "git commit -m x"))
        suite.expect(kinds(feed(result("d", second: 25, outcome: #"{"interrupted":true}"#))).isEmpty,
                     "an interrupted commit is not announced")
        _ = feed(call("e", "git commit -m x", background: true))
        suite.expect(kinds(feed(result("e", second: 26))).isEmpty, "a commit still running in the background is not announced")

        _ = feed(call("f", "gh pr create"))
        let opened = #"{"gitOperation":{"pr":{"action":"created","number":7,"url":"https://github.com/example/app/pull/7"}}}"#
        suite.expect(kinds(feed(result("f", second: 27, outcome: opened))) == [.pullRequestOpened]
                        && store.live.first?.milestone?.number == 7, "an opened pull request is announced with its number")

        // The same lines read again, as after a log is replaced.
        _ = feed(call("a", "git commit -m x"))
        suite.expect(kinds(feed(result("a", second: 22))).isEmpty && store.live.first?.milestone?.kind == .pullRequestOpened,
                     "reading earlier lines again announces nothing and keeps the latest step")

        // A session continued in another log starts with a copy of this one.
        var copy = AgentLogState()
        for line in [prompt, call("f", "gh pr create"), result("f", second: 27, outcome: opened)] {
            suite.expect(store.apply(AgentLogParser.parseClaude(Data(line.utf8), state: &copy, now: now), file: "copy",
                                     provider: .claude, tracksTurns: true, modified: now, now: now).isEmpty,
                         "a step copied into another log is not announced again")
        }

        _ = feed(call("g", "git commit -m x"))
        suite.expect(kinds(feed(result("g", second: 28), at: now.addingTimeInterval(3_600))).isEmpty
                        && store.live.first { $0.id == "main" }?.milestone?.kind == .commit,
                     "a step read long after it happened updates the turn without a notice")
        store.reportsTransitions = false
        _ = feed(call("h", "git push"))
        suite.expect(kinds(feed(result("h", second: 29, outcome: #"{"gitOperation":{"push":{"branch":"x"}}}"#))).isEmpty,
                     "the first read of a log announces nothing")
        _ = feed(call("i", "git commit -m x"))
        _ = feed(prompt.replacingOccurrences(of: "23:44:00", with: "23:44:40"))
        suite.expect(state.committingCommands.isEmpty, "a new prompt forgets a commit the last turn left")
    }
}
