// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct LiteLLMBudgetCard: View {
    let configuration: String
    let now: Date
    let remaining: Bool
    @Environment(\.notchSettingsPreview) private var preview
    @Environment(\.locale) private var locale
    @ObservedObject private var l10n = L10n.shared
    @State private var name = ""
    @State private var reading: LiteLLMBudget?
    @State private var checking = false
    @State private var failed = false
    @State private var refresh = UUID()
    @State private var forceNext = false
    private var text: LiteLLMStrings { LiteLLMStrings.forLanguage(l10n.language) }

    var body: some View {
        NotchAgentCardChrome {
            VStack(alignment: .leading, spacing: 3) {
                NotchAgentCardHeader(title: name.isEmpty ? "LiteLLM" : "LiteLLM · " + name,
                                     symbol: "gauge.with.dots.needle.50percent") {
                    Button { forceNext = true; refresh = UUID() } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.plain).disabled(checking || preview)
                        .accessibilityLabel(FeatureStrings.codexAccounts(l10n.language).check)
                }
                if let reading, reading.reset.map({ $0 > now }) ?? true {
                    let usd = FloatingPointFormatStyle<Double>.Currency(code: "USD").locale(locale)
                    let spend = reading.spend.formatted(usd)
                    let amount = reading.cap.map { spend + " / " + $0.formatted(usd) } ?? spend
                    Text(text.spent + " · " + amount)
                        .font(.system(size: 11, weight: .medium)).monospacedDigit()
                        .lineLimit(2).minimumScaleFactor(0.85).help(amount)
                    if let cap = reading.cap, cap > 0 {
                        let used = min(1, reading.spend / cap)
                        NotchAgentMeter(value: remaining ? 1 - used : used, height: 4)
                    }
                    if let reset = reading.reset {
                        Label(AgentFormat.duration(max(60, reset.timeIntervalSince(now)), locale: locale),
                              systemImage: "arrow.clockwise").font(.caption2).lineLimit(1)
                            .help(reset.formatted(date: .abbreviated, time: .shortened))
                            .accessibilityLabel(text.reset + " " + reset.formatted())
                    }
                    if failed {
                        Text(FeatureStrings.notchAgents(l10n.language).updated(reading.observed.formatted(.relative(presentation: .named).locale(locale))))
                            .font(.caption2).foregroundStyle(.orange).lineLimit(1)
                    }
                } else if preview {
                    Text("—").foregroundStyle(.secondary)
                } else {
                    Text(failed && !checking ? text.failure : FeatureStrings.notchAgents(l10n.language).loading)
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .task(id: refresh) {
            var cached = forceNext ? nil : LiteLLMBudgetCache.shared.fresh(for: configuration, at: Date())
            forceNext = false
            if preview {
                if let cached { (name, reading) = cached }
                return
            }
            while !Task.isCancelled {
                if let result = cached {
                    (name, reading) = result
                    checking = false
                    failed = false
                    cached = nil
                } else {
                    checking = true
                    do {
                        let result = try await LiteLLMGateway.reading(configuration)
                        try Task.checkCancellation()
                        LiteLLMBudgetCache.shared.store(result, for: configuration)
                        (name, reading) = result
                        failed = false
                    } catch {
                        if Task.isCancelled { return }
                        failed = true
                    }
                    checking = false
                }
                let delay = !failed ? reading.map { LiteLLMBudgetCache.nextCheck($0).timeIntervalSinceNow } : nil
                do { try await Task.sleep(for: .seconds(max(0, delay ?? LiteLLMBudgetCache.interval))) }
                catch { return }
            }
        }
    }
}
