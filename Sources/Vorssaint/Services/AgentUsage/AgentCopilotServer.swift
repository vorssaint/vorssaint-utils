// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Asks GitHub Copilot's own command-line tool how much of the account's
/// monthly allowance is left, through the JSON-RPC server its SDK uses. The
/// tool signs in with its own credentials, which Vorssaint never reads. No
/// session is opened, so no prompt, model, tool, hook or MCP server runs.
enum AgentCopilotServer {
    enum Failure: Error, Equatable {
        case missing, needsSignIn, outdated, unreachable
    }

    struct Summary: Equatable {
        /// Nil for a plan without a monthly allowance to run out of, as an
        /// unlimited one or a seat its organization pays for by use.
        let limits: AgentLimits?
        let plan: AgentPlan?
        let login: String?
    }

    static let timeout: TimeInterval = 20
    /// A monthly allowance moves slowly, so it is asked as often as Codex's.
    static let freshness: TimeInterval = 5 * 60
    static let retryAfter: TimeInterval = 5 * 60
    /// Only the person can install, update or sign in to the tool.
    static let settledRetry: TimeInterval = 30 * 60

    /// How the checks have gone, and when the next one is due.
    struct Check: Equatable {
        private(set) var attempted = Date.distantPast
        private(set) var failure: Failure?
        /// The last check was answered, and the plan has no allowance to show.
        private(set) var unmetered = false
        /// Checks in a row without an answer: each doubles the wait.
        private(set) var unanswered = 0

        mutating func begin(at now: Date) { attempted = now }

        mutating func end(_ result: Result<Summary, Failure>) {
            switch result {
            case .success(let summary):
                (failure, unmetered, unanswered) = (nil, summary.limits == nil, 0)
            case .failure(let failure):
                self.failure = failure
                unmetered = false
                unanswered = failure == .unreachable ? unanswered + 1 : 0
            }
        }

        /// A check stopped on purpose says nothing: the next may start at once.
        mutating func cancel() { attempted = .distantPast }

        /// Those the network failed say nothing about how the tool is set up.
        mutating func backOnline() { unanswered = 0 }

        func isDue(at now: Date) -> Bool { now.timeIntervalSince(attempted) >= interval }

        var interval: TimeInterval {
            switch failure {
            case nil: return freshness
            case .unreachable?: return min(settledRetry, retryAfter * Double(1 << min(3, max(0, unanswered - 1))))
            case .missing?, .needsSignIn?, .outdated?: return settledRetry
            }
        }
    }

    // MARK: The tool

    /// Where the tool can be: where its installer, Homebrew and npm put it,
    /// along the app's PATH, where Node version managers, Bun and pnpm keep
    /// global tools, then where `gh copilot` downloads it.
    static func candidates(home: URL, searchPath: String? = nil) -> [URL] {
        var folders: [String] = [home.appending(path: ".local/bin").path, "/opt/homebrew/bin", "/usr/local/bin"]
        folders += (searchPath ?? "").split(separator: ":").map(String.init).filter { $0.hasPrefix("/") }
        folders += AgentClaudeServer.toolFolders(home: home)
        folders.append(home.appending(path: ".local/share/gh/copilot").path)
        return folders.map { URL(fileURLWithPath: $0, isDirectory: true).appending(path: "copilot") }
    }

    static func executable(home: URL, searchPath: String? = nil) -> URL? {
        candidates(home: home, searchPath: searchPath).first {
            var directory: ObjCBool = false
            return FileManager.default.fileExists(atPath: $0.path, isDirectory: &directory) && !directory.boolValue
                && FileManager.default.isExecutableFile(atPath: $0.path)
        }
    }

    /// The tool keeps its settings here once it has run. Without them it was
    /// never signed in, and asking would only make the folder.
    static func hasProfile(home: URL) -> Bool {
        var directory: ObjCBool = false
        return FileManager.default.fileExists(atPath: home.appending(path: ".copilot").path, isDirectory: &directory)
            && directory.boolValue
    }

    /// Which GitHub to ask and how to reach it still apply.
    static let networkSettings: Set<String> = ["COPILOT_GH_HOST", "COPILOT_SYSTEM_PROXY", "COPILOT_PROXY_KERBEROS",
                                               "COPILOT_PAC_EVALUATION_TIMEOUT_MS"]

    /// The app may itself have been opened by another agent or from a shell.
    /// A token, a provider or another profile from there must not replace the
    /// sign-in the tool keeps, and a check never updates the tool.
    static func environment(_ base: [String: String]) -> [String: String] {
        var environment = base.filter {
            networkSettings.contains($0.key)
                || (!$0.key.hasPrefix("COPILOT_") && !["GH_TOKEN", "GITHUB_TOKEN"].contains($0.key))
        }
        environment["COPILOT_AUTO_UPDATE"] = "false"
        return environment
    }

    /// The tool starts a log on every launch and removes its oldest one, so
    /// checks sharing its folder would soon push out the person's own.
    static func arguments(logs: URL) -> [String] {
        ["--headless", "--stdio", "--no-auto-update", "--log-level", "none", "--log-dir", logs.path]
    }

    // MARK: Checks

    static func check(home: URL, searchPath: String?, base: [String: String],
                      cancellation: BoundedProcessCancellation) -> Result<Summary, Failure> {
        guard let executable = executable(home: home, searchPath: searchPath) else { return .failure(.missing) }
        guard hasProfile(home: home) else { return .failure(.needsSignIn) }
        var environment = AgentCodexServer.environment(for: executable, searchPath: nil, base: base)
        environment["PATH"] = AgentClaudeServer.searchPath(after: environment["PATH"] ?? "", home: home)
        return ask(executable, environment: environment, cancellation: cancellation)
    }

    static func ask(_ executable: URL, environment: [String: String], cancellation: BoundedProcessCancellation,
                    timeout: TimeInterval = AgentCopilotServer.timeout) -> Result<Summary, Failure> {
        let logs = FileManager.default.temporaryDirectory.appending(path: "vorssaint-copilot-\(UUID().uuidString)",
                                                                    directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: logs) }
        guard !cancellation.isCancelled,
              let conversation = AgentCopilotConversation(executable, arguments: arguments(logs: logs),
                                                          environment: self.environment(environment), timeout: timeout,
                                                          cancellation: cancellation) else { return .failure(.unreachable) }
        defer { conversation.end() }
        return conversation.ask("account.getQuota").flatMap { result in
            guard result["quotaSnapshots"] is [String: Any] else { return .failure(.unreachable) }
            // Only names the plan and tells one account from another, so a
            // tool that cannot say still gives the allowance.
            let account = (try? conversation.ask("account.getCurrentAuth").get())?["authInfo"] as? [String: Any]
            guard !cancellation.isCancelled else { return .failure(.unreachable) }
            return .success(Summary(limits: limits(result, observed: Date()),
                                    plan: plan(account?["copilotUser"] as? [String: Any]),
                                    login: account?["login"] as? String))
        }
    }

    // MARK: Answers

    /// The allowance agents spend. Paid plans meter it as premium
    /// interactions, in requests or in credits; Copilot Free reports those
    /// as an empty placeholder and meters chat. Inline completions are left
    /// out: no agent uses them.
    static func limits(_ result: [String: Any], observed: Date) -> AgentLimits? {
        guard let quotas = result["quotaSnapshots"] as? [String: Any],
              let window = ["premium_interactions", "chat"].lazy.compactMap({ name in
                  (quotas[name] as? [String: Any]).flatMap { window($0, id: "copilot.\(name)", observed: observed) }
              }).first else { return nil }
        return AgentLimits(provider: .copilot, windows: [window], observedAt: observed, source: .account)
    }

    private static func window(_ quota: [String: Any], id: String, observed: Date) -> AgentLimitWindow? {
        // An unlimited quota, and one with nothing in it, still say 100% left.
        guard quota["isUnlimitedEntitlement"] as? Bool != true,
              let entitlement = number(quota["entitlementRequests"]), entitlement > 0,
              let used = number(quota["remainingPercentage"]).map({ 100 - $0 })
                ?? number(quota["usedRequests"]).map({ $0 / entitlement * 100 }) else { return nil }
        let resets = (quota["resetDate"] as? String).flatMap(AgentTimestamp.parse).flatMap { $0 > observed ? $0 : nil }
        return AgentLimitWindow(id: id, kind: .monthly, minutes: resets.flatMap(length), scope: nil,
                                usedPercent: min(100, max(0, used)), resetsAt: resets)
    }

    /// A number, never a switch, which JSON decoding also hands over as one.
    private static func number(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              number.doubleValue.isFinite else { return nil }
        return number.doubleValue
    }

    /// How long the month before a renewal is: GitHub renews on UTC dates.
    private static func length(before resets: Date) -> Int? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar.date(byAdding: .month, value: -1, to: resets).map { Int(resets.timeIntervalSince($0) / 60) }
    }

    /// The plan's own name, untranslated. A name this version does not know
    /// is left out rather than shown raw.
    static func plan(_ user: [String: Any]?) -> AgentPlan? {
        let name: String?
        switch user?["access_type_sku"] as? String {
        case "free_limited_copilot": name = "Free"
        case "free_educational_quota": name = "Student"
        default:
            name = (user?["copilot_plan"] as? String).flatMap {
                ["free": "Free", "individual": "Pro", "individual_pro": "Pro+", "individual_max": "Max",
                 "individual_edu": "Student", "business": "Business", "enterprise": "Enterprise"][$0]
            }
        }
        return name.map { AgentPlan(name: $0, monthlyPrice: nil) }
    }

    static func failure(_ error: Any?) -> Failure {
        let error = error as? [String: Any]
        let message = (error?["message"] as? String ?? "").lowercased()
        if (error?["code"] as? NSNumber)?.intValue == -32601 { return .outdated }
        if message.contains("not authenticated") || message.contains("authenticate first") { return .needsSignIn }
        return .unreachable
    }
}

/// The tool's JSON-RPC on the shared bounded CLI transport.
private final class AgentCopilotConversation: AgentCLIConversation {
    private var lastID = 0

    init?(_ executable: URL, arguments: [String], environment: [String: String], timeout: TimeInterval,
          cancellation: BoundedProcessCancellation) {
        super.init(executable, arguments: arguments, environment: environment, timeout: timeout,
                   cancellation: cancellation, framing: .contentLength)
    }

    func ask(_ method: String) -> Result<[String: Any], AgentCopilotServer.Failure> {
        lastID += 1
        let id = lastID
        guard send(["jsonrpc": "2.0", "id": id, "method": method, "params": [String: Any]()])
        else { return .failure(.unreachable) }
        while let message = next() {
            // Notifications and the server's own requests are not the answer.
            guard message["method"] == nil, (message["id"] as? NSNumber)?.intValue == id else { continue }
            if let result = message["result"] as? [String: Any] { return .success(result) }
            return .failure(AgentCopilotServer.failure(message["error"]))
        }
        return .failure(.unreachable)
    }
}
