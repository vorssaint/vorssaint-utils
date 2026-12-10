// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// One agent's use told apart by the login that was signed in when it was
/// written, aligned with the snapshot's days, hours and periods. Built only for
/// an agent that has had more than one login, from the moments each became
/// the signed-in one, so no log has to name an account.
struct AgentAccountSplit: Equatable {
    struct Account: Equatable {
        let key: String
        let label: String
    }

    let accounts: [Account]
    /// One entry per snapshot day, each holding one total per account.
    var days: [[AgentTotals]]
    var hours: [[AgentTotals]]
    var periods: [AgentPeriod: [AgentTotals]]

    /// The totals of each account for one bucket, or nil outside the history.
    func parts(start: Date, in buckets: [AgentBucket], hourly: Bool) -> [AgentTotals]? {
        guard let index = buckets.firstIndex(where: { $0.start == start }) else { return nil }
        let rows = hourly ? hours : days
        return rows.indices.contains(index) ? rows[index] : nil
    }

    static func build(provider: AgentProvider, records: [AgentUsageRecord], ledger: AgentAccountLedger,
                      days: [AgentBucket], hours: [AgentBucket]) -> AgentAccountSplit? {
        let logins = ledger.logins(for: provider)
        guard logins.count > 1, let firstDay = days.first?.start, let lastDay = days.last?.start else { return nil }
        let slot = Dictionary(uniqueKeysWithValues: logins.enumerated().map { ($0.element.key, $0.offset) })
        let blank = Array(repeating: AgentTotals(), count: logins.count)
        var split = AgentAccountSplit(accounts: logins.map { Account(key: $0.key, label: $0.label) },
                                      days: Array(repeating: blank, count: days.count),
                                      hours: Array(repeating: blank, count: hours.count),
                                      periods: [:])
        let dayStarts = days.map(\.start), hourStarts = hours.map(\.start)
        let last = days.count - 1
        for record in records where record.provider == provider && !record.isAccountCharge {
            guard record.date >= firstDay, let account = ledger.account(for: provider, at: record.date),
                  let column = slot[account], let day = bucket(of: record.date, in: dayStarts, upTo: lastDay) else { continue }
            split.days[day][column].add(record)
            if day == last, let hour = bucket(of: record.date, in: hourStarts, upTo: nil) {
                split.hours[hour][column].add(record)
            }
            for period in AgentPeriod.allCases where day > last - period.days {
                split.periods[period, default: blank][column].add(record)
            }
        }
        return split
    }

    /// The last start at or before `date`, by bisection; `upTo` is the end of the
    /// last bucket when it is a day, nil for the hours of today.
    private static func bucket(of date: Date, in starts: [Date], upTo end: Date?) -> Int? {
        guard let first = starts.first, date >= first else { return nil }
        if let end, date >= end.addingTimeInterval(86_400) { return nil }
        var low = 0, high = starts.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if starts[middle] <= date { low = middle } else { high = middle - 1 }
        }
        if end == nil, date >= starts[low].addingTimeInterval(3_600) { return nil }
        return low
    }
}
