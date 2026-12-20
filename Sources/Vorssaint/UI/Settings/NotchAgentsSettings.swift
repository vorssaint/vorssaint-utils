// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// The AI page's options, under its row in the Dynamic Island settings.
struct NotchAgentsSettingsControls: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var usage = AgentUsageService.shared
    @AppStorage(DefaultsKey.notchAgentsClaude) private var claude = true
    @AppStorage(DefaultsKey.notchAgentsClaudeProfile) private var claudeProfile = ""
    @AppStorage(DefaultsKey.notchAgentsCodex) private var codex = true
    @AppStorage(DefaultsKey.notchAgentsOpenCode) private var opencode = true
    @AppStorage(DefaultsKey.notchAgentsCopilot) private var copilot = true
    @AppStorage(DefaultsKey.notchAgentsCursor) private var cursor = true
    @AppStorage(DefaultsKey.notchAgentsAntigravity) private var antigravity = true
    @AppStorage(DefaultsKey.notchAgentsCardOrder) private var cardOrder = ""
    @AppStorage(DefaultsKey.notchAgentsHiddenCards) private var hiddenCards = ""
    @AppStorage(DefaultsKey.notchAgentsLimitDisplay) private var limitDisplay = NotchAgentLimitDisplay.remaining.rawValue
    @AppStorage(DefaultsKey.notchAgentsLimitFocus) private var limitFocus = NotchAgentLimitFocus.mostUsed.rawValue
    @AppStorage(DefaultsKey.notchAgentsLiveActivity) private var liveActivity = true
    @AppStorage(DefaultsKey.notchAgentsReadout) private var readout = NotchAgentReadout.elapsed.rawValue
    @AppStorage(DefaultsKey.notchAgentsFinishAlert) private var finishAlert = true
    @AppStorage(DefaultsKey.notchAgentsFinishMinimum) private var finishMinimum = NotchAgentSupport.defaultFinishMinimum
    @AppStorage(DefaultsKey.notchAgentsLimitAlert) private var limitAlert = true
    @AppStorage(DefaultsKey.notchAgentsLimitThreshold) private var limitThreshold = NotchAgentSupport.defaultLimitThreshold
    @AppStorage(DefaultsKey.notchAgentsDailyBudget) private var dailyBudget = 0.0
    @AppStorage(DefaultsKey.notchAgentsPriceUpdates) private var priceUpdates = true
    @State private var dragging: NotchAgentCard?
    @State private var roots: [AgentProvider: Bool] = [:]
    @State private var rootsReadID = UUID()
    @State private var claudeApp: URL?
    @State private var antigravityApp: URL?
    /// Read from the file while the section is off and the service is idle.
    @State private var claudeAppFileCheck: Date?
    @State private var claudeAppReadID = UUID()

    private var text: NotchAgentStrings { FeatureStrings.notchAgents(l10n.language) }
    private var locale: Locale { l10n.language.formattingLocale() }

    private var orderedCards: [NotchAgentCard] {
        let stored = cardOrder.split(separator: ",").compactMap { NotchAgentCard(rawValue: String($0)) }
        var seen = Set<NotchAgentCard>()
        return (stored + NotchAgentCard.allCases).filter { seen.insert($0).inserted }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(text.settingsDescription)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            providerRow(.claude, isOn: $claude)
            providerRow(.codex, isOn: $codex)
            providerRow(.opencode, isOn: $opencode)
            providerRow(.copilot, isOn: $copilot)
            providerRow(.cursor, isOn: $cursor)
            providerRow(.antigravity, isOn: $antigravity)
            if claude { ClaudeAccountSettings() }
            if codex { CodexAccountsSettings() }

            Divider()
            Text(text.cardsTitle).font(.subheadline.weight(.medium))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], spacing: 8) {
                ForEach(orderedCards) { card in
                    PanelReorderableItem(item: card,
                                         order: Binding(get: { orderedCards },
                                                        set: { cardOrder = $0.map(\.rawValue).joined(separator: ",") }),
                                         dragging: $dragging) {
                        NotchEditorItem(symbol: card.symbol, title: text.card(card), included: cardBinding(card)) {
                            cardBinding(card).wrappedValue.toggle()
                        }
                        .accessibilityAction(named: FeatureStrings.clipboard(l10n.language).moveUp) { moveCard(card, by: -1) }
                        .accessibilityAction(named: FeatureStrings.clipboard(l10n.language).moveDown) { moveCard(card, by: 1) }
                    }
                }
            }
            Text(text.cardsHint).font(.caption).foregroundStyle(.secondary)
            // The card that makes Codex ask the default account, said where it is chosen.
            if codex, cardBinding(.resets).wrappedValue {
                Text(text.resetsHelp).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            SettingsChoiceRow(symbol: NotchAgentCard.limits.symbol, title: text.limitsAs, selection: $limitDisplay) {
                Text(text.remaining).tag(NotchAgentLimitDisplay.remaining.rawValue)
                Text(text.used).tag(NotchAgentLimitDisplay.used.rawValue)
            }
            // The resting island shows this allowance whatever the live
            // reading, and the live reading uses it when it shows a limit.
            SettingsMenuRow(symbol: "rectangle.topthird.inset.filled", title: text.limitFocus, selection: $limitFocus) {
                ForEach(NotchAgentLimitFocus.allCases) { focus in
                    Text(text.limitFocus(focus)).tag(focus.rawValue)
                }
            }

            Divider()
            Text(text.liveTitle).font(.subheadline.weight(.medium))
            switchRow("waveform.path.ecg", text.liveActivity, isOn: $liveActivity)
            if liveActivity {
                SettingsMenuRow(symbol: "camera.metering.center.weighted", title: text.readout, selection: $readout) {
                    ForEach(NotchAgentReadout.allCases) { option in
                        Text(text.readout(option)).tag(option.rawValue)
                    }
                }
                .padding(.leading, settingsRowTextInset)
                NotchAgentStripSample(readout: NotchAgentReadout(rawValue: readout) ?? .elapsed,
                                      display: NotchAgentLimitDisplay(rawValue: limitDisplay) ?? .remaining,
                                      focus: NotchAgentLimitFocus(rawValue: limitFocus) ?? .mostUsed,
                                      provider: claude ? .claude : codex ? .codex : opencode ? .opencode
                                        : copilot ? .copilot : cursor ? .cursor : .antigravity)
                    .padding(.leading, settingsRowTextInset)
            }

            Divider()
            Text(text.alerts).font(.subheadline.weight(.medium))
            switchRow("checkmark.circle", text.finishAlert, isOn: $finishAlert)
            if finishAlert {
                SettingsMenuRow(symbol: "timer", title: text.finishAfter, selection: $finishMinimum) {
                    ForEach(NotchAgentSupport.finishMinimums, id: \.self) { seconds in
                        Text(seconds == 0 ? text.anyLength : AgentFormat.duration(seconds, locale: locale, style: .short))
                            .tag(seconds)
                    }
                }
                .padding(.leading, settingsRowTextInset)
            }
            switchRow("exclamationmark.triangle", text.limitAlert, isOn: $limitAlert)
            if limitAlert {
                SettingsMenuRow(symbol: "gauge.with.dots.needle.67percent", title: text.limitAt, selection: $limitThreshold) {
                    ForEach(NotchAgentSupport.limitThresholds, id: \.self) { value in
                        Text(text.usedShare(AgentFormat.percent(value / 100))).tag(value)
                    }
                }
                .padding(.leading, settingsRowTextInset)
            }
            SettingsMenuRow(symbol: "dollarsign.circle", title: text.budget, selection: $dailyBudget) {
                ForEach(NotchAgentSupport.budgets, id: \.self) { value in
                    Text(value == 0 ? text.off : AgentFormat.cost(value)).tag(value)
                }
            }
            Text(text.valueNote).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            SettingsRow(symbol: "arrow.triangle.2.circlepath", title: text.priceUpdates, caption: priceCaption) {
                Toggle(text.priceUpdates, isOn: $priceUpdates).labelsHidden().toggleStyle(.switch)
            }

            if claude {
                Divider()
                Text(text.claudeLimitsTitle).font(.subheadline.weight(.medium))
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    claudeLimitsStatus(now: context.date)
                }
                if usage.claudeAccountChecking { ProgressView().controlSize(.small) }
                if claudeProfile.isEmpty {
                    Text(text.claudeLimitsPrivacy).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if antigravity {
                Divider()
                Text(text.antigravityLimitsTitle).font(.subheadline.weight(.medium))
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    antigravityLimitsStatus(now: context.date)
                }
                if usage.antigravityAccountChecking {
                    ProgressView().controlSize(.small)
                        .accessibilityHidden(usage.snapshot.limits[.antigravity] == nil && usage.antigravityAccountFailure == nil)
                        .accessibilityLabel(text.loading)
                }
                Text(text.antigravityLimitsPrivacy).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch)
        .onAppear {
            findRoots()
            // An agent turned off is not read at all, not even for its status.
            if antigravity { findAntigravityApp() }
        }
        .onChange(of: [claude, claudeProfile.isEmpty, usage.snapshot.loaded], initial: true) { _, _ in
            findClaudeApp()
        }
        .onChange(of: antigravity) { _, on in if on { findAntigravityApp() } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if claude && !claudeProfile.isEmpty { findRoots() }
            if !usage.snapshot.loaded { findClaudeApp() }
        }
        .onChange(of: claudeProfile) { _, _ in
            findRoots()
            NotchService.shared.syncWithPreferences()
        }
        // Cards and agents set the page's height, and the live reading the
        // closed island's width, which the island follows.
        .onChange(of: [cardOrder, hiddenCards, String(claude), String(codex), String(opencode), String(copilot),
                       String(cursor), String(antigravity), String(liveActivity), readout, limitDisplay, limitFocus]) { _, _ in
            NotchService.shared.syncWithPreferences()
        }
    }

    private var priceCaption: String {
        guard let day = usage.pricesUpdated else { return text.priceUpdatesHint }
        return text.priceUpdatesHint + " " + text.pricesFrom(AgentFormat.day(day, locale: locale))
    }

    /// Where Claude's plan limits stand, and the one step that brings them
    /// here when they are missing or old. Without a recent reading from
    /// Claude Code, why its last check failed shows beneath.
    @ViewBuilder private func claudeLimitsStatus(now: Date) -> some View {
        let account = usage.snapshot.limits[.claude].flatMap { $0.source == .account ? $0.observedAt : nil }
        let checked = account ?? (usage.snapshot.loaded ? usage.claudeAppChecked : claudeAppFileCheck)
        let failure = account.map { now.timeIntervalSince($0) < AgentClaudeAppUsage.freshness } == true ? nil
            : usage.claudeAccountFailure.map { text.claudeCode($0) }
        HStack(alignment: .top, spacing: 10) {
            if let account {
                Image(systemName: now.timeIntervalSince(account) < AgentClaudeAppUsage.freshness
                      ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .foregroundStyle(now.timeIntervalSince(account) < AgentClaudeAppUsage.freshness ? .green : .orange)
                explained(failure) { Text("Claude Code · " + text.updated(relative(account, now: now))) }
                Spacer(minLength: 0)
            } else if !claudeProfile.isEmpty {
                Image(systemName: "info.circle.fill").foregroundStyle(.secondary)
                Text(failure ?? FeatureStrings.claudeAccount(l10n.language).noLimits)
                Spacer(minLength: 0)
            } else if let checked, now.timeIntervalSince(checked) < AgentClaudeAppUsage.freshness {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                explained(failure) { Text(text.claudeLimitsCurrent(relative(checked, now: now))) }
                Spacer(minLength: 0)
            } else if claudeApp == nil, checked == nil {
                Image(systemName: "info.circle.fill").foregroundStyle(.secondary)
                explained(failure) { Text(text.claudeLimitsNoApp) }
                Spacer(minLength: 8)
                Button(text.getClaude) { NSWorkspace.shared.open(AgentClaudeAppUsage.downloadURL) }
            } else {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                explained(failure) {
                    if let checked { Text(text.claudeLimitsStale(relative(checked, now: now))) }
                    Text(text.claudeLimitsMenuBar)
                }
                Spacer(minLength: 8)
                if let claudeApp {
                    Button(text.openClaude) {
                        NSWorkspace.shared.openApplication(at: claudeApp, configuration: NSWorkspace.OpenConfiguration())
                    }
                }
            }
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func antigravityLimitsStatus(now: Date) -> some View {
        let account = usage.snapshot.limits[.antigravity]?.observedAt
        let fresh = account.map { now.timeIntervalSince($0) < AgentAntigravityServer.backgroundFreshness * 2 } == true
        let failure = fresh ? nil : usage.antigravityAccountFailure.map { text.antigravity($0) }
        let checkLabel = FeatureStrings.codexAccounts(l10n.language).check
        HStack(alignment: .top, spacing: 10) {
            if let account {
                Image(systemName: fresh ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .foregroundStyle(fresh ? .green : .orange)
                    .accessibilityHidden(true)
                explained(failure) { Text("Antigravity · " + text.updated(relative(account, now: now))) }
                if !fresh || failure != nil, !usage.antigravityAccountChecking {
                    Spacer(minLength: 8)
                    Button(checkLabel) { usage.checkAntigravityAccount() }
                        .accessibilityLabel(text.antigravityLimitsTitle + " · " + checkLabel)
                } else {
                    Spacer(minLength: 0)
                }
            } else if let failure {
                Image(systemName: usage.antigravityAccountFailure == .missing ? "info.circle.fill" : "exclamationmark.circle.fill")
                    .foregroundStyle(usage.antigravityAccountFailure == .missing ? Color.secondary : Color.orange)
                    .accessibilityHidden(true)
                Text(failure)
                Spacer(minLength: 8)
                if let antigravityApp, usage.antigravityAccountFailure == .needsSignIn {
                    Button(text.openAntigravity) {
                        NSWorkspace.shared.openApplication(at: antigravityApp, configuration: NSWorkspace.OpenConfiguration())
                    }
                }
                if !usage.antigravityAccountChecking {
                    Button(checkLabel) { usage.checkAntigravityAccount() }
                        .accessibilityLabel(text.antigravityLimitsTitle + " · " + checkLabel)
                }
            } else {
                Image(systemName: "info.circle.fill")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(usage.antigravityAccountChecking ? text.loading : FeatureStrings.codexAccounts(l10n.language).refreshHint)
                Spacer(minLength: 8)
                if !usage.antigravityAccountChecking {
                    Button(checkLabel) { usage.checkAntigravityAccount() }
                        .accessibilityLabel(text.antigravityLimitsTitle + " · " + checkLabel)
                }
            }
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// A status's words, and why Claude Code could not check when it failed.
    private func explained<Content: View>(_ failure: String?, @ViewBuilder _ status: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            status()
            if let failure { Text(failure).foregroundStyle(.secondary) }
        }
    }

    private func relative(_ date: Date, now: Date) -> String {
        min(date, now).formatted(.relative(presentation: .named).locale(locale))
    }

    /// Invalidate an idle lookup when the provider, profile or service changes.
    private func findClaudeApp() {
        let id = UUID()
        claudeAppReadID = id
        claudeAppFileCheck = nil
        guard claude, claudeProfile.isEmpty else { claudeApp = nil; return }
        let idle = !usage.snapshot.loaded
        DispatchQueue.global(qos: .utility).async {
            let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: AgentClaudeAppUsage.bundleIdentifier)
            let checked = idle ? AgentClaudeAppUsage.lastCheck() : nil
            DispatchQueue.main.async {
                guard claudeAppReadID == id, claude, claudeProfile.isEmpty else { return }
                claudeApp = app
                claudeAppFileCheck = usage.snapshot.loaded ? nil : checked
            }
        }
    }

    private func findAntigravityApp() {
        DispatchQueue.global(qos: .utility).async {
            let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: AgentAntigravityServer.appBundleIdentifier)
            DispatchQueue.main.async { antigravityApp = app }
        }
    }

    /// Laid out like every other row, with the agent's own mark for an icon.
    private func providerRow(_ provider: AgentProvider, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            NotchAgentMark(provider: provider, size: 13)
                .frame(width: 26, height: 26)
                .background(provider.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(provider.displayName)
                Text(roots[provider] == true ? text.found : text.notFound)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            // One agent stays on; turning the section off stops all.
            Toggle(provider.displayName, isOn: isOn).labelsHidden().toggleStyle(.switch)
                .disabled(isOn.wrappedValue && [claude, codex, opencode, copilot, cursor, antigravity].filter { $0 }.count <= 1)
        }
    }

    /// A saved profile can require several directory and permission checks.
    private func findRoots() {
        let id = UUID()
        rootsReadID = id
        let profile = ClaudeAccountProfile(directory: claudeProfile)
        let home = FileManager.default.homeDirectoryForCurrentUser
        DispatchQueue.global(qos: .utility).async {
            var found = Set(AgentLogRoot.all(home: home, claudeProfile: profile).filter(\.exists).map(\.provider))
            if AgentAntigravityReader.isInstalled(home: home) {
                found.insert(.antigravity)
            }
            let result = Dictionary(uniqueKeysWithValues: AgentProvider.allCases.map { ($0, found.contains($0)) })
            DispatchQueue.main.async {
                guard rootsReadID == id, claudeProfile == profile.directory else { return }
                roots = result
            }
        }
    }

    private func switchRow(_ symbol: String, _ title: String, isOn: Binding<Bool>) -> some View {
        SettingsRow(symbol: symbol, title: title) {
            Toggle(title, isOn: isOn).labelsHidden().toggleStyle(.switch)
        }
    }

    private func cardBinding(_ card: NotchAgentCard) -> Binding<Bool> {
        Binding {
            !hiddenCards.split(separator: ",").contains(Substring(card.rawValue))
        } set: { shown in
            var hidden = Set(hiddenCards.split(separator: ",").map(String.init))
            if shown { hidden.remove(card.rawValue) } else { hidden.insert(card.rawValue) }
            hiddenCards = hidden.sorted().joined(separator: ",")
        }
    }

    /// VoiceOver's way to reorder the cards, which otherwise only drag.
    private func moveCard(_ card: NotchAgentCard, by offset: Int) {
        var order = orderedCards
        guard let index = order.firstIndex(of: card), order.indices.contains(index + offset) else { return }
        order.swapAt(index, index + offset)
        cardOrder = order.map(\.rawValue).joined(separator: ",")
    }
}

extension NotchAgentCard: PanelOrderItem {}

/// The closed island while an agent works, drawn small beside its option:
/// the mark on one side of the camera and the chosen reading on the other.
/// A turn in progress shows its own numbers; otherwise an example does.
private struct NotchAgentStripSample: View {
    let readout: NotchAgentReadout
    let display: NotchAgentLimitDisplay
    let focus: NotchAgentLimitFocus
    let provider: AgentProvider
    @ObservedObject private var usage = AgentUsageService.shared
    private static let camera: CGFloat = 64

    var body: some View {
        NotchAgentReadoutTimeline(readout: readout) { date in
            let working = usage.snapshot.live.first?.provider ?? provider
            HStack(spacing: 0) {
                NotchAgentGlyph(provider: working, size: 11)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: Self.camera)
                Text(reading(at: date))
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(working.tint)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.horizontal, 10)
            .frame(width: Self.camera + 116, height: 24)
            .background(NotchShape(attached: true, radius: 9).fill(.black))
            .environment(\.colorScheme, .dark)
        }
        .accessibilityHidden(true)
    }

    private func reading(at now: Date) -> String {
        let snapshot = NotchAgentSupport.stripSampleSnapshot(usage.snapshot, provider: provider, focus: focus, now: now)
        return NotchAgentSupport.stripReading(snapshot, readout: readout, display: display, focus: focus, now: now)
    }
}
