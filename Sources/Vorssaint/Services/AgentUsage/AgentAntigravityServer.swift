// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Reads Antigravity's 5-hour and weekly quota pools through the installed
/// `agy` CLI (`agy usage --json`, falling back to `agy -p /usage --output-format json`).
/// Antigravity handles authentication itself; Vorssaint never reads credentials
/// or creates conversations.
enum AgentAntigravityServer {
    enum Failure: Error, Equatable {
        case missing, needsSignIn, unreachable
    }

    static let timeout: TimeInterval = 20
    /// While the AI page is on screen a reading this old is asked again.
    static let freshness: TimeInterval = 60
    /// Otherwise `agy` runs at most this often.
    static let backgroundFreshness: TimeInterval = 5 * 60
    static let retryAfter: TimeInterval = 5 * 60
    static let settledRetry: TimeInterval = 30 * 60

    static func interval(after failure: Failure?, repeated: Int = 1, pageVisible: Bool) -> TimeInterval {
        switch failure {
        case nil: return pageVisible ? freshness : backgroundFreshness
        case .unreachable?: return min(settledRetry, retryAfter * Double(1 << min(3, max(0, repeated - 1))))
        case .missing?, .needsSignIn?: return settledRetry
        }
    }

    static func candidates(home: URL, searchPath: String? = nil) -> [URL] {
        var folders: [String] = [
            home.appending(path: ".gemini/bin").path,
            home.appending(path: ".gemini/antigravity/bin").path,
            home.appending(path: ".local/bin").path,
            "/opt/homebrew/bin",
            "/usr/local/bin"
        ]
        folders += (searchPath ?? "").split(separator: ":").map(String.init).filter { $0.hasPrefix("/") }
        var seen = Set<String>()
        return folders.filter { seen.insert($0).inserted }
            .map { URL(fileURLWithPath: $0, isDirectory: true).appending(path: "agy") }
    }

    static func executable(home: URL, searchPath: String? = nil) -> URL? {
        candidates(home: home, searchPath: searchPath).first {
            var directory: ObjCBool = false
            return FileManager.default.fileExists(atPath: $0.path, isDirectory: &directory)
                && !directory.boolValue
                && FileManager.default.isExecutableFile(atPath: $0.path)
        }
    }

    /// Parses the JSON output of `agy usage --json` or `agy -p /usage --output-format json`.
    static func parse(_ data: Data, now: Date = Date()) -> Result<AgentLimits, Failure> {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .failure(.unreachable)
        }
        if let status = root["status"] as? String {
            let upper = status.uppercased()
            if upper.contains("UNAUTH") || upper.contains("SIGN") || upper.contains("LOGIN") {
                return .failure(.needsSignIn)
            }
            if upper != "SUCCESS", upper != "OK" {
                return .failure(.unreachable)
            }
        }
        guard let command = root["command"] as? [String: Any],
              let payload = command["data"] as? [String: Any],
              let groups = payload["groups"] as? [[String: Any]] else {
            return .failure(.unreachable)
        }

        var windows: [AgentLimitWindow] = []
        let primaryIndex = groups.firstIndex {
            ($0["name"] as? String)?.lowercased().contains("gemini") == true
        } ?? 0

        for (index, group) in groups.enumerated() {
            let groupName = (group["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let scope = index == primaryIndex ? nil : shortScope(groupName)
            guard let buckets = group["buckets"] as? [[String: Any]] else { continue }
            for bucket in buckets {
                guard let id = bucket["id"] as? String, !id.isEmpty,
                      let remaining = number(bucket["remaining_fraction"]),
                      remaining.isFinite else { continue }
                let resetsAt = (bucket["reset_time"] as? String).flatMap { AgentLogParser.timestamp($0) }
                if let resetsAt, resetsAt <= now { continue }
                let rawWindow = (bucket["window"] as? String)?.lowercased() ?? ""
                let kind: AgentLimitWindow.Kind
                let minutes: Int?
                switch rawWindow {
                case "5h", "five_hour", "session":
                    kind = .session
                    minutes = 300
                case "weekly", "week", "7d":
                    kind = .weekly
                    minutes = 10_080
                default:
                    kind = .other
                    minutes = nil
                }
                let clampedRemaining = min(1, max(0, remaining))
                let usedPercent = (1 - clampedRemaining) * 100
                windows.append(AgentLimitWindow(id: id, kind: kind, minutes: minutes, scope: scope,
                                                usedPercent: usedPercent, resetsAt: resetsAt))
            }
        }
        guard !windows.isEmpty else { return .failure(.unreachable) }
        return .success(AgentLimits(provider: .antigravity, windows: windows, observedAt: now, source: .account))
    }

    private static func shortScope(_ name: String) -> String? {
        guard !name.isEmpty else { return nil }
        if name.lowercased().contains("claude"), name.lowercased().contains("gpt") {
            return "Claude/GPT"
        }
        return name
    }

    private static func number(_ value: Any?) -> Double? {
        if let double = value as? Double { return double }
        if let int = value as? Int { return Double(int) }
        if let number = value as? NSNumber { return number.doubleValue }
        return nil
    }

    final class Request {
        private let lock = NSLock()
        private var cancelled = false
        private var process: Process?

        func cancel() {
            lock.lock()
            cancelled = true
            let running = process
            lock.unlock()
            if let running, running.isRunning { running.terminate() }
        }

        func run(_ executable: URL, environment: [String: String], now: Date = Date()) -> Result<AgentLimits, Failure> {
            let primary = execute(executable, arguments: ["usage", "--json"], environment: environment, now: now)
            if case .success = primary { return primary }
            if case .failure(.needsSignIn) = primary { return primary }
            if isCancelled { return .failure(.unreachable) }
            return execute(executable, arguments: ["-p", "/usage", "--output-format", "json"],
                           environment: environment, now: now)
        }

        private var isCancelled: Bool {
            lock.lock()
            defer { lock.unlock() }
            return cancelled
        }

        private func execute(_ executable: URL, arguments: [String], environment: [String: String],
                             now: Date) -> Result<AgentLimits, Failure> {
            lock.lock()
            if cancelled {
                lock.unlock()
                return .failure(.unreachable)
            }
            let process = Process()
            process.executableURL = executable
            process.arguments = arguments
            process.environment = environment
            let stdout = Pipe()
            let stderr = Pipe()
            process.standardOutput = stdout
            process.standardError = stderr
            self.process = process
            lock.unlock()

            let finished = DispatchSemaphore(value: 0)
            process.terminationHandler = { _ in finished.signal() }
            do {
                try process.run()
            } catch {
                clearProcess(process)
                return .failure(.unreachable)
            }

            let waitResult = finished.wait(timeout: .now() + AgentAntigravityServer.timeout)
            if waitResult == .timedOut, process.isRunning {
                process.terminate()
                _ = finished.wait(timeout: .now() + 2)
                clearProcess(process)
                return .failure(.unreachable)
            }
            clearProcess(process)

            let outData = stdout.fileHandleForReading.readDataToEndOfFile()
            let errData = stderr.fileHandleForReading.readDataToEndOfFile()
            if process.terminationStatus != 0 {
                let errText = String(data: errData, encoding: .utf8)?.lowercased() ?? ""
                if errText.contains("sign in") || errText.contains("login") || errText.contains("unauthenticated") {
                    return .failure(.needsSignIn)
                }
                return .failure(.unreachable)
            }
            return AgentAntigravityServer.parse(outData, now: now)
        }

        private func clearProcess(_ finished: Process) {
            lock.lock()
            if process === finished { process = nil }
            lock.unlock()
        }
    }
}
