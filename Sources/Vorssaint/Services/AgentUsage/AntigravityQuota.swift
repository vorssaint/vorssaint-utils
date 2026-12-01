// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum AntigravityQuota {
    /// The same outcomes a Claude Code check has, with the same waits: only
    /// a temporary failure keeps the last reading.
    typealias Failure = AgentClaudeServer.Failure

    static func executable() -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let search = ProcessInfo.processInfo.environment["PATH"] ?? ""
        let folders = [home + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"]
            + search.split(separator: ":").map(String.init).filter { $0.hasPrefix("/") }
        return folders.map { $0 + "/agy" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static func read(cancellation: BoundedProcessCancellation) -> Result<AgentLimits, Failure> {
        guard let path = executable() else { return .failure(.missing) }
        var environment = ProcessInfo.processInfo.environment
        environment["HOME"] = FileManager.default.homeDirectoryForCurrentUser.path
        let result = BoundedProcessRunner.run(path, ["--output-format", "json", "--print=/usage"],
                                              timeout: 15, maxOutputBytes: 262144, environment: environment,
                                              cancellation: cancellation)
        if !result.timedOut, result.status == 0, let limits = parse(result.output) { return .success(limits) }
        return .failure(failure(in: result.output))
    }

    /// Signed out, the CLI asks for a sign-in and waits for it until the
    /// check times out. A CLI that rejects the options, or answers the
    /// command in a shape this does not know, cannot report quotas; anything
    /// else may pass, so the last reading stays.
    static func failure(in output: Data) -> Failure {
        let text = String(decoding: output, as: UTF8.self).lowercased()
        if text.contains("authentication required") || text.contains("authentication failed") { return .needsSignIn }
        if text.contains("flags provided but not defined") || text.contains("unknown command") { return .outdated }
        struct Reply: Decodable { let status: String }
        let start = output.firstIndex(of: UInt8(ascii: "{")) ?? output.startIndex
        if let reply = try? JSONDecoder().decode(Reply.self, from: output[start...]), reply.status == "SUCCESS" {
            return .outdated
        }
        return .unreachable
    }

    /// Changes with each reading kept, so the usage archive saves a new one
    /// even while no agent log moves.
    static func checkpoint(_ limits: AgentLimits?) -> Int {
        var hasher = Hasher()
        hasher.combine(limits?.observedAt)
        hasher.combine(limits?.windows.count)
        return limits == nil ? 0 : hasher.finalize()
    }

    static func parse(_ data: Data, now: Date = Date()) -> AgentLimits? {
        struct Response: Decodable {
            struct Command: Decodable {
                struct Payload: Decodable {
                    struct Group: Decodable {
                        struct Bucket: Decodable {
                            let id: String
                            let window: String
                            let remainingFraction: Double?
                            let resetTime: String?
                        }
                        let name: String
                        let buckets: [Bucket]
                    }
                    let groups: [Group]
                }
                let name: String
                let data: Payload
            }
            let status: String
            let command: Command
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let response = try? decoder.decode(Response.self, from: data),
              response.status == "SUCCESS", response.command.name == "usage" else { return nil }
        let date = ISO8601DateFormatter()
        let fractionalDate = ISO8601DateFormatter()
        fractionalDate.formatOptions.insert(.withFractionalSeconds)
        var windows: [AgentLimitWindow] = []
        for group in response.command.data.groups {
            for bucket in group.buckets {
                guard let remaining = bucket.remainingFraction, (0...1).contains(remaining) else { continue }
                let kind: AgentLimitWindow.Kind
                let minutes: Int?
                switch bucket.window {
                case "5h": (kind, minutes) = (.session, 300)
                case "weekly": (kind, minutes) = (.weekly, 10080)
                default: (kind, minutes) = (.other, nil)
                }
                let reset = bucket.resetTime.flatMap { date.date(from: $0) ?? fractionalDate.date(from: $0) }
                windows.append(AgentLimitWindow(id: bucket.id, kind: kind, minutes: minutes, scope: group.name,
                                                usedPercent: (1 - remaining) * 100, resetsAt: reset))
            }
        }
        guard !windows.isEmpty else { return nil }
        return AgentLimits(provider: .antigravity, windows: windows, observedAt: now, source: .account)
    }
}
