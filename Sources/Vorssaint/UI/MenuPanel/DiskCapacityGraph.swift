// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Same physical usage as the disk bar, on an absolute 0–100% scale.
struct DiskCapacityGraph: View {
    typealias Point = DiskCapacityHistory.Point
    typealias Period = DiskCapacityHistory.Period

    let points: [Point]
    @ObservedObject private var l10n = L10n.shared
    @State private var period = Period.hour
    @State private var hover: Double?

    private var locale: Locale { l10n.language.formattingLocale() }

    var body: some View {
        if let latest = points.last {
            let segments = DiskCapacityHistory.segments(points, period: period)
            let selected = pointedSample(in: segments, end: latest.date)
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
                                hover = position.x / geometry.size.width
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
                    if let selected = selected ?? (points.count == 1 ? latest : nil) {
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

    private func pointedSample(in segments: [[Point]], end: Date) -> Point? {
        guard let hover else { return nil }
        let target = end.addingTimeInterval((hover - 1) * period.duration)
        // Snap to an isolated point, but don't report a reading inside a gap.
        let tolerance = period.duration * 0.015
        var nearest: Point?
        for segment in segments {
            guard let start = segment.first, let stop = segment.last,
                  target.timeIntervalSince(start.date) >= -tolerance,
                  target.timeIntervalSince(stop.date) <= tolerance else { continue }
            for point in segment {
                if let nearest, abs(nearest.date.timeIntervalSince(target)) <= abs(point.date.timeIntervalSince(target)) {
                    continue
                }
                nearest = point
            }
        }
        return nearest
    }

    private func plot(_ segments: [[Point]], end: Date, selected: Point?) -> some View {
        Canvas { context, size in
            let width = max(size.width - 6, 0)
            let height = max(size.height - 6, 0)
            func position(_ point: Point) -> CGPoint {
                CGPoint(x: 3 + CGFloat(1 + point.date.timeIntervalSince(end) / period.duration) * width,
                        y: 3 + CGFloat(1 - point.fraction) * height)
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
                if stop.x - start.x < 2 {
                    context.stroke(area, with: .color(tint.opacity(0.55)), lineWidth: 2)
                    context.fill(Path(ellipseIn: CGRect(x: stop.x - 2, y: stop.y - 2, width: 4, height: 4)),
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
