// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

/// Reads account quota limits through Antigravity's own `agy usage --json`
/// command. Antigravity handles authentication itself; Vorssaint never reads
/// tokens or credentials and sends no prompt.
enum AgentAntigravityServer {
    enum Failure: Error, Equatable {
        case missing, needsSignIn, outdated, unreachable
    }

    static let timeout: TimeInterval = 20
    /// While the AI page is on screen a reading this old is asked again.
    static let freshness: TimeInterval = 60
    /// Otherwise `agy` starts at most this often, matching Claude and Codex.
    static let backgroundFreshness: TimeInterval = 5 * 60
    static let retryAfter: TimeInterval = 5 * 60
    /// Only the person can install, update or sign in to Antigravity.
    static let settledRetry: TimeInterval = 30 * 60
    private static let maximumStdout = 1 << 20
    private static let maximumStderr = 8 << 10

    static func interval(after failure: Failure?, repeated: Int = 1, pageVisible: Bool) -> TimeInterval {
        switch failure {
        case nil: return pageVisible ? freshness : backgroundFreshness
        case .unreachable?: return min(settledRetry, retryAfter * Double(1 << min(3, max(0, repeated - 1))))
        case .missing?, .needsSignIn?, .outdated?: return settledRetry
        }
    }

    static func candidates(home: URL, searchPath: String? = nil) -> [URL] {
        var folders = [home.appending(path: ".local/bin").path, "/opt/homebrew/bin", "/usr/local/bin"]
        folders += (searchPath ?? "").split(separator: ":").map(String.init).filter { $0.hasPrefix("/") }
        return folders.map { URL(fileURLWithPath: $0, isDirectory: true).appending(path: "agy") }
    }

    static func executable(home: URL, searchPath: String? = nil) -> URL? {
        candidates(home: home, searchPath: searchPath).first {
            var directory: ObjCBool = false
            return FileManager.default.fileExists(atPath: $0.path, isDirectory: &directory) && !directory.boolValue
                && FileManager.default.isExecutableFile(atPath: $0.path)
        }
    }

    static func parseResponse(_ data: Data, observed: Date) -> Result<AgentLimits, Failure> {
        guard data.count <= maximumStdout,
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return .failure(.unreachable)
        }
        guard let status = json["status"] as? String else { return .failure(.unreachable) }
        guard status == "SUCCESS" else {
            let detail = ["error", "response", "message"]
                .compactMap { json[$0] as? String }.joined(separator: " ")
            return .failure(classify(detail))
        }
        guard let command = json["command"] as? [String: Any],
              let payload = command["data"] as? [String: Any],
              let groups = payload["groups"] as? [[String: Any]] else {
            return .failure(.unreachable)
        }
        var windows: [AgentLimitWindow] = []
        var seen = Set<String>()
        for group in groups {
            let groupName = (group["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let scope = groups.count == 1 ? nil : shortScope(groupName)
            guard let buckets = group["buckets"] as? [[String: Any]] else { continue }
            for bucket in buckets {
                guard let remaining = bucket["remaining_fraction"] as? NSNumber,
                      CFGetTypeID(remaining) != CFBooleanGetTypeID(),
                      remaining.doubleValue.isFinite,
                      (0...1).contains(remaining.doubleValue) else { continue }
                let windowName = (bucket["window"] as? String ?? "").lowercased()
                let (kind, minutes): (AgentLimitWindow.Kind, Int?)
                switch windowName {
                case "5h": (kind, minutes) = (.session, 300)
                case "weekly": (kind, minutes) = (.weekly, 10_080)
                default: (kind, minutes) = (.other, nil)
                }
                let rawReset = bucket["reset_time"].flatMap { $0 is NSNull ? nil : $0 }
                let resetsAt = (rawReset as? String).flatMap(AgentTimestamp.parse)
                if rawReset != nil && resetsAt == nil { continue }
                if let resetsAt, resetsAt <= observed { continue }
                let rawID = (bucket["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let slug = rawID.isEmpty ? "\(slugify(groupName)).\(slugify(windowName.isEmpty ? "other" : windowName))" : rawID
                let id = "antigravity.\(slug)"
                guard seen.insert(id).inserted else { continue }
                let usedPercent = min(100, max(0, (1 - remaining.doubleValue) * 100))
                windows.append(AgentLimitWindow(id: id, kind: kind, minutes: minutes, scope: scope,
                                                usedPercent: usedPercent, resetsAt: resetsAt))
            }
        }
        guard !windows.isEmpty else { return .failure(.unreachable) }
        windows.sort {
            ($0.minutes ?? .max, $0.id) < ($1.minutes ?? .max, $1.id)
        }
        return .success(AgentLimits(provider: .antigravity, windows: windows, observedAt: observed, source: .account))
    }

    static func limits(_ data: Data, observed: Date) -> AgentLimits? {
        try? parseResponse(data, observed: observed).get()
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

    static func classify(_ message: String) -> Failure {
        let lower = message.lowercased()
        if lower.contains("unknown command") || lower.contains("unknown subcommand") || lower.contains("unknown flag") {
            return .outdated
        }
        if lower.contains("not logged in") || lower.contains("unauthenticated")
            || lower.contains("sign in") || lower.contains("login") || lower.contains("auth") {
            return .needsSignIn
        }
        return .unreachable
    }

    private static func shortScope(_ name: String) -> String? {
        guard !name.isEmpty else { return nil }
        let trimmed = name.hasSuffix(" Models") ? String(name.dropLast(" Models".count)) : name
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func slugify(_ text: String) -> String {
        let lower = text.lowercased()
        let chars = lower.unicodeScalars.map { scalar -> Character in
            (("a"..."z").contains(scalar) || ("0"..."9").contains(scalar)) ? Character(scalar) : "-"
        }
        return String(chars).split(separator: "-").joined(separator: "-")
    }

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
            guard let active, active.isRunning else { return }
            active.terminate()
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1) {
                if active.isRunning { kill(active.processIdentifier, SIGKILL) }
            }
        }

        func run(_ executable: URL, environment: [String: String],
                 timeout: TimeInterval = AgentAntigravityServer.timeout) -> Result<AgentLimits, Failure> {
            guard !lock.withLock({ cancelled }) else { return .failure(.unreachable) }
            let child = Process()
            let stdout = Pipe()
            let stderr = Pipe()
            child.executableURL = executable
            child.arguments = ["usage", "--json"]
            child.environment = environment
            child.currentDirectoryURL = URL(fileURLWithPath: "/", isDirectory: true)
            child.standardInput = FileHandle.nullDevice
            child.standardOutput = stdout
            child.standardError = stderr

            let outputLock = NSLock()
            var outData = Data()
            var errData = Data()
            var overflowed = false
            var openPipes = 2
            let exited = DispatchSemaphore(value: 0)
            let drained = DispatchSemaphore(value: 0)
            func closePipe() {
                let done = outputLock.withLock { () -> Bool in
                    openPipes -= 1
                    return openPipes == 0
                }
                if done { drained.signal() }
            }

            stdout.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                if chunk.isEmpty {
                    handle.readabilityHandler = nil
                    closePipe()
                    return
                }
                outputLock.withLock {
                    if outData.count + chunk.count > maximumStdout { overflowed = true }
                    else { outData.append(chunk) }
                }
            }
            stderr.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                if chunk.isEmpty {
                    handle.readabilityHandler = nil
                    closePipe()
                    return
                }
                outputLock.withLock {
                    let room = maximumStderr - errData.count
                    if room > 0 { errData.append(chunk.prefix(room)) }
                }
            }
            child.terminationHandler = { _ in exited.signal() }

            do {
                try child.run()
            } catch {
                stdout.fileHandleForReading.readabilityHandler = nil
                stderr.fileHandleForReading.readabilityHandler = nil
                return .failure(.unreachable)
            }
            let accepted = lock.withLock { () -> Bool in
                guard !cancelled else { return false }
                process = child
                return true
            }
            if !accepted {
                if child.isRunning { child.terminate() }
                stdout.fileHandleForReading.readabilityHandler = nil
                stderr.fileHandleForReading.readabilityHandler = nil
                return .failure(.unreachable)
            }
            defer {
                stdout.fileHandleForReading.readabilityHandler = nil
                stderr.fileHandleForReading.readabilityHandler = nil
                lock.withLock { process = nil }
            }

            let deadline = DispatchTime.now() + timeout
            if exited.wait(timeout: deadline) == .timedOut {
                if child.isRunning { child.terminate() }
                if exited.wait(timeout: .now() + 1) == .timedOut, child.isRunning {
                    kill(child.processIdentifier, SIGKILL)
                }
                return .failure(.unreachable)
            }

            guard !lock.withLock({ cancelled }) else { return .failure(.unreachable) }
            // Wait briefly for the readability handlers to observe EOF so no
            // handler races with reading the pipe directly.
            _ = drained.wait(timeout: min(deadline, .now() + 1))
            let snapshot = outputLock.withLock { (outData, errData, overflowed) }
            guard !snapshot.2 else { return .failure(.unreachable) }
            if child.terminationStatus != 0 {
                return .failure(classify(String(decoding: snapshot.1, as: UTF8.self)))
            }
            return parseResponse(snapshot.0, observed: Date())
        }
    }
}
