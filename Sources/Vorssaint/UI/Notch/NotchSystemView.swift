// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct NotchSystemView: View {
    let size: CGSize
    let select: (MetricDetailKind) -> Void
    @ObservedObject private var monitor = SystemMonitor.shared
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.networkSpeedUnit) private var networkSpeedUnit = NetworkSpeedUnit.bytes
    @AppStorage(DefaultsKey.temperatureUnit) private var temperatureUnit = TemperatureUnit.celsius.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let graphHeight: CGFloat = 30

    private struct Card: Identifiable {
        let kind: MetricDetailKind
        let title: String
        let symbol: String
        let value: String?
        var detail: String? = nil
        var level: Double? = nil
        /// Set when the reading itself is the news, so the meter or graph says
        /// so without the person having to read the number.
        var wantsAttention = false
        /// Tells apart a card that opens another card's detail, as the
        /// Temperatures card opens the CPU's or the GPU's.
        var identity: String? = nil
        /// The history drawn behind the value, oldest first; nil for a card
        /// without one, which keeps its meter. Empty until the first samples.
        var graph: [Double]? = nil
        var graphCeiling: Double = 1
        var graphColor: Color = .accentColor
        /// Network's upload, hanging below the download in the panel's upload green.
        var mirroredGraph: [Double]? = nil
        var id: String { identity ?? kind.rawValue }
    }

    private var cards: [Card] {
        let snapshot = monitor.snapshot
        var cards: [Card] = []
        if AppFeature.monitorCPU.isAvailable {
            cards.append(Card(kind: .cpu, title: l10n.s.cpuLabel, symbol: "cpu",
                              value: percent(snapshot.cpuUsage), level: snapshot.cpuUsage,
                              wantsAttention: isBusy(snapshot.cpuUsage), graph: snapshot.cpuHistory))
        }
        if AppFeature.monitorGPU.isAvailable {
            cards.append(Card(kind: .gpu, title: l10n.s.gpuLabel, symbol: "rectangle.connected.to.line.below",
                              value: percent(snapshot.gpuUsage), level: snapshot.gpuUsage,
                              wantsAttention: isBusy(snapshot.gpuUsage), graph: snapshot.gpuHistory,
                              graphColor: PanelMetricColor.cyan(for: .dark)))
        }
        if NotchSystemCardSupport.showsTemperatures() {
            cards.append(temperatureCard(snapshot))
        }
        if AppFeature.monitorMemory.isAvailable {
            let ratio = snapshot.memoryUsed.flatMap { used in
                snapshot.memoryTotal.flatMap { total in total > 0 ? Double(used) / Double(total) : nil }
            }
            cards.append(Card(kind: .memory, title: l10n.s.memorySection, symbol: "memorychip",
                              value: percent(ratio), level: ratio, wantsAttention: isBusy(ratio),
                              graph: snapshot.memoryHistory, graphColor: PanelMetricColor.mint(for: .dark)))
        }
        if AppFeature.monitorPower.isAvailable, let power = snapshot.power, power.hasBattery {
            cards.append(Card(kind: .battery, title: l10n.s.batteryLabel,
                              symbol: power.externalConnected ? "battery.100percent.bolt" : "battery.100percent",
                              value: power.chargePercent.map { "\($0)%" },
                              level: power.chargePercent.map { Double($0) / 100 },
                              wantsAttention: !power.externalConnected && (power.chargePercent ?? 100) <= 20,
                              graph: snapshot.batteryHistory))
        }
        if AppFeature.monitorNetwork.isAvailable {
            // The observed unit, so a switch redraws the card at once, not on the next sample.
            let inBits = networkSpeedUnit == .bits
            let down = snapshot.netDownHistory
            let up = snapshot.netUpHistory
            cards.append(Card(kind: .network, title: l10n.s.networkSection, symbol: "network",
                              value: snapshot.netDownBytesPerSec.map { "↓ " + MetricFormat.networkRate($0, inBits: inBits) },
                              detail: snapshot.netUpBytesPerSec.map { "↑ " + MetricFormat.networkRate($0, inBits: inBits) },
                              graph: down,
                              graphCeiling: MetricFormat.networkGraphCeiling(max(down.max() ?? 0, up.max() ?? 0, 1),
                                                                             inBits: inBits),
                              mirroredGraph: up))
        }
        if AppFeature.monitorDisk.isAvailable {
            let disk = snapshot.disk?.devices.first(where: { $0.mountPath == "/" })
                ?? snapshot.disk?.devices.first(where: \.isInternal)
            cards.append(Card(kind: .disk, title: l10n.s.diskAvailable.localizedCapitalized, symbol: "internaldrive",
                              value: disk.map { MetricFormat.diskBytes($0.freeBytes) },
                              level: disk.map { 1 - $0.usedFraction },
                              wantsAttention: disk.map { 1 - $0.usedFraction < 0.1 } ?? false))
        }
        // The panel's power and fan sections, as cards opening the same details.
        if AppFeature.monitorPower.isAvailable {
            let power = snapshot.power
            let watts = snapshot.systemPowerHistory
            cards.append(Card(kind: .power, title: l10n.s.powerSection, symbol: "powerplug.fill",
                              value: power?.systemWatts.map(MetricFormat.wattsCompact),
                              detail: power?.externalConnected == true ? power?.adapterWatts.map(MetricFormat.watts) : nil,
                              graph: watts, graphCeiling: MetricFormat.graphCeiling(watts.max() ?? 0, unitStep: 1000)))
        }
        if AppFeature.fanControl.isAvailable, !snapshot.fanSpeeds.isEmpty {
            let strings = FeatureStrings.fanControl(l10n.language)
            cards.append(Card(kind: .fan, title: strings.title, symbol: "fanblades",
                              value: snapshot.fanSpeeds.first.map { String(format: strings.rpmFormat, Int($0.rounded())) }))
        }
        if AppFeature.connectedDevices.isAvailable {
            let strings = FeatureStrings.connectedDevices(l10n.language)
            cards.append(Card(kind: .connectedDevices, title: strings.title, symbol: "cable.connector",
                              value: "\(snapshot.connectedDevices.count)"))
        }
        return cards
    }

    /// Both chips' temperatures as one card led by the hotter chip, like the
    /// panel's Temperatures row; tapping it opens that chip's detail.
    private func temperatureCard(_ snapshot: SystemSnapshot) -> Card {
        let threshold = Defaults.sanitizedPercent(
            UserDefaults.standard.integer(forKey: DefaultsKey.monitorAlertCPUTemperatureThreshold),
            fallback: 90, range: 70...105)
        let reading = NotchSystemCardSupport.temperature(cpu: snapshot.cpuTemperature, gpu: snapshot.gpuTemperature,
                                                         history: snapshot.chipTemperatureHistory,
                                                         threshold: threshold)
        let unit = TemperatureUnit(rawValue: temperatureUnit) ?? .celsius
        let chips = [(l10n.s.cpuLabel, reading?.cpu), (l10n.s.gpuLabel, reading?.gpu)].compactMap { label, celsius in
            celsius.map { "\(label) \(MetricFormat.temperatureCompact($0, unit: unit))" }
        }
        let opens: MetricDetailKind = reading.map { $0.chip == .gpu ? .gpu : .cpu }
            ?? (AppFeature.monitorCPU.isAvailable ? .cpu : .gpu)
        return Card(kind: opens, title: l10n.s.temperatures, symbol: "thermometer.medium",
                    value: reading.map { MetricFormat.temperatureCompact($0.celsius, unit: unit) },
                    detail: chips.isEmpty ? nil : chips.joined(separator: " · "),
                    wantsAttention: reading?.wantsAttention ?? false, identity: "temperatures",
                    graph: reading?.graph ?? [],
                    graphColor: reading?.chip == .gpu ? PanelMetricColor.cyan(for: .dark) : .accentColor)
    }

    private func isBusy(_ level: Double?) -> Bool {
        guard let level, level.isFinite else { return false }
        return level >= 0.85
    }

    var body: some View {
        let cards = cards
        if cards.isEmpty {
            NotchEmptyView(symbol: "gauge.with.dots.needle.50percent", message: l10n.s.monitorUnavailable)
        } else {
            let inset = NotchLayout.systemHoverInset(width: size.width)
            let rows = NotchLayout.systemRowRanges(count: cards.count, width: size.width - inset * 2)
            let height = NotchLayout.railHeight(rows: rows.count, rowHeight: NotchLayout.systemCardHeight,
                                               spacing: NotchLayout.rowSpacing) + inset * 2
            Group {
                if height > size.height {
                    ScrollView {
                        grid(cards: cards, rows: rows).padding(inset)
                            .contentShape(Rectangle())
                    }
                } else {
                    grid(cards: cards, rows: rows).padding(inset)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    private func grid(cards: [Card], rows: [Range<Int>]) -> some View {
        VStack(spacing: NotchLayout.rowSpacing) {
            ForEach(rows, id: \.lowerBound) { row in
                HStack(spacing: NotchLayout.rowSpacing) {
                    ForEach(Array(cards[row])) { card in
                        cardButton(card)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    private func cardButton(_ card: Card) -> some View {
        Button { select(card.kind) } label: {
            VStack(alignment: .leading, spacing: 6) {
                Label(card.title, systemImage: card.symbol)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary).lineLimit(1)
                // The number carries the warning too: a graph tinted orange
                // looks unchanged where the system accent is orange.
                Text(card.value ?? "…")
                    .font(.system(size: card.detail == nil ? 22 : 15, weight: .medium, design: .rounded))
                    .foregroundStyle(card.wantsAttention ? Color.orange : Color.primary)
                    .monospacedDigit().contentTransition(.numericText()).lineLimit(1).minimumScaleFactor(0.75)
                    .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: card.value)
                if let detail = card.detail {
                    // Three-digit °F readings on both chips run past a compact card.
                    Text(detail).font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                        .minimumScaleFactor(0.85)
                } else if card.graph == nil, let level = card.level {
                    NotchMeter(value: level, tint: card.wantsAttention ? .orange : .white)
                }
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: NotchLayout.systemCardHeight)
            .background(alignment: .bottom) { graph(card) }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .modifier(NotchControlSurface(cornerRadius: 18))
        }
        .buttonStyle(NotchButtonStyle(cornerRadius: 18))
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { select(card.kind) }
        .accessibilityLabel(card.title)
        .accessibilityValue([card.value, card.detail].compactMap { $0 }.joined(separator: ", "))
    }

    /// The card's history along its lower part, behind the value, faint
    /// enough that a high line crossing the number leaves it readable.
    /// Network's upload hangs from the line its download rises from.
    @ViewBuilder
    private func graph(_ card: Card) -> some View {
        if let values = card.graph {
            let tint = card.wantsAttention ? Color.orange : card.graphColor
            Group {
                if let upload = card.mirroredGraph {
                    VStack(spacing: 0) {
                        Sparkline(values: values, color: tint, maxValue: card.graphCeiling)
                        Sparkline(values: upload, color: PanelMetricColor.green(for: .dark), maxValue: card.graphCeiling)
                            .scaleEffect(x: 1, y: -1)
                    }
                } else {
                    Sparkline(values: values, color: tint, maxValue: card.graphCeiling)
                }
            }
            .frame(height: Self.graphHeight)
            .opacity(0.6)
        }
    }

    private func percent(_ value: Double?) -> String? {
        value.flatMap { $0.isFinite ? "\(Int((min(1, max(0, $0)) * 100).rounded()))%" : nil }
    }
}
