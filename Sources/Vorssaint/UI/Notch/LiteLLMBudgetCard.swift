// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct LiteLLMBudgetCard: View {
    let configuration: String
    let now: Date
    let remaining: Bool
    @Environment(\.locale) private var locale
    @ObservedObject private var l10n = L10n.shared
    @State private var name = ""
    @State private var reading: LiteLLMBudget?
    @State private var checking = false
    @State private var failed = false
    @State private var refresh = UUID()
    private var text: LiteLLMStrings { LiteLLMStrings.forLanguage(l10n.language) }

    var body: some View {
        NotchAgentCardChrome {
            VStack(alignment: .leading, spacing: 5) {
                NotchAgentCardHeader(title: name.isEmpty ? "LiteLLM" : "LiteLLM · " + name,
                                     symbol: "gauge.with.dots.needle.50percent") {
                    Button { refresh = UUID() } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.plain).disabled(checking)
                        .accessibilityLabel(FeatureStrings.codexAccounts(l10n.language).check)
                }
                if let reading, reading.reset.map({ $0 > now }) ?? true {
                    let usd = FloatingPointFormatStyle<Double>.Currency(code: "USD").locale(locale)
                    let spend = reading.spend.formatted(usd)
                    let amount = reading.cap.map { spend + " / " + $0.formatted(usd) } ?? spend
                    Text(text.spent + " · " + amount).font(.system(size: 11, weight: .medium)).monospacedDigit()
                    if let cap = reading.cap, cap > 0 {
                        let used = min(1, reading.spend / cap)
                        NotchAgentMeter(value: remaining ? 1 - used : used, height: 4)
                    }
                    if let reset = reading.reset {
                        Label(AgentFormat.duration(max(60, reset.timeIntervalSince(now)), locale: locale),
                              systemImage: "arrow.clockwise").font(.caption2)
                            .help(reset.formatted(date: .abbreviated, time: .shortened))
                            .accessibilityLabel(text.reset + " " + reset.formatted())
                    }
                    if failed {
                        Text(FeatureStrings.notchAgents(l10n.language).updated(reading.observed.formatted(.relative(presentation: .named).locale(locale))))
                            .font(.caption2).foregroundStyle(.orange)
                    }
                } else {
                    Text(checking ? FeatureStrings.notchAgents(l10n.language).loading : text.failure)
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .task(id: refresh) {
            while !Task.isCancelled {
                checking = true
                do {
                    let result = try await LiteLLMGateway.reading(configuration)
                    try Task.checkCancellation()
                    (name, reading) = result
                    failed = false
                } catch {
                    if Task.isCancelled { return }
                    failed = true
                }
                checking = false
                do { try await Task.sleep(nanoseconds: 60_000_000_000) } catch { return }
            }
        }
    }
}
