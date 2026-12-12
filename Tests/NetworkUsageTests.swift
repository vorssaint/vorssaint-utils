// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum NetworkUsageTests {
    static func run(_ suite: TestSuite) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        func at(_ day: String, _ hour: Int, _ minute: Int = 0, _ second: Int = 0) -> Date {
            let parts = day.split(separator: "-").map { Int($0)! }
            return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2],
                                                      hour: hour, minute: minute, second: second))!
        }
        let wifi: Set<String> = ["en0"]
        let gb: UInt64 = 1 << 30

        // MARK: Baseline and normal deltas

        var ledger = NetworkUsageLedger()
        ledger.record(received: 1_000, sent: 500, interfaces: wifi, at: at("2026-11-28", 12), calendar: calendar)
        suite.expect(ledger.days.isEmpty, "first reading only sets the baseline")
        ledger.record(received: 3_000, sent: 700, interfaces: wifi, at: at("2026-11-28", 12, 1), calendar: calendar)
        ledger.record(received: 4_000, sent: 1_000, interfaces: wifi, at: at("2026-11-28", 12, 2), calendar: calendar)
        suite.expect(ledger.days == [NetworkUsageDay(day: "2026-11-28", down: 3_000, up: 500)],
                     "deltas add up within a day: \(ledger.days)")

        // MARK: Unobserved intervals are never credited to a later day

        // Quit on Friday, reopen on Monday: the counters moved a lot meanwhile.
        var weekend = NetworkUsageLedger()
        weekend.record(received: 0, sent: 0, interfaces: wifi, at: at("2026-11-27", 18), calendar: calendar)
        weekend.record(received: 10 * gb, sent: gb, interfaces: wifi, at: at("2026-11-30", 9), calendar: calendar)
        suite.expect(weekend.days.isEmpty, "a gap spanning several days only restarts the baseline")
        weekend.record(received: 10 * gb + 500, sent: gb + 50, interfaces: wifi,
                       at: at("2026-11-30", 9, 1), calendar: calendar)
        suite.expect(weekend.days == [NetworkUsageDay(day: "2026-11-30", down: 500, up: 50)],
                     "counting resumes from the new baseline: \(weekend.days)")

        // Sleep at 23:50, wake after midnight: the gap exceeds maxGap.
        var sleep = NetworkUsageLedger()
        sleep.record(received: 0, sent: 0, interfaces: wifi, at: at("2026-11-28", 23, 50), calendar: calendar)
        sleep.record(received: 9_000, sent: 9_000, interfaces: wifi, at: at("2026-11-29", 0, 20), calendar: calendar)
        suite.expect(sleep.days.isEmpty, "waking after midnight credits nothing to the new day")

        // A failed read across midnight drops the baseline (recorder calls clearBaseline).
        var lostRead = NetworkUsageLedger()
        lostRead.record(received: 0, sent: 0, interfaces: wifi, at: at("2026-11-28", 23, 59), calendar: calendar)
        lostRead.clearBaseline()
        lostRead.record(received: 5_000, sent: 5_000, interfaces: wifi, at: at("2026-11-29", 0, 1), calendar: calendar)
        suite.expect(lostRead.days.isEmpty, "a lost read across midnight restarts the baseline")

        // Time going backwards (clock change) never counts.
        var clock = NetworkUsageLedger()
        clock.record(received: 0, sent: 0, interfaces: wifi, at: at("2026-11-28", 12), calendar: calendar)
        clock.record(received: 100, sent: 100, interfaces: wifi, at: at("2026-11-28", 11), calendar: calendar)
        suite.expect(clock.days.isEmpty, "a reading earlier than the baseline is not counted")

        // Two readings 60 s apart across midnight split by time on each side.
        var midnight = NetworkUsageLedger()
        midnight.record(received: 0, sent: 0, interfaces: wifi, at: at("2026-11-28", 23, 59, 30), calendar: calendar)
        midnight.record(received: 6_000, sent: 600, interfaces: wifi, at: at("2026-11-29", 0, 0, 30), calendar: calendar)
        suite.expect(midnight.days == [NetworkUsageDay(day: "2026-11-28", down: 3_000, up: 300),
                                       NetworkUsageDay(day: "2026-11-29", down: 3_000, up: 300)],
                     "a reading pair across midnight is split between both days: \(midnight.days)")

        // MARK: Each direction on its own

        var oneWay = NetworkUsageLedger()
        oneWay.record(received: 50 * gb, sent: 50 * gb, interfaces: wifi, at: at("2026-11-28", 12), calendar: calendar)
        oneWay.record(received: 1_000, sent: 50 * gb + 1_024, interfaces: wifi, at: at("2026-11-28", 12, 1), calendar: calendar)
        suite.expect(oneWay.days == [NetworkUsageDay(day: "2026-11-28", down: 0, up: 1_024)],
                     "a reset of download alone keeps only the valid upload delta: \(oneWay.days)")
        oneWay.record(received: 3_000, sent: 10, interfaces: wifi, at: at("2026-11-28", 12, 2), calendar: calendar)
        suite.expect(oneWay.days == [NetworkUsageDay(day: "2026-11-28", down: 2_000, up: 1_024)],
                     "a reset of upload alone keeps only the valid download delta: \(oneWay.days)")

        // Switching interfaces only rebaselines.
        oneWay.record(received: 9 * gb, sent: 9 * gb, interfaces: ["en1"], at: at("2026-11-28", 12, 3), calendar: calendar)
        suite.expect(oneWay.days[0].down == 2_000 && oneWay.days[0].up == 1_024,
                     "an interface change is not a traffic spike")

        // MARK: Frozen inbound counter

        var frozen = NetworkUsageLedger()
        frozen.record(received: 1_000, sent: 1_000, interfaces: wifi, at: at("2026-11-28", 12), calendar: calendar)
        frozen.record(received: 1_000, sent: 90_000, interfaces: wifi, at: at("2026-11-28", 12, 1), calendar: calendar)
        frozen.record(received: 1_000, sent: 180_000, interfaces: wifi, at: at("2026-11-28", 12, 2), calendar: calendar)
        let frozenDay = frozen.total(lastDays: 1, today: at("2026-11-28", 13), calendar: calendar)
        suite.expect(frozenDay.down == 0 && frozenDay.up == 179_000 && frozenDay.downIncomplete,
                     "frozen download is marked incomplete, not shown as zero traffic: \(frozenDay)")
        let frozenWeek = frozen.total(lastDays: 7, today: at("2026-11-30", 13), calendar: calendar)
        suite.expect(frozenWeek.downIncomplete, "an incomplete day marks the 7-day total incomplete")
        let idle = ledger.total(lastDays: 1, today: at("2026-11-28", 13), calendar: calendar)
        suite.expect(!idle.downIncomplete, "normal traffic is complete")
        var quiet = NetworkUsageLedger()
        quiet.record(received: 0, sent: 0, interfaces: wifi, at: at("2026-11-28", 12), calendar: calendar)
        quiet.record(received: 0, sent: 0, interfaces: wifi, at: at("2026-11-28", 12, 1), calendar: calendar)
        suite.expect(quiet.days.isEmpty, "no traffic at all is zero, not incomplete")

        // MARK: Reset

        var reset = NetworkUsageLedger()
        reset.record(received: 0, sent: 0, interfaces: wifi, at: at("2026-11-28", 12), calendar: calendar)
        reset.record(received: 1_000, sent: 100, interfaces: wifi, at: at("2026-11-28", 12, 1), calendar: calendar)
        reset.resetUsage()
        suite.expect(reset.days.isEmpty && reset.baseline == nil, "reset clears days and the baseline")
        reset.record(received: 5_000, sent: 500, interfaces: wifi, at: at("2026-11-28", 12, 2), calendar: calendar)
        suite.expect(reset.days.isEmpty, "traffic from before the reset never comes back")
        // Reset, then an unavailable read (clearBaseline), then a good one.
        reset.resetUsage()
        reset.clearBaseline()
        reset.record(received: 8_000, sent: 800, interfaces: wifi, at: at("2026-11-28", 12, 4), calendar: calendar)
        suite.expect(reset.days.isEmpty, "a failed read after reset still starts from a fresh baseline")
        reset.record(received: 8_100, sent: 810, interfaces: wifi, at: at("2026-11-28", 12, 5), calendar: calendar)
        suite.expect(reset.days == [NetworkUsageDay(day: "2026-11-28", down: 100, up: 10)], "counting resumes after reset")

        // MARK: Totals, series, retention, persistence

        let today = at("2026-11-29", 12)
        var history = NetworkUsageLedger()
        history.add(down: 1_000, up: 100, day: "2026-11-23")
        history.add(down: 2_000, up: 200, day: "2026-11-29")
        let week = history.total(lastDays: 7, today: today, calendar: calendar)
        suite.expect(week.down == 3_000 && week.up == 300, "7-day total: \(week)")
        suite.expect(history.total(lastDays: 6, today: today, calendar: calendar).down == 2_000,
                     "a day outside the window is excluded")
        let series = history.daily(lastDays: 30, today: today, calendar: calendar)
        suite.expect(series.count == 30 && series.last?.day == "2026-11-29" && series.first?.day == "2026-10-31",
                     "30-day series ends today and covers 30 days")
        suite.expect(series.filter { $0.down == 0 && $0.up == 0 }.count == 28, "days without traffic are zero")

        var old = NetworkUsageLedger()
        old.add(down: 1, up: 1, day: "2026-01-01")
        old.add(down: 2, up: 2, day: "2026-11-01")
        old.prune(today: today, calendar: calendar)
        suite.expect(old.days.map(\.day) == ["2026-11-01"], "days older than 90 are dropped")
        old.add(down: 1, up: 0, day: "2026-10-15")
        suite.expect(old.days.map(\.day) == ["2026-10-15", "2026-11-01"], "days stay sorted")
        old.add(down: .max, up: 0, day: "2026-11-01")
        suite.expect(old.days[1].down == .max, "totals saturate instead of overflowing")

        let data = try? JSONEncoder().encode(frozen)
        let decoded = data.flatMap { try? JSONDecoder().decode(NetworkUsageLedger.self, from: $0) }
        suite.expect(decoded?.days == frozen.days, "days and the incomplete flag round-trip through JSON")
        suite.expect(decoded?.baseline == nil, "the baseline is never persisted")
        let version1 = #"{"version":1,"days":[{"day":"2026-11-28","down":5,"up":6}],"lastReceived":9,"lastSent":9}"#
        let migrated = try? JSONDecoder().decode(NetworkUsageLedger.self, from: Data(version1.utf8))
        suite.expect(migrated?.days == [NetworkUsageDay(day: "2026-11-28", down: 5, up: 6)] && migrated?.baseline == nil,
                     "a file from the first version loads its days and drops its old baseline")

        suite.expect(NetworkUsageLedger.dayKey(at("2026-03-07", 12), calendar: calendar) == "2026-03-07", "day key format")

        // MARK: Localization

        let english = NetworkUsageStrings.enUS
        for language in AppLanguage.allCases {
            let text = NetworkUsageStrings.current(language)
            let values = [text.title, text.today, text.last7Days, text.last30Days, text.footnote,
                          text.reset, text.resetQuestion, text.downloadIncomplete]
            suite.expect(values.allSatisfy { !$0.isEmpty }, "\(language.rawValue) usage strings are filled in")
            if language != .enUS {
                suite.expect(text.title != english.title && text.resetQuestion != english.resetQuestion
                                && text.last30Days != english.last30Days,
                             "\(language.rawValue) usage strings are translated")
            }
        }
    }
}
