// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// The cards the AI page can show, in the order a person arranges them. Raw
/// values are stored in the saved order, so cases are never renamed.
enum NotchAgentCard: String, CaseIterable, Identifiable {
    case limits, spend, live, trend, models, projects, activity, resets, kilo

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
        case .kilo: return "k.circle"
        }
    }

    /// Charts need the island's width; everything else pairs up.
    var fullWidth: Bool { self == .trend || self == .activity }

    /// Cards that cover the period chosen in the island's top row.
    var followsPeriod: Bool { self == .spend || self == .trend || self == .models || self == .projects || self == .kilo }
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
    /// The accounts one card holds, in the order a swipe steps through them: an
    /// empty string is the signed-in login the agent's own logs describe. Empty
    /// when the agent has a single account.
    var pages: [String] = []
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
        case .antigravity: return DefaultsKey.notchAgentsAntigravity
        case .gemini: return DefaultsKey.notchAgentsGemini
        case .deepseek: return DefaultsKey.notchAgentsDeepSeek
        case .kiro: return DefaultsKey.notchAgentsKiro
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
        guard let limits else { return nil }
        let kind: AgentLimitWindow.Kind
        switch focus {
        case .mostUsed: return nil
        case .session: kind = .session
        case .weekly: kind = .weekly
        }
        let direct = limits.windows
            .filter { $0.kind == kind && (limits.provider == .antigravity || $0.scope == nil) }
            .map { AgentLimitSupport.current($0, at: now) }
            .max { $0.usedPercent < $1.usedPercent }
        if let direct { return direct }
        if limits.provider == .antigravity, kind == .session {
            return limits.windows
                .filter { $0.kind == .other && ($0.minutes ?? 0) <= 1_440 }
                .map { AgentLimitSupport.current($0, at: now) }
                .max { $0.usedPercent < $1.usedPercent }
        }
        return nil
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

    /// The sessions waiting on their person that the island shows: only
    /// Claude's hook reports them, so none while Claude is left out.
    static func waitingRequests(_ requests: [AgentInputRequest] = AgentInputMonitor.shared.requests,
                                in defaults: UserDefaults = .standard) -> [AgentInputRequest] {
        showsNeedsInput(in: defaults) ? requests : []
    }

    /// Whether Claude waiting on its person shows: live activity on, Claude
    /// followed and the option itself on. The hook may still be missing.
    static func showsNeedsInput(in defaults: UserDefaults = .standard) -> Bool {
        showsLiveActivity(in: defaults) && providers(in: defaults).contains(.claude)
            && (defaults.object(forKey: DefaultsKey.notchAgentsNeedsInput) as? Bool ?? true)
    }

    static func needsInputAlert(in defaults: UserDefaults = .standard) -> Bool {
        showsNeedsInput(in: defaults) && (defaults.object(forKey: DefaultsKey.notchAgentsNeedsInputAlert) as? Bool ?? true)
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

    /// The agent strip's reading, "Needs you" included, at the size of a
    /// notice's title (NotchCapsuleLayout.titleFont), so the strip and the
    /// notices it leads to read as one voice.
    static let agentReadingMaximum: CGFloat = 12
    static func agentStripTextSize(height: CGFloat) -> CGFloat {
        min(agentReadingMaximum, stripTextSize(height: height))
    }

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

    /// What the strip's reading side shows: the waiting sessions while any
    /// wait on their person, otherwise the chosen reading. The island
    /// measures and draws this same text.
    static func liveReading(_ snapshot: AgentUsageSnapshot, waiting: [AgentInputRequest],
                            readout: NotchAgentReadout, display: NotchAgentLimitDisplay,
                            focus: NotchAgentLimitFocus, now: Date,
                            language: AppLanguage = L10n.shared.language) -> String {
        guard waiting.isEmpty else { return FeatureStrings.agentInput(language).waiting(count: waiting.count) }
        return stripReading(snapshot, readout: readout, display: display, focus: focus, now: now)
    }

    /// Every digit takes the same width, so a reading's shape, not its value,
    /// sets the strip's width: "12:34" and "59:59" match, "1:00:00" is wider.
    static func readingShape(_ reading: String) -> String {
        String(reading.map { $0.isNumber ? "0" : $0 })
    }

    // MARK: Layout

    static let spacing: CGFloat = 10
    /// A request shows alone, so the page is only as tall as its card. The
    /// layout clamps it to the island and the card's middle scrolls.
    static func approvalCardHeight(for request: ClaudeApprovalRequest) -> CGFloat {
        switch request.kind {
        // A line more for the rule "Always" would save.
        case .tool: return request.canAlways ? 150 : 132
        case .plan: return 300
        // One question shows at a time, so the tallest one sets the height:
        // its text and the Other row, then a two-line row per option.
        case .questions(let questions):
            let options = questions.map(\.options.count).max() ?? 0
            return min(380, 176 + 50 * CGFloat(options))
        }
    }
    /// Every waiting request's card, oldest first, above the page's own cards.
    static func approvalsHeight(_ requests: [ClaudeApprovalRequest]) -> CGFloat {
        guard !requests.isEmpty else { return 0 }
        return requests.map(approvalCardHeight).reduce(0, +) + spacing * CGFloat(requests.count - 1)
    }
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
                      claudeExtra: [String] = [], remembered: [AgentProvider: [String]] = [:],
                      snapshot: AgentUsageSnapshot = AgentUsageSnapshot()) -> [NotchAgentTile] {
        let activityOnly = providers == [.cursor] && !snapshot.days.contains { ($0.byProvider[.cursor]?.tokens.total ?? 0) > 0 }
        let shown = activityOnly ? cards.filter { $0 == .live } : cards
        return shown.flatMap { card -> [NotchAgentTile] in
            switch card {
            case .limits: return providers.filter(\.reportsLimits).map { provider -> NotchAgentTile in
                // One card per agent; each account it has is a page of it, the
                // live ones first and then those that signed out, newest first.
                var pages: [String]
                var primary: String?
                if provider == .claude {
                    primary = claudeAccount
                    pages = [claudeAccount ?? ""] + claudeExtra
                } else if provider == .codex, !codexAccounts.isEmpty {
                    primary = codexAccounts[0]
                    pages = codexAccounts
                } else {
                    pages = [""]
                }
                pages += remembered[provider] ?? []
                return NotchAgentTile(card: .limits, provider: provider, accountID: primary,
                                      pages: pages.count > 1 ? pages : [])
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
    /// Codex's Resets card is small and stands on its own, so it fills the
    /// first half row a chart or the end would otherwise leave empty. With
    /// no such gap it keeps its place in the order.
    static func rows(_ tiles: [NotchAgentTile], width: CGFloat) -> [[NotchAgentTile]] {
        let pairs = width >= pairWidth
        guard pairs, let index = tiles.firstIndex(where: { $0.card == .resets }) else { return pairedRows(tiles, pairs: pairs) }
        var rest = tiles
        let resets = rest.remove(at: index)
        var filled = false
        let rows = pairedRows(rest, pairs: pairs) { _ in
            guard !filled else { return nil }
            filled = true
            return resets
        }
        return filled ? rows : pairedRows(tiles, pairs: pairs)
    }

    /// `partner` offers a card for a half-width card left alone in its row.
    private static func pairedRows(_ tiles: [NotchAgentTile], pairs: Bool,
                                   partner: (NotchAgentTile) -> NotchAgentTile? = { _ in nil }) -> [[NotchAgentTile]] {
        var rows: [[NotchAgentTile]] = []
        var waiting: NotchAgentTile?
        func flush() {
            guard let lone = waiting else { return }
            rows.append(pairs ? [lone] + [partner(lone)].compactMap { $0 } : [lone])
            waiting = nil
        }
        for tile in tiles {
            if tile.card.fullWidth || !pairs {
                flush()
                rows.append([tile])
            } else if let first = waiting {
                rows.append([first, tile])
                waiting = nil
            } else {
                waiting = tile
            }
        }
        flush()
        return rows
    }

    /// The top block of the page: Claude's card on the left, tall, and two
    /// half-width cards stacked beside it, the Codex card first, taller than the
    /// rest for its details, then the Kilo Code card (or, without it, the Resets
    /// card). Kilo Code takes the place Codex would have had. Nil when the page is too narrow to pair,
    /// or there are not two cards to stack.
    struct Lead {
        let claude: NotchAgentTile
        let stack: [NotchAgentTile]
        let rest: [NotchAgentTile]
        var height: CGFloat { stack.map { NotchAgentSupport.stackedHeight(of: $0) }.reduce(0, +) + NotchAgentSupport.spacing }
    }

    static func lead(_ tiles: [NotchAgentTile], width: CGFloat) -> Lead? {
        guard width >= pairWidth,
              let index = tiles.firstIndex(where: { $0.card == .limits && $0.provider == .claude && $0.accountID == nil })
        else { return nil }
        var rest = tiles
        let claude = rest.remove(at: index)
        var stack: [NotchAgentTile] = []
        let isCodex: (NotchAgentTile) -> Bool = { $0.card == .limits && $0.provider == .codex && $0.accountID == nil }
        if let codex = rest.firstIndex(where: isCodex) {
            // Codex goes beside Claude; Kilo Code, if shown, takes its old place in the rows.
            let kilo = rest.firstIndex { $0.card == .kilo }
            let card = rest.remove(at: codex)
            if let kilo {
                let moved = kilo > codex ? kilo - 1 : kilo
                rest.insert(rest.remove(at: moved), at: min(codex, rest.count))
            }
            stack.append(card)
            if let second = rest.firstIndex(where: { $0.card == .kilo }) ?? rest.firstIndex(where: { $0.card == .resets }) {
                stack.append(rest.remove(at: second))
            }
        } else if let first = rest.firstIndex(where: { $0.card == .kilo }) ?? rest.firstIndex(where: { $0.card == .resets }) {
            stack.append(rest.remove(at: first))
        }
        while stack.count < 2, let next = rest.firstIndex(where: { !$0.card.fullWidth }) { stack.append(rest.remove(at: next)) }
        return stack.count == 2 ? Lead(claude: claude, stack: stack, rest: rest) : nil
    }

    /// What Codex's card adds under its limits when it sits beside Claude's.
    static let codexDetailHeight: CGFloat = 64

    /// A card in the stack beside Claude's: Codex's runs taller, for its details.
    static func stackedHeight(of tile: NotchAgentTile) -> CGFloat {
        let base = height(of: [tile])
        return tile.card == .limits && tile.provider == .codex && tile.accountID == nil
            ? base + codexDetailHeight : base
    }

    static func height(of row: [NotchAgentTile]) -> CGFloat {
        if row.contains(where: \.card.fullWidth) { return chartHeight }
        let base = row.contains { $0.accountID != nil || $0.pages.count > 1 || $0.namesDefaultAccount } ? accountCardHeight : cardHeight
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

    /// Kept below 100% unless `capped` is off, as for credits spent past
    /// their limit.
    static func percent(_ fraction: Double, capped: Bool = true, locale: Locale = .autoupdatingCurrent) -> String {
        let value = fraction.isFinite ? min(capped ? 1 : .greatestFiniteMagnitude, max(0, fraction)) : 0
        return value.formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }

    /// Use in the unit it was counted in: dollars or tokens, and Kiro's
    /// credits beside them, never priced, since its plan covers them.
    static func use(_ totals: AgentTotals, byCost: Bool, credits format: (String) -> String,
                    locale: Locale = .autoupdatingCurrent) -> String {
        let measured = byCost ? cost(totals.cost, locale: locale) : tokens(totals.tokens.total, locale: locale)
        guard totals.credits > 0 else { return measured }
        let counted = format(credits(totals.credits, locale: locale))
        let other = byCost ? totals.cost > 0 : totals.tokens.total > 0
        return other ? measured + " · " + counted : counted
    }

    /// Whole credits from a hundred on, as Kiro bills them in fractions:
    /// "1,045", "12.5".
    static func credits(_ value: Double, locale: Locale = .autoupdatingCurrent) -> String {
        let value = value.isFinite ? max(0, value) : 0
        return value.formatted(.number.precision(.fractionLength(0...(value >= 100 ? 0 : 1)))
            .grouping(.automatic).locale(locale))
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
