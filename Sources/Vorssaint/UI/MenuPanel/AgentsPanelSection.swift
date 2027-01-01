// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Provider pastels are tuned for the dark island; on the light panel card
/// they take the darker variants `PanelMetricColor` uses for its own colors.
private func panelAgentTint(_ provider: AgentProvider, for scheme: ColorScheme) -> Color {
    guard scheme == .light else { return provider.tint }
    switch provider {
    case .claude: return Color(red: 0.65, green: 0.25, blue: 0.12)
    case .codex: return Color(red: 0.10, green: 0.25, blue: 0.80)
    case .opencode: return Color(red: 0.00, green: 0.42, blue: 0.28)
    case .copilot: return Color(red: 0.00, green: 0.40, blue: 0.35)
    case .cursor: return Color(red: 0.20, green: 0.25, blue: 0.65)
    }
}

private func panelAgentLimitTint(_ provider: AgentProvider, usedFraction: Double, for scheme: ColorScheme) -> Color {
    if usedFraction >= 0.95 { return PanelMetricColor.red(for: scheme) }
    if usedFraction >= 0.8 { return PanelMetricColor.orange(for: scheme) }
    return panelAgentTint(provider, for: scheme)
}

/// The AI agents cards in the menu panel, for people who do not use the
/// island. Panel-native restyle of the island cards: one panel card, blocks
/// separated by dividers, adaptive type and compact meters.
struct AgentsPanelSection: View {
    var collapsible = true
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var usage = AgentUsageService.shared
    @ObservedObject private var accounts = CodexProfileLimitsService.shared
    @AppStorage(DefaultsKey.notchAgentsPeriod) private var period = AgentPeriod.today.rawValue
    @AppStorage(DefaultsKey.notchAgentsLimitDisplay) private var display = NotchAgentLimitDisplay.remaining.rawValue
    @AppStorage(DefaultsKey.notchAgentsCardOrder) private var cardOrder = ""
    @AppStorage(DefaultsKey.notchAgentsHiddenCards) private var hiddenCards = ""
    @AppStorage(DefaultsKey.notchAgentsClaude) private var claude = true
    @AppStorage(DefaultsKey.notchAgentsCodex) private var codex = true
    @AppStorage(DefaultsKey.notchAgentsOpenCode) private var opencode = true
    @AppStorage(DefaultsKey.notchAgentsCopilot) private var copilot = true
    @AppStorage(DefaultsKey.notchAgentsCursor) private var cursor = true

    private var text: NotchAgentStrings { FeatureStrings.notchAgents(l10n.language) }
    private var chosenPeriod: AgentPeriod { AgentPeriod(rawValue: period) ?? .today }

    /// An unknown stored raw value selects Today instead of nothing.
    private var periodBinding: Binding<String> {
        Binding(get: { chosenPeriod.rawValue }, set: { period = $0 })
    }

    private var codexAccounts: [CodexProfileLimitsState] {
        _ = (codex, hiddenCards)
        return NotchAgentSupport.showsCodexAccounts() ? accounts.states : []
    }

    private var providers: [AgentProvider] {
        _ = (claude, codex, opencode, copilot, cursor)
        return NotchAgentSupport.pageProviders(snapshot: usage.snapshot, hasCodexAccounts: !codexAccounts.isEmpty,
                                               hasClaudeAccount: !usage.claudeProfile.isDefault)
    }

    private var page: (providers: [AgentProvider], tiles: [NotchAgentTile]) {
        _ = (cardOrder, hiddenCards)
        return NotchAgentSupport.pageTiles(snapshot: usage.snapshot, codexAccountIDs: codexAccounts.map(\.id),
                                           claudeAccountID: usage.claudeProfile.isDefault ? nil : usage.claudeProfile.id)
    }

    private var showsPeriodPicker: Bool {
        _ = (cardOrder, hiddenCards, claude, codex, opencode, copilot, cursor)
        let codexAccountIDs = NotchAgentSupport.showsCodexAccounts() ? accounts.states.map(\.id) : []
        guard usage.snapshot.loaded || !codexAccountIDs.isEmpty else { return false }
        let page = NotchAgentSupport.pageTiles(snapshot: usage.snapshot, codexAccountIDs: codexAccountIDs,
                                               claudeAccountID: usage.claudeProfile.isDefault ? nil : usage.claudeProfile.id)
        return !page.providers.isEmpty && page.tiles.contains { $0.card.followsPeriod }
    }

    var body: some View {
        PanelSection(.agents, title: text.title, collapsible: collapsible) {
            VStack(alignment: .leading, spacing: 10) {
                if showsPeriodPicker {
                    Picker(text.period(chosenPeriod), selection: periodBinding) {
                        ForEach(AgentPeriod.allCases) { option in
                            Text(text.period(option)).tag(option.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    .controlSize(.small)
                    .labelsHidden()
                    .accessibilityLabel(text.period(chosenPeriod))
                    Divider()
                }
                bodyContent
            }
            .panelCard()
        }
        .environment(\.locale, l10n.language.formattingLocale())
        .onAppear {
            AgentUsageService.shared.syncWithPreferences()
            usage.pageDidAppear()
            accounts.pageDidAppear()
        }
        .onDisappear {
            usage.pageDidDisappear()
            accounts.pageDidDisappear()
        }
    }

    @ViewBuilder private var bodyContent: some View {
        if !usage.snapshot.loaded && codexAccounts.isEmpty {
            HStack(spacing: 7) {
                ProgressView().controlSize(.small)
                Text(text.loading)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        } else if providers.isEmpty {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Text(text.empty)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else if page.tiles.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(text.noCards)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    NotchService.shared.openSettings(showing: .agents)
                } label: {
                    Label(l10n.s.panelSettings, systemImage: "gearshape")
                        .font(.system(size: 11, weight: .medium))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
            }
        } else {
            TimelineView(.periodic(from: .now, by: 15)) { context in
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(page.tiles.enumerated()), id: \.element.id) { index, tile in
                        if index > 0 { Divider() }
                        block(tile, now: context.date)
                    }
                }
            }
        }
    }

    @ViewBuilder private func block(_ tile: NotchAgentTile, now: Date) -> some View {
        let snapshot = usage.snapshot
        switch tile.card {
        case .limits:
            if let provider = tile.provider {
                PanelAgentLimitsBlock(provider: provider, snapshot: snapshot, now: now,
                                      display: NotchAgentLimitDisplay(rawValue: display) ?? .remaining, text: text,
                                      account: account(tile, now: now),
                                      accountName: provider == .claude ? claudeAccountName : nil)
            }
        case .spend:
            PanelAgentSpendBlock(snapshot: snapshot, providers: providers, period: chosenPeriod, text: text)
        case .live:
            PanelAgentLiveBlock(snapshot: snapshot, providers: providers, text: text)
        case .trend:
            PanelAgentTrendBlock(snapshot: snapshot, providers: providers, period: chosenPeriod, text: text)
        case .models:
            PanelAgentShareBlock(title: text.modelsCard, symbol: NotchAgentCard.models.symbol,
                                 shares: snapshot.usage(chosenPeriod).models,
                                 byCost: snapshot.usage(chosenPeriod).fullyPriced, text: text)
        case .projects:
            PanelAgentShareBlock(title: text.projectsCard, symbol: NotchAgentCard.projects.symbol,
                                 shares: snapshot.usage(chosenPeriod).projects,
                                 byCost: snapshot.usage(chosenPeriod).fullyPriced, text: text)
        case .activity:
            PanelAgentActivityBlock(snapshot: snapshot, text: text)
        case .resets:
            PanelAgentResetsBlock(now: now, text: text, showsDefaultAccount: tile.namesDefaultAccount)
        }
    }

    private func account(_ tile: NotchAgentTile, now: Date) -> PanelAgentAccount? {
        if tile.provider == .claude, tile.accountID != nil {
            let strings = FeatureStrings.codexAccounts(l10n.language)
            return PanelAgentAccount(name: claudeAccountName, limits: usage.snapshot.limits[.claude],
                plan: usage.snapshot.plans[.claude]?.name, checking: usage.claudeAccountChecking,
                failure: usage.claudeAccountFailure.map(text.claudeCode), refreshHint: strings.refreshHint,
                checkLabel: strings.check, refresh: usage.checkClaudeAccount)
        }
        guard let id = tile.accountID, let state = codexAccounts.first(where: { $0.id == id }) else { return nil }
        let strings = FeatureStrings.codexAccounts(l10n.language)
        let failure = state.failure.map { failure -> String in
            switch failure {
            case .missingCLI: return text.resetsNeedCodex
            case .invalidProfile: return strings.folderProblem
            case .needsSignIn: return strings.signIn
            case .outdated: return strings.update
            case .unavailable, .cancelled: return strings.failed
            }
        }
        return PanelAgentAccount(name: state.profile.name, limits: state.currentLimits(at: now), plan: state.plan,
                                 checking: state.checking, failure: failure, refreshHint: strings.refreshHint,
                                 checkLabel: strings.check) { accounts.refresh(id: id, force: true) }
    }

    private var claudeAccountName: String {
        let name = usage.claudeProfile.name(defaultName: FeatureStrings.claudeAccount(l10n.language).defaultAccount)
        guard let email = usage.claudeAccountIdentity?.email else { return name }
        return usage.claudeProfile.isDefault ? email : name + " · " + email
    }
}

// MARK: - Shared bits

private struct PanelAgentAccount {
    let name: String
    let limits: AgentLimits?
    let plan: String?
    let checking: Bool
    let failure: String?
    let refreshHint: String
    let checkLabel: String
    let refresh: () -> Void
}

private struct PanelAgentHeader<Accessory: View>: View {
    let title: String
    var symbol: String = ""
    var tint: Color = .secondary
    var provider: AgentProvider? = nil
    @ViewBuilder var accessory: Accessory

    init(title: String, symbol: String = "", tint: Color = .secondary, provider: AgentProvider? = nil,
         @ViewBuilder accessory: () -> Accessory) {
        self.title = title
        self.symbol = symbol
        self.tint = tint
        self.provider = provider
        self.accessory = accessory()
    }

    var body: some View {
        HStack(spacing: 6) {
            if let provider {
                NotchAgentMark(provider: provider, size: 11, tint: tint)
                    .frame(width: 15, height: 15)
                    .accessibilityHidden(true)
            } else if !symbol.isEmpty {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 15)
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
            Spacer(minLength: 4)
            accessory
        }
    }
}

extension PanelAgentHeader where Accessory == EmptyView {
    init(title: String, symbol: String = "", tint: Color = .secondary, provider: AgentProvider? = nil) {
        self.init(title: title, symbol: symbol, tint: tint, provider: provider) { EmptyView() }
    }
}

private struct PanelAgentChip: View {
    let text: String
    var tint: Color = .secondary

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(tint)
            .lineLimit(1)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(tint.opacity(0.14), in: Capsule(style: .continuous))
    }
}

/// Compact meter: controlFill track, tinted fill, pace tick in primary.
private struct PanelAgentMeter: View {
    let value: Double
    var pace: Double? = nil
    var tint: Color
    var height: CGFloat = 3.5
    var dimmed = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let fraction = value.isFinite ? min(1, max(0, value)) : 0
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule(style: .continuous).fill(PanelSurface.controlFill(for: colorScheme))
                Capsule(style: .continuous)
                    .fill(tint.opacity(dimmed ? 0.45 : 0.92))
                    .frame(width: max(fraction > 0 ? height : 0, proxy.size.width * fraction))
                if let pace, pace.isFinite, pace > 0.02, pace < 0.98 {
                    RoundedRectangle(cornerRadius: 0.75)
                        .fill(Color.primary.opacity(0.85))
                        .frame(width: 1.5, height: height + 3)
                        .offset(x: proxy.size.width * pace - 0.75)
                }
            }
            .frame(height: proxy.size.height)
        }
        .frame(height: height + 3)
        .accessibilityHidden(true)
    }
}

private func panelCaption(_ string: String, color: Color = .secondary) -> some View {
    Text(string)
        .font(.system(size: 10))
        .foregroundStyle(color)
}

// MARK: - Limits

/// The share keeps its meaning at every width: the countdown uses spare
/// room, otherwise the full date stays in the row's tooltip.
private struct PanelAgentLimitReading: View {
    let title: String
    let share: String
    let countdown: String?
    let tint: Color

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 5) {
                heading.fixedSize()
                if let countdown {
                    Label(countdown, systemImage: "arrow.clockwise")
                        .labelStyle(PanelAgentInlineLabel())
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
                Spacer(minLength: 2)
                reading
            }
            HStack(spacing: 5) {
                heading.minimumScaleFactor(0.8)
                Spacer(minLength: 2)
                reading
            }
        }
    }

    private var heading: some View {
        Text(title)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }

    private var reading: some View {
        Text(share)
            .font(.system(size: 11, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(tint)
            .fixedSize()
            .contentTransition(.numericText())
            .accessibilityIdentifier("notch.agentLimitShare")
    }
}

private struct PanelAgentLimitsBlock: View {
    let provider: AgentProvider
    let snapshot: AgentUsageSnapshot
    let now: Date
    let display: NotchAgentLimitDisplay
    let text: NotchAgentStrings
    var account: PanelAgentAccount? = nil
    var accountName: String? = nil
    @Environment(\.locale) private var locale
    @Environment(\.colorScheme) private var colorScheme

    private var limits: AgentLimits? {
        guard let account else { return snapshot.limits[provider] }
        return account.limits
    }

    private var stale: Bool {
        NotchAgentSupport.limitsAreStale(limits, provider: provider, account: account != nil, now: now)
    }

    /// Three rows fit: the session and the two longer windows nearest running out.
    private var windows: [AgentLimitWindow] {
        let all = (limits?.windows ?? []).map { AgentLimitSupport.current($0, at: now) }
        let session = all.first { $0.kind == .session }
        let longer = all.filter { $0.kind != .session }
            .sorted { $0.usedPercent > $1.usedPercent }.prefix(2)
        return [session].compactMap { $0 } + Array(longer)
    }

    var body: some View {
        let windows = windows
        VStack(alignment: .leading, spacing: 5) {
            PanelAgentHeader(title: (account?.name ?? accountName).map { provider.displayName + " · " + $0 }
                             ?? provider.displayName,
                             tint: panelAgentTint(provider, for: colorScheme), provider: provider) {
                HStack(spacing: 4) {
                    if let account {
                        if let plan = account.plan { PanelAgentChip(text: plan, tint: panelAgentTint(provider, for: colorScheme)) }
                        if account.checking {
                            ProgressView().controlSize(.mini).scaleEffect(0.65).frame(width: 12, height: 12)
                        } else {
                            Button(action: account.refresh) {
                                Image(systemName: "arrow.clockwise").font(.system(size: 10))
                                    .frame(width: 22, height: 22)
                                    .background(PanelSurface.controlFill(for: colorScheme), in: Capsule(style: .continuous))
                                    .contentShape(Capsule(style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .help(account.checkLabel)
                            .accessibilityLabel(account.checkLabel)
                        }
                    } else {
                        if let plan = snapshot.plans[provider] { PanelAgentChip(text: plan.name, tint: panelAgentTint(provider, for: colorScheme)) }
                        if !snapshot.working(provider).isEmpty { NotchAgentPulse(tint: panelAgentTint(provider, for: colorScheme), size: 5) }
                    }
                }
            }
            .help(account?.name ?? accountName ?? provider.displayName)
            if let account {
                let notes = NotchAgentSupport.accountNotes(
                    hasWindows: !windows.isEmpty, checking: account.checking, failure: account.failure,
                    hint: account.refreshHint, loading: text.loading,
                    updated: limits.map { text.updated($0.observedAt.formatted(
                        .relative(presentation: .named, unitsStyle: .abbreviated).locale(locale))) })
                if let placeholder = notes.placeholder {
                    panelCaption(placeholder).lineLimit(2)
                }
                if !windows.isEmpty { meters(windows) }
                if let note = notes.caption {
                    Text(note)
                        .font(.system(size: 10))
                        .foregroundStyle(account.failure == nil && !stale ? Color.secondary : Color.orange)
                        .lineLimit(1)
                }
            } else if windows.isEmpty {
                estimate
            } else {
                meters(windows)
                if windows.count == 1 { caption }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func meters(_ windows: [AgentLimitWindow]) -> some View {
        VStack(spacing: 5) {
            ForEach(windows) { row($0) }
        }
        .opacity(stale ? 0.6 : 1)
    }

    @ViewBuilder private var caption: some View {
        if let observed = limits?.observedAt, now.timeIntervalSince(observed) > 600 {
            Text(text.updated(observed.formatted(.relative(presentation: .named, unitsStyle: .abbreviated).locale(locale))))
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
    }

    private func row(_ window: AgentLimitWindow) -> some View {
        let pace = AgentLimitSupport.pace(for: window, now: now)
        let tint = panelAgentLimitTint(provider, usedFraction: window.usedFraction, for: colorScheme)
        let remaining = display == .remaining
        let fraction = remaining ? window.remainingFraction : window.usedFraction
        let reset = AgentLimitSupport.displayedReset(window, now: now).map {
            (window.estimatedResetsAt == nil ? "" : "≈ ") + countdown(to: $0)
        }
        return VStack(alignment: .leading, spacing: 2) {
            PanelAgentLimitReading(title: label(window),
                                   share: NotchAgentSupport.limitShare(window, display: display, text: text),
                                   countdown: reset,
                                   tint: tint == panelAgentTint(provider, for: colorScheme) ? Color.primary : tint)
            PanelAgentMeter(value: fraction, pace: pace.map { remaining ? 1 - $0.elapsed : $0.elapsed }, tint: tint)
        }
        .help(help(window))
    }

    private func label(_ window: AgentLimitWindow) -> String {
        switch window.kind {
        case .session: return text.session
        case .weekly: return window.scope.map { "\(text.weekly) · \($0)" } ?? text.weekly
        case .other:
            guard let minutes = window.minutes else { return window.scope ?? text.readoutLimit }
            return AgentFormat.duration(TimeInterval(minutes) * 60, locale: locale, units: 1)
        }
    }

    private func countdown(to date: Date) -> String {
        let seconds = date.timeIntervalSince(now)
        return AgentFormat.duration(max(60, seconds), locale: locale, units: seconds >= 3600 ? 2 : 1)
    }

    private func help(_ window: AgentLimitWindow) -> String {
        var parts = [label(window), text.usedShare(AgentFormat.percent(window.usedFraction, locale: locale)),
                     text.left(AgentFormat.percent(window.remainingFraction, locale: locale))]
        if let resets = AgentLimitSupport.displayedReset(window, now: now) {
            parts.append(resets.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(locale)))
            if window.estimatedResetsAt != nil { parts.append(text.estimated) }
        }
        if let observed = limits?.observedAt, now.timeIntervalSince(observed) > 600 {
            parts.append(text.updated(observed.formatted(.relative(presentation: .named).locale(locale))))
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var estimate: some View {
        if provider == .claude, let block = snapshot.claudeBlock {
            let length = block.end.timeIntervalSince(block.start)
            let amount = AgentFormat.cost(block.totals, locale: locale)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(text.session)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                    Label(countdown(to: block.end), systemImage: "arrow.clockwise")
                        .labelStyle(PanelAgentInlineLabel())
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 2)
                    Text(amount)
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .accessibilityLabel(text.costDescription(amount, partial: block.totals.hasPartialCost))
                }
                PanelAgentMeter(value: length > 0 ? now.timeIntervalSince(block.start) / length : 0,
                                tint: panelAgentTint(provider, for: colorScheme), dimmed: true)
            }
            .help(text.costDescription(text.estimated, partial: block.totals.hasPartialCost))
            setUpLimits
        } else if provider == .claude {
            panelCaption(text.noSession)
            setUpLimits
        } else if provider == .opencode {
            let todayUsage = snapshot.usage(.today).byProvider[.opencode]
            if let todayUsage, todayUsage.tokens.total > 0 || todayUsage.requests > 0 || todayUsage.cost > 0 {
                let amount = AgentFormat.cost(todayUsage, locale: locale)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(text.period(.today))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 2)
                        Text(amount)
                            .font(.system(size: 11, weight: .medium))
                            .monospacedDigit()
                            .accessibilityLabel(text.costDescription(amount, partial: todayUsage.hasPartialCost))
                    }
                    .help(todayUsage.hasPartialCost ? text.partialCostNote : text.valueNote)
                    HStack(spacing: 4) {
                        panelCaption(AgentFormat.tokens(todayUsage.tokens.total, locale: locale))
                        if let rate = todayUsage.tokens.cacheHitRate, rate > 0 {
                            panelCaption("· " + text.cached(AgentFormat.percent(rate, locale: locale)))
                        }
                        Spacer()
                        lastUsed
                    }
                }
            } else {
                panelCaption(text.noSession)
                lastUsed
            }
        } else {
            panelCaption(text.waitingForLimits).lineLimit(2)
            lastUsed
        }
    }

    private var setUpLimits: some View {
        Button {
            NotchService.shared.openSettings(showing: .agents)
        } label: {
            Label(text.claudeLimitsHint, systemImage: "arrow.up.forward")
                .labelStyle(PanelAgentInlineLabel())
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(panelAgentTint(provider, for: colorScheme))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var lastUsed: some View {
        if let last = snapshot.lastActivity[provider] {
            Text(last.formatted(.relative(presentation: .named, unitsStyle: .abbreviated).locale(locale)))
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
    }
}

private struct PanelAgentInlineLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 2) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

// MARK: - Spend

private struct PanelAgentSpendBlock: View {
    let snapshot: AgentUsageSnapshot
    let providers: [AgentProvider]
    let period: AgentPeriod
    let text: NotchAgentStrings
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale

    var body: some View {
        let usage = snapshot.usage(period)
        let partial = snapshot.hasPartialCost(period)
        let amount = AgentFormat.cost(snapshot, for: period, locale: locale)
        VStack(alignment: .leading, spacing: 5) {
            PanelAgentHeader(title: text.spendCard, symbol: NotchAgentCard.spend.symbol) {
                if period == .month { multiples(usage) }
            }
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(amount)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .lineLimit(1)
                panelCaption(text.apiValue)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text.apiValue)
            .accessibilityValue(text.costDescription(amount, partial: partial))
            .help(partial ? text.partialCostNote : text.valueNote)
            split(usage)
            Text(footer(usage))
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .help(text.saved(AgentFormat.cost(usage.total.savings, locale: locale)))
        }
    }

    @ViewBuilder private func multiples(_ usage: AgentPeriodUsage) -> some View {
        HStack(spacing: 3) {
            ForEach(providers) { provider in
                if let plan = snapshot.plans[provider], let price = plan.monthlyPrice, price > 0,
                   let totals = usage.byProvider[provider], !totals.hasPartialCost, totals.cost > 0 {
                    let ratio = totals.cost / price
                    let multiple = ratio.formatted(.number.precision(.fractionLength(ratio < 10 ? 1 : 0)).locale(locale)) + "×"
                    PanelAgentChip(text: multiple, tint: panelAgentTint(provider, for: colorScheme))
                        .help(text.planMultiple(multiple, plan: "\(provider.displayName) \(plan.name)"))
                }
            }
        }
    }

    @ViewBuilder private func split(_ usage: AgentPeriodUsage) -> some View {
        let byCost = usage.fullyPriced
        let parts = providers.map { usage.byProvider[$0]?.weight(byCost: byCost) ?? 0 }
        let total = parts.reduce(0, +)
        let shown = parts.filter { $0 > 0 }.count
        GeometryReader { proxy in
            let gap: CGFloat = 2
            let room = max(0, proxy.size.width - gap * CGFloat(max(0, shown - 1)) - 4 * CGFloat(shown))
            HStack(spacing: gap) {
                if total <= 0 {
                    Capsule().fill(PanelSurface.controlFill(for: colorScheme))
                } else {
                    ForEach(providers.indices, id: \.self) { index in
                        if parts[index] > 0 {
                            Capsule(style: .continuous).fill(panelAgentTint(providers[index], for: colorScheme).opacity(0.9))
                                .frame(width: 4 + room * parts[index] / total)
                        }
                    }
                }
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }

    private func footer(_ usage: AgentPeriodUsage) -> String {
        var parts = [text.tokens(AgentFormat.tokens(usage.total.tokens.total, locale: locale))]
        if let rate = usage.total.tokens.cacheHitRate, rate > 0 { parts.append(text.cached(AgentFormat.percent(rate, locale: locale))) }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Live

private struct PanelAgentLiveBlock: View {
    let snapshot: AgentUsageSnapshot
    let providers: [AgentProvider]
    let text: NotchAgentStrings
    @Environment(\.locale) private var locale
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let live = snapshot.live.filter { providers.contains($0.provider) }
        VStack(alignment: .leading, spacing: 5) {
            PanelAgentHeader(title: text.liveCard, symbol: NotchAgentCard.live.symbol,
                             tint: live.first.map { panelAgentTint($0.provider, for: colorScheme) } ?? .secondary) {
                HStack(spacing: 4) {
                    if live.count > 3 { PanelAgentChip(text: "+\(live.count - 3)") }
                    if let first = live.first { NotchAgentPulse(tint: panelAgentTint(first.provider, for: colorScheme), size: 5) }
                }
            }
            if live.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(providers) { idleRow($0) }
                }
            } else {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(live.prefix(3)) { row($0, now: context.date) }
                    }
                }
            }
        }
    }

    private func row(_ session: AgentLiveSession, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                NotchAgentGlyph(provider: session.provider, size: 9)
                Text(session.project.isEmpty ? session.provider.displayName : session.project)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                Text(AgentFormat.clock(now.timeIntervalSince(session.started)))
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(panelAgentTint(session.provider, for: colorScheme))
            }
            if session.provider != .cursor {
                Text([AgentPricing.displayName(session.model),
                      session.tokens.output > 0 ? text.written(AgentFormat.tokens(session.tokens.output, locale: locale)) : "",
                      session.cost > 0 ? AgentFormat.cost(session.cost, locale: locale) : ""]
                        .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .help(session.provider == .cursor ? session.provider.displayName : text.tokens(AgentFormat.tokens(session.tokens.total, locale: locale)) + " · "
              + text.cached(AgentFormat.percent(session.tokens.cacheHitRate ?? 0, locale: locale)))
    }

    private func idleRow(_ provider: AgentProvider) -> some View {
        HStack(spacing: 5) {
            NotchAgentGlyph(provider: provider, size: 9, working: false)
            Text(provider.displayName)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(snapshot.lastActivity[provider].map {
                $0.formatted(.relative(presentation: .named, unitsStyle: .abbreviated).locale(locale))
            } ?? text.idle)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

// MARK: - Trend

private struct PanelAgentBars: View {
    let buckets: [AgentBucket]
    let providers: [AgentProvider]
    let byCost: Bool
    @Binding var hovered: Date?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let values = buckets.map { bucket in providers.map { bucket.byProvider[$0]?.weight(byCost: byCost) ?? 0 } }
        let peak = max(values.map { $0.reduce(0, +) }.max() ?? 0, .leastNonzeroMagnitude)
        GeometryReader { proxy in
            let count = CGFloat(max(1, buckets.count))
            let gap: CGFloat = count > 24 ? 2 : 4
            let width = max(1, (proxy.size.width - gap * (count - 1)) / count)
            HStack(alignment: .bottom, spacing: gap) {
                ForEach(Array(buckets.enumerated()), id: \.element.id) { index, bucket in
                    let parts = values[index]
                    let total = parts.reduce(0, +)
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        if total <= 0 {
                            Capsule().fill(PanelSurface.controlFill(for: colorScheme)).frame(height: 2)
                        } else {
                            VStack(spacing: 0) {
                                ForEach(providers.indices.reversed(), id: \.self) { slot in
                                    if parts[slot] > 0 {
                                        Rectangle()
                                            .fill(panelAgentTint(providers[slot], for: colorScheme).opacity(hovered == nil || hovered == bucket.start ? 0.95 : 0.5))
                                            .frame(height: max(1, proxy.size.height * parts[slot] / peak))
                                    }
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: min(3, width / 2), style: .continuous))
                        }
                    }
                    .frame(width: width, height: proxy.size.height)
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside { hovered = bucket.start } else if hovered == bucket.start { hovered = nil }
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

private struct PanelAgentTrendBlock: View {
    let snapshot: AgentUsageSnapshot
    let providers: [AgentProvider]
    let period: AgentPeriod
    let text: NotchAgentStrings
    @State private var hovered: Date?
    @Environment(\.locale) private var locale

    private var buckets: [AgentBucket] {
        period == .today ? snapshot.hours : Array(snapshot.days.suffix(period.days))
    }

    var body: some View {
        let byCost = snapshot.usage(period).fullyPriced
        let caption = self.caption(byCost: byCost)
        VStack(alignment: .leading, spacing: 5) {
            PanelAgentHeader(title: text.trendCard, symbol: NotchAgentCard.trend.symbol) {
                Text(caption.reading)
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .accessibilityLabel(text.costDescription(caption.reading, partial: caption.partial))
            }
            PanelAgentBars(buckets: buckets, providers: providers, byCost: byCost, hovered: $hovered)
                .frame(height: 44)
            axis
        }
    }

    private func caption(byCost: Bool) -> (reading: String, partial: Bool) {
        let buckets = self.buckets
        if let hovered, let bucket = buckets.first(where: { $0.start == hovered }) {
            let total = bucket.total
            let partial = byCost && snapshot.hasPartialCost(total, byProvider: bucket.byProvider)
            let tokens = text.tokens(AgentFormat.tokens(total.tokens.total, locale: locale))
            let value = byCost ? AgentFormat.cost(total.cost, partial: partial, locale: locale) + " · " + tokens : tokens
            return (label(bucket.start, long: true) + " · " + value, partial)
        }
        let total = snapshot.usage(period).total
        let partial = byCost && snapshot.hasPartialCost(period)
        let value = byCost ? AgentFormat.cost(total.cost, partial: partial, locale: locale)
            : text.tokens(AgentFormat.tokens(total.tokens.total, locale: locale))
        return (text.period(period) + " · " + value, partial)
    }

    private func label(_ date: Date, long: Bool) -> String {
        if period == .today { return date.formatted(.dateTime.hour().locale(locale)) }
        if period == .week, !long { return date.formatted(.dateTime.weekday(.narrow).locale(locale)) }
        return date.formatted(.dateTime.day().month(.abbreviated).locale(locale))
    }

    private var axis: some View {
        let marks: [Int] = period == .week ? Array(buckets.indices)
            : buckets.isEmpty ? [] : [0, buckets.count / 2, buckets.count - 1]
        return HStack(spacing: 0) {
            if period == .week {
                ForEach(marks, id: \.self) { index in
                    Text(label(buckets[index].start, long: false)).frame(maxWidth: .infinity)
                }
            } else {
                ForEach(Array(marks.enumerated()), id: \.offset) { position, index in
                    if position > 0 { Spacer(minLength: 4) }
                    Text(label(buckets[index].start, long: false))
                }
            }
        }
        .font(.system(size: 9))
        .foregroundStyle(.tertiary)
        .lineLimit(1)
        .frame(height: 10)
        .accessibilityHidden(true)
    }
}

// MARK: - Models and projects

private struct PanelAgentShareBlock: View {
    let title: String
    let symbol: String
    let shares: [AgentShare]
    let byCost: Bool
    let text: NotchAgentStrings
    @Environment(\.locale) private var locale
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shown = Array(shares.prefix(4))
        let peak = max(shown.map { $0.totals.weight(byCost: byCost) }.max() ?? 0, .leastNonzeroMagnitude)
        VStack(alignment: .leading, spacing: 5) {
            PanelAgentHeader(title: title, symbol: symbol)
            if shown.isEmpty {
                panelCaption(text.noActivity)
            } else {
                VStack(spacing: 4) {
                    ForEach(shown) { share in row(share, peak: peak) }
                }
            }
        }
    }

    private func row(_ share: AgentShare, peak: Double) -> some View {
        let weight = share.totals.weight(byCost: byCost)
        let tint = share.provider.map { panelAgentTint($0, for: colorScheme) } ?? Color.primary
        let tokens = AgentFormat.tokens(share.totals.tokens.total, locale: locale)
        let amount = AgentFormat.cost(share.totals, locale: locale)
        let reading = text.costDescription([share.name, text.tokens(tokens), amount].joined(separator: " · "),
                                           partial: share.totals.hasPartialCost)
        return HStack(spacing: 6) {
            Text(share.name)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            Capsule(style: .continuous)
                .fill(tint.opacity(0.85))
                .frame(width: max(3, 44 * weight / peak), height: 4)
                .frame(width: 44, alignment: .leading)
            Text(byCost ? amount : tokens)
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(minWidth: 40, alignment: .trailing)
        }
        .frame(height: 14)
        .accessibilityRepresentation { Text(verbatim: reading) }
        .help(reading)
    }
}

// MARK: - Activity

private struct PanelAgentHeatmap: View {
    let days: [AgentBucket]
    let byCost: Bool
    @Binding var hovered: Date?
    var calendar: Calendar = .autoupdatingCurrent
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { proxy in
            let columns = NotchAgentHeatmap.columns(days, calendar: calendar)
            let spacing = NotchAgentHeatmap.spacing
            let cell = min((proxy.size.height - spacing * 6) / 7,
                           (proxy.size.width - spacing * CGFloat(max(0, columns.count - 1))) / CGFloat(max(1, columns.count)))
            let levels = thresholds
            HStack(alignment: .top, spacing: spacing) {
                ForEach(Array(columns.enumerated()), id: \.offset) { _, week in
                    VStack(spacing: spacing) {
                        ForEach(0..<7, id: \.self) { row in
                            if let day = week[row] {
                                let value = day.total.weight(byCost: byCost)
                                RoundedRectangle(cornerRadius: min(2.5, cell / 3), style: .continuous)
                                    .fill(fill(value, levels: levels))
                                    .overlay {
                                        if hovered == day.start || calendar.isDateInToday(day.start) {
                                            RoundedRectangle(cornerRadius: min(2.5, cell / 3), style: .continuous)
                                                .strokeBorder(Color.primary.opacity(hovered == day.start ? 0.8 : 0.4), lineWidth: 1)
                                        }
                                    }
                                    .frame(width: cell, height: cell)
                                    .contentShape(Rectangle())
                                    .onHover { inside in
                                        if inside { hovered = day.start } else if hovered == day.start { hovered = nil }
                                    }
                            } else {
                                Color.clear.frame(width: cell, height: cell)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .accessibilityHidden(true)
    }

    private func fill(_ value: Double, levels: [Double]) -> Color {
        guard value > 0 else { return PanelSurface.controlFill(for: colorScheme) }
        let level = levels.filter { value > $0 }.count
        let steps: [Double] = colorScheme == .light ? [0.45, 0.6, 0.8, 0.95] : [0.25, 0.45, 0.65, 0.9]
        return Color.accentColor.opacity(steps[min(3, level)])
    }

    private var thresholds: [Double] {
        let values = days.map { $0.total.weight(byCost: byCost) }.filter { $0 > 0 }.sorted()
        guard !values.isEmpty else { return [] }
        return [0.25, 0.5, 0.75].map { values[min(values.count - 1, Int(Double(values.count) * $0))] }
    }
}

private struct PanelAgentActivityBlock: View {
    let snapshot: AgentUsageSnapshot
    let text: NotchAgentStrings
    @State private var hovered: Date?
    @Environment(\.locale) private var locale

    private func hasActivity(_ day: AgentBucket) -> Bool {
        day.observedCursorActivity || day.byProvider.values.contains { $0.requests > 0 }
    }

    private var streak: Int {
        var count = 0
        for day in snapshot.days.reversed() {
            if hasActivity(day) { count += 1 }
            else if count > 0 || day.id != snapshot.days.last?.id { break }
        }
        return count
    }

    var body: some View {
        let total = snapshot.historyTotal
        let byCost = total.unpriced == 0
        VStack(alignment: .leading, spacing: 5) {
            PanelAgentHeader(title: text.activityCard, symbol: NotchAgentCard.activity.symbol) {
                if streak > 1 {
                    Label("\(streak)", systemImage: "flame.fill")
                        .labelStyle(PanelAgentInlineLabel())
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.orange)
                        .help(text.streak)
                        .accessibilityLabel(text.streak)
                        .accessibilityValue("\(streak)")
                }
            }
            HStack(alignment: .top, spacing: 10) {
                PanelAgentHeatmap(days: snapshot.days, byCost: byCost, hovered: $hovered)
                    .frame(width: NotchAgentHeatmap.width(height: 54, days: snapshot.days), height: 54)
                figures(total: total, byCost: byCost)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }

    private func figures(total: AgentTotals, byCost: Bool) -> some View {
        let activeDays = snapshot.days.lazy.filter(hasActivity).count
        let busiest = snapshot.days.lazy.filter { $0.total.requests > 0 }
            .max { $0.total.weight(byCost: byCost) < $1.total.weight(byCost: byCost) }
        let pointed = hovered.flatMap { date in snapshot.days.first { $0.start == date } }
        let partial = byCost && total.hasPartialCost
        let amount = value(total, byCost: byCost, partial: partial)
        return VStack(alignment: .leading, spacing: 2) {
            Text(amount)
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityLabel(text.costDescription(amount, partial: partial))
            panelCaption(AgentFormat.span(days: snapshot.days.count, locale: locale)).lineLimit(1)
            Spacer(minLength: 3)
            figure(text.activeDays, "\(activeDays)")
            if let day = pointed ?? busiest {
                let dayPartial = byCost && day.total.hasPartialCost
                let date = day.start.formatted(.dateTime.day().month(.abbreviated).locale(locale))
                figure(pointed == nil ? text.busiestDay : day.start.formatted(.dateTime.weekday(.wide).locale(locale)),
                       date + " · " + value(day.total, byCost: byCost, partial: dayPartial), partial: dayPartial)
            }
        }
    }

    private func figure(_ label: String, _ value: String, partial: Bool = false) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(value)
                .font(.system(size: 10, weight: .medium))
                .monospacedDigit()
                .lineLimit(1)
                .accessibilityLabel(text.costDescription(value, partial: partial))
        }
        .minimumScaleFactor(0.85)
    }

    private func value(_ totals: AgentTotals, byCost: Bool, partial: Bool) -> String {
        byCost ? AgentFormat.cost(totals.cost, partial: partial, locale: locale) : AgentFormat.tokens(totals.tokens.total, locale: locale)
    }
}

// MARK: - Resets

private struct PanelAgentResetsBlock: View {
    let now: Date
    let text: NotchAgentStrings
    var showsDefaultAccount = false
    @ObservedObject private var resets = AgentCodexResetService.shared
    @ObservedObject private var l10n = L10n.shared
    @State private var confirming = false
    @Environment(\.locale) private var locale
    @Environment(\.colorScheme) private var colorScheme

    private var tint: Color { panelAgentTint(.codex, for: colorScheme) }

    /// What a use did stays on the card for a minute.
    private var finished: AgentCodexResetService.Finished? {
        resets.finished.flatMap { now.timeIntervalSince($0.date) < 60 ? $0 : nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            PanelAgentHeader(title: text.resetsCard, symbol: NotchAgentCard.resets.symbol, tint: tint, provider: .codex) {
                if let summary = resets.summary, summary.available > 0 {
                    PanelAgentChip(text: summary.available.formatted(.number.locale(locale)), tint: tint)
                } else if resets.checking {
                    ProgressView().controlSize(.mini)
                }
            }
            if showsDefaultAccount {
                panelCaption("Codex · " + FeatureStrings.codexAccounts(l10n.language).defaultAccount).lineLimit(1)
            }
            content
        }
        .help(text.resetsHelp)
        .onAppear { resets.refreshIfStale() }
        .onChange(of: resets.summary?.available) { _, _ in confirming = false }
    }

    @ViewBuilder private var content: some View {
        if resets.redeeming {
            HStack(spacing: 5) {
                ProgressView().controlSize(.mini)
                line(text.resetting)
            }
        } else if confirming, let summary = resets.summary, summary.available > 0 {
            action(text.resetConfirm, emphasized: true) {
                pill(FeatureStrings.clipboard(l10n.language).cancel, prominent: false) { confirming = false }
                pill(text.confirmReset) {
                    confirming = false
                    resets.redeem()
                }
            }
        } else if let finished {
            if finished.outcome == nil, let summary = resets.summary, summary.available > 0 {
                VStack(alignment: .leading, spacing: 4) {
                    outcome(nil)
                    useButton
                }
            } else {
                outcome(finished.outcome)
            }
        } else if resets.summary == nil, let failure = resets.failure {
            action(message(failure)) {
                pill(FeatureStrings.notchMusicExtras(l10n.language).retry, prominent: false) {
                    resets.refresh(searchingShell: failure == .missing)
                }
            }
        } else if let summary = resets.summary {
            if summary.available > 0 {
                // A reset a day from expiring is worth using soon.
                let soon = summary.nextExpiry.map { $0.timeIntervalSince(now) < 86_400 } ?? false
                action(summary.nextExpiry.map(expiry) ?? "", tint: soon ? .orange : nil) { useButton }
            } else {
                line(text.resetsNone)
            }
        }
    }

    private var useButton: some View {
        pill(text.useReset, symbol: "arrow.counterclockwise") { confirming = true }
    }

    private func action<Buttons: View>(_ message: String, emphasized: Bool = false, tint: Color? = nil,
                                       @ViewBuilder buttons: () -> Buttons) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if !message.isEmpty {
                Text(message)
                    .font(.system(size: 11, weight: emphasized ? .medium : .regular))
                    .foregroundStyle(tint.map { AnyShapeStyle($0) }
                                     ?? (emphasized ? AnyShapeStyle(Color.primary) : AnyShapeStyle(Color.secondary)))
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 6) { buttons() }
        }
    }

    private func expiry(_ date: Date) -> String {
        text.resetsExpiry(date.formatted(.relative(presentation: .named).locale(locale)))
    }

    @ViewBuilder private func outcome(_ outcome: AgentCodexServer.Outcome?) -> some View {
        switch outcome {
        case .reset?:
            line(text.resetDone, symbol: "checkmark.circle.fill", tint: .green)
        case .nothingToReset?:
            line(text.resetNotNeeded, symbol: "info.circle.fill", tint: .secondary)
        case .alreadyRedeemed?:
            line(text.resetTaken, symbol: "info.circle.fill", tint: .secondary)
        case .noCredit?:
            line(text.resetsNone)
        case nil:
            line(text.resetFailed, symbol: "exclamationmark.circle.fill", tint: .orange)
        }
    }

    private func message(_ failure: AgentCodexServer.Failure) -> String {
        switch failure {
        case .missing: return text.resetsNeedCodex
        case .needsSignIn: return text.resetsSignIn
        case .outdated: return text.resetsUpdate
        case .unreachable, .refused: return text.resetsCheckFailed
        }
    }

    private func line(_ message: String, symbol: String? = nil, tint: Color = .secondary) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if let symbol { Image(systemName: symbol).foregroundStyle(tint) }
            Text(message).foregroundStyle(symbol == nil ? AnyShapeStyle(Color.secondary) : AnyShapeStyle(Color.primary))
        }
        .font(.system(size: 11, weight: .medium))
        .lineLimit(2)
        .minimumScaleFactor(0.85)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func pill(_ title: String, symbol: String? = nil, prominent: Bool = true,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                if let symbol { Image(systemName: symbol).imageScale(.small) }
                Text(title).lineLimit(1).minimumScaleFactor(0.8)
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 9)
            .frame(height: 22)
            .background((prominent ? Color.accentColor.opacity(0.16) : PanelSurface.controlFill(for: colorScheme)),
                        in: Capsule(style: .continuous))
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
