// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Adapted from Airband. Copyright (c) 2026 Kaeden Murphy (MIT).
// See Resources/Licenses/Airband.txt for the original license.

import Foundation

struct AirPodsLogEntry: Identifiable, Sendable {
    let id = UUID()
    let timestamp: Date
    let message: String

    var formattedTime: String {
        Self.formatter.string(from: timestamp)
    }

    private static let formatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss.SSS"
        return df
    }()
}

final class AirPodsEventLog: @unchecked Sendable {
    static let shared = AirPodsEventLog()

    private let lock = NSLock()
    private var entries: [AirPodsLogEntry] = []
    private let maxEntries = 150
    var onChange: (@Sendable () -> Void)?

    func log(_ message: String) {
        let entry = AirPodsLogEntry(timestamp: Date(), message: message)
        lock.lock()
        entries.append(entry)
        if entries.count > maxEntries {
            entries.removeFirst(entries.count - maxEntries)
        }
        let callback = onChange
        lock.unlock()
        callback?()
    }

    func snapshot() -> [AirPodsLogEntry] {
        lock.lock()
        defer { lock.unlock() }
        return entries
    }

    func formattedDump() -> String {
        snapshot()
            .map { "[\($0.formattedTime)] \($0.message)" }
            .joined(separator: "\n")
    }

    func clear() {
        lock.lock()
        entries.removeAll()
        let callback = onChange
        lock.unlock()
        callback?()
    }
}
