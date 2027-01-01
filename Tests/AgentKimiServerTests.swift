// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Kimi Code's account limits, asked of the server its CLI starts.
enum AgentKimiServerTests {
    static func run(_ suite: TestSuite) {
        answers(suite)
        endpoints(suite)
        conversation(suite)
    }

    private static func json(_ text: String) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] ?? [:]
    }

    private static func answers(_ suite: TestSuite) {
        let now = AgentTimestamp.parse("2026-12-08T00:00:00Z")!
        let ok = json(#"{"code":0,"msg":"success","data":{"kind":"ok","quota":{"usages":{"limit5h":{"usedRatio":0.5518,"resetAt":"2026-12-08T01:41:51Z"},"limit7d":{"usedRatio":0.1,"resetAt":"2026-12-12T00:00:00Z"},"monthTotal":{"usedRatio":0.2456,"resetAt":"2026-12-30T00:00:00Z"},"monthCode":{"usedRatio":0.2256,"resetAt":"2026-12-30T00:00:00Z"}},"extraUsage":null}},"request_id":"r"}"#)
        if case .success(let limits) = AgentKimiServer.limits(ok, observed: now) {
            let ids = limits.windows.map(\.id)
            suite.expect(limits.provider == .kimi && limits.source == .account
                            && ids == ["kimi.5h", "kimi.7d", "kimi.mt", "kimi.mc"],
                         "a Kimi usage answer gives its session, weekly and monthly windows")
            let session = limits.windows[0]
            suite.expect(session.kind == .session && session.minutes == 300 && abs(session.usedPercent - 55.18) < 0.001
                            && session.resetsAt == AgentTimestamp.parse("2026-12-08T01:41:51Z"),
                         "Kimi's used ratio becomes a percentage with its renewal")
            suite.expect(limits.windows[3].kind == .other && limits.windows[3].scope == "Code"
                            && limits.windows[2].scope == nil, "the coding month keeps its own name")
        } else {
            suite.expect(false, "a Kimi usage answer gives its session, weekly and monthly windows")
        }
        let partial = json(#"{"data":{"kind":"ok","quota":{"usages":{"limit5h":{"usedRatio":1.7,"resetAt":"2026-12-07T00:00:00Z"},"monthTotal":{"usedRatio":1.7}}}}}"#)
        if case .success(let limits) = AgentKimiServer.limits(partial, observed: now) {
            suite.expect(limits.windows.map(\.id) == ["kimi.mt"] && limits.windows[0].usedPercent == 100,
                         "a renewed Kimi window is dropped and an overspent one is full")
        } else {
            suite.expect(false, "a renewed Kimi window is dropped and an overspent one is full")
        }
        let signedOut = json(#"{"data":{"kind":"error","message":"Not logged in","status":401}}"#)
        suite.expect(AgentKimiServer.limits(signedOut, observed: now) == .failure(.needsSignIn),
                     "a signed-out Kimi Code asks for sign-in")
        let failed = json(#"{"data":{"kind":"error","message":"Failed to fetch: request timed out."}}"#)
        suite.expect(AgentKimiServer.limits(failed, observed: now) == .failure(.unreachable),
                     "a Kimi fetch that failed is retried later")
        let empty = json(#"{"data":{"kind":"ok","quota":{"usages":{}}}}"#)
        suite.expect(AgentKimiServer.limits(empty, observed: now) == .failure(.needsSignIn),
                     "an account without an allowance, as with an API key, has no limits")
        let reading = AgentLimits(provider: .kimi, windows: [
            AgentLimitWindow(id: "kimi.5h", kind: .session, minutes: 300, scope: nil, usedPercent: 10,
                             resetsAt: now.addingTimeInterval(60))], observedAt: now, source: .account)
        suite.expect(AgentKimiServer.current(reading, now: now) == reading
                        && AgentKimiServer.current(reading, now: now.addingTimeInterval(61)) == nil,
                     "a Kimi window leaves once it renews")
        suite.expect(AgentKimiServer.interval(after: nil, pageVisible: true) == AgentClaudeServer.freshness
                        && AgentKimiServer.interval(after: .missing, pageVisible: true) == AgentClaudeServer.settledRetry
                        && AgentKimiServer.interval(after: .unreachable, repeated: 2, pageVisible: false)
                            == AgentClaudeServer.retryAfter * 2,
                     "Kimi checks keep Claude's cadence and back off on failure")
    }

    private static func endpoints(_ suite: TestSuite) {
        let local = AgentKimiServer.endpoint(json(#"{"origin":"http://127.0.0.1:58627","ws_url":"ws://x","token":"t"}"#))
        suite.expect(local?.url.absoluteString == "http://127.0.0.1:58627/api/v1/oauth/usage" && local?.token == "t",
                     "the Kimi server's startup line names the usage endpoint and its token")
        suite.expect(AgentKimiServer.endpoint(json(#"{"origin":"http://example.com:58627","token":"t"}"#)) == nil
                        && AgentKimiServer.endpoint(json(#"{"origin":"http://127.0.0.1:1","token":""}"#)) == nil,
                     "a token is only ever sent to this Mac")
        let home = URL(fileURLWithPath: "/Users/me", isDirectory: true)
        let paths = AgentKimiServer.candidates(home: home, searchPath: "/custom/bin:relative").map(\.path)
        suite.expect(paths.prefix(4) == ["/Users/me/.local/bin/kimi", "/Users/me/.kimi-code/bin/kimi",
                                         "/opt/homebrew/bin/kimi", "/usr/local/bin/kimi"]
                        && paths.contains("/custom/bin/kimi") && !paths.contains("relative/kimi"),
                     "Kimi Code CLI is looked for where its installers put it")
        let environment = AgentKimiServer.environment(["PATH": "/usr/bin", "KIMI_API_KEY": "k", "HOME": "/h"], home: home)
        suite.expect(environment["KIMI_API_KEY"] == nil && environment["KIMI_DISABLE_TELEMETRY"] == "1"
                        && environment["HOME"] == "/h" && environment["PATH"]?.hasPrefix("/usr/bin:") == true,
                     "a Kimi check keeps the CLI's own sign-in and sends no telemetry")
    }

    /// A stand-in `kimi` that serves one answer the way `kimi web --json` does.
    private static func conversation(_ suite: TestSuite) {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "kimi-server-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let tool = folder.appending(path: "kimi")
        let server = folder.appending(path: "server.py")
        let python = """
        import http.server, json, sys
        class H(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                ok = self.path == "/api/v1/oauth/usage" and self.headers.get("Authorization") == "Bearer minted"
                body = json.dumps({"code": 0, "data": {"kind": "ok", "quota": {"usages": {
                    "limit5h": {"usedRatio": 0.25, "resetAt": "2099-01-01T00:00:00Z"}}}}} if ok else {}).encode()
                self.send_response(200 if ok else 401)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)
            def log_message(self, *a): pass
        s = http.server.HTTPServer(("127.0.0.1", 0), H)
        print(json.dumps({"origin": "http://127.0.0.1:%d" % s.server_port, "token": "minted"}), flush=True)
        s.serve_forever()
        """
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try python.write(to: server, atomically: true, encoding: .utf8)
            let script = "#!/bin/sh\n[ \"$1 $2 $3\" = \"web --json --no-open\" ] || exit 2\nexec /usr/bin/python3 -I \"\(server.path)\"\n"
            try script.write(to: tool, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        } catch {
            suite.expect(false, "the Kimi stand-in is written: \(error)")
            return
        }
        let result = AgentKimiServer.Request().run(tool, environment: ["PATH": "/usr/bin:/bin"], timeout: 15)
        if case .success(let limits) = result {
            suite.expect(limits.windows.map(\.id) == ["kimi.5h"] && limits.windows[0].usedPercent == 25,
                         "Kimi limits come from the server the CLI starts, with the token it minted")
        } else {
            suite.expect(false, "Kimi limits come from the server the CLI starts, with the token it minted: \(result)")
        }
        let cancelled = AgentKimiServer.Request()
        cancelled.cancel()
        suite.expect(cancelled.run(tool, environment: ["PATH": "/usr/bin:/bin"]) == .failure(.unreachable),
                     "a cancelled Kimi check starts nothing")
        let silent = folder.appending(path: "silent")
        try? "#!/bin/sh\nexit 0\n".write(to: silent, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: silent.path)
        suite.expect(AgentKimiServer.Request().run(silent, environment: [:], timeout: 5) == .failure(.outdated),
                     "a Kimi CLI without a usage server is too old")
    }
}
