// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct OpenRouterBudgetCard: View {
    @ObservedObject var service: OpenRouterBudgetService
    let now: Date
    let display: NotchAgentLimitDisplay
    let language: AppLanguage
    var preview = false

    private var locale: Locale { language.formattingLocale() }
    private var text: OpenRouterBudgetStrings { FeatureStrings.openRouterBudget(language) }
    private var agents: NotchAgentStrings { FeatureStrings.notchAgents(language) }

    var body: some View {
        NotchAgentCardChrome {
            VStack(alignment: .leading, spacing: 4) {
                NotchAgentCardHeader(title: "OpenRouter", symbol: "creditcard") {
                    if service.checking {
                        ProgressView().controlSize(.mini).scaleEffect(0.65).frame(width: 12, height: 12)
                    } else {
                        Button { service.refresh(force: true) } label: {
                            Image(systemName: "arrow.clockwise").font(.system(size: 10))
                        }
                        .buttonStyle(.plain)
                        .help(FeatureStrings.codexAccounts(language).check)
                        .accessibilityLabel(FeatureStrings.codexAccounts(language).check)
                        .disabled(preview)
                    }
                }
                if let reading = service.reading {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(text.scope(reading.scope)).font(.system(size: 9.5)).foregroundStyle(.secondary)
                        if let amount = display == .remaining ? reading.remainingUSD : reading.spentUSD {
                            HStack(spacing: 4) {
                                Text(display == .remaining ? agents.remaining : agents.used)
                                    .font(.system(size: 10)).foregroundStyle(.secondary)
                                Spacer(minLength: 2)
                                ViewThatFits(in: .horizontal) {
                                    Text(money(amount) + (reading.limitUSD.map { " / " + money($0) } ?? "")).fixedSize()
                                    Text(money(amount)).fixedSize()
                                    Text(money(amount)).minimumScaleFactor(0.7)
                                }
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .monospacedDigit().lineLimit(1)
                                .help(details(reading))
                            }
                        } else if let spent = reading.spentUSD {
                            Text(agents.usedShare(money(spent))).font(.system(size: 12, weight: .semibold))
                        } else if let limit = reading.limitUSD {
                            Text(text.budget + " · " + money(limit)).font(.system(size: 10)).foregroundStyle(.secondary)
                        }
                        if let used = reading.usedFraction {
                            NotchAgentMeter(value: display == .remaining ? 1 - used : used,
                                            tint: used >= 0.95 ? .red : used >= 0.8 ? .orange : .secondary, height: 4)
                        } else if reading.limitUSD == nil {
                            Text(text.unlimited).font(.system(size: 9)).foregroundStyle(.secondary)
                        }
                        if let resets = reading.resetsAt, resets > now, service.failure == nil {
                            Label {
                                Text(AgentFormat.duration(max(60, resets.timeIntervalSince(now)), locale: locale, units: 2))
                            } icon: { Image(systemName: "arrow.clockwise") }
                                .font(.system(size: 9)).foregroundStyle(.secondary)
                                .help(resets.formatted(.dateTime.locale(locale)))
                        }
                    }
                    .opacity(reading.isStale(at: now) || service.failure != nil ? 0.6 : 1)
                    Text(caption(reading)).font(.system(size: 8.5)).foregroundStyle(.secondary).lineLimit(1)
                        .help(details(reading) + (service.failure.map { " · " + text.error($0) } ?? ""))
                    if let failure = service.failure {
                        Text(text.error(failure)).font(.system(size: 8.5)).foregroundStyle(.orange)
                            .lineLimit(1).help(text.error(failure))
                    }
                } else if service.checking {
                    Text(agents.loading).font(.system(size: 10)).foregroundStyle(.secondary)
                }
                if service.reading == nil, let failure = service.failure {
                    Text(text.error(failure)).font(.system(size: 9)).foregroundStyle(.orange)
                        .lineLimit(2).help(text.error(failure))
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func money(_ amount: Decimal) -> String {
        amount.formatted(.currency(code: "USD").locale(locale))
    }

    private func caption(_ reading: OpenRouterBudgetReading) -> String {
        agents.updated(reading.observedAt.formatted(
            .relative(presentation: .named, unitsStyle: .abbreviated).locale(locale)))
    }

    private func details(_ reading: OpenRouterBudgetReading) -> String {
        var parts = [text.scope(reading.scope)]
        if let limit = reading.limitUSD { parts.append(text.budget + " · " + money(limit)) }
        if let spent = reading.spentUSD { parts.append(agents.usedShare(money(spent))) }
        if let remaining = reading.remainingUSD { parts.append(agents.left(money(remaining))) }
        if let reset = reading.resetsAt { parts.append(reset.formatted(.dateTime.locale(locale))) }
        parts.append(agents.updated(reading.observedAt.formatted(.dateTime.locale(locale))))
        return parts.joined(separator: " · ")
    }
}
