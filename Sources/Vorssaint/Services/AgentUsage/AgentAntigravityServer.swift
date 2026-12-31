// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Reads Antigravity CLI's account quota by running `agy usage --json`.
/// `agy` manages its own sign-in; Vorssaint never reads any credential or
/// token file and sends no model prompt.
enum AgentAntigravityServer {
    enum Failure: Error, Equatable {
        case missing, needsSignIn, outdated, unreachable
    }

    struct Summary: Equatable {
        let limits: AgentLimits
        let plan: AgentPlan?
    }

    static let timeout: TimeInterval = 25
    /// While the AI page is on screen a reading this old is asked again.
    static let freshness: TimeInterval = 60
    /// Otherwise `agy` starts at most this often, matching Claude and Codex.
    static let backgroundFreshness: TimeInterval = 5 * 60
    static let retryAfter: TimeInterval = 5 * 60
    /// Only the person can install, update or sign in to Antigravity CLI.
    static let settledRetry: TimeInterval = 30 * 60
    static let staleAfter: TimeInterval = 10 * 60
    private static let maximumOutput = 256 << 10

    static func interval(after failure: Failure?, repeated: Int = 1, pageVisible: Bool) -> TimeInterval {
        switch failure {
        case nil: return pageVisible ? freshness : backgroundFreshness
        case .unreachable?: return min(settledRetry, retryAfter * Double(1 << min(3, max(0, repeated - 1))))
        case .missing?, .needsSignIn?, .outdated?: return settledRetry
        }
    }

    static func candidates(home: URL, searchPath: String? = nil) -> [URL] {
        var folders: [String] = [home.appending(path: ".local/bin").path, "/opt/homebrew/bin", "/usr/local/bin"]
        folders += (searchPath ?? "").split(separator: ":").map(String.init).filter { $0.hasPrefix("/") }
        folders += AgentClaudeServer.toolFolders(home: home)
        return folders.map { URL(fileURLWithPath: $0, isDirectory: true).appending(path: "agy") }
    }

    static func executable(home: URL, searchPath: String? = nil) -> URL? {
        candidates(home: home, searchPath: searchPath).first {
            var directory: ObjCBool = false
            return FileManager.default.fileExists(atPath: $0.path, isDirectory: &directory) && !directory.boolValue
                && FileManager.default.isExecutableFile(atPath: $0.path)
        }
    }

    static func environment(_ base: [String: String], home: URL) -> [String: String] {
        // The app may itself have been launched from inside an agent harness
        // that overrides token storage or home paths. Drop those overrides so
        // `agy` reads the user's own sign-in while keeping proxy settings.
        var env = base.filter { key, _ in
            !key.hasPrefix("AGY_") && !key.hasPrefix("ANTIGRAVITY_") && key != "GEMINI_HOME"
        }
        env["AGY_CLI_DISABLE_AUTO_UPDATE"] = "1"
        env["NO_COLOR"] = "1"
        env["PATH"] = AgentClaudeServer.searchPath(after: env["PATH"] ?? "", home: home)
        return env
    }

    /// Expires each window whose reset passed without inventing zero usage.
    static func current(_ reading: AgentLimits?, now: Date) -> AgentLimits? {
        guard var reading else { return nil }
        let age = now.timeIntervalSince(reading.observedAt)
        reading.windows.removeAll { window in
            if let resets = window.resetsAt { return resets <= now }
            return age >= (window.kind == .session ? TimeInterval(window.minutes ?? 300) * 60 : 7 * 86_400)
        }
        return reading.windows.isEmpty ? nil : reading
    }

    // MARK: Parsing

    static func parseOutput(stdout: Data, stderr: Data = Data(), observed: Date) -> Result<Summary, Failure> {
        let trimmed = stdout.trimmingASCIIWhitespace()
        if !trimmed.isEmpty, let summary = parseJSON(trimmed, observed: observed) {
            return .success(summary)
        }
        let combined = String(decoding: stderr, as: UTF8.self) + "\n" + String(decoding: stdout, as: UTF8.self)
        return .failure(classifyFailure(combined))
    }

    static func classifyFailure(_ text: String) -> Failure {
        let lower = text.lowercased()
        if lower.contains("unknown command") || lower.contains("unknown flag")
            || lower.contains("flag provided but not defined") || lower.contains("no longer supported") {
            return .outdated
        }
        if lower.contains("please sign in") || lower.contains("not signed in")
            || lower.contains("not authenticated") || lower.contains("agy login")
            || lower.contains("api key") && lower.contains("unavailable") {
            return .needsSignIn
        }
        return .unreachable
    }

    private static func parseJSON(_ data: Data, observed: Date) -> Summary? {
        guard data.count <= maximumOutput,
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let payload = ((root["command"] as? [String: Any])?["data"] as? [String: Any])
            ?? (root["data"] as? [String: Any])
            ?? root

        var windows: [AgentLimitWindow] = []
        if let groups = payload["groups"] as? [[String: Any]] {
            for group in groups {
                let groupName = (group["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard let buckets = group["buckets"] as? [[String: Any]] else { continue }
                for bucket in buckets {
                    if let window = parseBucket(bucket, groupName: groupName, observed: observed) {
                        windows.append(window)
                    }
                }
            }
        } else if let buckets = payload["buckets"] as? [[String: Any]] {
            for bucket in buckets {
                if let window = parseBucket(bucket, groupName: "", observed: observed) {
                    windows.append(window)
                }
            }
        }
        guard !windows.isEmpty else { return nil }

        // Keep native Gemini windows primary (`scope == nil`), then third-party pools.
        windows.sort { lhs, rhs in
            if (lhs.scope == nil) != (rhs.scope == nil) { return lhs.scope == nil }
            if lhs.kind != rhs.kind { return kindOrder(lhs.kind) < kindOrder(rhs.kind) }
            return lhs.id < rhs.id
        }
        let limits = AgentLimits(provider: .antigravity, windows: windows, observedAt: observed, source: .account)
        let plan = extractPlan(from: payload) ?? extractPlan(from: root)
        return Summary(limits: limits, plan: plan)
    }

    private static func kindOrder(_ kind: AgentLimitWindow.Kind) -> Int {
        switch kind {
        case .session: return 0
        case .weekly: return 1
        case .other: return 2
        }
    }

    private static func parseBucket(_ bucket: [String: Any], groupName: String, observed: Date) -> AgentLimitWindow? {
        guard let rawID = (bucket["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawID.isEmpty else { return nil }
        let disabled = bucket["disabled"] as? Bool ?? false
        let usedPercent: Double
        if disabled {
            usedPercent = 100
        } else if let remaining = finiteNumber(bucket["remaining_fraction"] ?? bucket["remainingFraction"]) {
            usedPercent = min(100, max(0, (1 - remaining) * 100))
        } else if let used = finiteNumber(bucket["used_fraction"] ?? bucket["usedFraction"]) {
            usedPercent = min(100, max(0, used * 100))
        } else if let pct = finiteNumber(bucket["used_percent"] ?? bucket["usedPercent"]) {
            usedPercent = min(100, max(0, pct))
        } else {
            return nil
        }

        // Unused rolling buckets report 1970-01-01T00:00:00Z until first use.
        var resetsAt: Date?
        if let resetText = (bucket["reset_time"] ?? bucket["resetTime"]) as? String,
           let parsed = AgentTimestamp.parse(resetText),
           parsed.timeIntervalSince1970 > 86_400,
           parsed > observed {
            resetsAt = parsed
        }

        let lowerID = rawID.lowercased()
        let windowHint = (bucket["window"] as? String ?? "").lowercased()
        let kind: AgentLimitWindow.Kind
        let minutes: Int?
        if windowHint == "5h" || windowHint == "session" || lowerID.contains("5h") || lowerID.contains("session") {
            kind = .session
            minutes = 300
        } else if windowHint == "weekly" || windowHint == "7d" || windowHint == "week"
                    || lowerID.contains("weekly") || lowerID.contains("7d") || lowerID.contains("week") {
            kind = .weekly
            minutes = 10_080
        } else {
            kind = .other
            minutes = nil
        }

        let scope: String?
        if lowerID.hasPrefix("gemini-") || lowerID == "gemini" {
            scope = nil
        } else if lowerID.hasPrefix("3p-") || lowerID.hasPrefix("claude") {
            scope = "3P"
        } else if !groupName.isEmpty && !groupName.lowercased().contains("gemini") {
            scope = groupName.count <= 14 ? groupName : String(groupName.prefix(14)).trimmingCharacters(in: .whitespaces)
        } else {
            scope = nil
        }

        return AgentLimitWindow(id: "antigravity.\(lowerID)", kind: kind, minutes: minutes, scope: scope,
                                usedPercent: usedPercent, resetsAt: resetsAt)
    }

    private static func extractPlan(from object: [String: Any]) -> AgentPlan? {
        for key in ["plan_name", "planName", "subscription_tier", "tier", "plan"] {
            guard let raw = object[key] as? String else { continue }
            if let badge = shortPlanName(raw) {
                return AgentPlan(name: badge, monthlyPrice: nil)
            }
        }
        return nil
    }

    static func shortPlanName(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()
        if lower.contains("ultra") { return "Ultra" }
        if lower.contains("ai pro") || lower == "pro" { return "Pro" }
        if lower.contains("plus") { return "Plus" }
        if lower.contains("team premium") { return "Team+" }
        if lower.contains("team standard") || lower == "team" { return "Team" }
        if lower.contains("enterprise") { return "Enterprise" }
        if lower.contains("free") { return "Free" }
        return trimmed.count <= 14 ? trimmed : String(trimmed.prefix(14)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func finiteNumber(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let double = number.doubleValue
        return double.isFinite ? double : nil
    }

    // MARK: Process runner

    /// A cancellable, short-lived `agy usage --json` invocation.
    final class Request {
        private let lock = NSLock()
        private var cancelled = false
        private var process: Process?

        func cancel() {
            let active = lock.withLock { () -> Process? in
                cancelled = true
                return process
            }
            if let active, active.isRunning { active.terminate() }
        }

        func run(_ executable: URL, home: URL, environment: [String: String],
                 timeout: TimeInterval = AgentAntigravityServer.timeout) -> Result<Summary, Failure> {
            guard !lock.withLock({ cancelled }) else { return .failure(.unreachable) }
            let proc = Process()
            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            proc.executableURL = executable
            proc.arguments = ["usage", "--json"]
            proc.currentDirectoryURL = FileManager.default.temporaryDirectory
            proc.environment = AgentAntigravityServer.environment(environment, home: home)
            proc.standardInput = FileHandle.nullDevice
            proc.standardOutput = stdoutPipe
            proc.standardError = stderrPipe

            let exited = DispatchSemaphore(value: 0)
            proc.terminationHandler = { _ in exited.signal() }

            let accepted = lock.withLock { () -> Bool in
                guard !cancelled else { return false }
                process = proc
                return true
            }
            guard accepted else { return .failure(.unreachable) }

            do {
                try proc.run()
            } catch {
                lock.withLock { process = nil }
                return .failure(.unreachable)
            }
            defer {
                lock.withLock { process = nil }
                if proc.isRunning {
                    proc.terminate()
                    if exited.wait(timeout: .now() + 1.5) == .timedOut, proc.isRunning {
                        kill(proc.processIdentifier, SIGKILL)
                    }
                }
            }

            // Drain both pipes concurrently so large output cannot deadlock.
            var stdoutData = Data()
            var stderrData = Data()
            let group = DispatchGroup()
            let limit = AgentAntigravityServer.maximumOutput
            for (handle, isStdout) in [(stdoutPipe.fileHandleForReading, true), (stderrPipe.fileHandleForReading, false)] {
                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    var collected = Data()
                    while collected.count < limit {
                        guard let chunk = try? handle.read(upToCount: min(8192, limit - collected.count)),
                              !chunk.isEmpty else { break }
                        collected.append(chunk)
                    }
                    if isStdout { stdoutData = collected } else { stderrData = collected }
                    group.leave()
                }
            }

            if exited.wait(timeout: .now() + timeout) == .timedOut {
                proc.terminate()
                _ = exited.wait(timeout: .now() + 1.5)
                if proc.isRunning { kill(proc.processIdentifier, SIGKILL) }
                _ = group.wait(timeout: .now() + 1)
                return .failure(.unreachable)
            }
            _ = group.wait(timeout: .now() + 2)
            guard !lock.withLock({ cancelled }) else { return .failure(.unreachable) }
            return parseOutput(stdout: stdoutData, stderr: stderrData, observed: Date())
        }
    }
}

private extension Data {
    func trimmingASCIIWhitespace() -> Data {
        var start = startIndex
        var end = endIndex
        while start < end, [9, 10, 13, 32].contains(self[start]) { start = index(after: start) }
        while end > start, [9, 10, 13, 32].contains(self[index(before: end)]) { end = index(before: end) }
        return self[start..<end]
    }
}
