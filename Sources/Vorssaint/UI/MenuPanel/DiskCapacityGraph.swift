// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Same physical usage as the disk bar, on an absolute 0–100% scale.
struct DiskCapacityGraph: View {
    typealias Point = DiskCapacityHistory.Point
    typealias Period = DiskCapacityHistory.Period
    typealias Plot = DiskCapacityHistory.Plot

    let points: [Point]
    @ObservedObject private var l10n = L10n.shared
    @State private var period = Period.hour
    @State private var hover: (x: CGFloat, width: CGFloat)?

    private var locale: Locale { l10n.language.formattingLocale() }

    var body: some View {
        if let latest = points.last {
            let segments = DiskCapacityHistory.segments(points, period: period)
            let selected = hover.flatMap {
                Plot(width: $0.width, end: latest.date, period: period).sample(at: $0.x, in: segments)
            }
            VStack(spacing: 6) {
                Picker(l10n.s.monitorItemDiskUsage, selection: $period) {
                    ForEach(Period.allCases, id: \.self) { span in
                        Text(Self.label(span, locale: locale)).tag(span)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                GeometryReader { geometry in
                    plot(segments, end: latest.date, selected: selected)
                        .contentShape(Rectangle())
                        .onContinuousHover { phase in
                            if case .active(let position) = phase, geometry.size.width > 0 {
                                hover = (position.x, geometry.size.width)
                            } else {
                                hover = nil
                            }
                        }
                }
                .frame(height: 62)
                .graphCeilingLabel(MetricFormat.percent(1))
                .accessibilityElement()
                .accessibilityLabel(l10n.s.monitorItemDiskUsage)
                .accessibilityValue(readout(selected ?? latest))
                HStack(spacing: 4) {
                    if let selected = selected ?? (hover == nil && points.count == 1 ? latest : nil) {
                        Text(readout(selected))
                            .foregroundStyle(.primary)
                    } else {
                        Text(tick(latest.date.addingTimeInterval(-period.duration)))
                        Spacer()
                        Text(tick(latest.date))
                    }
                }
                .font(.system(size: 10))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
        }
    }

    static func label(_ span: Period, locale: Locale) -> String {
        let style = Duration.UnitsFormatStyle(allowedUnits: span.rawValue <= 24 ? [.hours] : [.days],
                                              width: .abbreviated)
        return Duration.seconds(span.duration).formatted(style.locale(locale))
    }

    private func tick(_ date: Date) -> String {
        if period == .hour { return date.formatted(.dateTime.hour().minute().locale(locale)) }
        if period == .day { return date.formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(locale)) }
        return date.formatted(.dateTime.day().month(.abbreviated).locale(locale))
    }

    private func readout(_ point: Point) -> String {
        let date = point.date.formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(locale))
        let percent = point.fraction.formatted(.percent.precision(.fractionLength(1)).locale(locale))
        return "\(date)  ·  \(percent) \(l10n.s.diskUsed)"
    }

    private func plot(_ segments: [[Point]], end: Date, selected: Point?) -> some View {
        Canvas { context, size in
            let plot = Plot(width: size.width, end: end, period: period)
            let height = max(size.height - 6, 0)
            func position(_ point: Point) -> CGPoint {
                CGPoint(x: plot.x(point), y: 3 + CGFloat(1 - point.fraction) * height)
            }
            let baseline = height + 3
            var grid = Path()
            for tick in 1...4 {
                let y = 3 + height * CGFloat(tick) / 4
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(grid, with: .color(.secondary.opacity(0.2)), lineWidth: 0.5)
            let tint = Color.accentColor
            for segment in segments {
                guard let first = segment.first, let last = segment.last else { continue }
                let start = position(first)
                let stop = position(last)
                var line = Path()
                line.move(to: start)
                for point in segment.dropFirst() { line.addLine(to: position(point)) }
                var area = line
                area.addLine(to: CGPoint(x: stop.x, y: baseline))
                area.addLine(to: CGPoint(x: start.x, y: baseline))
                area.closeSubpath()
                context.fill(area, with: .linearGradient(
                    Gradient(colors: [tint.opacity(0.75), tint.opacity(0.28)]),
                    startPoint: .zero, endPoint: CGPoint(x: 0, y: baseline)))
                context.stroke(line, with: .color(tint), lineWidth: 1.5)
                // A fresh history or a short mount still has a visible mark.
                let radius = Plot.dotRadius
                if stop.x - start.x < radius {
                    context.stroke(area, with: .color(tint.opacity(0.55)), lineWidth: 2)
                    context.fill(Path(ellipseIn: CGRect(x: stop.x - radius, y: stop.y - radius,
                                                        width: radius * 2, height: radius * 2)),
                                 with: .color(tint))
                }
            }
            if let selected {
                let point = position(selected)
                var guide = Path()
                guide.move(to: CGPoint(x: point.x, y: 0))
                guide.addLine(to: CGPoint(x: point.x, y: baseline))
                context.stroke(guide, with: .color(.primary.opacity(0.6)), lineWidth: 1)
                let dot = Path(ellipseIn: CGRect(x: point.x - 2.5, y: point.y - 2.5, width: 5, height: 5))
                context.fill(dot, with: .color(tint))
                context.stroke(dot, with: .color(.primary), lineWidth: 1)
            }
        }
    }
}
