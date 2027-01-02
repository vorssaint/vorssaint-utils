// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// A faithful, live miniature of the menu bar corner. It uses the same compact
/// lines the real status item renders, so choices in Settings have an immediate
/// visual cost before they occupy the actual menu bar.
struct MenuBarMetricsPreview: View {
    @ObservedObject private var monitor = SystemMonitor.shared
    @AppStorage(DefaultsKey.menuBarCPU) private var cpu = false
    @AppStorage(DefaultsKey.menuBarGPU) private var gpu = false
    @AppStorage(DefaultsKey.menuBarMemory) private var memory = false
    @AppStorage(DefaultsKey.menuBarCPUTemperature) private var cpuTemperature = false
    @AppStorage(DefaultsKey.menuBarGPUTemperature) private var gpuTemperature = false
    @AppStorage(DefaultsKey.menuBarBatteryTemperature) private var batteryTemperature = false
    @AppStorage(DefaultsKey.menuBarNetwork) private var network = false
    @AppStorage(DefaultsKey.menuBarDiskUsage) private var diskUsage = false
    @AppStorage(DiskMenuBarStyle.defaultsKey) private var diskStyle = DiskMenuBarStyle.percent
    @AppStorage(DefaultsKey.menuBarDiskActivity) private var diskActivity = false
    @AppStorage(DefaultsKey.menuBarBattery) private var battery = false
    @AppStorage(DefaultsKey.menuBarBatteryTime) private var batteryTime = false
    @AppStorage(DefaultsKey.menuBarPeripheralBattery) private var peripheralBattery = false
    @AppStorage(DefaultsKey.menuBarPower) private var power = false
    @AppStorage(DefaultsKey.menuBarFanSpeed) private var fanSpeed = false
    @AppStorage(DefaultsKey.menuBarConnectedDevices) private var connectedDevices = false
    @AppStorage(DefaultsKey.menuBarMetricOrder) private var metricOrder = ""
    @AppStorage(DefaultsKey.menuBarCombineTemperatures) private var combineTemperatures = true
    @AppStorage(DefaultsKey.menuBarMetricAppearance) private var metricAppearance = "values"
    @AppStorage(DefaultsKey.menuBarUsageBarNormalColor) private var usageBarNormalColor = "#64D2FF"
    @AppStorage(DefaultsKey.menuBarUsageBarElevatedColor) private var usageBarElevatedColor = "#FFD60A"
    @AppStorage(DefaultsKey.menuBarUsageBarCriticalColor) private var usageBarCriticalColor = "#FF453A"
    @AppStorage(DefaultsKey.menuBarNetworkDownloadColor) private var networkDownloadColor = MenuBarUsageBarSupport.defaultNetworkDownloadColor
    @AppStorage(DefaultsKey.menuBarNetworkUploadColor) private var networkUploadColor = MenuBarUsageBarSupport.defaultNetworkUploadColor
    @AppStorage(DefaultsKey.menuBarUsageBarMediumThreshold) private var usageBarMediumThreshold = 70
    @AppStorage(DefaultsKey.menuBarUsageBarHighThreshold) private var usageBarHighThreshold = 90
    @AppStorage(DefaultsKey.menuBarLabelStyle) private var labelStyle = "compact"
    @AppStorage(DefaultsKey.menuBarNetworkUploadFirst) private var networkUploadFirst = false
    @AppStorage(DefaultsKey.menuBarMemoryStyle) private var memoryStyle = "percent"
    @AppStorage(DefaultsKey.temperatureUnit) private var temperatureUnit = TemperatureUnit.celsius.rawValue
    @AppStorage(DefaultsKey.networkSpeedUnit) private var networkSpeedUnit = NetworkSpeedUnit.bytes
    @AppStorage(DefaultsKey.menuBarMetricSpacing) private var metricSpacing = "standard"
    @AppStorage(DefaultsKey.menuBarHideIconWithMetrics) private var hideIconWithMetrics = false
    @AppStorage(DefaultsKey.menuBarSeparateMetrics) private var separateMetrics = false
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        let _ = metricOrder
        let _ = combineTemperatures
        let _ = metricAppearance
        let _ = usageBarNormalColor
        let _ = usageBarElevatedColor
        let _ = usageBarCriticalColor
        let _ = usageBarMediumThreshold
        let _ = usageBarHighThreshold
        let _ = labelStyle
        let _ = networkUploadFirst
        let _ = memoryStyle
        let _ = diskStyle
        let _ = temperatureUnit
        let _ = networkSpeedUnit
        let _ = metricSpacing
        let metrics = activeMetrics
        let lines = separateMetrics ? [] : MenuBarRenderer.lines(for: monitor.snapshot, metrics: metrics)
        // Separate items are their own status items, which macOS seats to
        // the left of the one that was there first.
        let items = separateMetrics
            ? StatusItemController.metricStatusGroups(for: metrics, strings: l10n.s)
                .map { MenuBarRenderer.lines(for: monitor.snapshot, metrics: $0.metrics) }
                .filter { !$0.isEmpty }
            : []
        // The steady state of the hide option: a pending update, a running
        // Keep Awake or a muted microphone brings the real icon back, and the
        // preview does not pretend to know about any of them.
        let iconHidden = hideIconWithMetrics && (!lines.isEmpty || !items.isEmpty)

        HStack(spacing: 12) {
            Spacer()
            Image(systemName: "wifi")
                .foregroundStyle(.white.opacity(0.5))
            if PowerSampler.hasInternalBattery {
                Image(systemName: "battery.75")
                    .foregroundStyle(.white.opacity(0.5))
            }
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                linesView(item)
            }
            if !iconHidden || !lines.isEmpty {
                HStack(spacing: 5) {
                    if !iconHidden {
                        glyph
                            .frame(width: BlackHoleGlyph.pointSize.width,
                                   height: BlackHoleGlyph.pointSize.height)
                    }
                    if !lines.isEmpty {
                        linesView(lines)
                    }
                }
            }
        }
        .font(.system(size: 12))
        .padding(.horizontal, 14)
        .frame(height: 32)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.black.opacity(0.82))
        )
    }

    private func linesView(_ lines: [[MenuBarSegment]]) -> some View {
        let stacked = lines.count > 1
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                HStack(spacing: 0) {
                    ForEach(Array(line.enumerated()), id: \.offset) { _, segment in
                        segmentView(segment, stacked: stacked)
                    }
                }
                .frame(height: MenuBarRenderer.statusLineHeight(stacked: stacked))
            }
        }
    }

    private var activeMetrics: [MenuBarMetric] {
        let _ = cpu
        let _ = gpu
        let _ = memory
        let _ = cpuTemperature
        let _ = gpuTemperature
        let _ = batteryTemperature
        let _ = network
        let _ = diskUsage
        let _ = diskActivity
        let _ = battery
        let _ = batteryTime
        let _ = peripheralBattery
        let _ = power
        let _ = fanSpeed
        let _ = connectedDevices
        return MenuBarMetric.enabled(in: .standard)
    }

    @ViewBuilder
    private func segmentView(_ segment: MenuBarSegment, stacked: Bool) -> some View {
        switch segment {
        case let .text(string):
            Text(string)
                .font(.system(size: MenuBarRenderer.statusFontSize(stacked: stacked),
                              weight: stacked ? .semibold : .medium,
                              design: .monospaced))
                .foregroundStyle(.white)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        case let .symbol(name):
            Image(systemName: name)
                .font(.system(size: stacked ? 8.8 : 10.8, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: stacked ? 9.2 : 11.4, height: stacked ? 9.2 : 11.4)
        case let .largeSymbol(name):
            Image(systemName: name)
                .font(.system(size: 13.6, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 14.2, height: 14.2)
        case let .metricBlock(label, value, minimumValue, style, pressure, warning):
            metricBlock(label: label,
                        value: value,
                        minimumValue: minimumValue,
                        style: style,
                        pressure: pressure,
                        warning: warning)
        case let .usageBarBlock(label, fraction, style, pressure):
            usageBarBlock(label: label,
                          fraction: fraction,
                          style: style,
                          pressure: pressure)
        case let .sparklineBlock(label, values, maxValue, style):
            sparklineBlock(label: label, values: values, maxValue: maxValue, style: style)
        case let .timelineBlock(label, runs, style):
            timelineBlock(label: label, runs: runs, style: style)
        case let .networkSparklineBlock(upValues, downValues, style):
            networkSparklineBlock(upValues: upValues, downValues: downValues, style: style)
        case let .networkBlock(down, up, style):
            let rows = networkUploadFirst ? [("↑", up), ("↓", down)] : [("↓", down), ("↑", up)]
            VStack(alignment: .trailing, spacing: -0.6) {
                Text(rows[0].0 + rows[0].1)
                    .lineLimit(1)
                Text(rows[1].0 + rows[1].1)
                    .lineLimit(1)
            }
            .font(.system(size: MenuBarRenderer.networkBlockFontSize(style: style),
                          weight: .semibold,
                          design: .monospaced))
            .foregroundStyle(.white)
            .frame(width: MenuBarRenderer.rateBlockWidth(style: style),
                   height: style == .readable ? 22 : 20,
                   alignment: .center)
        case let .diskActivityBlock(read, write, style):
            VStack(alignment: .trailing, spacing: -0.6) {
                Text("R\(read)")
                    .lineLimit(1)
                Text("W\(write)")
                    .lineLimit(1)
            }
            .font(.system(size: MenuBarRenderer.networkBlockFontSize(style: style),
                          weight: .semibold,
                          design: .monospaced))
            .foregroundStyle(.white)
            .frame(width: MenuBarRenderer.rateBlockWidth(style: style),
                   height: style == .readable ? 22 : 20,
                   alignment: .center)
        case let .batteryBlock(percent, isCharging, externalConnected, warning, style):
            HStack(spacing: style == .readable ? 5 : 4) {
                Image(systemName: BatteryPowerSupport.menuBarSymbol(percent: percent,
                                                                    isCharging: isCharging,
                                                                    externalConnected: externalConnected))
                    .font(.system(size: style == .readable ? 17 : 15.5, weight: .regular))
                Text("\(max(0, min(100, percent)))%")
                    .font(.system(size: style == .readable ? 13 : 12,
                                  weight: .semibold,
                                  design: .monospaced))
                    .frame(minWidth: style == .readable ? 33 : 30, alignment: .leading)
            }
            .foregroundStyle(MenuBarRenderer.nsColor(for: warning).map { Color(nsColor: $0) } ?? .white)
            .fixedSize(horizontal: true, vertical: true)
        case let .dot(pressure):
            Circle()
                .fill(dotColor(pressure))
                .frame(width: stacked ? 5.5 : 7.5, height: stacked ? 5.5 : 7.5)
        case .separator:
            Text("│")
                .font(.system(size: MenuBarRenderer.statusFontSize(stacked: stacked),
                              weight: .medium,
                              design: .monospaced))
                .foregroundStyle(.white.opacity(0.28))
                .padding(.horizontal, 5)
        }
    }

    private func metricBlock(label: String,
                             value: String,
                             minimumValue: String,
                             style: MenuBarBlockStyle,
                             pressure: MemoryPressure?,
                             warning: BatteryWarning) -> some View {
        VStack(spacing: -1) {
            Text(label)
                .font(.system(size: style == .readable ? 7.2 : 6.6, weight: .medium))
            HStack(spacing: pressure == nil || value.isEmpty ? 0 : 4) {
                if let pressure {
                    Circle()
                        .fill(dotColor(pressure))
                        .frame(width: style == .readable ? 5.2 : 4.8,
                               height: style == .readable ? 5.2 : 4.8)
                }
                if !value.isEmpty {
                    Text(value)
                        .foregroundStyle(MenuBarRenderer.nsColor(for: warning).map { Color(nsColor: $0) } ?? .white)
                        .font(.system(size: style == .readable ? 13 : 12,
                                      weight: .semibold,
                                      design: .monospaced))
                        .frame(minWidth: metricValueMinWidth(minimumValue: minimumValue, style: style),
                               alignment: .center)
                }
            }
        }
        .foregroundStyle(.white)
        .fixedSize(horizontal: true, vertical: true)
    }

    private func usageBarBlock(label: String,
                               fraction: Double?,
                               style: MenuBarBlockStyle,
                               pressure: MemoryPressure?) -> some View {
        let size = MenuBarRenderer.usageBarSize(style: style, showsPressure: pressure != nil)
        let barWidth: CGFloat = style == .readable ? 10 : 9
        let barHeight: CGFloat = style == .readable ? 20 : 18
        let innerHeight = barHeight - 4.2
        let clamped = fraction.map(MenuBarUsageBarSupport.clampedFraction)

        return HStack(spacing: 2) {
            VStack(spacing: -1.8) {
                ForEach(Array(label.prefix(3).enumerated()), id: \.offset) { _, character in
                    Text(String(character))
                        .font(.system(size: style == .readable ? 6.5 : 6.1,
                                      weight: .semibold))
                        .frame(height: (size.height - 2) / 3)
                }
            }
            .frame(width: style == .readable ? 6.5 : 6)

            if let pressure {
                Circle()
                    .fill(dotColor(pressure))
                    .frame(width: style == .readable ? 4.8 : 4.4,
                           height: style == .readable ? 4.8 : 4.4)
                    .padding(.trailing, 0.2)
            }

            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 2.2, style: .continuous)
                    .stroke(Color.white, lineWidth: 1.15)
                if let clamped, clamped > 0 {
                    RoundedRectangle(cornerRadius: 1.2, style: .continuous)
                        .fill(usageBarColor(for: clamped))
                        .frame(width: barWidth - 4.2,
                               height: max(1, innerHeight * clamped))
                        .padding(.bottom, 2.1)
                } else if clamped == nil {
                    Rectangle()
                        .fill(Color.white.opacity(0.55))
                        .frame(width: barWidth - 4.8, height: 1)
                }
            }
            .frame(width: barWidth, height: barHeight)
        }
        .foregroundStyle(.white)
        .frame(width: size.width, height: size.height)
        .fixedSize(horizontal: true, vertical: true)
    }

    private func sparklineBlock(label: String,
                                values: [Double],
                                maxValue: Double?,
                                style: MenuBarBlockStyle) -> some View {
        let color = values.last.map { sparklineColor(fraction: $0) } ?? Color.white.opacity(0.55)
        return graphBlock(label: label, isEmpty: values.count < 2, style: style) {
            solidGraph(runs: MenuBarRenderer.sparklineRuns(values: values, maxValue: maxValue),
                       color: color, lineWidth: 1.4)
        }
    }

    private func timelineBlock(label: String, runs: [[CGPoint]], style: MenuBarBlockStyle) -> some View {
        let color = runs.last?.last.map { sparklineColor(fraction: Double($0.y)) } ?? Color.white.opacity(0.55)
        return graphBlock(label: label, isEmpty: runs.isEmpty, style: style) {
            solidGraph(runs: runs, color: color, lineWidth: 1.4)
        }
    }

    /// Opaque down to the baseline, like the menu bar. The panel's `Sparkline`
    /// fades its fill out, which would show a different graph here.
    private func solidGraph(runs: [[CGPoint]], color: Color, lineWidth: CGFloat) -> some View {
        ZStack {
            TimelineShape(runs: runs, closed: true).fill(color)
            TimelineShape(runs: runs, closed: false)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
        }
    }

    private func graphBlock<Graph: View>(label: String,
                                         isEmpty: Bool,
                                         style: MenuBarBlockStyle,
                                         @ViewBuilder graph: () -> Graph) -> some View {
        let size = MenuBarRenderer.sparklineSize(style: style)
        let labelWidth: CGFloat = style == .readable ? 6.5 : 6
        let plotWidth: CGFloat = size.width - labelWidth - 2
        let plotHeight: CGFloat = style == .readable ? 20 : 18

        return HStack(spacing: 2) {
            VStack(spacing: -1.8) {
                ForEach(Array(label.prefix(3).enumerated()), id: \.offset) { _, character in
                    Text(String(character))
                        .font(.system(size: style == .readable ? 6.5 : 6.1,
                                      weight: .semibold))
                        .frame(height: (size.height - 2) / 3)
                }
            }
            .frame(width: style == .readable ? 6.5 : 6)

            ZStack {
                // Borderless, matching the actual menu bar render — see
                // MenuBarRenderer.sparklineBlockImage for why.
                if !isEmpty {
                    graph()
                } else {
                    Rectangle()
                        .fill(Color.white.opacity(0.55))
                        .frame(width: plotWidth - 0.6, height: 1)
                }
            }
            .frame(width: plotWidth, height: plotHeight)
        }
        .foregroundStyle(.white)
        .frame(width: size.width, height: size.height)
        .fixedSize(horizontal: true, vertical: true)
    }

    /// Mirrors `MenuBarRenderer.sparklineBlockImage`'s color choice: the same
    /// Settings-driven Normal/Medium/High colors at every tier, for every
    /// metric — no per-metric hue any more, so this preview stays truthful
    /// to what actually renders in the menu bar.
    private func sparklineColor(fraction: Double) -> Color {
        let level = MenuBarUsageBarSupport.currentLevel(for: fraction)
        let hex = MenuBarUsageBarSupport.currentColorHex(for: level)
        let rgb = MenuBarUsageBarSupport.rgb(for: hex, fallback: MenuBarUsageBarSupport.defaultNormalColor)
        return Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }

    /// Mirrors `MenuBarRenderer.networkSparklineBlockImage`'s butterfly
    /// layout: up in its natural bottom-up orientation (its baseline already
    /// sits at the shared center line), down flipped vertically so its
    /// baseline sits at that same center line but grows downward instead.
    private func networkSparklineBlock(upValues: [Double],
                                       downValues: [Double],
                                       style: MenuBarBlockStyle) -> some View {
        let size = MenuBarRenderer.sparklineSize(style: style)
        let labelWidth: CGFloat = style == .readable ? 6.5 : 6
        let plotWidth: CGFloat = size.width - labelWidth - 2
        let plotHeight: CGFloat = style == .readable ? 20 : 18
        let sharedPeak = max(upValues.max() ?? 0, downValues.max() ?? 0, 0.0001)
        let upColor = networkColor(hex: MenuBarUsageBarSupport.currentNetworkColorHex(for: .upload))
        let downColor = networkColor(hex: MenuBarUsageBarSupport.currentNetworkColorHex(for: .download))

        return HStack(spacing: 2) {
            VStack(spacing: -1.8) {
                ForEach(Array("NET".enumerated()), id: \.offset) { _, character in
                    Text(String(character))
                        .font(.system(size: style == .readable ? 6.5 : 6.1, weight: .semibold))
                        .frame(height: (size.height - 2) / 3)
                }
            }
            .frame(width: labelWidth)

            VStack(spacing: 0) {
                if upValues.count >= 2 {
                    solidGraph(runs: MenuBarRenderer.sparklineRuns(values: upValues, maxValue: sharedPeak),
                               color: upColor, lineWidth: 1.2)
                } else {
                    Color.clear
                }
                Rectangle().fill(Color.white.opacity(0.35)).frame(height: 0.6)
                if downValues.count >= 2 {
                    solidGraph(runs: MenuBarRenderer.sparklineRuns(values: downValues, maxValue: sharedPeak),
                               color: downColor, lineWidth: 1.2)
                        .scaleEffect(x: 1, y: -1)
                } else {
                    Color.clear
                }
            }
            .frame(width: plotWidth, height: plotHeight)
        }
        .foregroundStyle(.white)
        .frame(width: size.width, height: size.height)
        .fixedSize(horizontal: true, vertical: true)
    }

    private func networkColor(hex: String) -> Color {
        let rgb = MenuBarUsageBarSupport.rgb(for: hex, fallback: MenuBarUsageBarSupport.defaultNormalColor)
        return Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }

    private func usageBarColor(for fraction: Double) -> Color {
        let level = MenuBarUsageBarSupport.currentLevel(for: fraction)
        let hex = MenuBarUsageBarSupport.currentColorHex(for: level)
        let rgb = MenuBarUsageBarSupport.rgb(for: hex,
                                             fallback: MenuBarUsageBarSupport.defaultNormalColor)
        return Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }

    private func metricValueMinWidth(minimumValue: String, style: MenuBarBlockStyle) -> CGFloat {
        switch minimumValue {
        case "100% 999°":
            return style == .readable ? 62 : 56
        case "100%", "999°":
            return style == .readable ? 33 : 30
        case "99W":
            return style == .readable ? 28 : 25
        case "100%+9":
            return style == .readable ? 50 : 46
        default:
            return 0
        }
    }

    private func dotColor(_ pressure: MemoryPressure) -> Color {
        switch pressure {
        case .normal: return .green
        case .warning: return .yellow
        case .critical: return .red
        case .unknown: return .gray
        }
    }

    private var glyph: some View {
        Group {
            if let image = BlackHoleGlyph.image(active: true) {
                Image(nsImage: image).renderingMode(.template)
            } else {
                Image(systemName: "circle.fill")
            }
        }
        .foregroundStyle(.white)
    }
}

/// Runs of unit-square points, as the line alone or closed down to the
/// baseline for the fill. The gaps between runs stay empty.
private struct TimelineShape: Shape {
    let runs: [[CGPoint]]
    let closed: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for run in runs {
            guard let first = run.first, let last = run.last else { continue }
            path.addLines(run.map { point($0, in: rect) })
            if closed {
                path.addLine(to: point(CGPoint(x: last.x, y: 0), in: rect))
                path.addLine(to: point(CGPoint(x: first.x, y: 0), in: rect))
                path.closeSubpath()
            }
        }
        return path
    }

    private func point(_ unit: CGPoint, in rect: CGRect) -> CGPoint {
        CGPoint(x: rect.minX + rect.width * unit.x, y: rect.maxY - rect.height * unit.y)
    }
}
