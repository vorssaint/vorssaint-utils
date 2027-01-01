// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// The Git page: cards the person picked, gathered across every account it
/// follows, paired across the island.
struct NotchForgeView: View {
    let size: CGSize
    @ObservedObject private var forge = ForgeService.shared
    @ObservedObject private var l10n = L10n.shared
    @Environment(\.notchSettingsPreview) private var preview
    @AppStorage(DefaultsKey.notchForgePeriod) private var period = ForgePeriod.week.rawValue
    @AppStorage(DefaultsKey.notchForgeCardOrder) private var cardOrder = ""
    @AppStorage(DefaultsKey.notchForgeHiddenCards) private var hiddenCards = ""

    private var text: ForgeStrings { FeatureStrings.forge(l10n.language) }
    private var chosen: ForgePeriod { ForgePeriod(rawValue: period) ?? .week }

    private var rows: [[NotchForgeTile]] {
        let hidden = NotchForgeSupport.hiddenCards(stored: hiddenCards)
        let cards = NotchForgeSupport.orderedCards(stored: cardOrder).filter { !hidden.contains($0) }
        return NotchForgeSupport.rows(NotchForgeSupport.tiles(cards: cards, accounts: forge.accounts.map(\.id)),
                                      width: size.width)
    }

    var body: some View {
        Group {
            if forge.accounts.isEmpty {
                NotchEmptyView(symbol: "person.crop.circle.badge.plus", message: text.empty) {
                    NotchPillButton(title: text.signIn, prominent: true) { NotchService.shared.openSettings(showing: .forge) }
                }
            } else if !forge.loaded {
                VStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(text.loading).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if forge.readings.isEmpty, let account = forge.accounts.first,
                      let failure = forge.states[account.id]?.failure {
                NotchEmptyView(symbol: "exclamationmark.triangle", message: ForgeFailureText.message(failure, account: account, text: text)) {
                    HStack(spacing: 6) {
                        NotchPillButton(title: text.refresh) { forge.refresh(force: true) }
                        NotchPillButton(title: l10n.s.menuSettings, prominent: true) { NotchService.shared.openSettings(showing: .forge) }
                    }
                }
            } else if rows.isEmpty {
                NotchEmptyView(symbol: "square.grid.2x2", message: text.noCards)
            } else {
                let rows = rows
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    if NotchForgeSupport.contentHeight(rows) > size.height + 0.5 {
                        ScrollView { grid(rows, now: context.date) }
                            .scrollIndicators(.automatic)
                    } else {
                        grid(rows, now: context.date)
                    }
                }
                .notchBand(leading: {
                    if rows.joined().contains(where: { $0.card.followsPeriod }) { periodMenu }
                }, trailing: { refreshButton })
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .environment(\.locale, l10n.language.formattingLocale())
        .onAppear { forge.pageDidAppear(preview: preview) }
        .onDisappear {
            guard !preview else { return }
            forge.pageDidDisappear()
        }
        .onChange(of: period) { _, value in forge.periodDidChange(ForgePeriod(rawValue: value) ?? .week) }
    }

    private var periodMenu: some View {
        NotchMenuButton(title: text.period(chosen), items: ForgePeriod.allCases.map { option in
            NotchMenuItem(title: text.period(option), checked: option == chosen) { period = option.rawValue }
        }, cornerRadius: 9) {
            NotchBandMenuLabel(title: text.period(chosen))
        }
    }

    @ViewBuilder private var refreshButton: some View {
        if forge.refreshing {
            ProgressView().controlSize(.small).frame(width: 28, height: 28)
        } else {
            NotchIconButton(symbol: "arrow.clockwise", title: text.refresh) { forge.refresh(force: true) }
        }
    }

    private func grid(_ rows: [[NotchForgeTile]], now: Date) -> some View {
        VStack(spacing: NotchForgeSupport.spacing) {
            ForEach(rows, id: \.first?.id) { row in
                HStack(spacing: NotchForgeSupport.spacing) {
                    ForEach(row) { tile in card(tile, now: now) }
                }
                .frame(height: NotchForgeSupport.height(of: row))
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }

    @ViewBuilder private func card(_ tile: NotchForgeTile, now: Date) -> some View {
        let readings = forge.readings
        let multiple = forge.accounts.count > 1
        if tile.card.waitsForHistory, chosen == .all, forge.historyPending {
            NotchForgeWaitingCard(card: tile.card, text: text)
        } else {
            periodCard(tile, readings: readings, multiple: multiple, now: now)
        }
    }

    @ViewBuilder private func periodCard(_ tile: NotchForgeTile, readings: [ForgeAccountData], multiple: Bool,
                                         now: Date) -> some View {
        switch tile.card {
        case .profile:
            if let id = tile.accountID, let account = forge.accounts.first(where: { $0.id == id }) {
                NotchForgeProfileCard(account: account, state: forge.states[id], period: chosen, text: text, now: now)
            }
        case .code:
            NotchForgeCodeCard(totals: ForgeSummary.code(readings, period: chosen, now: now), allTime: chosen == .all,
                               failure: historyFailureText, text: text)
        case .activity:
            NotchForgeActivityCard(counts: ForgeSummary.contributions(readings, period: chosen),
                                   merged: ForgeSummary.merged(readings, period: chosen, now: now),
                                   floor: ForgeSummary.historyMissing(readings, period: chosen), text: text)
        case .notifications:
            NotchForgeNotificationsCard(notifications: ForgeSummary.notifications(readings), accounts: forge.accounts,
                                        text: text, now: now)
        case .pullRequests:
            NotchForgeChangesCard(title: text.pullRequestsCard, symbol: tile.card.symbol,
                                  changes: ForgeSummary.authored(readings), empty: text.noPullRequests,
                                  showsChecks: true, multiple: multiple, text: text)
        case .reviews:
            NotchForgeChangesCard(title: text.reviewsCard, symbol: tile.card.symbol,
                                  changes: ForgeSummary.reviewRequests(readings), empty: text.noReviews,
                                  showsChecks: false, multiple: multiple, text: text)
        case .issues:
            NotchForgeIssuesCard(issues: ForgeSummary.assigned(readings), text: text)
        case .calendar:
            NotchForgeCalendarCard(days: ForgeSummary.calendar(readings), period: chosen,
                                   figures: ForgeSummary.calendarFigures(readings, period: chosen, now: now), text: text)
        case .trend:
            NotchForgeTrendCard(buckets: ForgeSummary.trend(readings, period: chosen, now: now), period: chosen,
                                codePartial: ForgeSummary.code(readings, period: chosen, now: now).partial,
                                contributionsPartial: ForgeSummary.historyMissing(readings, period: chosen),
                                note: chosen == .all ? [text.historyNote, historyFailureText].compactMap { $0 }
                                    .joined(separator: " ") : nil,
                                text: text)
        case .repositories:
            NotchForgeRepositoriesCard(activity: ForgeSummary.repositories(readings, period: chosen, now: now),
                                       owned: readings.flatMap(\.repositories).sorted { $0.stars > $1.stars },
                                       text: text)
        case .languages:
            NotchForgeLanguagesCard(languages: ForgeSummary.languages(readings), text: text)
        }
    }
}

extension NotchForgeView {
    /// Why all time leaves an account's history out, when it does.
    fileprivate var historyFailureText: String? {
        guard chosen == .all, let missing = forge.historyFailure else { return nil }
        return ForgeFailureText.message(missing.failure, account: missing.account, text: text)
    }
}

/// A card that follows the period while all time's history is read.
private struct NotchForgeWaitingCard: View {
    let card: NotchForgeCard
    let text: ForgeStrings

    var body: some View {
        NotchAgentCardChrome {
            VStack(alignment: .leading, spacing: 6) {
                NotchAgentCardHeader(title: text.card(card), symbol: card.symbol)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text(text.historyLoading).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                Spacer(minLength: 0)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// What a failure says, and the host it names.
enum ForgeFailureText {
    static func message(_ failure: ForgeFailure, account: ForgeAccount?, text: ForgeStrings,
                        provider: ForgeProvider? = nil, host: String? = nil) -> String {
        let provider = account?.provider ?? provider ?? .github
        let host = account?.host ?? host ?? provider.defaultHost
        switch failure {
        case .signedOut: return text.failureSignedOut(provider.displayName)
        case .missingCredential:
            if account?.method == .cli, let cli = provider.cli { return text.cliSignedOut(cli.signInCommand) }
            return text.failureMissing
        case .cliMissing: return text.failureCLIMissing(provider.cli?.displayName ?? provider.displayName)
        case .rateLimited: return text.failureRateLimited
        case .unreachable: return text.failureUnreachable(host)
        case .server: return text.failureServer(provider.displayName)
        case .unreadable: return text.failureUnreadable(host)
        case .noClientID: return text.failureNoClientID
        case .denied: return text.failureDenied
        case .expired: return text.failureExpired
        case .keychain: return text.failureKeychain
        }
    }
}

// MARK: Profile

private struct NotchForgeProfileCard: View {
    let account: ForgeAccount
    let state: ForgeService.AccountState?
    let period: ForgePeriod
    let text: ForgeStrings
    let now: Date
    @Environment(\.locale) private var locale

    var body: some View {
        let data = state?.data
        let streak = ForgeSummary.streak(data?.calendar ?? [], today: ForgeDay.key(now))
        NotchAgentCardChrome {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    ForgeAvatar(url: account.avatarURL, size: 17)
                    Text(account.name ?? account.login)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)
                    if account.name != nil {
                        Text("@" + account.login).font(.system(size: 9.5)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if streak.current > 1 {
                        Label("\(streak.current)", systemImage: "flame.fill")
                            .labelStyle(ForgeInlineLabel())
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.orange)
                            .help(text.currentStreak)
                            .accessibilityLabel(text.currentStreak)
                            .accessibilityValue("\(streak.current)")
                    }
                    ForgeMark(provider: account.provider, size: 10)
                }
                .frame(height: 17)
                .contentShape(Rectangle())
                .onTapGesture { NSWorkspace.shared.open(account.profileURL) }
                .help(text.openOn(account.host))
                if let failure = state?.failure, data == nil || failure.needsSignIn {
                    Text(ForgeFailureText.message(failure, account: account, text: text))
                        .font(.system(size: 10)).foregroundStyle(.orange).lineLimit(2)
                    Spacer(minLength: 0)
                    if failure.needsSignIn {
                        Button(text.signIn) { NotchService.shared.openSettings(showing: .forge) }
                            .buttonStyle(.plain)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(account.provider.tint)
                    }
                } else if let data {
                    let reading = [withHistory(data)]
                    let floor = ForgeSummary.historyMissing(reading, period: period) ? "≥ " : ""
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(floor + ForgeFormat.count(ForgeSummary.contributions(reading, period: period).total,
                                                       locale: locale))
                            .font(.system(size: 20, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text(text.contributionsIn(period))
                            .font(.system(size: 9.5)).foregroundStyle(.secondary).lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Spacer(minLength: 0)
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 10) {
                        figure("person.2", data.profile.followers, text.followers)
                        figure("star", data.profile.stars, text.stars)
                        figure("folder", data.profile.repositories, text.repositoriesCard)
                        Spacer(minLength: 0)
                    }
                } else {
                    Spacer(minLength: 0)
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity)
                    Spacer(minLength: 0)
                }
            }
        }
    }

    /// All time adds the history the service keeps beside the reading.
    private func withHistory(_ data: ForgeAccountData) -> ForgeAccountData {
        var reading = data
        reading.history = state?.history
        return reading
    }

    private func figure(_ symbol: String, _ value: Int, _ label: String) -> some View {
        Label(ForgeFormat.count(value, locale: locale), systemImage: symbol)
            .labelStyle(ForgeInlineLabel())
            .font(.system(size: 10, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .help(label)
            .accessibilityLabel(label)
            .accessibilityValue("\(value)")
    }
}

/// A glyph and its words, closer together than a stock label.
private struct ForgeInlineLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

// MARK: Code

/// Lines the account's commits changed over the period: the figure a
/// developer means by "code written".
private struct NotchForgeCodeCard: View {
    let totals: ForgeCodeTotals
    var allTime = false
    /// Why an account's history is missing from all time.
    var failure: String? = nil
    let text: ForgeStrings
    @Environment(\.locale) private var locale

    private var help: String {
        var parts = [text.linesNote]
        if allTime { parts.append(text.historyNote) }
        if totals.partial { parts.append(text.partialNote) }
        if let failure { parts.append(failure) }
        return parts.joined(separator: " ")
    }

    var body: some View {
        let floor = totals.partial ? "≥ " : ""
        NotchAgentCardChrome {
            VStack(alignment: .leading, spacing: 5) {
                NotchAgentCardHeader(title: text.codeCard, symbol: NotchForgeCard.code.symbol)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(floor + ForgeFormat.added(totals.additions, locale: locale))
                        .foregroundStyle(ForgePalette.added)
                    Text(ForgeFormat.removed(totals.deletions, locale: locale))
                        .foregroundStyle(ForgePalette.removed)
                    Spacer(minLength: 0)
                }
                .font(.system(size: 20, weight: .medium, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .contentTransition(.numericText())
                .accessibilityElement(children: .combine)
                ForgeChangeBar(additions: totals.additions, deletions: totals.deletions)
                Text([text.commits(floor + ForgeFormat.count(totals.commits, locale: locale)),
                      totals.filesCounted ? text.files(ForgeFormat.count(totals.files, locale: locale)) : nil,
                      text.repositories(ForgeFormat.count(totals.repositories, locale: locale))]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .help(help)
    }
}

// MARK: Activity

private struct NotchForgeActivityCard: View {
    let counts: ForgeContributionCounts
    let merged: Int
    /// All time without an account's history counts only its last year.
    var floor = false
    let text: ForgeStrings
    @Environment(\.locale) private var locale

    var body: some View {
        NotchAgentCardChrome {
            VStack(alignment: .leading, spacing: 6) {
                NotchAgentCardHeader(title: text.activityCard, symbol: NotchForgeCard.activity.symbol) {
                    ForgeChip(text: (floor ? "≥ " : "") + ForgeFormat.count(counts.total, locale: locale),
                              tint: ForgePalette.added)
                        .help(text.contributions(ForgeFormat.count(counts.total, locale: locale)))
                }
                Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 5) {
                    GridRow {
                        figure(text.commitsLabel, counts.commits)
                        figure(text.pullRequestsCard, counts.pullRequests)
                        figure(text.merged, merged)
                    }
                    GridRow {
                        figure(text.reviews, counts.reviews)
                        figure(text.issuesCard, counts.issues)
                        figure(text.privateLabel, counts.restricted)
                    }
                }
            }
        }
    }

    private func figure(_ label: String, _ value: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(ForgeFormat.count(value, locale: locale))
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(label).font(.system(size: 8.5)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: Lists

private struct NotchForgeChangesCard: View {
    let title: String
    let symbol: String
    let changes: [ForgeChangeRequest]
    let empty: String
    let showsChecks: Bool
    let multiple: Bool
    let text: ForgeStrings

    var body: some View {
        NotchAgentCardChrome {
            VStack(alignment: .leading, spacing: 5) {
                NotchAgentCardHeader(title: title, symbol: symbol) {
                    if !changes.isEmpty { ForgeChip(text: "\(changes.count)") }
                }
                if changes.isEmpty {
                    Text(empty).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(2)
                } else {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(changes.prefix(NotchForgeSupport.listRows)) { row($0) }
                    }
                }
            }
        }
    }

    private func row(_ change: ForgeChangeRequest) -> some View {
        ForgeRowButton(help: help(change), action: { NSWorkspace.shared.open(change.url) }) {
            HStack(spacing: 5) {
                if showsChecks { ForgeChecksGlyph(checks: change.checks) }
                else { Image(systemName: "arrow.triangle.pull").font(.system(size: 9)).foregroundStyle(.secondary) }
                Text(change.title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(change.draft ? 0.55 : 0.9))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                switch change.review {
                case .approved:
                    Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(ForgePalette.added)
                case .changesRequested:
                    Image(systemName: "exclamationmark.bubble").font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.orange)
                default: EmptyView()
                }
                Text(ForgeFormat.shortName(change.repository) + " #\(change.number)")
                    .font(.system(size: 9.5))
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .layoutPriority(-1)
            }
        }
    }

    private func help(_ change: ForgeChangeRequest) -> String {
        var parts = ["\(change.repository) #\(change.number)", change.title]
        if change.draft { parts.append(text.draft) }
        switch change.checks {
        case .passing: parts.append(text.checksPassed)
        case .failing: parts.append(text.checksFailed)
        case .running: parts.append(text.checksRunning)
        case .none: break
        }
        switch change.review {
        case .approved: parts.append(text.approved)
        case .changesRequested: parts.append(text.changesRequested)
        default: break
        }
        if change.additions + change.deletions > 0 {
            parts.append(ForgeFormat.added(change.additions) + " " + ForgeFormat.removed(change.deletions))
        }
        return parts.joined(separator: " · ")
    }
}

private struct NotchForgeIssuesCard: View {
    let issues: [ForgeIssue]
    let text: ForgeStrings

    var body: some View {
        NotchAgentCardChrome {
            VStack(alignment: .leading, spacing: 5) {
                NotchAgentCardHeader(title: text.issuesCard, symbol: NotchForgeCard.issues.symbol) {
                    if !issues.isEmpty { ForgeChip(text: "\(issues.count)") }
                }
                if issues.isEmpty {
                    Text(text.noIssues).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(2)
                } else {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(issues.prefix(NotchForgeSupport.listRows)) { issue in
                            ForgeRowButton(help: "\(issue.repository) #\(issue.number) · \(issue.title)",
                                           action: { NSWorkspace.shared.open(issue.url) }) {
                                HStack(spacing: 5) {
                                    Image(systemName: "smallcircle.filled.circle")
                                        .font(.system(size: 9)).foregroundStyle(ForgePalette.added)
                                    Text(issue.title).font(.system(size: 10.5, weight: .medium)).lineLimit(1)
                                    Spacer(minLength: 4)
                                    Text(ForgeFormat.shortName(issue.repository) + " #\(issue.number)")
                                        .font(.system(size: 9.5)).monospacedDigit().foregroundStyle(.tertiary)
                                        .lineLimit(1).layoutPriority(-1)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct NotchForgeNotificationsCard: View {
    let notifications: [ForgeNotification]?
    let accounts: [ForgeAccount]
    let text: ForgeStrings
    let now: Date
    @Environment(\.locale) private var locale

    var body: some View {
        NotchAgentCardChrome {
            VStack(alignment: .leading, spacing: 5) {
                NotchAgentCardHeader(title: text.notificationsCard, symbol: NotchForgeCard.notifications.symbol,
                                     tint: notifications?.isEmpty == false ? .orange : .secondary) {
                    if let notifications, !notifications.isEmpty {
                        HStack(spacing: 4) {
                            ForgeChip(text: notifications.count >= 30 ? "30+" : "\(notifications.count)", tint: .orange)
                            Button { ForgeService.shared.markAllRead() } label: {
                                Image(systemName: "envelope.open").font(.system(size: 10))
                            }
                            .buttonStyle(.plain)
                            .help(text.markAllRead)
                            .accessibilityLabel(text.markAllRead)
                        }
                    } else if let account = accounts.first {
                        Button { NSWorkspace.shared.open(account.provider.notificationsURL(host: account.host)) } label: {
                            Image(systemName: "arrow.up.forward").font(.system(size: 9.5))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help(text.openOn(account.host))
                    }
                }
                if let notifications {
                    if notifications.isEmpty {
                        Label(text.noNotifications, systemImage: "checkmark.circle")
                            .font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
                    } else {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(notifications.prefix(NotchForgeSupport.listRows)) { row($0) }
                        }
                    }
                } else {
                    Text(text.notificationsUnavailable)
                        .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func row(_ notification: ForgeNotification) -> some View {
        ForgeRowButton(help: notification.repository + " · " + notification.title,
                       action: { ForgeService.shared.open(notification) }) {
            HStack(spacing: 5) {
                Image(systemName: notification.kind.symbol)
                    .font(.system(size: 9)).foregroundStyle(.secondary).frame(width: 12)
                Text(notification.title).font(.system(size: 10.5, weight: .medium)).lineLimit(1)
                Spacer(minLength: 4)
                Text(min(notification.updated, now).formatted(.relative(presentation: .numeric, unitsStyle: .narrow)
                    .locale(locale)))
                    .font(.system(size: 9.5)).monospacedDigit().foregroundStyle(.tertiary).lineLimit(1)
                    .layoutPriority(-1)
            }
        }
    }
}

// MARK: Charts

/// The last year's calendar, the period's days lit, beside the period's figures.
private struct NotchForgeCalendarCard: View {
    let days: [ForgeContributionDay]
    let period: ForgePeriod
    let figures: ForgeCalendarFigures
    let text: ForgeStrings
    @State private var hovered: String?
    @Environment(\.locale) private var locale

    var body: some View {
        NotchAgentCardChrome {
            VStack(alignment: .leading, spacing: 6) {
                NotchAgentCardHeader(title: text.calendarCard, symbol: NotchForgeCard.calendar.symbol) {
                    if figures.current > 1 {
                        Label("\(figures.current)", systemImage: "flame.fill")
                            .labelStyle(ForgeInlineLabel())
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.orange)
                            .help(text.currentStreak)
                    }
                }
                GeometryReader { proxy in
                    let weeks = NotchForgeSupport.calendarWeeks(width: proxy.size.width, height: proxy.size.height)
                    HStack(alignment: .top, spacing: 14) {
                        summary
                            .frame(width: 136, alignment: .topLeading)
                        ForgeCalendarGrid(days: days, weeks: weeks, first: figures.first, hovered: $hovered)
                    }
                }
            }
        }
    }

    private var summary: some View {
        let pointed = hovered.flatMap { key in days.first { $0.day == key } }
        return VStack(alignment: .leading, spacing: 2) {
            Text((figures.floor ? "≥ " : "") + ForgeFormat.count(figures.total, locale: locale))
                .font(.system(size: 17, weight: .medium, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .contentTransition(.numericText())
            Text(text.contributionsIn(period)).font(.system(size: 9.5)).foregroundStyle(.secondary).lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 3)
            figure(text.currentStreak, "\(figures.current)")
            figure(text.longestStreak, "\(figures.longest)")
            if let day = pointed ?? figures.busiest {
                figure(pointed == nil ? text.busiestDay : date(day.day, weekday: true),
                       (pointed == nil ? date(day.day, weekday: false) + " · " : "") + "\(day.count)")
            }
        }
    }

    private func date(_ key: String, weekday: Bool) -> String {
        guard let date = ForgeDay.date(key) else { return key }
        return weekday ? date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(locale))
            : date.formatted(.dateTime.day().month(.abbreviated).locale(locale))
    }

    private func figure(_ label: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text(label).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 4)
            Text(value).monospacedDigit().lineLimit(1)
        }
        .font(.system(size: 10, weight: .medium))
        .minimumScaleFactor(0.85)
    }
}

private struct NotchForgeTrendCard: View {
    let buckets: [ForgeBucket]
    let period: ForgePeriod
    /// Commits and lines are a floor over the period.
    var codePartial = false
    var contributionsPartial = false
    /// Where all time's figures come from, and what they leave out.
    var note: String? = nil
    let text: ForgeStrings
    @AppStorage(DefaultsKey.notchForgeTrendMetric) private var metricValue = ForgeTrendMetric.contributions.rawValue
    @State private var hovered: Date?
    @Environment(\.locale) private var locale

    private var metric: Binding<ForgeTrendMetric> {
        Binding(get: { ForgeTrendMetric(rawValue: metricValue) ?? .contributions },
                set: { metricValue = $0.rawValue })
    }

    private var shown: ForgeTrendMetric { metric.wrappedValue.shown(for: period) }

    private func value(_ bucket: ForgeBucket) -> Int {
        shown == .contributions ? bucket.contributions : bucket.commits
    }

    private var floor: String {
        (shown == .contributions ? contributionsPartial : codePartial) ? "≥ " : ""
    }

    var body: some View {
        NotchAgentCardChrome {
            VStack(alignment: .leading, spacing: 6) {
                NotchAgentCardHeader(title: text.trendCard, symbol: NotchForgeCard.trend.symbol) {
                    HStack(spacing: 8) {
                        ForgeSegments(options: ForgeTrendMetric.allCases, selection: metric, title: text.metric)
                            .accessibilityLabel(text.trendCard)
                        Spacer(minLength: 0)
                        Text(caption)
                            .font(.system(size: 9.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .layoutPriority(-1)
                    }
                }
                Group {
                    if shown == .lines {
                        ForgeLineBars(buckets: buckets, hovered: $hovered)
                    } else {
                        ForgeBars(buckets: buckets, value: value, hovered: $hovered)
                    }
                }
                .help(note ?? "")
                axis
            }
        }
    }

    private func lines(_ additions: Int, _ deletions: Int) -> String {
        ForgeFormat.added(additions, locale: locale) + " " + ForgeFormat.removed(deletions, locale: locale)
    }

    private var caption: String {
        let count = { (value: Int) in ForgeFormat.count(value, locale: locale) }
        if let hovered, let bucket = buckets.first(where: { $0.start == hovered }) {
            var parts = [label(bucket, long: true)]
            switch shown {
            case .contributions: parts.append(text.contributions(count(bucket.contributions)))
            case .commits: parts.append(text.commits(count(bucket.commits)))
            case .lines: parts.append(lines(bucket.additions, bucket.deletions))
            }
            if shown == .lines {
                if bucket.commits > 0 { parts.append(text.commits(count(bucket.commits))) }
            } else if bucket.additions + bucket.deletions > 0 {
                parts.append(lines(bucket.additions, bucket.deletions))
            }
            return parts.joined(separator: " · ")
        }
        let total: String
        switch shown {
        case .contributions: total = text.contributions(floor + count(buckets.reduce(0) { $0 + $1.contributions }))
        case .commits: total = text.commits(floor + count(buckets.reduce(0) { $0 + $1.commits }))
        case .lines: total = floor + lines(buckets.reduce(0) { $0 + $1.additions }, buckets.reduce(0) { $0 + $1.deletions })
        }
        return text.period(period) + " · " + total
    }

    private func label(_ bucket: ForgeBucket, long: Bool) -> String {
        let date = bucket.start
        switch bucket.span {
        case .hour: return date.formatted(.dateTime.hour().locale(locale))
        case .year: return date.formatted(.dateTime.year().locale(locale))
        case .month:
            return long ? date.formatted(.dateTime.month(.wide).year().locale(locale))
                : date.formatted(.dateTime.month(.abbreviated).year(.twoDigits).locale(locale))
        default:
            if period == .week && !long { return date.formatted(.dateTime.weekday(.narrow).locale(locale)) }
            return date.formatted(.dateTime.day().month(.abbreviated).locale(locale))
        }
    }

    /// Every bar a letter over a week; the ends and the middle otherwise.
    private var axis: some View {
        let marks: [Int] = period == .week ? Array(buckets.indices)
            : buckets.isEmpty ? [] : Array(Set([0, buckets.count / 2, buckets.count - 1])).sorted()
        return HStack(spacing: 0) {
            if period == .week {
                ForEach(marks, id: \.self) { index in
                    Text(label(buckets[index], long: false)).frame(maxWidth: .infinity)
                }
            } else {
                ForEach(Array(marks.enumerated()), id: \.offset) { position, index in
                    if position > 0 { Spacer(minLength: 4) }
                    Text(label(buckets[index], long: false))
                }
            }
        }
        .font(.system(size: 8.5, weight: .medium))
        .foregroundStyle(.tertiary)
        .lineLimit(1)
        .frame(height: 10)
    }
}

// MARK: Repositories and languages

private struct NotchForgeRepositoriesCard: View {
    let activity: [ForgeRepositoryActivity]
    let owned: [ForgeRepository]
    let text: ForgeStrings
    @Environment(\.locale) private var locale

    var body: some View {
        NotchAgentCardChrome {
            VStack(alignment: .leading, spacing: 6) {
                NotchAgentCardHeader(title: text.repositoriesCard, symbol: NotchForgeCard.repositories.symbol)
                if !activity.isEmpty {
                    let shown = Array(activity.prefix(3))
                    let peak = Double(max(1, shown.map(\.commits).max() ?? 1))
                    VStack(spacing: 5) {
                        ForEach(shown) { repository in
                            row(ForgeFormat.shortName(repository.name), weight: Double(repository.commits) / peak,
                                value: text.commits(ForgeFormat.count(repository.commits, locale: locale)),
                                help: repository.name + " · " + ForgeFormat.added(repository.additions, locale: locale)
                                    + " " + ForgeFormat.removed(repository.deletions, locale: locale))
                        }
                    }
                } else if !owned.isEmpty {
                    let shown = Array(owned.prefix(3))
                    let peak = Double(max(1, shown.map(\.stars).max() ?? 1))
                    VStack(spacing: 5) {
                        ForEach(shown) { repository in
                            row(ForgeFormat.shortName(repository.name), weight: Double(repository.stars) / peak,
                                value: "★ " + ForgeFormat.count(repository.stars, locale: locale), help: repository.name,
                                url: repository.url)
                        }
                    }
                } else {
                    Text(text.noCommits).font(.system(size: 10.5)).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func row(_ name: String, weight: Double, value: String, help: String, url: URL? = nil) -> some View {
        HStack(spacing: 6) {
            Text(name)
                .font(.system(size: 10.5, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            Capsule(style: .continuous)
                .fill(ForgePalette.added.opacity(0.85))
                .frame(width: max(3, 40 * weight), height: 4)
                .frame(width: 40, alignment: .leading)
            Text(value)
                .font(.system(size: 10, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(minWidth: 54, alignment: .trailing)
        }
        .frame(height: 14)
        .contentShape(Rectangle())
        .onTapGesture { if let url { NSWorkspace.shared.open(url) } }
        .help(help)
        .accessibilityElement(children: .combine)
    }
}

private struct NotchForgeLanguagesCard: View {
    let languages: [ForgeLanguage]
    let text: ForgeStrings
    @Environment(\.locale) private var locale

    var body: some View {
        let total = Double(max(1, languages.reduce(0) { $0 + $1.size }))
        NotchAgentCardChrome {
            VStack(alignment: .leading, spacing: 6) {
                NotchAgentCardHeader(title: text.languagesCard, symbol: NotchForgeCard.languages.symbol)
                if languages.isEmpty {
                    Text(text.noLanguages).font(.system(size: 10.5)).foregroundStyle(.secondary)
                } else {
                    // The whole mix in one bar, the leaders named beneath it.
                    GeometryReader { proxy in
                        HStack(spacing: 1.5) {
                            ForEach(languages.prefix(8)) { language in
                                Rectangle().fill(ForgePalette.language(language.color))
                                    .frame(width: max(2, proxy.size.width * Double(language.size) / total))
                            }
                            Spacer(minLength: 0)
                        }
                        .clipShape(Capsule(style: .continuous))
                    }
                    .frame(height: 5)
                    .accessibilityHidden(true)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], alignment: .leading,
                              spacing: 3) {
                        ForEach(languages.prefix(4)) { language in
                            HStack(spacing: 4) {
                                Circle().fill(ForgePalette.language(language.color)).frame(width: 6, height: 6)
                                Text(language.name).font(.system(size: 10, weight: .medium)).lineLimit(1)
                                Spacer(minLength: 2)
                                Text((Double(language.size) / total).formatted(.percent.precision(.fractionLength(0))
                                    .locale(locale)))
                                    .font(.system(size: 9.5)).monospacedDigit().foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
    }
}
