// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// One bar of the trend: an hour of today, a day, a week of the year, or a
/// month or a year of all time.
struct ForgeBucket: Identifiable, Equatable {
    let start: Date
    /// What one bar covers.
    var span: Calendar.Component = .day
    var contributions = 0
    var commits = 0
    var additions = 0
    var deletions = 0
    var id: Date { start }
}

/// Some of an account's code, dated: a commit read on its own, or a week
/// of the host's repository statistics.
struct ForgeCodeEntry: Equatable {
    let date: Date
    let repository: String
    var commits = 1
    var additions = 0
    var deletions = 0
    /// nil where statistics stand in for the commits, which count no files.
    var files: Int?
}

/// The contribution calendar's figures for a period.
struct ForgeCalendarFigures: Equatable {
    /// The period's first day, "2026-11-10"; empty for all time. The calendar
    /// dims the days before it.
    var first = ""
    var total = 0
    /// All time without an account's history counts only its last year.
    var floor = false
    var current = 0
    var longest = 0
    var busiest: ForgeContributionDay?
}

/// A repository's share of the period's commits.
struct ForgeRepositoryActivity: Identifiable, Equatable {
    let name: String
    var commits = 0
    var additions = 0
    var deletions = 0
    var id: String { name }
}

/// What the page shows, gathered across every account it follows. Pure, so
/// each figure can be checked without a host.
enum ForgeSummary {
    // MARK: Contributions

    /// One calendar for all accounts. A single account keeps its host's
    /// shades; several are shaded again by the quartiles of their sum.
    static func calendar(_ accounts: [ForgeAccountData]) -> [ForgeContributionDay] {
        merged(accounts.map(\.calendar))
    }

    /// Several accounts' days added up by day, shaded as `calendar` says.
    static func merged(_ calendars: [[ForgeContributionDay]]) -> [ForgeContributionDay] {
        let calendars = calendars.filter { !$0.isEmpty }
        if calendars.count <= 1 { return calendars.first ?? [] }
        var counts: [String: Int] = [:]
        for day in calendars.joined() { counts[day.day, default: 0] += day.count }
        let levels = quartiles(Array(counts.values))
        return counts.keys.sorted().map { day in
            let count = counts[day] ?? 0
            return ForgeContributionDay(day: day, count: count, level: level(count, quartiles: levels))
        }
    }

    /// The busiest days always take the darkest shade, however few days there are.
    static func quartiles(_ counts: [Int]) -> [Int] {
        let values = counts.filter { $0 > 0 }.sorted()
        guard !values.isEmpty else { return [] }
        return [0.25, 0.5, 0.75].map { values[Int(Double(values.count - 1) * $0)] }
    }

    static func level(_ count: Int, quartiles: [Int]) -> Int {
        guard count > 0 else { return 0 }
        return min(4, 1 + quartiles.filter { count > $0 }.count)
    }

    /// All time is the last year read with the account, and its history before it.
    static func contributions(_ accounts: [ForgeAccountData], period: ForgePeriod) -> ForgeContributionCounts {
        let none = ForgeContributionCounts()
        return accounts.reduce(none) { total, account in
            guard period == .all else { return total + (account.contributions[period] ?? none) }
            return total + (account.contributions[.year] ?? none) + (account.history?.contributions ?? none)
        }
    }

    /// All time reaches past what was read while an account's history is missing.
    static func historyMissing(_ accounts: [ForgeAccountData], period: ForgePeriod) -> Bool {
        period == .all && accounts.contains { $0.history == nil }
    }

    /// Every day with a contribution: the history's until the calendar
    /// begins, then the calendar's, which a reading keeps current.
    static func allDays(_ account: ForgeAccountData) -> [ForgeContributionDay] {
        guard let history = account.history else { return account.calendar }
        guard let first = account.calendar.first?.day else { return history.days }
        return history.days.filter { $0.day < first } + account.calendar
    }

    /// Days in a row with a contribution, up to today: a today without one
    /// yet does not end the run, as the host's own profile counts it. A day
    /// the list leaves out breaks a run as an empty one does, since a history
    /// keeps only the days with a contribution. The longest is the longest
    /// run that reaches `since` or later, counted whole; the current run
    /// reaches every period, so it is never longer.
    static func streak(_ days: [ForgeContributionDay], today: String, since: String = "",
                       calendar: Calendar = .autoupdatingCurrent) -> (current: Int, longest: Int) {
        let shown = days.filter { $0.day <= today && $0.count > 0 }.sorted { $0.day < $1.day }
        var longest = 0, run = 0
        var previous: Date?
        for day in shown {
            guard let date = ForgeDay.date(day.day, calendar: calendar) else { continue }
            let next = previous.flatMap { calendar.date(byAdding: .day, value: 1, to: $0) }
            run = next.map { ForgeDay.key($0, calendar: calendar) } == day.day ? run + 1 : 1
            previous = date
            if day.day >= since { longest = max(longest, run) }
        }
        guard let last = shown.last?.day, let date = ForgeDay.date(today, calendar: calendar),
              let yesterday = calendar.date(byAdding: .day, value: -1, to: date) else { return (0, longest) }
        let current = last >= ForgeDay.key(yesterday, calendar: calendar) ? run : 0
        return (current, max(longest, current))
    }

    /// The calendar card's figures for a period: its contributions, the
    /// longest run that reaches into it, its busiest day, and the run going
    /// on now, which every period ends with.
    static func calendarFigures(_ accounts: [ForgeAccountData], period: ForgePeriod, now: Date,
                                calendar: Calendar = .autoupdatingCurrent) -> ForgeCalendarFigures {
        let today = ForgeDay.key(now, calendar: calendar)
        let days = period == .all ? merged(accounts.map(allDays)) : merged(accounts.map(\.calendar))
        var figures = ForgeCalendarFigures()
        if period != .all { figures.first = ForgeDay.key(period.start(now: now, calendar: calendar), calendar: calendar) }
        figures.total = contributions(accounts, period: period).total
        figures.floor = historyMissing(accounts, period: period)
        (figures.current, figures.longest) = streak(days, today: today, since: figures.first, calendar: calendar)
        figures.busiest = days.filter { $0.day >= figures.first && $0.day <= today && $0.count > 0 }
            .max { $0.count < $1.count }
        return figures
    }

    // MARK: Code

    /// Where an account's weekly statistics hand over to the commits read
    /// one by one: the first week boundary at or after those commits
    /// begin, so no week counts twice and none is skipped.
    static func handover(_ weeks: [ForgeCodeWeek], commitsSince: Date) -> Date {
        guard let anchor = weeks.first?.start else { return commitsSince }
        let week: TimeInterval = 7 * 86_400
        let elapsed = commitsSince.timeIntervalSince(anchor)
        return anchor.addingTimeInterval((elapsed / week).rounded(.up) * week)
    }

    /// An account's code over the period, a commit an entry; all time takes
    /// the statistics' weeks up to the handover and the commits after it.
    static func codeEntries(_ account: ForgeAccountData, period: ForgePeriod, now: Date,
                            calendar: Calendar = .autoupdatingCurrent) -> [ForgeCodeEntry] {
        var start = period.start(now: now, calendar: calendar)
        var entries: [ForgeCodeEntry] = []
        if period == .all, let history = account.history {
            let boundary = handover(history.weeks, commitsSince: account.commitsSince)
            entries = history.weeks.filter { $0.start.addingTimeInterval(7 * 86_400) <= boundary }.map {
                ForgeCodeEntry(date: $0.start, repository: $0.repository, commits: $0.commits,
                               additions: $0.additions, deletions: $0.deletions, files: nil)
            }
            start = boundary
        }
        entries += account.commits.filter { $0.date >= start && $0.date <= now }.map {
            ForgeCodeEntry(date: $0.date, repository: $0.repository, additions: $0.additions,
                           deletions: $0.deletions, files: $0.files)
        }
        return entries
    }

    /// More commits than were read, a period reaching back further than
    /// they were, or statistics that left a repository out.
    static func codePartial(_ account: ForgeAccountData, period: ForgePeriod, now: Date,
                            calendar: Calendar = .autoupdatingCurrent) -> Bool {
        if !account.commitsComplete { return true }
        if period == .all { return account.history.map { !$0.codeComplete } ?? true }
        return account.commitsSince > period.start(now: now, calendar: calendar)
    }

    /// Commits and the lines they changed since the period began; a floor
    /// where `codePartial` says so.
    static func code(_ accounts: [ForgeAccountData], period: ForgePeriod, now: Date,
                     calendar: Calendar = .autoupdatingCurrent) -> ForgeCodeTotals {
        var totals = ForgeCodeTotals()
        var repositories = Set<String>()
        for account in accounts {
            for entry in codeEntries(account, period: period, now: now, calendar: calendar) {
                totals.commits += entry.commits
                totals.additions += entry.additions
                totals.deletions += entry.deletions
                if let files = entry.files { totals.files += files } else { totals.filesCounted = false }
                repositories.insert(entry.repository)
            }
            if codePartial(account, period: period, now: now, calendar: calendar) { totals.partial = true }
        }
        totals.repositories = repositories.count
        return totals
    }

    static func repositories(_ accounts: [ForgeAccountData], period: ForgePeriod, now: Date,
                             calendar: Calendar = .autoupdatingCurrent) -> [ForgeRepositoryActivity] {
        var shares: [String: ForgeRepositoryActivity] = [:]
        for entry in accounts.flatMap({ codeEntries($0, period: period, now: now, calendar: calendar) }) {
            var share = shares[entry.repository] ?? ForgeRepositoryActivity(name: entry.repository)
            share.commits += entry.commits
            share.additions += entry.additions
            share.deletions += entry.deletions
            shares[entry.repository] = share
        }
        return shares.values.sorted { $0.commits != $1.commits ? $0.commits > $1.commits : $0.name < $1.name }
    }

    /// Pull requests merged over the period; the year's and all time's are
    /// the host's counts.
    static func merged(_ accounts: [ForgeAccountData], period: ForgePeriod, now: Date,
                       calendar: Calendar = .autoupdatingCurrent) -> Int {
        if period == .year { return accounts.reduce(0) { $0 + $1.mergedYear } }
        if period == .all { return accounts.reduce(0) { $0 + $1.mergedAll } }
        let start = period.start(now: now, calendar: calendar)
        return Set(accounts.flatMap(\.merged).filter { ($0.merged ?? .distantPast) >= start }.map(\.id)).count
    }

    static func languages(_ accounts: [ForgeAccountData]) -> [ForgeLanguage] {
        var sizes: [String: (size: Int, color: String?)] = [:]
        for language in accounts.flatMap(\.languages) {
            sizes[language.name, default: (0, language.color)].size += language.size
        }
        return sizes.map { ForgeLanguage(name: $0.key, color: $0.value.color, size: $0.value.size) }
            .sorted { $0.size != $1.size ? $0.size > $1.size : $0.name < $1.name }
    }

    // MARK: Trend

    /// All time is drawn by the month up to this many bars, by the year beyond.
    static let monthlyBars = 60

    /// Today by the hour from its commits; a week or month by the day and a
    /// year by the week, from the contribution calendar, which counts them
    /// all, and the commits; all time by the month or the year.
    static func trend(_ accounts: [ForgeAccountData], period: ForgePeriod, now: Date,
                      calendar: Calendar = .autoupdatingCurrent) -> [ForgeBucket] {
        let entries = accounts.flatMap { codeEntries($0, period: period, now: now, calendar: calendar) }
        switch period {
        case .today:
            let today = calendar.startOfDay(for: now)
            var buckets = (0..<24).compactMap { calendar.date(byAdding: .hour, value: $0, to: today) }
                .map { ForgeBucket(start: $0, span: .hour) }
            for entry in entries {
                let hour = calendar.component(.hour, from: entry.date)
                guard buckets.indices.contains(hour) else { continue }
                buckets[hour].contributions += entry.commits
                add(entry, to: &buckets[hour])
            }
            return buckets
        case .week, .month:
            let days = Dictionary(self.calendar(accounts).map { ($0.day, $0.count) }, uniquingKeysWith: +)
            let start = period.start(now: now, calendar: calendar)
            var buckets = (0..<(period.days ?? 0)).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
                .map { ForgeBucket(start: $0, span: .day, contributions: days[ForgeDay.key($0, calendar: calendar)] ?? 0) }
            let index = Dictionary(buckets.enumerated().map { (ForgeDay.key($1.start, calendar: calendar), $0) },
                                   uniquingKeysWith: { first, _ in first })
            for entry in entries {
                guard let position = index[ForgeDay.key(entry.date, calendar: calendar)] else { continue }
                add(entry, to: &buckets[position])
            }
            return buckets
        case .year:
            let start = calendar.dateInterval(of: .weekOfYear, for: period.start(now: now, calendar: calendar))?.start
                ?? period.start(now: now, calendar: calendar)
            var buckets: [ForgeBucket] = []
            var week = start
            while week <= now {
                buckets.append(ForgeBucket(start: week, span: .weekOfYear))
                guard let next = calendar.date(byAdding: .weekOfYear, value: 1, to: week) else { break }
                week = next
            }
            for day in self.calendar(accounts) {
                guard let date = ForgeDay.date(day.day, calendar: calendar), date >= start,
                      let index = buckets.lastIndex(where: { $0.start <= date }) else { continue }
                buckets[index].contributions += day.count
            }
            for entry in entries {
                guard let index = buckets.lastIndex(where: { $0.start <= entry.date }) else { continue }
                add(entry, to: &buckets[index])
            }
            return buckets
        case .all:
            return allTime(accounts, entries: entries, now: now, calendar: calendar)
        }
    }

    /// From the month of the first contribution or commit to now.
    private static func allTime(_ accounts: [ForgeAccountData], entries: [ForgeCodeEntry], now: Date,
                                calendar: Calendar) -> [ForgeBucket] {
        let days = accounts.flatMap(allDays).filter { $0.count > 0 }
        let firstDay = days.map(\.day).min().flatMap { ForgeDay.date($0, calendar: calendar) }
        let earliest = min(now, [firstDay, entries.map(\.date).min()].compactMap { $0 }.min() ?? now)
        let months = (calendar.dateComponents([.month], from: earliest, to: now).month ?? 0) + 1
        let span: Calendar.Component = months > monthlyBars ? .year : .month
        guard var start = calendar.dateInterval(of: span, for: earliest)?.start else { return [] }
        var buckets: [ForgeBucket] = []
        while start <= now {
            buckets.append(ForgeBucket(start: start, span: span))
            guard let next = calendar.date(byAdding: span, value: 1, to: start), next > start else { break }
            start = next
        }
        // A day's key begins with its month's and its year's: "2026-12-07".
        let width = span == .year ? 4 : 7
        let index = Dictionary(buckets.enumerated().map {
            (String(ForgeDay.key($1.start, calendar: calendar).prefix(width)), $0)
        }, uniquingKeysWith: { first, _ in first })
        for day in days {
            guard let position = index[String(day.day.prefix(width))] else { continue }
            buckets[position].contributions += day.count
        }
        for entry in entries {
            guard let position = index[String(ForgeDay.key(entry.date, calendar: calendar).prefix(width))] else { continue }
            add(entry, to: &buckets[position])
        }
        return buckets
    }

    private static func add(_ entry: ForgeCodeEntry, to bucket: inout ForgeBucket) {
        bucket.commits += entry.commits
        bucket.additions += entry.additions
        bucket.deletions += entry.deletions
    }

    // MARK: Lists

    /// Each list across accounts, most recently updated first.
    static func authored(_ accounts: [ForgeAccountData]) -> [ForgeChangeRequest] {
        unique(accounts.flatMap(\.authored)).sorted { $0.updated > $1.updated }
    }

    static func reviewRequests(_ accounts: [ForgeAccountData]) -> [ForgeChangeRequest] {
        unique(accounts.flatMap(\.reviewRequests)).sorted { $0.updated > $1.updated }
    }

    static func assigned(_ accounts: [ForgeAccountData]) -> [ForgeIssue] {
        unique(accounts.flatMap(\.assigned)).sorted { $0.updated > $1.updated }
    }

    /// Unread across accounts; nil while no account may read them.
    static func notifications(_ accounts: [ForgeAccountData]) -> [ForgeNotification]? {
        let readable = accounts.compactMap(\.notifications)
        guard !readable.isEmpty else { return nil }
        return unique(readable.flatMap { $0 }).sorted { $0.updated > $1.updated }
    }

    private static func unique<Item: Identifiable>(_ items: [Item]) -> [Item] {
        var seen = Set<Item.ID>()
        return items.filter { seen.insert($0.id).inserted }
    }

    // MARK: Events

    /// What changed between two refreshes of one account that is worth a
    /// notice. The first refresh after launch has nothing to compare with,
    /// so it announces nothing, and a list the host could not read stays quiet.
    static func events(from old: ForgeAccountData?, to new: ForgeAccountData) -> [ForgeEvent] {
        guard let old else { return [] }
        var events: [ForgeEvent] = []
        let waiting = Set(old.reviewRequests.map(\.id))
        events += new.reviewRequests.filter { !waiting.contains($0.id) }.map(ForgeEvent.reviewRequested)

        let before = Dictionary(old.authored.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for change in new.authored {
            guard let previous = before[change.id] else { continue }
            if change.checks == .failing, previous.checks != .failing { events.append(.checksFailed(change)) }
            // Only a run seen in progress passing: a pull request that was
            // already green says nothing new.
            if change.checks == .passing, previous.checks == .running { events.append(.checksPassed(change)) }
            if change.review == .approved, previous.review != .approved { events.append(.approved(change)) }
            if change.review == .changesRequested, previous.review != .changesRequested {
                events.append(.changesRequested(change))
            }
        }

        // Search can take a while to list a merge, so one merged well before
        // the last refresh is old news found late, not a new merge.
        let mergedBefore = Set(old.merged.map(\.id))
        events += new.merged.filter {
            !mergedBefore.contains($0.id) && ($0.merged ?? .distantPast) > old.fetched.addingTimeInterval(-3600)
        }.map(ForgeEvent.merged)

        if let previous = old.notifications, let current = new.notifications {
            let known = Set(previous.map(\.id))
            let arrived = current.filter { !known.contains($0.id) && $0.updated > old.fetched.addingTimeInterval(-60) }
            if let latest = arrived.max(by: { $0.updated < $1.updated }) {
                events.append(.notifications(count: arrived.count, latest: latest))
            }
        }
        return events
    }
}

/// Numbers in the reader's region, short enough for a card.
enum ForgeFormat {
    /// "842", "4.2K", "48K", "1.2M".
    static func count(_ value: Int, locale: Locale = .autoupdatingCurrent) -> String {
        let magnitude = Double(abs(value))
        let sign = value < 0 ? "−" : ""
        switch magnitude {
        case ..<1000: return sign + Int(magnitude).formatted(.number.locale(locale))
        case ..<1_000_000: return sign + scaled(magnitude / 1000, locale: locale) + "K"
        default: return sign + scaled(magnitude / 1_000_000, locale: locale) + "M"
        }
    }

    static func added(_ value: Int, locale: Locale = .autoupdatingCurrent) -> String { "+" + count(max(0, value), locale: locale) }
    static func removed(_ value: Int, locale: Locale = .autoupdatingCurrent) -> String { "−" + count(max(0, value), locale: locale) }

    /// One decimal below ten, none above, never rounded up past what was counted.
    private static func scaled(_ value: Double, locale: Locale) -> String {
        let digits = value < 10 ? 1 : 0
        let factor = digits == 1 ? 10.0 : 1.0
        let rounded = (value * factor).rounded(.down) / factor
        return rounded.formatted(.number.precision(.fractionLength(0...digits)).locale(locale))
    }

    /// "owner/repo" read as "repo", which a narrow card has room for.
    static func shortName(_ repository: String) -> String {
        repository.split(separator: "/").last.map(String.init) ?? repository
    }

    /// The host's "#3178c6", as red, green and blue from zero to one.
    static func rgb(_ hex: String?) -> (red: Double, green: Double, blue: Double)? {
        guard var text = hex?.trimmingCharacters(in: .whitespaces) else { return nil }
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = Int(text, radix: 16) else { return nil }
        return (Double((value >> 16) & 0xff) / 255, Double((value >> 8) & 0xff) / 255, Double(value & 0xff) / 255)
    }
}
