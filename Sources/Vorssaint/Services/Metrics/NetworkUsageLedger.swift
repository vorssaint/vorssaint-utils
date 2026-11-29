// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Bytes moved on one local calendar day.
struct NetworkUsageDay: Codable, Equatable {
    /// Local calendar day as `yyyy-MM-dd`.
    let day: String
    var down: UInt64
    var up: UInt64
    /// True when the inbound interface counter was frozen during part of the
    /// day, so `down` is a lower bound rather than the full download.
    var downIncomplete: Bool?

    var isDownIncomplete: Bool { downIncomplete == true }
}

/// A total over several days.
struct NetworkUsageTotal: Equatable {
    var down: UInt64 = 0
    var up: UInt64 = 0
    var downIncomplete = false
}

/// Per-day network usage kept on disk. Pure value type: it never reads the
/// clock or the counters itself, so every rule here is testable.
///
/// Only dates and byte counts are stored. Nothing about apps, hosts or
/// addresses, and nothing ever leaves the Mac.
///
/// Traffic is only counted between two readings close enough together to
/// assign it to a local day. The baseline lives in memory only: after a quit,
/// sleep, a failed read or a disabled feature, the next reading starts a
/// fresh baseline instead of crediting the unobserved interval to its day.
struct NetworkUsageLedger: Codable {
    static let retentionDays = 90
    /// Longest gap between readings whose traffic is still counted. The
    /// recorder reads every 60 s, so this tolerates timer leeway but not sleep.
    static let maxGap: TimeInterval = 180

    struct Sample: Equatable {
        var received: UInt64
        var sent: UInt64
        var interfaces: [String]
        var time: Date
    }

    var version = 2
    /// Oldest first, at most one entry per day.
    private(set) var days: [NetworkUsageDay] = []
    private(set) var baseline: Sample?
    private var inboundFallback = NetworkCounterFallback()

    private enum CodingKeys: String, CodingKey { case version, days }

    /// Feeds one reading of the cumulative interface counters taken at `time`.
    ///
    /// - No baseline, a different set of interfaces (Wi-Fi ↔ Ethernet), a gap
    ///   longer than `maxGap` or time going backwards: only becomes the new
    ///   baseline. Those bytes cannot be assigned to a day, so they are dropped.
    /// - Each direction is handled on its own: a counter that went backwards
    ///   contributes nothing, the other keeps its valid delta.
    /// - A reading pair across local midnight is split between both days in
    ///   proportion to the time on each side.
    /// - Upload advancing while download stays frozen marks the day's download
    ///   as incomplete (the known macOS inbound counter freeze).
    mutating func record(received: UInt64, sent: UInt64, interfaces: Set<String>,
                         at time: Date, calendar: Calendar = .current) {
        let sample = Sample(received: received, sent: sent,
                            interfaces: interfaces.sorted(), time: time)
        defer { baseline = sample }
        guard let previous = baseline, previous.interfaces == sample.interfaces else {
            inboundFallback.reset()
            return
        }
        let gap = time.timeIntervalSince(previous.time)
        guard gap > 0, gap <= Self.maxGap else {
            inboundFallback.reset()
            return
        }

        let down = received >= previous.received ? received - previous.received : 0
        let up = sent >= previous.sent ? sent - previous.sent : 0
        let fallback = inboundFallback.observe(
            previous: NetworkCounters(received: previous.received, sent: previous.sent),
            current: NetworkCounters(received: received, sent: sent))
        let downIncomplete = fallback.sampleProcesses || fallback.useProcessDownload

        let todayStart = calendar.startOfDay(for: time)
        if previous.time < todayStart {
            let fraction = time.timeIntervalSince(todayStart) / gap
            let downToday = Self.portion(down, fraction)
            let upToday = Self.portion(up, fraction)
            add(down: down - downToday, up: up - upToday,
                day: Self.dayKey(previous.time, calendar: calendar), downIncomplete: downIncomplete)
            add(down: downToday, up: upToday,
                day: Self.dayKey(time, calendar: calendar), downIncomplete: downIncomplete)
        } else {
            add(down: down, up: up, day: Self.dayKey(time, calendar: calendar),
                downIncomplete: downIncomplete)
        }
    }

    /// Forgets the baseline, so the next reading only starts a new one. Used
    /// when a reading fails or collection stops.
    mutating func clearBaseline() {
        baseline = nil
        inboundFallback.reset()
    }

    mutating func add(down: UInt64, up: UInt64, day: String, downIncomplete: Bool = false) {
        guard down > 0 || up > 0 || downIncomplete else { return }
        if let index = days.lastIndex(where: { $0.day == day }) {
            days[index].down = Self.saturatingAdd(days[index].down, down)
            days[index].up = Self.saturatingAdd(days[index].up, up)
            if downIncomplete { days[index].downIncomplete = true }
        } else {
            days.append(NetworkUsageDay(day: day, down: down, up: up,
                                        downIncomplete: downIncomplete ? true : nil))
            days.sort { $0.day < $1.day }
        }
    }

    /// Drops days older than `retentionDays` before `today`.
    mutating func prune(today: Date, calendar: Calendar = .current) {
        guard let cutoff = calendar.date(byAdding: .day, value: -(Self.retentionDays - 1),
                                         to: calendar.startOfDay(for: today)) else { return }
        let cutoffKey = Self.dayKey(cutoff, calendar: calendar)
        days.removeAll { $0.day < cutoffKey }
    }

    /// Clears the history and the baseline, so traffic from before the reset
    /// never comes back on the next reading.
    mutating func resetUsage() {
        days = []
        clearBaseline()
    }

    /// One entry per day for the `count` days ending on `today` (oldest first);
    /// days without traffic are zero.
    func daily(lastDays count: Int, today: Date, calendar: Calendar = .current) -> [NetworkUsageDay] {
        guard count > 0 else { return [] }
        let start = calendar.startOfDay(for: today)
        let byDay = Dictionary(days.map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first })
        return (0..<count).reversed().compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: start) else { return nil }
            let key = Self.dayKey(date, calendar: calendar)
            return byDay[key] ?? NetworkUsageDay(day: key, down: 0, up: 0)
        }
    }

    /// Total over the `count` days ending on `today`, today included.
    func total(lastDays count: Int, today: Date, calendar: Calendar = .current) -> NetworkUsageTotal {
        daily(lastDays: count, today: today, calendar: calendar).reduce(into: NetworkUsageTotal()) {
            $0.down = Self.saturatingAdd($0.down, $1.down)
            $0.up = Self.saturatingAdd($0.up, $1.up)
            $0.downIncomplete = $0.downIncomplete || $1.isDownIncomplete
        }
    }

    static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private static func portion(_ bytes: UInt64, _ fraction: Double) -> UInt64 {
        guard fraction.isFinite, fraction > 0 else { return 0 }
        guard fraction < 1 else { return bytes }
        return UInt64((Double(bytes) * fraction).rounded(.down))
    }

    private static func saturatingAdd(_ lhs: UInt64, _ rhs: UInt64) -> UInt64 {
        let result = lhs.addingReportingOverflow(rhs)
        return result.overflow ? .max : result.partialValue
    }
}
