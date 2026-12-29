// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Claude Code maintains this total even after it removes old session logs.
struct ClaudeAllTimeCard: View {
    let usage: ClaudeAllTimeUsage
    let language: AppLanguage

    private var locale: Locale { language.formattingLocale() }
    private var labels: ClaudeAllTimeStrings { .localized(language) }
    private var text: NotchAgentStrings { FeatureStrings.notchAgents(language) }

    var body: some View {
        let share = usage.total > 0 ? Double(usage.cacheRead) / Double(usage.total) : 0
        NotchAgentCardChrome {
            VStack(alignment: .leading, spacing: 5) {
                NotchAgentCardHeader(title: "Claude Code · " + labels.allTime, symbol: NotchAgentCard.activity.symbol,
                                     tint: AgentProvider.claude.tint, provider: .claude) {
                    if let start = usage.firstSessionDate {
                        Text(labels.since(start.formatted(.dateTime.day().month().year().locale(locale))))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 8) {
                    Text(text.tokens(compact(usage.total)))
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .help(exact(usage.total))
                        .accessibilityLabel(exact(usage.total))
                        .layoutPriority(1)
                    Spacer(minLength: 0)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { cache(share) }
                        VStack(alignment: .trailing, spacing: 0) { cache(share) }
                            .font(.system(size: 10, weight: .semibold))
                    }
                }
                .font(.system(size: 11, weight: .semibold))
                NotchAgentMeter(value: share, tint: AgentProvider.claude.tint, height: 4)
                HStack(alignment: .top, spacing: 10) {
                    counter(labels.input, usage.input)
                    Spacer(minLength: 0)
                    counter(labels.output, usage.output)
                    Spacer(minLength: 0)
                    counter(labels.cacheWrites, usage.cacheWrite)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .monospacedDigit()
        }
    }

    @ViewBuilder private func cache(_ fraction: Double) -> some View {
        Text(labels.cacheReads).foregroundStyle(.secondary)
        Text(compact(usage.cacheRead) + " · " + AgentFormat.percent(fraction, locale: locale))
            .foregroundStyle(AgentProvider.claude.tint)
            .help(exact(usage.cacheRead))
            .accessibilityValue(exact(usage.cacheRead))
    }

    private func counter(_ title: String, _ value: Int64) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
            Text(compact(value)).font(.system(size: 12, weight: .semibold))
        }
        .help(exact(value))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(exact(value))
    }

    private func compact(_ value: Int64) -> String {
        // Keep 176.4B distinct from 176B on cache-heavy profiles.
        guard value >= 1_000_000_000 else { return AgentFormat.tokens(Int(value), locale: locale) }
        return (Double(value) / 1_000_000_000).formatted(.number.precision(.fractionLength(0...1))
            .rounded(rule: .down).locale(locale)) + "B"
    }

    private func exact(_ value: Int64) -> String {
        text.tokens(value.formatted(.number.locale(locale)))
    }
}
