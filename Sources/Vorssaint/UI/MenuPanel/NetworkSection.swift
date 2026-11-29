// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The "Network" card: live download/upload speed, a history graph and the
/// totals moved this session.
struct NetworkSection: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var monitor = SystemMonitor.shared
    @ObservedObject private var speed = SpeedTest.shared
    @ObservedObject private var usage = NetworkUsageRecorder.shared
    @StateObject private var addresses = NetworkAddressService()
    @Environment(\.colorScheme) private var colorScheme
    var collapsible = true
    @AppStorage(DefaultsKey.monitorGraphNetwork) private var showGraph = true
    @AppStorage(DefaultsKey.monitorNetSpeed) private var netSpeed = true
    @AppStorage(DefaultsKey.monitorNetApps) private var netApps = true
    @AppStorage(DefaultsKey.monitorNetTotals) private var netTotals = true
    @AppStorage(DefaultsKey.monitorNetTest) private var netTest = true
    @AppStorage(DefaultsKey.monitorNetAddresses) private var netAddresses = true
    @AppStorage(DefaultsKey.monitorNetUsage) private var netUsage = true
    @State private var confirmUsageReset = false
    @AppStorage(DefaultsKey.panelNetworkOrder) private var networkOrderRaw = ""
    @AppStorage(DefaultsKey.networkSpeedUnit) private var speedUnit = NetworkSpeedUnit.bytes
    @State private var draggingBlock: Block?
    @State private var appRows: [ProcessUsage] = []
    @State private var appRowsLoading = false
    @State private var lastAppRefresh = Date.distantPast
    @State private var appRefreshSerial = 0
    @State private var networkMonitoringActive = false
    private let appLimit = 6

    var body: some View {
        PanelSection(.network, title: l10n.s.networkSection, collapsible: collapsible,
                     supportsEditing: true,
                     resetAction: resetPanelDefaults) { editing in
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(blocks(editing: editing).enumerated()), id: \.element) { index, block in
                    if index > 0 { Divider() }
                    PanelReorderableItem(item: block,
                                         isEnabled: editing,
                                         order: blockOrderBinding,
                                         dragging: $draggingBlock) {
                        HStack(alignment: .top, spacing: 8) {
                            if editing {
                                PanelDragHandle()
                            }
                            blockContent(block, editing: editing)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
            .panelCard()
        }
        .onAppear {
            if netApps {
                startNetworkMonitoringIfNeeded()
            }
            refreshAppRows(force: true, delay: 0.2)
            if netUsage { usage.refresh() }
        }
        .onReceive(monitor.$snapshot) { _ in
            refreshAppRows(force: false, delay: 0.2)
        }
        .onChange(of: netApps) { _, visible in
            if visible {
                startNetworkMonitoringIfNeeded()
                refreshAppRows(force: true, delay: 0.2)
            } else {
                appRefreshSerial &+= 1
                appRows = []
                appRowsLoading = false
                stopNetworkMonitoringIfNeeded()
            }
        }
        .onDisappear {
            appRefreshSerial &+= 1
            appRows = []
            appRowsLoading = false
            stopNetworkMonitoringIfNeeded()
        }
    }

    private enum Block: String, PanelOrderItem { case speed, apps, totals, usage, addresses, test }

    private var visibleBlocks: [Block] {
        orderedBlocks.filter(isVisible)
    }

    private func blocks(editing: Bool) -> [Block] {
        editing ? orderedBlocks : visibleBlocks
    }

    private var orderedBlocks: [Block] {
        _ = networkOrderRaw
        return PanelLayout.itemOrder(Block.self, key: DefaultsKey.panelNetworkOrder)
    }

    private var blockOrderBinding: Binding<[Block]> {
        Binding {
            orderedBlocks
        } set: { newValue in
            PanelLayout.setItemOrder(newValue, key: DefaultsKey.panelNetworkOrder)
        }
    }

    private func isVisible(_ block: Block) -> Bool {
        switch block {
        case .speed: return netSpeed
        case .apps: return netApps
        case .totals: return netTotals
        case .usage: return netUsage
        case .addresses: return netAddresses
        case .test: return netTest
        }
    }

    private func resetPanelDefaults() {
        PanelLayout.resetItemOrder(key: DefaultsKey.panelNetworkOrder)
        networkOrderRaw = ""
        netSpeed = true
        netApps = true
        netTotals = true
        netUsage = true
        netAddresses = true
        netTest = true
    }

    @ViewBuilder
    private func blockContent(_ block: Block, editing: Bool) -> some View {
        switch block {
        case .speed: speedBlock(editing: editing)
        case .apps: appUsageBlock(editing: editing)
        case .totals: totalsRow(editing: editing)
        case .usage: usageBlock(editing: editing)
        case .addresses: NetworkAddressBlock(service: addresses, isVisible: $netAddresses, editing: editing)
        case .test: speedTestRow(editing: editing)
        }
    }

    @ViewBuilder
    private func appUsageBlock(editing: Bool) -> some View {
        if !netApps {
            PanelHiddenItemRow(title: l10n.s.networkApps,
                               systemImage: "list.bullet.rectangle",
                               isVisible: $netApps)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(l10n.s.networkApps)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.tertiary)
                    Spacer(minLength: 0)
                    if editing {
                        PanelInlineHideButton(isVisible: $netApps)
                    }
                }
                if appRows.isEmpty {
                    Text(appRowsLoading ? l10n.s.breakdownMeasuring : l10n.s.networkAppsIdle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                } else {
                    ForEach(appRows) { row in
                        ProcessUsageRow(row: row,
                                        value: networkValue(row),
                                        iconSize: 14)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func speedBlock(editing: Bool) -> some View {
        if !netSpeed {
            PanelHiddenItemRow(title: l10n.s.monitorItemNetSpeed,
                               systemImage: "arrow.down",
                               isVisible: $netSpeed)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                if editing {
                    HStack {
                        Spacer(minLength: 0)
                        PanelInlineHideButton(isVisible: $netSpeed)
                    }
                }
                HStack(spacing: 10) {
                    rateColumn(icon: "arrow.down",
                               label: l10n.s.networkDownload,
                               value: monitor.snapshot.netDownBytesPerSec,
                               color: .accentColor)
                    Divider().frame(height: 28)
                    rateColumn(icon: "arrow.up",
                               label: l10n.s.networkUpload,
                               value: monitor.snapshot.netUpBytesPerSec,
                               color: PanelMetricColor.green(for: colorScheme))
                    speedUnitToggle
                }
                if showGraph, monitor.snapshot.netDownHistory.count >= 2 {
                    graph
                }
            }
        }
    }

    private var speedInBits: Bool { speedUnit == .bits }

    /// Flips every live network speed (panel, menu bar, island) between
    /// bits and bytes per second. The label shows the unit in use. Its
    /// symbol alone would not tell VoiceOver or a hover what it changes.
    private var speedUnitToggle: some View {
        let title = FeatureStrings.monitorLayout(l10n.language).networkSpeedUnit
        let symbol = speedInBits ? "bit/s" : "B/s"
        return Button {
            speedUnit = speedInBits ? .bytes : .bits
        } label: {
            Text(symbol)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .frame(height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(0.10))
                )
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help("\(title) · \(speedInBits ? "bit/s → B/s" : "B/s → bit/s")")
        .accessibilityLabel(title)
        .accessibilityValue(symbol)
    }

    private func rateColumn(icon: String, label: String, value: Double?, color: Color) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(color)
            VStack(alignment: .leading, spacing: 1) {
                Text(value.map { MetricFormat.networkRate($0, inBits: speedInBits) } ?? l10n.s.networkMeasuring)
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text(label)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Download (filled) and upload (line) share one scale so they compare fairly.
    private var graph: some View {
        let down = monitor.snapshot.netDownHistory
        let up = monitor.snapshot.netUpHistory
        let peak = MetricFormat.networkGraphCeiling(max(down.max() ?? 0, up.max() ?? 0, 1),
                                                    inBits: speedInBits)
        return ZStack {
            Sparkline(values: down, color: .accentColor, maxValue: peak, showsZeroBaseline: true)
            Sparkline(values: up,
                      color: PanelMetricColor.green(for: colorScheme),
                      maxValue: peak,
                      fillOpacity: 0.08)
        }
        .frame(height: 30)
        .graphCeilingLabel(MetricFormat.networkRate(peak, inBits: speedInBits))
    }

    @ViewBuilder
    private func totalsRow(editing: Bool) -> some View {
        if !netTotals {
            PanelHiddenItemRow(title: l10n.s.monitorItemNetTotals,
                               systemImage: "sum",
                               isVisible: $netTotals)
        } else {
            HStack(spacing: 6) {
                Text(l10n.s.networkThisSession)
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                Spacer()
                if let down = monitor.snapshot.netTotalDown, let up = monitor.snapshot.netTotalUp {
                    Text("↓\(MetricFormat.bytes(down))  ↑\(MetricFormat.bytes(up))")
                        .font(.system(size: 10.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                if editing {
                    PanelInlineHideButton(isVisible: $netTotals)
                }
            }
        }
    }

    /// Daily usage: today, last 7 and 30 days, and one bar per day.
    @ViewBuilder
    private func usageBlock(editing: Bool) -> some View {
        let text = NetworkUsageStrings.current(l10n.language)
        if !netUsage {
            PanelHiddenItemRow(title: text.title,
                               systemImage: "calendar",
                               isVisible: $netUsage)
        } else {
            let now = Date()
            let ledger = usage.ledger
            let daily = ledger.daily(lastDays: 30, today: now)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(text.title)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.tertiary)
                    Spacer(minLength: 0)
                    if editing {
                        PanelInlineHideButton(isVisible: $netUsage)
                    }
                }
                let month = ledger.total(lastDays: 30, today: now)
                usageRow(text.today, ledger.total(lastDays: 1, today: now), text)
                usageRow(text.last7Days, ledger.total(lastDays: 7, today: now), text)
                usageRow(text.last30Days, month, text)
                usageBars(daily, text)
                if month.downIncomplete {
                    Text(text.downloadIncomplete)
                        .font(.system(size: 9.5))
                        .foregroundStyle(PanelMetricColor.orange(for: colorScheme))
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Text(text.footnote)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                    Spacer(minLength: 0)
                    Button(text.reset) { confirmUsageReset = true }
                        .buttonStyle(.plain)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                }
            }
            .confirmationDialog(text.resetQuestion, isPresented: $confirmUsageReset) {
                Button(text.reset, role: .destructive) { usage.reset() }
            }
        }
    }

    /// "≥" marks a download total that is only a lower bound, because the
    /// inbound counter froze for part of the period.
    private func downText(_ bytes: UInt64, incomplete: Bool) -> String {
        "↓\(incomplete ? "≥" : "")\(MetricFormat.bytes(bytes))"
    }

    private func usageRow(_ label: String, _ total: NetworkUsageTotal,
                          _ text: NetworkUsageStrings) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            Spacer()
            Text("\(downText(total.down, incomplete: total.downIncomplete))  ↑\(MetricFormat.bytes(total.up))")
                .font(.system(size: 10.5, weight: .medium))
                .monospacedDigit()
                .help(total.downIncomplete ? text.downloadIncomplete : "")
        }
    }

    /// One bar per day, oldest left; download filled, upload stacked on top.
    private func usageBars(_ days: [NetworkUsageDay], _ text: NetworkUsageStrings) -> some View {
        let peak = max(days.map { Double($0.down) + Double($0.up) }.max() ?? 0, 1)
        let green = PanelMetricColor.green(for: colorScheme)
        return HStack(alignment: .bottom, spacing: 2) {
            ForEach(days, id: \.day) { day in
                let downHeight = 34 * Double(day.down) / peak
                let upHeight = 34 * Double(day.up) / peak
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    Rectangle().fill(green).frame(height: upHeight)
                    Rectangle().fill(Color.accentColor).frame(height: downHeight)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background(Color.primary.opacity(0.05))
                .clipShape(RoundedRectangle(cornerRadius: 1.5))
                .help("\(day.day)  \(downText(day.down, incomplete: day.isDownIncomplete))  ↑\(MetricFormat.bytes(day.up))")
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// On-demand internet speed test (latency, download, upload).
    @ViewBuilder
    private func speedTestRow(editing: Bool) -> some View {
        if !netTest {
            PanelHiddenItemRow(title: l10n.s.monitorItemNetTest,
                               systemImage: "gauge.with.dots.needle.67percent",
                               isVisible: $netTest)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    if speed.isRunning {
                        ProgressView().controlSize(.small)
                        Text(l10n.s.speedTestTesting)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    } else {
                        Button {
                            speed.start()
                        } label: {
                            Label(speed.downloadMbps == nil ? l10n.s.speedTestRun : l10n.s.speedTestAgain,
                                  systemImage: "gauge.with.dots.needle.67percent")
                                .font(.system(size: 11))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    Spacer()
                    if let down = speed.downloadMbps, let up = speed.uploadMbps {
                        Text("↓\(mbps(down)) ↑\(mbps(up)) Mbps")
                            .font(.system(size: 11, weight: .semibold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                    }
                    if editing {
                        PanelInlineHideButton(isVisible: $netTest)
                    }
                }
                if case .failed = speed.phase {
                    Text(l10n.s.speedTestFailed)
                        .font(.system(size: 10))
                        .foregroundStyle(PanelMetricColor.orange(for: colorScheme))
                } else if let latency = speed.latencyMs {
                    Text("\(l10n.s.speedTestLatency): \(Int(latency.rounded())) ms")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    private func mbps(_ value: Double) -> String {
        value >= 100 ? String(format: "%.0f", locale: MetricFormat.locale, value)
                     : String(format: "%.1f", locale: MetricFormat.locale, value)
    }

    private func startNetworkMonitoringIfNeeded() {
        guard !networkMonitoringActive else { return }
        networkMonitoringActive = true
        ProcessUsageService.shared.startNetworkMonitoring()
    }

    private func stopNetworkMonitoringIfNeeded() {
        guard networkMonitoringActive else { return }
        networkMonitoringActive = false
        ProcessUsageService.shared.stopNetworkMonitoring()
    }

    private func refreshAppRows(force: Bool, delay: TimeInterval = 0) {
        guard netApps else { return }
        if force {
            if let cached = ProcessUsageService.shared.cachedTop(.network, limit: appLimit) {
                appRows = cached
                appRowsLoading = false
            } else {
                appRows = []
                appRowsLoading = true
            }
        }
        guard force || Date().timeIntervalSince(lastAppRefresh) > 2 else { return }
        lastAppRefresh = Date()

        appRefreshSerial &+= 1
        let serial = appRefreshSerial
        let run = {
            guard self.appRefreshSerial == serial, self.netApps else { return }
            self.appRowsLoading = self.appRows.isEmpty
            DispatchQueue.global(qos: .utility).async {
                let rows = ProcessUsageService.shared.top(.network, limit: appLimit)
                let isWarmingUp = ProcessUsageService.shared.networkMonitoringIsWarmingUp
                DispatchQueue.main.async {
                    guard self.appRefreshSerial == serial, self.netApps else { return }
                    self.appRowsLoading = rows.isEmpty && isWarmingUp
                    if !rows.isEmpty || self.appRows.isEmpty {
                        self.appRows = rows
                    }
                    if rows.isEmpty && isWarmingUp {
                        self.refreshAppRows(force: true, delay: 1.0)
                    }
                }
            }
        }
        if delay > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: run)
        } else {
            run()
        }
    }

    private func networkValue(_ row: ProcessUsage) -> String {
        let down = row.networkDownBytesPerSec ?? 0
        let up = row.networkUpBytesPerSec ?? 0
        return "↓\(MetricFormat.networkRateCompact(down, inBits: speedInBits)) ↑\(MetricFormat.networkRateCompact(up, inBits: speedInBits))"
    }
}

/// The local address block. Nothing here leaves the machine.
private struct NetworkAddressBlock: View {
    @ObservedObject var service: NetworkAddressService
    @Binding var isVisible: Bool
    var editing: Bool
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        if !isVisible {
            PanelHiddenItemRow(title: l10n.s.networkIPAddresses,
                               systemImage: "network", isVisible: $isVisible)
        } else {
            HStack(alignment: .top, spacing: 6) {
                Text(l10n.s.networkLocalIP)
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                Spacer()
                // Nothing connected: the value is left out, like the totals block.
                if !service.localAddresses.isEmpty {
                    Text(service.localAddresses.joined(separator: "\n"))
                        .font(.system(size: 10.5, weight: .medium))
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                if editing { PanelInlineHideButton(isVisible: $isVisible) }
            }
            // The interfaces are read only while this line is on screen: a
            // hidden block or a collapsed card costs nothing per snapshot.
            .onAppear { service.refreshLocalAddresses() }
            .onReceive(SystemMonitor.shared.$snapshot) { _ in service.refreshLocalAddresses() }
            .onDisappear { service.cancel() }
        }
    }
}
