// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Reads Google Antigravity account quota pools through the installed `agy`
/// CLI (`agy usage --json`, falling back to `agy -p /usage --output-format json`
/// on older releases). Antigravity handles its own sign-in; Vorssaint never
/// reads credentials, starts a conversation or saves these limits to disk.
enum AgentAntigravityServer {
    enum Failure: Error, Equatable {
        case missing, needsSignIn, outdated, unreachable
    }

    static let timeout: TimeInterval = 25
    /// While the AI page is on screen a reading this old is asked again.
    static let freshness: TimeInterval = 60
    /// Otherwise `agy` starts at most this often, matching Claude and Codex.
    static let backgroundFreshness: TimeInterval = 5 * 60
    static let retryAfter: TimeInterval = 5 * 60
    /// Only the person can install, update or sign in to Antigravity.
    static let settledRetry: TimeInterval = 30 * 60
    private static let maximumOutputBytes = 1 << 20
    /// Upper bound on parsed window durations: one year in minutes.
    private static let maximumWindowMinutes = 365 * 24 * 60
    private static let maximumWindowHours = 365 * 24
    private static let maximumWindowDays = 365

    static func interval(after failure: Failure?, repeated: Int = 1, pageVisible: Bool) -> TimeInterval {
        switch failure {
        case nil: return pageVisible ? freshness : backgroundFreshness
        case .unreachable?: return min(settledRetry, retryAfter * Double(1 << min(3, max(0, repeated - 1))))
        case .missing?, .needsSignIn?, .outdated?: return settledRetry
        }
    }

    static func candidates(home: URL, searchPath: String? = nil) -> [URL] {
        var folders: [String] = [
            home.appending(path: ".local/bin").path,
            home.appending(path: ".gemini/bin").path,
            home.appending(path: ".gemini/antigravity-cli/bin").path,
            "/opt/homebrew/bin",
            "/usr/local/bin",
        ]
        folders += (searchPath ?? "").split(separator: ":").map(String.init).filter { $0.hasPrefix("/") }
        folders += AgentClaudeServer.toolFolders(home: home)
        return folders.map { URL(fileURLWithPath: $0, isDirectory: true).appending(path: "agy") }
    }

    static func executable(home: URL, searchPath: String? = nil) -> URL? {
        candidates(home: home, searchPath: searchPath).first { url in
            var directory: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &directory) && !directory.boolValue
                && FileManager.default.isExecutableFile(atPath: url.path)
        }
    }

    /// Parses the JSON produced by `agy usage --json` or `agy -p /usage --output-format json`.
    static func limits(_ data: Data, observed: Date) -> AgentLimits? {
        guard let root = decodeJSONObject(data) else { return nil }
        if let status = root["status"] as? String, status.uppercased() != "SUCCESS" { return nil }
        let command = root["command"] as? [String: Any]
        let payload = (command?["data"] as? [String: Any]) ?? (root["data"] as? [String: Any]) ?? root
        guard let groups = payload["groups"] as? [[String: Any]] else { return nil }
        var windows: [AgentLimitWindow] = []
        var seen = Set<String>()
        for (groupIndex, group) in groups.enumerated() {
            let groupName = (group["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard let buckets = group["buckets"] as? [[String: Any]] else { continue }
            for (bucketIndex, bucket) in buckets.enumerated() {
                guard let remaining = finiteNumber(bucket["remaining_fraction"]) else { continue }
                let clampedRemaining = min(1, max(0, remaining))
                let usedPercent = min(100, max(0, (1 - clampedRemaining) * 100))
                let rawReset = bucket["reset_time"]
                let resetString = (rawReset as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let hasReset = rawReset != nil && !(rawReset is NSNull) && (resetString?.isEmpty == false)
                let resetDate = resetString.flatMap { $0.isEmpty ? nil : AgentTimestamp.parse($0) }
                // A window whose renewal already passed says nothing about the current window.
                guard !hasReset || resetDate.map({ $0 > observed }) == true else { continue }

                let rawID = (bucket["id"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let id = "antigravity." + (rawID.isEmpty ? "\(groupIndex).\(bucketIndex)" : rawID)
                guard seen.insert(id).inserted else { continue }
                let (kind, minutes) = parseWindow(bucket["window"] as? String, fallbackName: bucket["name"] as? String)
                let scope = scopeName(groupName: groupName, bucketID: rawID, groupIndex: groupIndex, totalGroups: groups.count)
                windows.append(AgentLimitWindow(id: id, kind: kind, minutes: minutes, scope: scope,
                                                usedPercent: usedPercent, resetsAt: resetDate))
            }
        }
        guard !windows.isEmpty else { return nil }
        return AgentLimits(provider: .antigravity, windows: windows, observedAt: observed, source: .account)
    }

    /// Expires each window without inventing zero usage after a reset.
    static func current(_ reading: AgentLimits?, now: Date) -> AgentLimits? {
        guard var reading else { return nil }
        let age = now.timeIntervalSince(reading.observedAt)
        reading.windows.removeAll { window in
            if let resets = window.resetsAt { return resets <= now }
            return age >= (window.kind == .session ? TimeInterval(window.minutes ?? 300) * 60 : 86_400)
        }
        return reading.windows.isEmpty ? nil : reading
    }

    /// Parses bounded durations like `"5h"`, `"weekly"`, `"7d"`, `"300m"`.
    /// An invalid or out-of-range duration yields `(kind: .other, minutes: nil)`
    /// without overflowing or discarding valid sibling buckets.
    static func parseWindow(_ raw: String?, fallbackName: String? = nil) -> (kind: AgentLimitWindow.Kind, minutes: Int?) {
        let token = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch token {
        case "weekly", "week":
            return (.weekly, 10_080)
        case "session":
            return (.session, 300)
        default:
            break
        }
        if token.count >= 2, let unit = token.last, let value = Int(token.dropLast()), value > 0 {
            let minutes: Int?
            switch unit {
            case "m":
                minutes = value <= maximumWindowMinutes ? value : nil
            case "h":
                minutes = value <= maximumWindowHours ? value * 60 : nil
            case "d":
                minutes = value <= maximumWindowDays ? value * 1_440 : nil
            default:
                minutes = nil
            }
            if let minutes { return (AgentLogParser.kind(minutes: minutes), minutes) }
            return (.other, nil)
        }
        let name = (fallbackName ?? "").lowercased()
        if name.contains("weekly") || name.contains("7-day") || name.contains("7 day") { return (.weekly, 10_080) }
        if name.contains("five hour") || name.contains("5-hour") || name.contains("5 hour") { return (.session, 300) }
        return (.other, nil)
    }

    private static func scopeName(groupName: String, bucketID: String, groupIndex: Int, totalGroups: Int) -> String? {
        let lowerName = groupName.lowercased()
        let lowerID = bucketID.lowercased()
        if totalGroups <= 1 || lowerID.hasPrefix("gemini-") || lowerName == "gemini models" || lowerName == "gemini" {
            return nil
        }
        if lowerID.hasPrefix("3p-") || (lowerName.contains("claude") && lowerName.contains("gpt")) {
            return "Claude/GPT"
        }
        if groupIndex == 0 && groupName.isEmpty { return nil }
        return groupName.isEmpty ? nil : AgentLogParser.native(groupName)
    }

    private static func finiteNumber(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let double = number.doubleValue
        return double.isFinite ? double : nil
    }

    /// Accepts either pure JSON or stdout/stderr output containing a JSON object line.
    private static func decodeJSONObject(_ data: Data) -> [String: Any]? {
        if let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] { return object }
        for line in data.split(separator: 0x0A).reversed() {
            let trimmed = line.drop { $0 == 0x20 || $0 == 0x09 || $0 == 0x0D }
            guard trimmed.first == 0x7B,
                  let object = (try? JSONSerialization.jsonObject(with: Data(trimmed))) as? [String: Any] else { continue }
            return object
        }
        return nil
    }

    static func classifyFailure(output: Data, status: Int32) -> Failure {
        let text = String(decoding: output, as: UTF8.self).lowercased()
        if text.contains("not logged in") || text.contains("sign in") || text.contains("unauthenticated")
            || text.contains("agy login") || text.contains("authentication required")
            || text.contains("please login") || text.contains("please log in") {
            return .needsSignIn
        }
        if text.contains("unknown command") || text.contains("unknown flag")
            || text.contains("flag provided but not defined") || text.contains("unsupported") {
            return .outdated
        }
        if status == 0, let json = decodeJSONObject(output) {
            if let error = (json["error"] as? String ?? json["response"] as? String)?.lowercased() {
                if error.contains("login") || error.contains("sign in") || error.contains("auth") {
                    return .needsSignIn
                }
                if error.contains("unknown command") || error.contains("not found") {
                    return .outdated
                }
            }
            if json["command"] == nil, json["groups"] == nil { return .outdated }
        }
        return .unreachable
    }

    /// A cancellable, short-lived `agy` CLI check; pause/disable terminates it.
    final class Request {
        private let lock = NSLock()
        private var cancelled = false
        private var activeCancellation: BoundedProcessCancellation?

        func cancel() {
            let current = lock.withLock { () -> BoundedProcessCancellation? in
                cancelled = true
                return activeCancellation
            }
            current?.cancel()
        }

        func run(_ executable: URL, environment: [String: String],
                 timeout: TimeInterval = AgentAntigravityServer.timeout) -> Result<AgentLimits, Failure> {
            let first = invoke(executable, arguments: ["usage", "--json"], environment: environment, timeout: timeout)
            switch first {
            case .success(let reading):
                return .success(reading)
            case .failure(.outdated):
                // Older `agy` releases (`>= 1.1.11`) serve `/usage` via print mode.
                return invoke(executable, arguments: ["-p", "/usage", "--output-format", "json"],
                              environment: environment, timeout: timeout)
            case .failure(let failure):
                return .failure(failure)
            }
        }

        private func invoke(_ executable: URL, arguments: [String], environment: [String: String],
                            timeout: TimeInterval) -> Result<AgentLimits, Failure> {
            let token = BoundedProcessCancellation()
            let accepted = lock.withLock { () -> Bool in
                guard !cancelled else { return false }
                activeCancellation = token
                return true
            }
            guard accepted else { return .failure(.unreachable) }
            defer {
                lock.withLock {
                    if activeCancellation === token { activeCancellation = nil }
                }
            }
            let result = BoundedProcessRunner.run(executable.path, arguments, timeout: timeout,
                                                  maxOutputBytes: AgentAntigravityServer.maximumOutputBytes,
                                                  environment: environment, cancellation: token)
            guard !lock.withLock({ cancelled }), !result.timedOut else { return .failure(.unreachable) }
            if result.status == 0, let reading = AgentAntigravityServer.limits(result.output, observed: Date()) {
                return .success(reading)
            }
            return .failure(AgentAntigravityServer.classifyFailure(output: result.output, status: result.status))
        }
    }
}
