// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// The cards the AI page can show, in the order a person arranges them. Raw
/// values are stored in the saved order, so cases are never renamed.
enum NotchAgentCard: String, CaseIterable, Identifiable {
    case limits, spend, live, trend, models, projects, activity, resets

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .limits: return "gauge.with.dots.needle.33percent"
        case .spend: return "dollarsign.circle"
        case .live: return "waveform.path.ecg"
        case .trend: return "chart.bar.xaxis"
        case .models: return "cpu"
        case .projects: return "folder"
        case .activity: return "square.grid.3x3.fill"
        case .resets: return "arrow.counterclockwise.circle"
        }
    }

    /// Charts need the island's width; everything else pairs up.
    var fullWidth: Bool { self == .trend || self == .activity }

    /// Cards that cover the period chosen in the island's top row.
    var followsPeriod: Bool { self == .spend || self == .trend || self == .models || self == .projects }
}

/// What the closed island shows beside the camera while an agent works.
enum NotchAgentReadout: String, CaseIterable, Identifiable {
    case elapsed, tokens, cost, limit
    var id: String { rawValue }

    /// Tokens and cost change only with a new snapshot. Limits still need
    /// the clock: an allowance can renew, or show elapsed time while unknown.
    var advancesWithClock: Bool { self == .elapsed || self == .limit }
}

enum NotchAgentLimitDisplay: String, CaseIterable, Identifiable {
    case remaining, used
    var id: String { rawValue }
}

/// Which allowance the closed island shows.
enum NotchAgentLimitFocus: String, CaseIterable, Identifiable {
    case mostUsed, session, weekly
    var id: String { rawValue }
}

struct NotchAgentTile: Identifiable, Equatable {
    let card: NotchAgentCard
    /// The account a limits card belongs to.
    let provider: AgentProvider?
    /// An explicitly chosen account's card; nil for the default reading.
    var accountID: String? = nil
    /// The Resets card beside added Codex homes, which says whose resets they are.
    var namesDefaultAccount = false
    /// When nothing is running, the Now card lists each visible provider.
    var idleProviderCount = 0
    var id: String { card.rawValue + (provider.map { "." + $0.rawValue } ?? "") + (accountID.map { "." + $0 } ?? "") }
}

enum NotchAgentSupport {
    static let defaultFinishMinimum: TimeInterval = 60
    static let finishMinimums: [TimeInterval] = [0, 30, 60, 120, 300]
    static let defaultLimitThreshold = 80.0
    static let limitThresholds = [50.0, 75.0, 80.0, 90.0, 95.0]
    static let budgets = [0.0, 5, 10, 25, 50, 100, 250]
    /// A turn silent for this long is not shown as working.
    static let idleTurn: TimeInterval = 10 * 60
    /// Agents announce that they wait for you by posting this distributed
    /// notification with "question" or "permission" as its object and the
    /// Claude configuration folder (`CLAUDE_CONFIG_DIR`, empty for the usual
    /// login) as "profile" in its user info, as the hook in
    /// docs/AGENT-INPUT-HOOK.md does. Logs never say so.
    static let inputNotification = Notification.Name("com.vorssaint.agent-input")

    static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        NotchSupport.isEnabled(in: defaults) && sectionShows(in: defaults)
    }

    /// The AI section is installed, switched on and shown, whether or not the
    /// island itself is.
    static func sectionShows(in defaults: UserDefaults = .standard) -> Bool {
        AppFeature.notchAgents.isAvailable(in: defaults) && defaults.bool(forKey: DefaultsKey.notchAgentsEnabled)
            && NotchSupport.modules(in: defaults).contains(.agents)
    }

    static func providers(in defaults: UserDefaults = .standard) -> [AgentProvider] {
        AgentProvider.allCases.filter {
            defaults.object(forKey: key(for: $0)) as? Bool ?? true
        }
    }

    static func pageProviders(snapshot: AgentUsageSnapshot, hasCodexAccounts: Bool, hasClaudeAccount: Bool,
                              in defaults: UserDefaults = .standard) -> [AgentProvider] {
        providers(in: defaults).filter { provider in
            snapshot.seen.contains(provider)
                || (provider == .cursor && snapshot.cursorProjectsFound)
                || (provider == .codex && hasCodexAccounts)
                || (provider == .claude && hasClaudeAccount)
        }
    }

    static func key(for provider: AgentProvider) -> String {
        switch provider {
        case .claude: return DefaultsKey.notchAgentsClaude
        case .codex: return DefaultsKey.notchAgentsCodex
        case .opencode: return DefaultsKey.notchAgentsOpenCode
        case .copilot: return DefaultsKey.notchAgentsCopilot
        case .cursor: return DefaultsKey.notchAgentsCursor
        }
    }

    /// Every card in the saved order; cards added later join at the end.
    static func orderedCards(in defaults: UserDefaults = .standard) -> [NotchAgentCard] {
        let stored = (defaults.string(forKey: DefaultsKey.notchAgentsCardOrder) ?? "")
            .split(separator: ",").compactMap { NotchAgentCard(rawValue: String($0)) }
        var seen = Set<NotchAgentCard>()
        return (stored + NotchAgentCard.allCases).filter { seen.insert($0).inserted }
    }

    static func hiddenCards(in defaults: UserDefaults = .standard) -> Set<NotchAgentCard> {
        Set((defaults.string(forKey: DefaultsKey.notchAgentsHiddenCards) ?? "")
            .split(separator: ",").compactMap { NotchAgentCard(rawValue: String($0)) })
    }

    static func cards(in defaults: UserDefaults = .standard) -> [NotchAgentCard] {
        let hidden = hiddenCards(in: defaults)
        return orderedCards(in: defaults).filter { !hidden.contains($0) }
    }

    /// Added Codex accounts have cards only in the Limits card's place.
    static func showsCodexAccounts(in defaults: UserDefaults = .standard) -> Bool {
        providers(in: defaults).contains(.codex) && !hiddenCards(in: defaults).contains(.limits)
    }

    static func period(in defaults: UserDefaults = .standard) -> AgentPeriod {
        AgentPeriod(rawValue: defaults.string(forKey: DefaultsKey.notchAgentsPeriod) ?? "") ?? .today
    }

    static func limitDisplay(in defaults: UserDefaults = .standard) -> NotchAgentLimitDisplay {
        NotchAgentLimitDisplay(rawValue: defaults.string(forKey: DefaultsKey.notchAgentsLimitDisplay) ?? "") ?? .remaining
    }

    static func limitFocus(in defaults: UserDefaults = .standard) -> NotchAgentLimitFocus {
        NotchAgentLimitFocus(rawValue: defaults.string(forKey: DefaultsKey.notchAgentsLimitFocus) ?? "") ?? .mostUsed
    }

    /// The allowance the closed island shows: the window the person chose,
    /// or the one closest to running out while the account reports no such
    /// window. A model's own allowance is never the chosen one.
    static func focusedLimit(_ limits: AgentLimits?, focus: NotchAgentLimitFocus, now: Date) -> AgentLimitWindow? {
        chosenLimit(limits, focus: focus, now: now) ?? AgentLimitSupport.binding(limits, now: now)
    }

    /// The plan-wide window of the chosen kind; nil for the most used one or
    /// while the account reports no such window.
    private static func chosenLimit(_ limits: AgentLimits?, focus: NotchAgentLimitFocus, now: Date) -> AgentLimitWindow? {
        let kind: AgentLimitWindow.Kind
        switch focus {
        case .mostUsed: return nil
        case .session: kind = .session
        case .weekly: kind = .weekly
        }
        return limits?.windows.first { $0.kind == kind && $0.scope == nil }.map { AgentLimitSupport.current($0, at: now) }
    }

    /// The resting island's allowance across every account: the most spent
    /// of the chosen windows, or of each account's most used window while no
    /// account reports the chosen one.
    static func restingLimit(_ snapshot: AgentUsageSnapshot, focus: NotchAgentLimitFocus,
                             now: Date) -> (provider: AgentProvider, window: AgentLimitWindow)? {
        func mostSpent(_ pick: (AgentLimits) -> AgentLimitWindow?) -> (provider: AgentProvider, window: AgentLimitWindow)? {
            snapshot.limits.compactMap { provider, limits in pick(limits).map { (provider: provider, window: $0) } }.max {
                $0.window.usedPercent != $1.window.usedPercent ? $0.window.usedPercent < $1.window.usedPercent
                    : $0.provider.rawValue > $1.provider.rawValue
            }
        }
        return mostSpent { chosenLimit($0, focus: focus, now: now) }
            ?? mostSpent { AgentLimitSupport.binding($0, now: now) }
    }

    static func showsLiveActivity(in defaults: UserDefaults = .standard) -> Bool {
        isEnabled(in: defaults) && (defaults.object(forKey: DefaultsKey.notchAgentsLiveActivity) as? Bool ?? true)
    }

    static func readout(in defaults: UserDefaults = .standard) -> NotchAgentReadout {
        NotchAgentReadout(rawValue: defaults.string(forKey: DefaultsKey.notchAgentsReadout) ?? "") ?? .elapsed
    }

    /// The shortest turn worth a notice when it ends; nil while those are off.
    static func finishMinimum(in defaults: UserDefaults = .standard) -> TimeInterval? {
        guard defaults.object(forKey: DefaultsKey.notchAgentsFinishAlert) as? Bool ?? true else { return nil }
        let value = defaults.object(forKey: DefaultsKey.notchAgentsFinishMinimum) as? Double ?? defaultFinishMinimum
        return value.isFinite ? min(3600, max(0, value)) : defaultFinishMinimum
    }

    /// Percent used that earns a warning; nil while warnings are off.
    static func limitThreshold(in defaults: UserDefaults = .standard) -> Double? {
        guard defaults.object(forKey: DefaultsKey.notchAgentsLimitAlert) as? Bool ?? true else { return nil }
        let value = defaults.object(forKey: DefaultsKey.notchAgentsLimitThreshold) as? Double ?? defaultLimitThreshold
        return value.isFinite ? min(100, max(1, value)) : defaultLimitThreshold
    }

    static func dailyBudget(in defaults: UserDefaults = .standard) -> Double? {
        let value = defaults.double(forKey: DefaultsKey.notchAgentsDailyBudget)
        return value.isFinite && value > 0 ? value : nil
    }

    /// Whether the public price list may be downloaded once a day.
    static func updatesPrices(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: DefaultsKey.notchAgentsPriceUpdates) as? Bool ?? true
    }

    /// Whether anything shows or alerts on the plan limits: their alerts, the
    /// live reading when it shows a limit, the resting island's allowance or,
    /// while the AI page shows, its Limits card. Nothing asks for them otherwise.
    static func limitsInUse(pageShown: Bool, in defaults: UserDefaults = .standard) -> Bool {
        limitThreshold(in: defaults) != nil
            || (showsLiveActivity(in: defaults) && readout(in: defaults) == .limit)
            || NotchSupport.idleContent(in: defaults) == .agents
            || (pageShown && !hiddenCards(in: defaults).contains(.limits))
    }

    // MARK: Strip

    /// A wing is never narrower than the music strip's, nor wide enough to
    /// crowd the menus beside the camera.
    static let stripWingRange: ClosedRange<CGFloat> = 44...80
    /// Air between the camera and what sits beside it.
    static let stripCameraGap: CGFloat = 6

    static func stripTextSize(height: CGFloat) -> CGFloat { min(15, height - 7) }

    /// What the strip shows beside the camera while agents work: the reading
    /// the person chose, or the time elapsed while that one is unknown.
    static func stripReading(_ snapshot: AgentUsageSnapshot, readout: NotchAgentReadout,
                             display: NotchAgentLimitDisplay, focus: NotchAgentLimitFocus = .mostUsed,
                             now: Date) -> String {
        let live = snapshot.live
        func elapsed() -> String { AgentFormat.clock(now.timeIntervalSince(live.map(\.started).min() ?? now)) }
        switch readout {
        case .elapsed:
            return elapsed()
        case .tokens, .cost:
            let metered = live.filter { $0.provider != .cursor }
            let partial = metered.count != live.count
            // What the agent wrote, the count its own window shows; the
            // context it reads again on every call is in the cost.
            if readout == .tokens {
                let tokens = metered.reduce(0) { $0 + $1.tokens.output }
                let prefix = partial ? "≥ " : ""
                return partial && tokens == 0 ? "—" : prefix + AgentFormat.tokens(tokens)
            }
            let cost = metered.reduce(0) { $0 + $1.cost }
            return AgentFormat.cost(cost, partial: partial)
        case .limit:
            guard let provider = AgentProvider.allCases.first(where: { provider in live.contains { $0.provider == provider } }),
                  let window = focusedLimit(snapshot.limits[provider], focus: focus, now: now) else { return elapsed() }
            return AgentFormat.percent(display == .used ? window.usedFraction : window.remainingFraction)
        }
    }

    /// Settings must illustrate the selected reading even before any agent
    /// has reported an allowance. Example data stays in this preview copy.
    static func stripSampleSnapshot(_ snapshot: AgentUsageSnapshot, provider: AgentProvider,
                                    focus: NotchAgentLimitFocus, now: Date) -> AgentUsageSnapshot {
        var sample = snapshot
        if sample.live.isEmpty {
            sample.live = [AgentLiveSession(id: "example", provider: provider, started: now.addingTimeInterval(-754),
                                            lastActivity: now, model: "", project: "",
                                            tokens: AgentTokens(input: 1_180_000, output: 20_000), cost: 4.56)]
        }
        let working = AgentProvider.allCases.first { provider in sample.live.contains { $0.provider == provider } } ?? provider
        if working != .cursor, focusedLimit(sample.limits[working], focus: focus, now: now) == nil {
            sample.limits[working] = AgentLimits(provider: working, windows: [
                AgentLimitWindow(id: "example-session", kind: .session, minutes: 300, scope: nil,
                                 usedPercent: 32, resetsAt: now.addingTimeInterval(3600)),
                AgentLimitWindow(id: "example-week", kind: .weekly, minutes: 10_080, scope: nil,
                                 usedPercent: 57, resetsAt: now.addingTimeInterval(86_400))
            ], observedAt: now, source: .sessionLog)
        }
        return sample
    }

    /// A limit's share on the island's card. It names which share it is:
    /// a bare 99% left reads as 99% spent.
    static func limitShare(_ window: AgentLimitWindow, display: NotchAgentLimitDisplay,
                           text: NotchAgentStrings) -> String {
        display == .remaining ? text.left(AgentFormat.percent(window.remainingFraction))
            : text.usedShare(AgentFormat.percent(window.usedFraction))
    }

    /// Every digit takes the same width, so a reading's shape, not its value,
    /// sets the strip's width: "12:34" and "59:59" match, "1:00:00" is wider.
    static func readingShape(_ reading: String) -> String {
        String(reading.map { $0.isNumber ? "0" : $0 })
    }

    // MARK: Layout

    static let spacing: CGFloat = 10
    static let cardHeight: CGFloat = 96
    static let chartHeight: CGFloat = 118
    /// An account card also says when it was checked, and the Resets card
    /// beside account cards names the account its resets belong to.
    static let accountCardHeight: CGFloat = 116
    /// An account card's reading, checked every five minutes, has missed two.
    static let accountStaleness: TimeInterval = 10 * 60
    /// Below this width every card takes a row of its own.
    static let pairWidth: CGFloat = 390

    /// Codex homes the person added take the place of Codex's one limits
    /// card, the usual home among them when they add it.
    static func tiles(cards: [NotchAgentCard], providers: [AgentProvider],
                      codexAccounts: [String] = [], claudeAccount: String? = nil,
                      snapshot: AgentUsageSnapshot = AgentUsageSnapshot()) -> [NotchAgentTile] {
        let activityOnly = providers == [.cursor] && !snapshot.days.contains { ($0.byProvider[.cursor]?.tokens.total ?? 0) > 0 }
        let shown = activityOnly ? cards.filter { $0 == .live } : cards
        return shown.flatMap { card -> [NotchAgentTile] in
            switch card {
            case .limits: return providers.filter(\.reportsLimits).flatMap { provider -> [NotchAgentTile] in
                if provider == .claude, let claudeAccount {
                    return [NotchAgentTile(card: .limits, provider: provider, accountID: claudeAccount)]
                }
                guard provider == .codex, !codexAccounts.isEmpty else { return [NotchAgentTile(card: .limits, provider: provider)] }
                return codexAccounts.map { NotchAgentTile(card: .limits, provider: provider, accountID: $0) }
            }
            // Banked resets belong to a Codex account: the default one, which
            // the card names once others have cards.
            case .resets: return providers.contains(.codex)
                ? [NotchAgentTile(card: .resets, provider: .codex, namesDefaultAccount: !codexAccounts.isEmpty)] : []
            case .live:
                let working = snapshot.live.contains { providers.contains($0.provider) }
                return [NotchAgentTile(card: .live, provider: nil, idleProviderCount: working ? 0 : providers.count)]
            default: return [NotchAgentTile(card: card, provider: nil)]
            }
        }
    }

    /// Cards pair up in reading order; a chart, or a card left without a
    /// partner, takes the whole row.
    static func rows(_ tiles: [NotchAgentTile], width: CGFloat) -> [[NotchAgentTile]] {
        let pairs = width >= pairWidth
        var rows: [[NotchAgentTile]] = []
        var waiting: NotchAgentTile?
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

    static func height(of row: [NotchAgentTile]) -> CGFloat {
        if row.contains(where: \.card.fullWidth) { return chartHeight }
        let base = row.contains { $0.accountID != nil || $0.namesDefaultAccount } ? accountCardHeight : cardHeight
        guard let count = row.first(where: { $0.idleProviderCount > 0 })?.idleProviderCount else { return base }
        // Vertical padding, header and header gap take 44 points. Each idle
        // mark needs 15 points, with a 5-point gap between providers.
        return max(base, 44 + 15 * CGFloat(count) + 5 * CGFloat(count - 1))
    }

    /// An account card's line in place of its windows while it has none, or
    /// under them: a failure takes one of the two, never both.
    static func accountNotes(hasWindows: Bool, checking: Bool, failure: String?, hint: String, loading: String,
                             updated: String?) -> (placeholder: String?, caption: String?) {
        guard hasWindows else { return (checking ? loading : failure ?? hint, nil) }
        return (nil, failure ?? updated)
    }

    /// A reading old enough to have missed use elsewhere shows quieter: an
    /// account card's after missed checks, and among the others only
    /// Claude's, which the Claude app or Claude Code took a while ago.
    static func limitsAreStale(_ limits: AgentLimits?, provider: AgentProvider, account: Bool, now: Date) -> Bool {
        guard let limits else { return false }
        let age = now.timeIntervalSince(limits.observedAt)
        if account { return age >= accountStaleness }
        return provider == .claude && age >= AgentClaudeAppUsage.freshness
    }

    static func contentHeight(_ rows: [[NotchAgentTile]]) -> CGFloat {
        guard !rows.isEmpty else { return 0 }
        return rows.map(height).reduce(0, +) + spacing * CGFloat(rows.count - 1)
    }
}

/// Numbers in the reader's region; costs in US dollars, the currency both
/// providers list their prices in.
enum AgentFormat {
    static func cost(_ totals: AgentTotals, locale: Locale = .autoupdatingCurrent) -> String {
        cost(totals.cost, partial: totals.hasPartialCost, locale: locale)
    }

    static func cost(_ snapshot: AgentUsageSnapshot, for period: AgentPeriod, locale: Locale = .autoupdatingCurrent) -> String {
        cost(snapshot.usage(period).total.cost, partial: snapshot.hasPartialCost(period), locale: locale)
    }

    static func cost(_ value: Double, partial: Bool = false, locale: Locale = .autoupdatingCurrent) -> String {
        guard value.isFinite else { return partial ? "—" : "$0" }
        if partial && value < 0.01 { return value > 0 ? "> " + cost(0, locale: locale) : "—" }
        let prefix = partial ? "≥ $" : "$"
        let magnitude = abs(value)
        if magnitude >= 10_000 { return prefix + scaled(magnitude / 1000, locale: locale) + "K" }
        let digits = magnitude >= 100 ? 0 : 2
        return prefix + value.formatted(.number.precision(.fractionLength(digits))
            .rounded(rule: partial ? .down : .toNearestOrEven).grouping(.automatic).locale(locale))
    }

    static func tokens(_ value: Int, locale: Locale = .autoupdatingCurrent) -> String {
        let magnitude = Double(max(0, value))
        switch magnitude {
        case ..<1000: return Int(magnitude).formatted(.number.locale(locale))
        case ..<1_000_000: return scaled(magnitude / 1000, locale: locale) + "K"
        case ..<1_000_000_000: return scaled(magnitude / 1_000_000, locale: locale) + "M"
        default: return scaled(magnitude / 1_000_000_000, locale: locale) + "B"
        }
    }

    /// One decimal below ten, none above: "4.2", "48", "120".
    private static func scaled(_ value: Double, locale: Locale) -> String {
        let digits = value < 10 ? 1 : 0
        let rounded = (value * (digits == 1 ? 10 : 1)).rounded(.down) / (digits == 1 ? 10 : 1)
        return rounded.formatted(.number.precision(.fractionLength(0...digits)).locale(locale))
    }

    static func percent(_ fraction: Double, locale: Locale = .autoupdatingCurrent) -> String {
        let value = fraction.isFinite ? min(1, max(0, fraction)) : 0
        return value.formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }

    /// "4m 12s", "1h 05m", "2d 3h", in the app's language.
    static func duration(_ seconds: TimeInterval, locale: Locale, units: Int = 2,
                         style: DateComponentsFormatter.UnitsStyle = .abbreviated) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = style
        formatter.maximumUnitCount = units
        formatter.allowedUnits = seconds >= 86_400 ? [.day, .hour] : seconds >= 3600 ? [.hour, .minute] : [.minute, .second]
        var calendar = Calendar.current
        calendar.locale = locale
        formatter.calendar = calendar
        return formatter.string(from: max(0, seconds.isFinite ? seconds : 0)) ?? ""
    }

    /// "13 weeks" or "30 days", spelled out in the app's language.
    static func span(days: Int, locale: Locale) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        let weeks = days % 7 == 0
        formatter.allowedUnits = weeks ? [.weekOfMonth] : [.day]
        var calendar = Calendar.current
        calendar.locale = locale
        formatter.calendar = calendar
        // Components, not an interval: an interval is measured from today and
        // can lose a week across a month.
        let count = max(0, days)
        return formatter.string(from: weeks ? DateComponents(weekOfMonth: count / 7) : DateComponents(day: count)) ?? ""
    }

    /// A running stopwatch: "0:42", "12:05", "1:02:05".
    static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds.isFinite ? seconds : 0))
        if total >= 3600 { return String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60) }
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// A calendar day kept in UTC, like the price list's, read as that same
    /// day wherever the Mac is.
    static func day(_ date: Date, locale: Locale) -> String {
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale)
        style.timeZone = .gmt
        return date.formatted(style)
    }
}

/// The finished notice's cash register, synthesized so no audio file ships:
/// a drawer's clunk, then a bell struck twice.
enum AgentAlertTone {
    static func cashRegister(rate: Int = 44_100) -> Data {
        let strikes: [(at: Float, gain: Float)] = [(0.07, 1), (0.14, 0.7)]
        let partials: [(hz: Float, gain: Float)] = [(2637, 1), (3520, 0.6), (4186, 0.45), (5274, 0.3)]
        var seed: UInt32 = 0x5EED // fixed noise, so every play sounds the same
        var samples = [Float](repeating: 0, count: rate * 9 / 10)
        for i in samples.indices {
            let t = Float(i) / Float(rate)
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let noise = Float(Int32(bitPattern: seed)) / Float(Int32.max)
            var value: Float = 0
            if t < 0.05 { value += (noise * 0.5 + sin(2 * .pi * 180 * t) * 0.6) * exp(-t / 0.012) }
            for strike in strikes where t >= strike.at {
                let u = t - strike.at
                for partial in partials {
                    value += strike.gain * partial.gain * 0.25 * sin(2 * .pi * partial.hz * u) * exp(-u / 0.25)
                }
            }
            samples[i] = value
        }
        let peak = max(samples.map(abs).max() ?? 0, .leastNonzeroMagnitude)
        return wav(samples.map { $0 / peak * 0.8 }, rate: rate)
    }

    /// 16-bit mono PCM in a RIFF container.
    static func wav(_ samples: [Float], rate: Int) -> Data {
        var data = Data()
        func put<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        let bytes = UInt32(samples.count * 2)
        data.append(contentsOf: Array("RIFF".utf8)); put(36 + bytes)
        data.append(contentsOf: Array("WAVEfmt ".utf8)); put(UInt32(16)); put(UInt16(1)); put(UInt16(1))
        put(UInt32(rate)); put(UInt32(rate * 2)); put(UInt16(2)); put(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); put(bytes)
        for sample in samples { put(Int16(max(-1, min(1, sample)) * Float(Int16.max))) }
        return data
    }
}

extension NotchAgentSupport {
    /// A hook's question and the session record turning to waiting a moment
    /// later are one wait, announced once.
    static let inputEcho: TimeInterval = 15

    static func announcesInput(_ kind: AgentInputKind, lastAnnounced: Date?, now: Date) -> Bool {
        guard kind == .waiting, let lastAnnounced else { return true }
        return now.timeIntervalSince(lastAnnounced) >= inputEcho
    }
}

/// Hears an agent that waits for you while it listens, and only for one
/// Claude profile: a hook for another profile, or one heard while reading
/// is paused (display asleep, Mac locked), announces nothing.
final class AgentInputListener {
    private let center: NotificationCenter
    private let queue: OperationQueue?
    private let handler: (AgentInputKind) -> Void
    private var observer: NSObjectProtocol?

    init(center: NotificationCenter = DistributedNotificationCenter.default(), queue: OperationQueue? = .main,
         handler: @escaping (AgentInputKind) -> Void) {
        self.center = center
        self.queue = queue
        self.handler = handler
    }

    deinit { stop() }

    var isListening: Bool { observer != nil }

    func listen(profile: ClaudeAccountProfile) {
        stop()
        let wanted = Self.folder(profile.directory)
        observer = center.addObserver(forName: NotchAgentSupport.inputNotification, object: nil,
                                      queue: queue) { [weak self] note in
            guard let self, self.observer != nil,
                  let kind = Self.kind(object: note.object, userInfo: note.userInfo, profile: wanted) else { return }
            self.handler(kind)
        }
    }

    func stop() {
        if let observer { center.removeObserver(observer) }
        observer = nil
    }

    /// A hook that names no profile is the usual login's.
    static func kind(object: Any?, userInfo: [AnyHashable: Any]?, profile: String) -> AgentInputKind? {
        guard let kind = (object as? String).flatMap(AgentInputKind.init(rawValue:)),
              folder(userInfo?["profile"] as? String ?? "") == profile else { return nil }
        return kind
    }

    static func folder(_ path: String) -> String {
        path.isEmpty ? "" : (path as NSString).standardizingPath
    }
}
