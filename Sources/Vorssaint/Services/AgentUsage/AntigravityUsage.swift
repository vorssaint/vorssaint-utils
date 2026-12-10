// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreFoundation
import Foundation

struct AntigravityUsageReading: Equatable, Identifiable {
    let id: String
    let name: String
    let limits: AgentLimits

    func currentLimits(at now: Date) -> AgentLimits? {
        var current = limits
        current.windows.removeAll { $0.resetsAt.map { $0 <= now } ?? false }
        return current.windows.isEmpty ? nil : current
    }
}

enum AntigravityCLI {
    static func candidates(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                           searchPath: String? = ProcessInfo.processInfo.environment["PATH"]) -> [URL] {
        let folders = [home.appending(path: ".local/bin").path, "/opt/homebrew/bin", "/usr/local/bin"]
            + (searchPath ?? "").split(separator: ":").map(String.init).filter { $0.hasPrefix("/") }
        return folders.map { URL(fileURLWithPath: $0, isDirectory: true).appending(path: "agy") }
    }

    static func executable(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                           searchPath: String? = ProcessInfo.processInfo.environment["PATH"]) -> URL? {
        candidates(home: home, searchPath: searchPath).first {
            var directory: ObjCBool = false
            return FileManager.default.fileExists(atPath: $0.path, isDirectory: &directory) && !directory.boolValue
                && FileManager.default.isExecutableFile(atPath: $0.path)
        }
    }
}

enum AntigravityUsageError: Error, Equatable {
    case missing, unavailable, invalidResponse, cancelled
}

/// Parses `agy usage --json`. Each model group (for example Gemini Models,
/// Claude and GPT models) becomes a separate limits reading so each group gets
/// its own card in the island, while merged limits feed alerts and the resting
/// readout.
enum AntigravityUsageParser {
    static func readings(_ data: Data, observedAt: Date) -> [AntigravityUsageReading]? {
        guard data.count <= 4 * 1024 * 1024,
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              (root["status"] as? String)?.uppercased() == "SUCCESS",
              let command = root["command"] as? [String: Any],
              let payload = command["data"] as? [String: Any],
              let groups = payload["groups"] as? [[String: Any]]
        else { return nil }

        var readings: [AntigravityUsageReading] = []
        var identifiers: Set<String> = []

        for (index, group) in groups.enumerated() {
            let rawName = (group["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawName.isEmpty, let buckets = group["buckets"] as? [[String: Any]] else { continue }
            var id = slug(rawName)
            if id.isEmpty { id = "group-\(index)" }
            if identifiers.contains(id) { id += "-\(index)" }
            identifiers.insert(id)

            let windows = buckets.compactMap { bucket($0, group: id) }.sorted { lhs, rhs in
                windowOrder(lhs.kind) < windowOrder(rhs.kind)
            }
            guard !windows.isEmpty else { continue }
            readings.append(AntigravityUsageReading(
                id: id,
                name: String(rawName.prefix(100)),
                limits: AgentLimits(provider: .antigravity, windows: windows, observedAt: observedAt, source: .account)
            ))
        }
        return readings
    }

    static func limits(for readings: [AntigravityUsageReading]) -> AgentLimits? {
        let windows = readings.flatMap(\.limits.windows)
        guard let observed = readings.map(\.limits.observedAt).max(), !windows.isEmpty else { return nil }
        return AgentLimits(provider: .antigravity, windows: windows, observedAt: observed, source: .account)
    }

    private static func bucket(_ item: [String: Any], group: String) -> AgentLimitWindow? {
        guard let bucketID = item["id"] as? String, !bucketID.isEmpty,
              let remaining = fraction(item["remaining_fraction"])
        else { return nil }
        let usedPercent = min(100, max(0, (1 - remaining) * 100))
        let windowTag = (item["window"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let label = (item["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        let kind: AgentLimitWindow.Kind
        let minutes: Int?
        let scope: String?
        switch windowTag {
        case "5h":
            kind = .session
            minutes = 300
            scope = nil
        case "weekly", "7d":
            kind = .weekly
            minutes = 7 * 1440
            scope = nil
        case "monthly", "30d":
            kind = .monthly
            minutes = 30 * 1440
            scope = nil
        default:
            kind = .other
            minutes = nil
            scope = label.isEmpty ? nil : label
        }

        // Antigravity either omits reset_time or reports Unix epoch
        // (1970-01-01T00:00:00Z) when a window has not been consumed yet;
        // treat both as no active reset timestamp.
        let resetsAt = AgentLogParser.timestamp(item["reset_time"]).flatMap {
            $0.timeIntervalSince1970 > 0 ? $0 : nil
        }

        return AgentLimitWindow(id: "antigravity.\(group).\(bucketID)", kind: kind, minutes: minutes,
                                scope: scope, usedPercent: usedPercent, resetsAt: resetsAt)
    }

    private static func windowOrder(_ kind: AgentLimitWindow.Kind) -> Int {
        switch kind {
        case .session: return 0
        case .weekly: return 1
        case .monthly: return 2
        case .other: return 3
        }
    }

    private static func fraction(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              number.doubleValue.isFinite, number.doubleValue >= 0, number.doubleValue <= 1
        else { return nil }
        return number.doubleValue
    }

    private static func slug(_ name: String) -> String {
        name.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: "-")
    }
}
