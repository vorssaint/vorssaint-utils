// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// The cards the Git page can show, in the order a person arranges them.
/// Raw values are stored in the saved order, so cases are never renamed.
enum NotchForgeCard: String, CaseIterable, Identifiable {
    case profile, code, activity, notifications, pullRequests, reviews, calendar, trend, issues, repositories, languages

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .profile: return "person.crop.circle"
        case .code: return "plus.forwardslash.minus"
        case .activity: return "chart.bar.doc.horizontal"
        case .notifications: return "bell"
        case .pullRequests: return "arrow.triangle.pull"
        case .reviews: return "eye"
        case .calendar: return "square.grid.3x3.fill"
        case .trend: return "chart.bar.xaxis"
        case .issues: return "smallcircle.filled.circle"
        case .repositories: return "folder"
        case .languages: return "chevron.left.forwardslash.chevron.right"
        }
    }

    /// Charts need the island's width; everything else pairs up.
    var fullWidth: Bool { self == .calendar || self == .trend }

    /// Cards that cover the period chosen in the island's top row.
    var followsPeriod: Bool {
        switch self {
        case .profile, .code, .activity, .calendar, .trend, .repositories: return true
        case .notifications, .pullRequests, .reviews, .issues, .languages: return false
        }
    }

    /// Cards that wait while all time's history is read. The profile, which
    /// also signs an account back in, shows the last year's floor meanwhile.
    var waitsForHistory: Bool { followsPeriod && self != .profile }

    /// Lists show a few rows and need the room.
    var isList: Bool { self == .notifications || self == .pullRequests || self == .reviews || self == .issues }
}

/// What the trend card draws. Raw values are stored as the choice, so cases
/// are never renamed.
enum ForgeTrendMetric: String, CaseIterable, Identifiable {
    case contributions, commits, lines
    var id: String { rawValue }

    /// Today has only the commits it can time: its contributions are those.
    func shown(for period: ForgePeriod) -> ForgeTrendMetric {
        period == .today && self == .contributions ? .commits : self
    }
}

struct NotchForgeTile: Identifiable, Equatable {
    let card: NotchForgeCard
    /// The account a profile card belongs to; every other card covers them all.
    var accountID: String? = nil
    var id: String { card.rawValue + (accountID.map { "." + $0 } ?? "") }
}

enum NotchForgeSupport {
    static let refreshMinutes: [Double] = [2, 5, 10, 15, 30]
    static let defaultRefreshMinutes = 5.0
    /// While the page shows, a reading this old is taken again.
    static let pageFreshness: TimeInterval = 60
    /// Rows a list card has room for.
    static let listRows = 3

    static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        NotchSupport.isEnabled(in: defaults) && sectionShows(in: defaults)
    }

    /// The Git section is installed, switched on and shown, whether or not
    /// the island itself is.
    static func sectionShows(in defaults: UserDefaults = .standard) -> Bool {
        AppFeature.notchForge.isAvailable(in: defaults) && defaults.bool(forKey: DefaultsKey.notchForgeEnabled)
            && NotchSupport.modules(in: defaults).contains(.forge)
    }

    static func accounts(in defaults: UserDefaults = .standard) -> [ForgeAccount] {
        ForgeAccountList.decode(defaults.string(forKey: DefaultsKey.notchForgeAccounts))
    }

    /// Every card in the saved order; cards added later join at the end.
    static func orderedCards(in defaults: UserDefaults = .standard) -> [NotchForgeCard] {
        orderedCards(stored: defaults.string(forKey: DefaultsKey.notchForgeCardOrder) ?? "")
    }

    static func orderedCards(stored: String) -> [NotchForgeCard] {
        let saved = stored.split(separator: ",").compactMap { NotchForgeCard(rawValue: String($0)) }
        var seen = Set<NotchForgeCard>()
        return (saved + NotchForgeCard.allCases).filter { seen.insert($0).inserted }
    }

    static func hiddenCards(in defaults: UserDefaults = .standard) -> Set<NotchForgeCard> {
        hiddenCards(stored: defaults.string(forKey: DefaultsKey.notchForgeHiddenCards) ?? "")
    }

    static func hiddenCards(stored: String) -> Set<NotchForgeCard> {
        Set(stored.split(separator: ",").compactMap { NotchForgeCard(rawValue: String($0)) })
    }

    static func cards(in defaults: UserDefaults = .standard) -> [NotchForgeCard] {
        let hidden = hiddenCards(in: defaults)
        return orderedCards(in: defaults).filter { !hidden.contains($0) }
    }

    static func period(in defaults: UserDefaults = .standard) -> ForgePeriod {
        ForgePeriod(rawValue: defaults.string(forKey: DefaultsKey.notchForgePeriod) ?? "") ?? .week
    }

    static func trendMetric(in defaults: UserDefaults = .standard) -> ForgeTrendMetric {
        ForgeTrendMetric(rawValue: defaults.string(forKey: DefaultsKey.notchForgeTrendMetric) ?? "") ?? .contributions
    }

    /// Commits are read back a month, or a year while the year shows; all
    /// time reads the weeks before them from each repository's statistics.
    static func commitWindow(for period: ForgePeriod) -> ForgePeriod {
        period == .year ? .year : .month
    }

    /// A history is read again once a day begins, since the regular
    /// reading's year moved past it; after a day in any case; within minutes
    /// while the host was still counting; and a failed one after a pause.
    static func historyIsDue(_ history: ForgeHistory?, attempted: Date?, failed: Bool, now: Date,
                             calendar: Calendar = .autoupdatingCurrent) -> Bool {
        if let attempted, now.timeIntervalSince(attempted) < historyRetry, failed || history?.counting == true {
            return false
        }
        guard let history else { return true }
        if history.counting { return true }
        return history.before != ForgePeriod.year.start(now: now, calendar: calendar)
            || now.timeIntervalSince(history.fetched) >= 86_400
    }

    /// The pause before a failed or unfinished history is asked for again.
    static let historyRetry: TimeInterval = 120

    static func refreshInterval(in defaults: UserDefaults = .standard) -> TimeInterval {
        let minutes = defaults.object(forKey: DefaultsKey.notchForgeRefreshMinutes) as? Double ?? defaultRefreshMinutes
        return (minutes.isFinite ? min(60, max(1, minutes)) : defaultRefreshMinutes) * 60
    }

    /// The OAuth app browser sign-in asks for: one named in Advanced
    /// settings, or the one that ships for the provider's public host.
    static func clientID(for provider: ForgeProvider, host: String, in defaults: UserDefaults = .standard) -> String? {
        let custom = (defaults.string(forKey: DefaultsKey.notchForgeClientID(provider)) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !custom.isEmpty { return custom }
        return host == provider.defaultHost ? provider.builtInClientID : nil
    }

    static func alertKey(_ kind: ForgeEvent.Kind) -> String? {
        switch kind {
        case .reviews: return DefaultsKey.notchForgeAlertReviews
        case .checks: return DefaultsKey.notchForgeAlertChecks
        case .pullRequests: return DefaultsKey.notchForgeAlertPullRequests
        case .notifications: return DefaultsKey.notchForgeAlertNotifications
        // Losing access always says so: nothing else would.
        case .account: return nil
        }
    }

    static func alerts(_ kind: ForgeEvent.Kind, in defaults: UserDefaults = .standard) -> Bool {
        guard let key = alertKey(kind) else { return true }
        return defaults.object(forKey: key) as? Bool ?? (kind != .notifications)
    }

    // MARK: Layout

    static let spacing: CGFloat = 10
    static let cardHeight: CGFloat = 96
    static let listHeight: CGFloat = 116
    static let chartHeight: CGFloat = 118
    /// Below this width every card takes a row of its own.
    static let pairWidth: CGFloat = 390

    /// Every account has a profile card of its own; the other cards gather them all.
    static func tiles(cards: [NotchForgeCard], accounts: [String]) -> [NotchForgeTile] {
        cards.flatMap { card -> [NotchForgeTile] in
            card == .profile ? accounts.map { NotchForgeTile(card: .profile, accountID: $0) } : [NotchForgeTile(card: card)]
        }
    }

    /// Cards pair up in reading order; a chart, or a card left without a
    /// partner, takes the whole row.
    static func rows(_ tiles: [NotchForgeTile], width: CGFloat) -> [[NotchForgeTile]] {
        let pairs = width >= pairWidth
        var rows: [[NotchForgeTile]] = []
        var waiting: NotchForgeTile?
        for tile in tiles {
            if tile.card.fullWidth || !pairs {
                if let waiting { rows.append([waiting]) }
                waiting = nil
                rows.append([tile])
            } else if let partner = waiting {
                rows.append([partner, tile])
                waiting = nil
            } else {
                waiting = tile
            }
        }
        if let waiting { rows.append([waiting]) }
        return rows
    }

    static func height(of row: [NotchForgeTile]) -> CGFloat {
        if row.contains(where: \.card.fullWidth) { return chartHeight }
        return row.contains(where: \.card.isList) ? listHeight : cardHeight
    }

    static func contentHeight(_ rows: [[NotchForgeTile]]) -> CGFloat {
        guard !rows.isEmpty else { return 0 }
        return rows.map(height).reduce(0, +) + spacing * CGFloat(rows.count - 1)
    }

    /// The last `weeks` weeks of the calendar, a column each, starting on the
    /// reader's first weekday.
    static func calendarColumns(_ days: [ForgeContributionDay], weeks: Int,
                                calendar: Calendar) -> [[ForgeContributionDay?]] {
        var columns: [[ForgeContributionDay?]] = []
        var current = [ForgeContributionDay?](repeating: nil, count: 7)
        for day in days.sorted(by: { $0.day < $1.day }) {
            guard let date = ForgeDay.date(day.day, calendar: calendar) else { continue }
            let weekday = (calendar.component(.weekday, from: date) - calendar.firstWeekday + 7) % 7
            if weekday == 0, current.contains(where: { $0 != nil }) {
                columns.append(current)
                current = [ForgeContributionDay?](repeating: nil, count: 7)
            }
            current[weekday] = day
        }
        if current.contains(where: { $0 != nil }) { columns.append(current) }
        return Array(columns.suffix(max(1, weeks)))
    }

    /// Weeks of the contribution calendar that fit beside its figures.
    static func calendarWeeks(width: CGFloat, height: CGFloat, figures: CGFloat = 150) -> Int {
        let cell = max(1, (height - 2.5 * 6) / 7)
        return max(4, min(53, Int((width - figures + 2.5) / (cell + 2.5))))
    }
}
