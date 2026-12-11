// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Kimi Code's own local server, started for one question at a time, answers
/// for the account. `kimi web --json` signs in with Kimi Code's credentials,
/// which Vorssaint never reads, and prints a bearer token it mints for that
/// process alone; the server is stopped as soon as the answer arrives.
enum AgentKimiServer {
    enum Failure: Error, Equatable {
        /// Kimi Code CLI is not on this Mac.
        case missing
        /// Kimi Code is signed out, or signed in with an API key, which has no plan.
        case needsSignIn
        /// A Kimi Code CLI from before its server reported usage.
        case outdated
        /// No answer that says what happened.
        case unreachable
    }

    static let timeout: TimeInterval = 25
    static let path = "/api/v1/oauth/usage"
    /// A month's allowance renews on a calendar date; thirty days names it.
    static let monthMinutes = 43_200

    /// How long after the last check the CLI is asked again, as for Claude.
    static func interval(after failure: Failure?, repeated: Int = 1, pageVisible: Bool) -> TimeInterval {
        switch failure {
        case nil: return pageVisible ? AgentClaudeServer.freshness : AgentClaudeServer.backgroundFreshness
        case .unreachable?:
            return min(AgentClaudeServer.settledRetry,
                       AgentClaudeServer.retryAfter * Double(1 << min(3, max(0, repeated - 1))))
        case .missing?, .needsSignIn?, .outdated?: return AgentClaudeServer.settledRetry
        }
    }

    /// Where the installer, Homebrew and npm put `kimi`, then the app's PATH
    /// and the folders Node version managers keep global tools in.
    static func candidates(home: URL, searchPath: String? = nil) -> [URL] {
        var folders: [String] = [home.appending(path: ".local/bin").path, home.appending(path: ".kimi-code/bin").path,
                                 "/opt/homebrew/bin", "/usr/local/bin"]
        folders += (searchPath ?? "").split(separator: ":").map(String.init).filter { $0.hasPrefix("/") }
        folders += AgentClaudeServer.toolFolders(home: home)
        return folders.map { URL(fileURLWithPath: $0, isDirectory: true).appending(path: "kimi") }
    }

    static func executable(home: URL, searchPath: String? = nil) -> URL? {
        candidates(home: home, searchPath: searchPath).first {
            var directory: ObjCBool = false
            return FileManager.default.fileExists(atPath: $0.path, isDirectory: &directory) && !directory.boolValue
                && FileManager.default.isExecutableFile(atPath: $0.path)
        }
    }

    /// The app's environment for a check. The CLI keeps to its own home and
    /// sign-in, and sends no telemetry for a check the person did not start.
    static func environment(_ base: [String: String], home: URL) -> [String: String] {
        var environment = base.filter { !$0.key.hasPrefix("KIMI_") }
        environment["KIMI_DISABLE_TELEMETRY"] = "1"
        environment["PATH"] = AgentClaudeServer.searchPath(after: environment["PATH"] ?? "/usr/bin:/bin", home: home)
        return environment
    }

    /// The server's startup line: where it listens and the token it minted.
    static func endpoint(_ line: [String: Any]) -> (url: URL, token: String)? {
        guard let origin = line["origin"] as? String, let token = line["token"] as? String, !token.isEmpty,
              let base = URL(string: origin), let host = base.host,
              ["127.0.0.1", "localhost", "::1"].contains(host),
              let url = URL(string: origin.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + path)
        else { return nil }
        return (url, token)
    }

    /// The usage answer, `{ code, msg, data: { kind, quota } }`.
    static func limits(_ response: [String: Any], observed: Date) -> Result<AgentLimits, Failure> {
        guard let data = response["data"] as? [String: Any] else { return .failure(.unreachable) }
        guard data["kind"] as? String == "ok" else {
            let status = (data["status"] as? NSNumber)?.intValue
            let message = "\(data["message"] ?? "") \(data["errorCode"] ?? "")".lowercased()
            if status == 401 || status == 403 || message.contains("login") || message.contains("auth")
                || message.contains("oauth") || message.contains("sign") { return .failure(.needsSignIn) }
            return .failure(.unreachable)
        }
        guard let usages = (data["quota"] as? [String: Any])?["usages"] as? [String: Any] else { return .failure(.unreachable) }
        let windows: [AgentLimitWindow] = [
            ("limit5h", "kimi.5h", AgentLimitWindow.Kind.session, 300, nil as String?),
            ("limit7d", "kimi.7d", .weekly, 10_080, nil),
            ("monthTotal", "kimi.mt", .other, monthMinutes, nil),
            ("monthCode", "kimi.mc", .other, monthMinutes, "Code")].compactMap { key, id, kind, minutes, scope in
                guard let window = usages[key] as? [String: Any], let ratio = window["usedRatio"] as? NSNumber,
                      CFGetTypeID(ratio) != CFBooleanGetTypeID(), ratio.doubleValue.isFinite else { return nil }
                let end = (window["resetAt"] as? String).flatMap(AgentTimestamp.parse)
                // A window that renewed before the reading says nothing about now.
                if let end, end <= observed { return nil }
                return AgentLimitWindow(id: id, kind: kind, minutes: minutes, scope: scope,
                                        usedPercent: min(100, max(0, ratio.doubleValue * 100)), resetsAt: end)
            }
        guard !windows.isEmpty else { return .failure(.needsSignIn) }
        return .success(AgentLimits(provider: .kimi, windows: windows, observedAt: observed, source: .account))
    }

    /// Drops windows whose renewal has passed, as for Claude's account reading.
    static func current(_ reading: AgentLimits?, now: Date) -> AgentLimits? {
        AgentClaudeServer.current(reading, now: now)
    }

    /// A cancellable, short-lived server; pause or turning Kimi off ends it.
    final class Request {
        private let lock = NSLock()
        private var cancelled = false
        private var conversation: AgentCLIConversation?
        private var task: URLSessionDataTask?

        func cancel() {
            let (active, request) = lock.withLock { () -> (AgentCLIConversation?, URLSessionDataTask?) in
                cancelled = true
                return (conversation, task)
            }
            request?.cancel()
            active?.end()
        }

        private var isCancelled: Bool { lock.withLock { cancelled } }

        func run(_ executable: URL, environment: [String: String],
                 timeout: TimeInterval = AgentKimiServer.timeout) -> Result<AgentLimits, Failure> {
            guard !isCancelled else { return .failure(.unreachable) }
            // Loopback only, no browser, a token for this process alone.
            let arguments = ["web", "--json", "--no-open"]
            guard let channel = AgentCLIConversation(executable, arguments: arguments,
                                                     environment: environment, timeout: timeout) else { return .failure(.unreachable) }
            let accepted = lock.withLock { () -> Bool in
                guard !cancelled else { return false }
                conversation = channel
                return true
            }
            defer {
                channel.end()
                lock.withLock { conversation = nil }
            }
            guard accepted else { return .failure(.unreachable) }
            var endpoint: (url: URL, token: String)?
            while endpoint == nil, let line = channel.next() {
                endpoint = AgentKimiServer.endpoint(line)
            }
            guard let endpoint else { return .failure(.outdated) }
            return fetch(endpoint, timeout: timeout)
        }

        private func fetch(_ endpoint: (url: URL, token: String), timeout: TimeInterval) -> Result<AgentLimits, Failure> {
            var request = URLRequest(url: endpoint.url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData,
                                     timeoutInterval: timeout)
            request.setValue("Bearer \(endpoint.token)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            let configuration = URLSessionConfiguration.ephemeral
            configuration.connectionProxyDictionary = [:]
            let session = URLSession(configuration: configuration)
            defer { session.invalidateAndCancel() }
            let done = DispatchSemaphore(value: 0)
            var result: Result<AgentLimits, Failure> = .failure(.unreachable)
            let task = session.dataTask(with: request) { data, response, _ in
                defer { done.signal() }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status == 404 { result = .failure(.outdated); return }
                guard status == 200, let data,
                      let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
                result = AgentKimiServer.limits(json, observed: Date())
            }
            let accepted = lock.withLock { () -> Bool in
                guard !cancelled else { return false }
                self.task = task
                return true
            }
            guard accepted else { return .failure(.unreachable) }
            task.resume()
            _ = done.wait(timeout: .now() + timeout)
            lock.withLock { self.task = nil }
            task.cancel()
            return isCancelled ? .failure(.unreachable) : result
        }
    }
}
