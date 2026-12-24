// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Reads the plan's allowance through the Grok CLI's own agent mode, one
/// short conversation at a time. Grok signs in with its own credentials,
/// which Vorssaint never reads. No session is opened, so no model request,
/// MCP server or tool runs.
enum AgentGrokServer {
    struct Summary: Equatable {
        let limits: AgentLimits
        let plan: String?
    }

    static let timeout: TimeInterval = 20
    /// While the AI page is on screen a reading this old is asked again.
    static let freshness: TimeInterval = 60
    static let backgroundFreshness: TimeInterval = 5 * 60

    static func executable(home: URL) -> URL? {
        [home.appending(path: ".grok/bin").path, home.appending(path: ".local/bin").path, "/opt/homebrew/bin", "/usr/local/bin"]
            .map { URL(fileURLWithPath: $0, isDirectory: true).appending(path: "grok") }
            .first { url in
                var directory: ObjCBool = false
                return FileManager.default.fileExists(atPath: url.path, isDirectory: &directory) && !directory.boolValue
                    && FileManager.default.isExecutableFile(atPath: url.path)
            }
    }

    static func check(_ executable: URL, environment: [String: String]) -> Summary? {
        guard let channel = AgentCLIConversation(executable, arguments: ["agent", "--no-leader", "stdio"],
                                                 environment: environment, timeout: timeout) else { return nil }
        defer { channel.end() }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let hello: [String: Any] = ["protocolVersion": 1, "clientCapabilities": [String: Any](),
                                    "clientInfo": ["name": "vorssaint", "version": version]]
        guard ask(channel, id: 1, "initialize", hello) != nil,
              let result = ask(channel, id: 2, "_x.ai/billing", [:]) else { return nil }
        return summary(result, observed: Date())
    }

    private static func ask(_ channel: AgentCLIConversation, id: Int, _ method: String,
                            _ params: [String: Any]) -> [String: Any]? {
        guard channel.send(["jsonrpc": "2.0", "id": id, "method": method, "params": params]) else { return nil }
        while let message = channel.next() {
            guard message["method"] == nil, (message["id"] as? NSNumber)?.intValue == id else { continue }
            return message["result"] as? [String: Any]
        }
        return nil
    }

    /// Nil for an account without a plan allowance. A period with no share
    /// has not been used yet.
    static func summary(_ result: [String: Any], observed: Date) -> Summary? {
        guard let config = result["config"] as? [String: Any],
              let period = config["currentPeriod"] as? [String: Any],
              let start = (period["start"] as? String).flatMap(AgentTimestamp.parse),
              let end = (period["end"] as? String).flatMap(AgentTimestamp.parse), end > observed, end > start else { return nil }
        let used = (config["creditUsagePercent"] as? NSNumber)?.doubleValue ?? 0
        guard used.isFinite else { return nil }
        let weekly = period["type"] as? String == "USAGE_PERIOD_TYPE_WEEKLY"
        let minutes = weekly ? 10_080 : Int((end.timeIntervalSince(start) / 60).rounded())
        let window = AgentLimitWindow(id: "grok.\(minutes)", kind: weekly ? .weekly : .other, minutes: minutes, scope: nil,
                                      usedPercent: min(100, max(0, used)), resetsAt: end)
        let plan = (result["subscription_tier"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        return Summary(limits: AgentLimits(provider: .grok, windows: [window], observedAt: observed, source: .account), plan: plan)
    }
}
