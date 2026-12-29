// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreFoundation
import Darwin
import Foundation

/// A banked reset: one renewal of the Codex session and weekly limits at
/// once, kept on the account until it is used or expires.
struct AgentCodexReset: Equatable, Identifiable {
    let id: String
    let expiresAt: Date?
}

/// The account's banked resets, as Codex reads them.
struct AgentCodexResetSummary: Equatable {
    let available: Int
    /// Soonest to expire first. The account can list fewer than it has, or
    /// none when only the count is known.
    let resets: [AgentCodexReset]
    /// The limits read in the same request, newer than any log.
    let limits: AgentLimits?
    let checkedAt: Date

    var nextExpiry: Date? { resets.lazy.compactMap(\.expiresAt).min() }
}

/// Daily token totals returned by the signed-in ChatGPT profile.
public struct CodexAccountTokenActivity: Equatable, Sendable {
    public struct Day: Equatable, Sendable {
        /// The profile's civil date in YYYY-MM-DD form, without a time zone conversion.
        public let date: String
        public let tokens: Int
    }

    /// Oldest first. An empty array is a valid response with no daily buckets.
    public let days: [Day]
    /// The profile can report a streak longer than its available daily history.
    public let currentStreakDays: Int?

    init(days: [Day], currentStreakDays: Int? = nil) {
        self.days = days
        self.currentStreakDays = currentStreakDays
    }
}

/// Codex's own server, started for one short conversation at a time, answers
/// for the account. It signs in with Codex's credentials, which Vorssaint
/// never reads, and hears only the questions asked here.
enum AgentCodexServer {
    enum Failure: Error, Equatable {
        /// Neither the Codex app nor its command-line tool is on this Mac.
        case missing
        /// Codex is signed out, or signed in with a key or a cloud account,
        /// which have no plan and so no resets.
        case needsSignIn
        /// A Codex that does not recognize the request.
        case outdated
        /// No answer that says what happened: it stopped, ran out of time or
        /// answered in words this version does not know.
        case unreachable
        /// It answered with an error of its own. For a use, that includes its
        /// request to the account timing out, which may still have spent one.
        case refused
    }

    /// What using a reset did, in the server's words.
    enum Outcome: String, Equatable {
        case reset, nothingToReset, noCredit, alreadyRedeemed
    }

    /// The maker's desktop apps, which carry the tool inside and keep it current.
    static let appIdentifiers = ["com.openai.codex", "com.openai.chat"]
    static let checkTimeout: TimeInterval = 20
    static let redeemTimeout: TimeInterval = 30

    /// Where the tool can be: inside the desktop app, in its current layout
    /// and its earlier one, then where the official installer, Homebrew and
    /// npm put it, then along a shell's PATH when one was asked for.
    static func candidates(apps: [URL], home: URL, searchPath: String? = nil) -> [URL] {
        let bundled = apps.flatMap { app in
            ["Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
             "Contents/Resources/codex-cli/bin/codex", "Contents/Resources/codex"].map {
                app.appending(path: $0, directoryHint: .notDirectory)
            }
        }
        let folders = [home.appending(path: ".local/bin").path, "/opt/homebrew/bin", "/usr/local/bin"]
            + (searchPath ?? "").split(separator: ":").map(String.init).filter { $0.hasPrefix("/") }
        return bundled + folders.map { URL(fileURLWithPath: $0, isDirectory: true).appending(path: "codex") }
    }

    static func executable(apps: [URL], home: URL, searchPath: String? = nil) -> URL? {
        candidates(apps: apps, home: home, searchPath: searchPath).first { url in
            var directory: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &directory) && !directory.boolValue
                && FileManager.default.isExecutableFile(atPath: url.path)
        }
    }

    /// A Terminal window's PATH, which runs the person's shell startup files:
    /// asked only when they look again for a Codex that was not found.
    static func loginShellPath() -> String? {
        HomebrewEnvironment.loginShellExports(shellPath: HomebrewCommandBuilder.currentShellPath)["PATH"]
    }

    /// An app opened from Finder has only the system folders on its PATH,
    /// and a tool installed with npm needs `node`, which sits beside it or
    /// on the shell's PATH.
    static func environment(for executable: URL, searchPath: String?,
                            base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var environment = base
        let folders = [executable.deletingLastPathComponent().path]
            + (searchPath.map { [$0] } ?? ["/opt/homebrew/bin", "/usr/local/bin"])
            + [base["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"]
        environment["PATH"] = folders.joined(separator: ":")
        return environment
    }

    // MARK: Conversations

    /// The account's resets and limits. An account without a plan has no
    /// resets, so its limits are not asked for either.
    static func check(_ executable: URL, environment: [String: String]) -> Result<AgentCodexResetSummary, Failure> {
        guard let conversation = AgentCodexConversation(executable, environment: environment,
                                                        timeout: checkTimeout) else { return .failure(.unreachable) }
        defer { conversation.end() }
        return conversation.start()
            .flatMap { _ in conversation.ask("account/read") }
            .flatMap { account -> Result<Void, Failure> in
                if let failure = signInFailure(account) { return .failure(failure) }
                return .success(())
            }
            .flatMap { _ in conversation.summary() }
    }

    /// A user-initiated retry can use the login shell's PATH for discovery and execution.
    static func readProfileActivity(apps: [URL], home: URL, shellPath: String?, retryAfter failure: Failure? = nil,
                                    cancellation: BoundedProcessCancellation, loginPath: () -> String? = loginShellPath,
                                    findExecutable: ([URL], URL, String?) -> URL? = executable)
        -> (reading: Result<CodexAccountTokenActivity, Failure>, shellPath: String?) {
        guard !cancellation.isCancelled else { return (.failure(.unreachable), shellPath) }
        // Codex may still be installed while a dependency moved off the cached PATH.
        let searchingShell = failure == .missing || failure == .unreachable
        let path = searchingShell ? loginPath() ?? shellPath : shellPath
        guard !cancellation.isCancelled else { return (.failure(.unreachable), path) }
        guard let executable = findExecutable(apps, home, path) else {
            return (.failure(.missing), path)
        }
        let environment = CodexAccountUsageReader.environment(
            directory: home.appending(path: ".codex", directoryHint: .isDirectory),
            executable: executable, searchPath: path)
        return (readActivity(executable, environment: environment, cancellation: cancellation), path)
    }

    /// Reads the profile's daily buckets using Codex's signed-in account.
    static func readActivity(_ executable: URL, environment: [String: String],
                             cancellation: BoundedProcessCancellation? = nil) -> Result<CodexAccountTokenActivity, Failure> {
        guard let conversation = AgentCodexConversation(executable, environment: environment, timeout: checkTimeout,
                                                        cancellation: cancellation ?? BoundedProcessCancellation()) else {
            return .failure(.unreachable)
        }
        defer { conversation.end() }
        return conversation.start()
            .flatMap { _ in conversation.ask("account/usage/read") }
            .flatMap { result in
                guard let usage = activity(result) else { return .failure(.unreachable) }
                return .success(usage)
            }
    }

    /// Uses one reset, the one `credit` names or else the account's next,
    /// and reads the account again, which a lost reply may have changed too.
    /// The same `key` for a second try of one use never spends two.
    static func redeem(_ executable: URL, environment: [String: String], credit: String?,
                       key: String) -> (outcome: Result<Outcome, Failure>, summary: AgentCodexResetSummary?) {
        guard let conversation = AgentCodexConversation(executable, environment: environment,
                                                        timeout: redeemTimeout) else { return (.failure(.unreachable), nil) }
        defer { conversation.end() }
        var params: [String: Any] = ["idempotencyKey": key]
        if let credit { params["creditId"] = credit }
        let outcome = conversation.start()
            .flatMap { _ in conversation.ask("account/rateLimitResetCredit/consume", params) }
            .flatMap { result -> Result<Outcome, Failure> in
                guard let outcome = Self.outcome(result) else { return .failure(.unreachable) }
                return .success(outcome)
            }
        return (outcome, try? conversation.summary().get())
    }

    // MARK: Answers

    static func activity(_ result: [String: Any]) -> CodexAccountTokenActivity? {
        guard let buckets = result["dailyUsageBuckets"] as? [[String: Any]] else { return nil }
        var byDate: [String: Int] = [:]
        var total = 0
        for bucket in buckets {
            guard let date = bucket["startDate"] as? String, isCivilDate(date),
                  let tokens = activityCount(bucket["tokens"]) else { return nil }
            if let previous = byDate[date] {
                guard previous == tokens else { return nil }
                continue
            }
            guard tokens <= Int.max - total else { return nil }
            total += tokens
            byDate[date] = tokens
        }
        let days = byDate.sorted { $0.key < $1.key }
            .map { CodexAccountTokenActivity.Day(date: $0.key, tokens: $0.value) }
        let summary = result["summary"] as? [String: Any]
        return CodexAccountTokenActivity(days: days, currentStreakDays: activityCount(summary?["currentStreakDays"]))
    }

    private static func activityCount(_ value: Any?) -> Int? {
        // Reject booleans and floating-point values, even if rounded to an integer.
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              !["f", "d", "D"].contains(String(cString: number.objCType)),
              let count = Int(number.stringValue), count >= 0 else { return nil }
        return count
    }

    private static func isCivilDate(_ date: String) -> Bool {
        let parts = date.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.map({ $0.utf8.count }) == [4, 2, 2],
              parts.allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } }),
              let year = Int(parts[0]), year > 0,
              let month = Int(parts[1]), (1...12).contains(month),
              let day = Int(parts[2]), day > 0 else { return false }
        let leap = year.isMultiple(of: 4) && (!year.isMultiple(of: 100) || year.isMultiple(of: 400))
        let daysInMonth = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        return day <= daysInMonth[month - 1]
    }

    /// Nil while the account has a plan.
    static func signInFailure(_ result: [String: Any]) -> Failure? {
        (result["account"] as? [String: Any])?["type"] as? String == "chatgpt" ? nil : .needsSignIn
    }

    /// Nil for a Codex that does not report resets at all; one that reports
    /// none leaves the count at zero.
    static func summary(_ result: [String: Any], now: Date) -> AgentCodexResetSummary? {
        guard result.keys.contains("rateLimitResetCredits") else { return nil }
        let credits = result["rateLimitResetCredits"] as? [String: Any]
        let listed = (credits?["credits"] as? [[String: Any]] ?? []).compactMap { credit -> AgentCodexReset? in
            guard let id = credit["id"] as? String, !id.isEmpty,
                  (credit["status"] as? String ?? "available") == "available" else { return nil }
            let expires = AgentLogParser.seconds(credit["expiresAt"])
            if let expires, expires <= now { return nil }
            return AgentCodexReset(id: id, expiresAt: expires)
        }
        let resets = listed.sorted { ($0.expiresAt ?? .distantFuture) < ($1.expiresAt ?? .distantFuture) }
        let count = max(resets.count, AgentLogParser.int(credits?["availableCount"]))
        return AgentCodexResetSummary(available: count, resets: resets, limits: limits(result, observed: now),
                                      checkedAt: now)
    }

    /// The main allowance's windows, as a log names them.
    static func limits(_ result: [String: Any], observed: Date) -> AgentLimits? {
        var snapshot = (result["rateLimitsByLimitId"] as? [String: Any])?["codex"] as? [String: Any]
        if snapshot == nil, let single = result["rateLimits"] as? [String: Any],
           AgentLogParser.isMainBucket(["limit_id": single["limitId"] as? String ?? ""]) {
            snapshot = single
        }
        guard let snapshot,
              let windows = AgentLogParser.codexWindows(snapshot, observed: observed,
                                                        keys: ("usedPercent", "windowDurationMins", "resetsAt",
                                                               "individualLimit", "remainingPercent")),
              !windows.isEmpty else { return nil }
        return AgentLimits(provider: .codex, windows: windows, observedAt: observed, source: .account)
    }

    static func outcome(_ result: [String: Any]) -> Outcome? {
        (result["outcome"] as? String).flatMap(Outcome.init(rawValue:))
    }

    /// The server words its refusals: a question it does not know is an
    /// unknown variant to it, and a signed-out account needs authentication.
    static func failure(_ error: Any?) -> Failure {
        let error = error as? [String: Any]
        let message = (error?["message"] as? String ?? "").lowercased()
        if (error?["code"] as? NSNumber)?.intValue == -32601 || message.contains("unknown variant")
            || message.contains("method not found") { return .outdated }
        if message.contains("authentication") || message.contains("not logged in") { return .needsSignIn }
        return .refused
    }
}

/// Codex's JSON-RPC protocol on the shared bounded CLI transport.
final class AgentCodexConversation: AgentCLIConversation {
    private var lastID = 0
    init?(_ executable: URL, environment: [String: String], timeout: TimeInterval,
          cancellation: BoundedProcessCancellation? = nil) {
        // Account metadata does not need plugins or marketplace updates.
        super.init(executable, arguments: ["-c", "features.plugins=false", "app-server"],
                   environment: environment, timeout: timeout, cancellation: cancellation)
    }

    /// Introduces the app, as every conversation must begin.
    func start() -> Result<Void, AgentCodexServer.Failure> {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let client: [String: Any] = ["name": "vorssaint", "title": "Vorssaint", "version": version]
        return ask("initialize", ["clientInfo": client, "capabilities": NSNull()])
            .flatMap { _ -> Result<Void, AgentCodexServer.Failure> in
                send(["method": "initialized"]) ? .success(()) : .failure(.unreachable)
            }
    }

    func ask(_ method: String, _ params: [String: Any] = [:]) -> Result<[String: Any], AgentCodexServer.Failure> {
        lastID += 1
        let id = lastID
        guard send(["id": id, "method": method, "params": params]) else { return .failure(.unreachable) }
        while let message = next() {
            // Notifications and the server's own requests are not the answer.
            guard message["method"] == nil, (message["id"] as? NSNumber)?.intValue == id else { continue }
            if let result = message["result"] as? [String: Any] { return .success(result) }
            return .failure(AgentCodexServer.failure(message["error"]))
        }
        return .failure(.unreachable)
    }

    func summary(now: Date = Date()) -> Result<AgentCodexResetSummary, AgentCodexServer.Failure> {
        ask("account/rateLimits/read").flatMap { result -> Result<AgentCodexResetSummary, AgentCodexServer.Failure> in
            guard let summary = AgentCodexServer.summary(result, now: now) else { return .failure(.outdated) }
            return .success(summary)
        }
    }

}
