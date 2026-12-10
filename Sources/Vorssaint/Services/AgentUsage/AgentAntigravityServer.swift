// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

/// Reads account-wide quota limits through the `agy` CLI (`agy usage --json`).
/// Antigravity handles authentication itself; no prompt, model request, or
/// conversation is started.
enum AgentAntigravityServer {
    enum Failure: Error, Equatable {
        case missing, needsSignIn, outdated, unreachable
    }

    static let appBundleIdentifier = "com.google.antigravity"
    static let timeout: TimeInterval = 30
    /// While the AI page is on screen a reading this old is asked again.
    static let freshness: TimeInterval = 60
    /// Otherwise `agy` starts at most this often, matching Claude and Codex.
    static let backgroundFreshness: TimeInterval = 5 * 60
    static let retryAfter: TimeInterval = 5 * 60
    /// Only the person can install, update, or sign in to Antigravity.
    static let settledRetry: TimeInterval = 30 * 60

    static let proxySettings = ["HTTPS_PROXY", "HTTP_PROXY", "NO_PROXY"]
    static let certSettings = ["SSL_CERT_FILE", "NODE_EXTRA_CA_CERTS"]
    static let networkSettings = proxySettings + certSettings
    private static let maxOutputBytes = 512 * 1024

    static func interval(after failure: Failure?, repeated: Int = 1, pageVisible: Bool) -> TimeInterval {
        switch failure {
        case nil: return pageVisible ? freshness : backgroundFreshness
        case .unreachable?: return min(settledRetry, retryAfter * Double(1 << min(3, max(0, repeated - 1))))
        case .missing?, .needsSignIn?, .outdated?: return settledRetry
        }
    }

    /// Where `agy` can be installed: its default installer location, Homebrew,
    /// system bins, `PATH`, and JS/Node tool folders.
    static func candidates(home: URL, searchPath: String? = nil) -> [URL] {
        var folders: [String] = [home.appending(path: ".local/bin").path, "/opt/homebrew/bin", "/usr/local/bin"]
        folders += sanitizedFolders(searchPath)
        folders += AgentClaudeServer.toolFolders(home: home)
        var seen = Set<String>()
        return folders.filter { seen.insert($0).inserted }
            .map { URL(fileURLWithPath: $0, isDirectory: true).appending(path: "agy") }
    }

    static func executable(home: URL, searchPath: String? = nil) -> URL? {
        for candidate in candidates(home: home, searchPath: searchPath) {
            guard isSafeDirectory(candidate.deletingLastPathComponent()) else { continue }
            let resolved = candidate.resolvingSymlinksInPath()
            guard isSafeExecutable(resolved) else { continue }
            return resolved
        }
        return nil
    }

    private static func sanitizedFolders(_ searchPath: String?) -> [String] {
        (searchPath ?? "").split(separator: ":").map(String.init)
            .filter { $0.hasPrefix("/") && !$0.contains("/../") && !$0.hasSuffix("/..") }
            .map { URL(fileURLWithPath: $0, isDirectory: true).standardizedFileURL.path }
    }

    private static func isSafeDirectory(_ directory: URL) -> Bool {
        let uid = getuid()
        let resolved = directory.resolvingSymlinksInPath()
        var dirInfo = stat()
        guard stat(resolved.path, &dirInfo) == 0,
              (dirInfo.st_mode & S_IFMT) == S_IFDIR,
              dirInfo.st_uid == uid || dirInfo.st_uid == 0,
              (dirInfo.st_mode & (S_IWGRP | S_IWOTH)) == 0 else {
            return false
        }
        return true
    }

    private static func isSafeExecutable(_ url: URL) -> Bool {
        let uid = getuid()
        var fileInfo = stat()
        guard stat(url.path, &fileInfo) == 0,
              (fileInfo.st_mode & S_IFMT) == S_IFREG,
              fileInfo.st_uid == uid || fileInfo.st_uid == 0,
              (fileInfo.st_mode & (S_IWGRP | S_IWOTH)) == 0,
              FileManager.default.isExecutableFile(atPath: url.path) else {
            return false
        }
        return isSafeDirectory(url.deletingLastPathComponent())
    }

    static func environment(_ base: [String: String], home: URL, executable: URL? = nil) -> [String: String] {
        var environment: [String: String] = [:]
        let allowed = Set(["HOME", "TMPDIR", "USER", "LOGNAME", "LANG", "TERM"] + proxySettings)
        for (key, value) in base where allowed.contains(key) || key.hasPrefix("LC_") {
            environment[key] = value
        }
        for certKey in certSettings {
            if let path = base[certKey], path.hasPrefix("/"), FileManager.default.isReadableFile(atPath: path) {
                environment[certKey] = path
            }
        }
        var pathParts: [String] = []
        if let executable {
            pathParts.append(executable.deletingLastPathComponent().path)
        }
        pathParts += sanitizedFolders(base["PATH"])
        pathParts += ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        pathParts += AgentClaudeServer.toolFolders(home: home)
        var seen = Set<String>()
        environment["PATH"] = pathParts.filter { seen.insert($0).inserted }.joined(separator: ":")
        environment["HOME"] = home.path
        environment["NO_COLOR"] = "1"
        return environment
    }

    static func limits(_ data: Data, observed: Date) -> Result<AgentLimits, Failure> {
        if let json = decodeJSONObject(from: data) {
            if let status = json["status"] as? String, status.uppercased() != "SUCCESS" {
                return .failure(classify(errorMessage(from: json)))
            }
            guard let command = json["command"] as? [String: Any],
                  let payload = command["data"] as? [String: Any],
                  let groups = payload["groups"] as? [[String: Any]] else {
                return .failure(.unreachable)
            }
            let multiGroup = groups.count > 1
            var windows: [AgentLimitWindow] = []
            var seenIDs = Set<String>()
            for group in groups {
                let groupName = (group["name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                let scope = multiGroup ? groupName : nil
                guard let buckets = group["buckets"] as? [[String: Any]] else { continue }
                for bucket in buckets {
                    guard let remaining = bucket["remaining_fraction"] as? NSNumber,
                          CFGetTypeID(remaining) != CFBooleanGetTypeID(),
                          remaining.doubleValue.isFinite,
                          (-0.01...1.01).contains(remaining.doubleValue) else { continue }
                    let resetRaw = bucket["reset_time"].flatMap { $0 is NSNull ? nil : $0 }
                    let resetsAt = (resetRaw as? String).flatMap(AgentTimestamp.parse)
                    guard resetRaw == nil || resetsAt.map({ $0 > observed }) == true else { continue }

                    let windowTag = (bucket["window"] as? String ?? "").lowercased()
                    let (kind, minutes): (AgentLimitWindow.Kind, Int?) = switch windowTag {
                    case "5h": (.session, 300)
                    case "weekly": (.weekly, 10_080)
                    default: (.other, nil)
                    }
                    let baseID = (bucket["id"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                        ?? "\(groupName ?? "antigravity").\(windowTag.isEmpty ? "other" : windowTag)"
                    var windowID = "antigravity.\(baseID)"
                    if !seenIDs.insert(windowID).inserted {
                        windowID = "\(windowID).\(windows.count)"
                        seenIDs.insert(windowID)
                    }
                    let usedPercent = min(100, max(0, (1.0 - remaining.doubleValue) * 100.0))
                    windows.append(AgentLimitWindow(id: windowID, kind: kind, minutes: minutes,
                                                    scope: scope, usedPercent: usedPercent, resetsAt: resetsAt))
                }
            }
            guard !windows.isEmpty else { return .failure(.unreachable) }
            windows.sort { ($0.minutes ?? .max) < ($1.minutes ?? .max) }
            return .success(AgentLimits(provider: .antigravity, windows: windows, observedAt: observed, source: .account))
        }
        let text = String(decoding: data, as: UTF8.self)
        return .failure(classify(text))
    }

    private static func errorMessage(from json: [String: Any]) -> String {
        if let error = json["error"] as? String { return error }
        if let nested = json["error"] as? [String: Any], let message = nested["message"] as? String { return message }
        if let message = json["message"] as? String { return message }
        if let response = json["response"] as? String { return response }
        return ""
    }

    private static func decodeJSONObject(from data: Data) -> [String: Any]? {
        if let direct = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            return direct
        }
        // Fallback: scan line starts for a JSON object if CLI preamble appeared.
        var index = data.startIndex
        while index < data.endIndex {
            let lineEnd = data[index...].firstIndex(of: 0x0A) ?? data.endIndex
            let trimmed = data[index..<lineEnd].drop(while: { $0 == 0x20 || $0 == 0x09 || $0 == 0x0D })
            if trimmed.first == 0x7B {
                if let obj = (try? JSONSerialization.jsonObject(with: Data(trimmed))) as? [String: Any] {
                    return obj
                }
                if let obj = (try? JSONSerialization.jsonObject(with: data[trimmed.startIndex...])) as? [String: Any] {
                    return obj
                }
            }
            index = lineEnd < data.endIndex ? data.index(after: lineEnd) : data.endIndex
        }
        return nil
    }

    static func classify(_ message: String) -> Failure {
        let lower = message.lowercased()
        if lower.contains("unknown command") || lower.contains("unknown flag")
            || lower.contains("unrecognized") || lower.contains("unsupported command")
            || lower.contains("unsupported flag") {
            return .outdated
        }
        if lower.contains("sign in") || lower.contains("login required") || lower.contains("not logged in")
            || lower.contains("agy login") || lower.contains("unauthenticated")
            || lower.contains("not authenticated") || lower.contains("unauthorized")
            || lower.contains("auth failed") || lower.contains("authentication")
            || lower.contains("invalid credential") || lower.contains("missing credential") {
            return .needsSignIn
        }
        return .unreachable
    }

    /// Expires each window once its reset time passes or, without one, after its
    /// nominal duration.
    static func current(_ reading: AgentLimits?, now: Date) -> AgentLimits? {
        guard var reading else { return nil }
        let age = now.timeIntervalSince(reading.observedAt)
        reading.windows.removeAll { window in
            if let resets = window.resetsAt { return resets <= now }
            return age >= (window.kind == .session ? TimeInterval(window.minutes ?? 300) * 60 : 86_400)
        }
        return reading.windows.isEmpty ? nil : reading
    }

    /// A cancellable, short-lived `agy usage --json` invocation.
    final class Request {
        private let cancellation = BoundedProcessCancellation()

        func cancel() {
            cancellation.cancel()
        }

        func run(_ executable: URL, home: URL, environment: [String: String],
                 timeout: TimeInterval = AgentAntigravityServer.timeout) -> Result<AgentLimits, Failure> {
            guard !cancellation.isCancelled else { return .failure(.unreachable) }
            let deadline = Date().addingTimeInterval(timeout)
            let env = AgentAntigravityServer.environment(environment, home: home, executable: executable)
            var result = BoundedProcessRunner.run(executable.path, ["usage", "--json"],
                                                  timeout: timeout, maxOutputBytes: AgentAntigravityServer.maxOutputBytes,
                                                  environment: env, cancellation: cancellation, mergeError: true)
            guard !cancellation.isCancelled, !result.timedOut else { return .failure(.unreachable) }
            let parsed = AgentAntigravityServer.limits(result.output, observed: Date())
            if case .success = parsed { return parsed }

            // If an inherited proxy (e.g. from a closed tunnel/launcher) refused
            // connection, retry once directly without proxy or proxy-CA variables.
            let text = String(decoding: result.output, as: UTF8.self).lowercased()
            let hasProxy = proxySettings.contains { env[$0] != nil }
            let proxyFailed = text.contains("proxyconnect") || text.contains("proxy error")
                || (text.contains("socks") && text.contains("connect"))
            if hasProxy, proxyFailed {
                let remaining = deadline.timeIntervalSinceNow
                guard remaining > 1 else { return .failure(.unreachable) }
                var directEnv = env
                for key in networkSettings { directEnv.removeValue(forKey: key) }
                result = BoundedProcessRunner.run(executable.path, ["usage", "--json"],
                                                  timeout: remaining, maxOutputBytes: AgentAntigravityServer.maxOutputBytes,
                                                  environment: directEnv, cancellation: cancellation, mergeError: true)
                guard !cancellation.isCancelled, !result.timedOut else { return .failure(.unreachable) }
                return AgentAntigravityServer.limits(result.output, observed: Date())
            }
            return parsed
        }
    }
}
