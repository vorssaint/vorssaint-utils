// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

struct FanControlCurveEditor: View {
    let strings: FanControlFeatureStrings
    @Binding var curves: [FanControlCurve]
    let snapshot: FanControlSnapshot
    let temperatureUnit: TemperatureUnit
    let disabled: Bool
    @AppStorage(DefaultsKey.fanControlShowLivePosition) private var showLivePosition = true

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(curves.indices, id: \.self) { index in
                curveRule(at: index)
                if index < curves.count - 1 { Divider().opacity(0.55) }
            }

            if let source = nextAvailableSource {
                Button {
                    curves.append(FanControlCurve(
                        sensor: source,
                        points: FanControlConfiguration.defaultCurve.points
                    ))
                } label: {
                    Label(strings.addSensor, systemImage: "plus.circle")
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
                .disabled(disabled)
            }

            Toggle(strings.showLivePosition, isOn: $showLivePosition)
                .font(.system(size: 10))
                .toggleStyle(.checkbox)
                .controlSize(.mini)
        }
    }

    @ViewBuilder
    private func curveRule(at curveIndex: Int) -> some View {
        let curve = curveBinding(at: curveIndex)
        let sensorTemperature = temperature(for: curve.wrappedValue.sensor)
        let formattedReading = sensorTemperature.map(formattedTemperature)
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Picker(strings.sensor, selection: curve.sensor) {
                    ForEach(sourceOptions(at: curveIndex)) { source in
                        Text(sourceName(source)).tag(source)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.small)
                .disabled(disabled)

                Spacer(minLength: 4)

                if let formattedReading {
                    Text(formattedReading)
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                if curves.count > 1 {
                    Button {
                        curves.remove(at: curveIndex)
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help(strings.removeSensor)
                    .accessibilityLabel(strings.removeSensor)
                    .disabled(disabled)
                }
            }

            FanControlCurveGraph(points: curve.points,
                                 liveTemperature: showLivePosition ? sensorTemperature : nil,
                                 accessibilityLabel: strings.curveGraph,
                                 accessibilityValue: formattedReading ?? "",
                                 disabled: disabled)
                .id(curve.wrappedValue.sensor)
                .frame(height: 92)

            HStack {
                Text(strings.temperature)
                Spacer()
                Text(strings.fanSpeed)
                Spacer().frame(width: 20)
            }
            .font(.system(size: 9.5))
            .foregroundStyle(.secondary)

            ForEach(curve.wrappedValue.points.indices, id: \.self) { pointIndex in
                pointRow(curveIndex: curveIndex, pointIndex: pointIndex)
            }

            if curve.wrappedValue.points.count < FanControlPolicy.maximumCurvePointCount,
               FanControlPolicy.nextCurvePoint(for: curve.wrappedValue.points) != nil {
                Button {
                    guard let updated = FanControlPolicy.addingCurvePoint(to: curves[curveIndex].points) else { return }
                    curves[curveIndex].points = updated
                } label: {
                    Label(strings.addPoint, systemImage: "plus")
                }
                .buttonStyle(.borderless)
                .controlSize(.mini)
                .disabled(disabled)
            }
        }
    }

    private func pointRow(curveIndex: Int, pointIndex: Int) -> some View {
        let point = curves[curveIndex].points[pointIndex]
        return HStack(spacing: 5) {
            Text(formattedTemperature(Double(point.temperature)))
                .font(.system(size: 10).monospacedDigit())
                .frame(width: 42, alignment: .trailing)
            Stepper(strings.temperature,
                    value: temperatureBinding(curveIndex: curveIndex,
                                              pointIndex: pointIndex),
                    in: temperatureRange(curveIndex: curveIndex, pointIndex: pointIndex))
                .labelsHidden()
                .controlSize(.mini)
                .accessibilityValue(formattedTemperature(Double(point.temperature)))
                .disabled(disabled)

            Spacer(minLength: 4)

            Text("\(point.coolingLevel)%")
                .font(.system(size: 10).monospacedDigit())
                .frame(width: 34, alignment: .trailing)
            Stepper(strings.fanSpeed,
                    value: levelBinding(curveIndex: curveIndex,
                                        pointIndex: pointIndex),
                    in: levelRange(curveIndex: curveIndex, pointIndex: pointIndex),
                    step: FanControlPolicy.coolingLevelStep)
                .labelsHidden()
                .controlSize(.mini)
                .accessibilityValue("\(point.coolingLevel)%")
                .disabled(disabled)

            Button {
                var points = curves[curveIndex].points
                points.remove(at: pointIndex)
                curves[curveIndex].points = points
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .frame(width: 16)
            .help(strings.removePoint)
            .accessibilityLabel(strings.removePoint)
            .disabled(disabled
                      || curves[curveIndex].points.count <= FanControlPolicy.minimumCurvePointCount)
        }
    }

    private func curveBinding(at index: Int) -> Binding<FanControlCurve> {
        Binding(
            get: { curves[index] },
            set: { curves[index] = $0 }
        )
    }

    private func temperatureBinding(curveIndex: Int, pointIndex: Int) -> Binding<Int> {
        Binding(
            get: { curves[curveIndex].points[pointIndex].temperature },
            set: { curves[curveIndex].points[pointIndex].temperature = $0 }
        )
    }

    private func levelBinding(curveIndex: Int, pointIndex: Int) -> Binding<Int> {
        Binding(
            get: { curves[curveIndex].points[pointIndex].coolingLevel },
            set: { curves[curveIndex].points[pointIndex].coolingLevel = $0 }
        )
    }

    private func temperatureRange(curveIndex: Int, pointIndex: Int) -> ClosedRange<Int> {
        let points = curves[curveIndex].points
        let lower = pointIndex == 0
            ? FanControlPolicy.minimumCurveTemperature
            : points[pointIndex - 1].temperature + 1
        let upper = pointIndex == points.count - 1
            ? FanControlPolicy.maximumCurveTemperature
            : points[pointIndex + 1].temperature - 1
        return lower...max(lower, upper)
    }

    private func levelRange(curveIndex: Int, pointIndex: Int) -> ClosedRange<Int> {
        let points = curves[curveIndex].points
        let lower = pointIndex == 0
            ? FanControlPolicy.minimumCoolingLevel
            : points[pointIndex - 1].coolingLevel
        let upper = pointIndex == points.count - 1
            ? FanControlPolicy.maximumCoolingLevel
            : points[pointIndex + 1].coolingLevel
        return lower...max(lower, upper)
    }

    private func sourceOptions(at index: Int) -> [FanControlTemperatureSource] {
        let current = curves[index].sensor
        let detected = snapshot.availableTemperatureSources
        let base = detected.isEmpty ? Set(FanControlTemperatureSource.allCases) : detected
        let used = Set(curves.enumerated().compactMap { $0.offset == index ? nil : $0.element.sensor })
        return FanControlTemperatureSource.allCases.filter {
            ($0 == current || (base.contains($0) && !used.contains($0)))
        }
    }

    private var nextAvailableSource: FanControlTemperatureSource? {
        let used = Set(curves.map(\.sensor))
        let detected = snapshot.availableTemperatureSources
        let candidates = detected.isEmpty ? FanControlTemperatureSource.allCases
                                          : FanControlTemperatureSource.allCases.filter(detected.contains)
        return candidates.first { !used.contains($0) }
    }

    private func temperature(for source: FanControlTemperatureSource) -> Double? {
        snapshot.temperatures?.first { $0.source == source }?.celsius
    }

    private func formattedTemperature(_ celsius: Double) -> String {
        MetricFormat.temperature(celsius, unit: temperatureUnit)
    }

    private func sourceName(_ source: FanControlTemperatureSource) -> String {
        switch source {
        case .averageSoC: return strings.averageSoC
        case .hottestSoC: return strings.hottestSoC
        case .averageCPU: return strings.averageCPU
        case .hottestCPU: return strings.hottestCPU
        case .hottestGPU: return strings.hottestGPU
        }
    }
}

private struct FanControlCurveGraph: View {
    @Binding var points: [FanControlCurvePoint]
    let liveTemperature: Double?
    let accessibilityLabel: String
    let accessibilityValue: String
    let disabled: Bool
    @State private var draggedPoint: Int?
    @State private var lastPointClick: (point: FanControlCurvePoint, date: Date)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let curvePoints = points
            let line = linePositions(in: size)
            let curvePath = Path { $0.addLines(line) }
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(0.035))

                ForEach(0..<5, id: \.self) { index in
                    let fraction = CGFloat(index) / 4
                    Path { path in
                        path.move(to: CGPoint(x: 6, y: 6 + fraction * (geometry.size.height - 12)))
                        path.addLine(to: CGPoint(x: geometry.size.width - 6,
                                                 y: 6 + fraction * (geometry.size.height - 12)))
                    }
                    .stroke(Color.secondary.opacity(0.14), lineWidth: 0.5)
                }

                curvePath.stroke(Color.cyan,
                                 style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

                ForEach(curvePoints.indices, id: \.self) { index in
                    Circle()
                        .fill(Color.cyan)
                        .overlay(Circle().stroke(Color.white.opacity(0.9), lineWidth: 1))
                        .frame(width: draggedPoint == index ? 10 : 8,
                               height: draggedPoint == index ? 10 : 8)
                        .position(position(for: curvePoints[index], in: size))
                }

                if let liveTemperature,
                   let reading = FanControlPolicy.curveOperatingPoint(points: curvePoints,
                                                                      temperature: liveTemperature) {
                    FanControlCurveMarker(position: position(temperature: reading.temperature,
                                                             level: reading.level, in: size),
                                          temperature: reading.temperature,
                                          line: line,
                                          animated: !reduceMotion)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 3)
                .onChanged { value in
                    if draggedPoint == nil {
                        lastPointClick = nil
                        draggedPoint = nearestPoint(to: value.startLocation, in: size)
                    }
                    guard let draggedPoint else { return }
                    movePoint(at: draggedPoint, to: value.location, in: size)
                }
                .onEnded { _ in draggedPoint = nil }
                .exclusively(before: SpatialTapGesture().onEnded { value in
                    let location = value.location
                    if let index = nearestPoint(to: location, in: size),
                       squaredDistance(position(for: points[index], in: size), location) <= 36 {
                        clickPoint(at: index)
                        return
                    }
                    lastPointClick = nil
                    let hitStyle = StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round)
                    let hitArea = curvePath.strokedPath(hitStyle)
                    let clickedTemperature = temperature(at: location.x, in: size)
                    guard hitArea.contains(location),
                          let updated = FanControlPolicy.addingCurvePoint(to: points,
                                                                        at: clickedTemperature) else { return }
                    points = updated
                }))
            .allowsHitTesting(!disabled)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(accessibilityValue)
    }

    /// The drawn line, with the first and last levels carried flat to the axis edges.
    private func linePositions(in size: CGSize) -> [CGPoint] {
        guard let first = points.first, let last = points.last else { return [] }
        return [position(temperature: Double(FanControlPolicy.minimumCurveTemperature),
                         level: Double(first.coolingLevel), in: size)]
            + points.map { position(for: $0, in: size) }
            + [position(temperature: Double(FanControlPolicy.maximumCurveTemperature),
                        level: Double(last.coolingLevel), in: size)]
    }

    private func position(for point: FanControlCurvePoint, in size: CGSize) -> CGPoint {
        position(temperature: Double(point.temperature), level: Double(point.coolingLevel), in: size)
    }

    private func position(temperature: Double, level: Double, in size: CGSize) -> CGPoint {
        let width = max(1, size.width - 12)
        let height = max(1, size.height - 12)
        let x = (temperature - Double(FanControlPolicy.minimumCurveTemperature))
            / Double(FanControlPolicy.maximumCurveTemperature
                     - FanControlPolicy.minimumCurveTemperature)
        let y = 1 - level / Double(FanControlPolicy.maximumCoolingLevel)
        return CGPoint(x: 6 + CGFloat(x) * width, y: 6 + CGFloat(y) * height)
    }

    private func nearestPoint(to location: CGPoint, in size: CGSize) -> Int? {
        points.indices.min { left, right in
            squaredDistance(position(for: points[left], in: size), location)
                < squaredDistance(position(for: points[right], in: size), location)
        }
    }

    private func squaredDistance(_ lhs: CGPoint, _ rhs: CGPoint) -> CGFloat {
        let x = lhs.x - rhs.x
        let y = lhs.y - rhs.y
        return x * x + y * y
    }

    private func temperature(at x: CGFloat, in size: CGSize) -> Int {
        let width = max(1, size.width - 12)
        let fraction = min(1, max(0, (x - 6) / width))
        let temperatureRange = FanControlPolicy.maximumCurveTemperature
            - FanControlPolicy.minimumCurveTemperature
        return FanControlPolicy.minimumCurveTemperature
            + Int((fraction * CGFloat(temperatureRange)).rounded())
    }

    /// A double click removes the point. Pairing the clicks here, not with a two-click gesture,
    /// keeps adding a point immediate and never removes the one the first click just added.
    private func clickPoint(at index: Int) {
        guard let last = lastPointClick, last.point == points[index],
              Date().timeIntervalSince(last.date) <= NSEvent.doubleClickInterval else {
            lastPointClick = (points[index], Date())
            return
        }
        lastPointClick = nil
        guard points.count > FanControlPolicy.minimumCurvePointCount else { return }
        points.remove(at: index)
    }

    private func movePoint(at index: Int, to location: CGPoint, in size: CGSize) {
        guard points.indices.contains(index) else { return }
        let height = max(1, size.height - 12)
        let y = min(1, max(0, (location.y - 6) / height))
        var temperature = temperature(at: location.x, in: size)
        var level = Int(((1 - y) * CGFloat(FanControlPolicy.maximumCoolingLevel)
                         / CGFloat(FanControlPolicy.coolingLevelStep)).rounded())
            * FanControlPolicy.coolingLevelStep

        if index > 0 {
            temperature = max(temperature, points[index - 1].temperature + 1)
            level = max(level, points[index - 1].coolingLevel)
        }
        if index + 1 < points.count {
            temperature = min(temperature, points[index + 1].temperature - 1)
            level = min(level, points[index + 1].coolingLevel)
        }
        temperature = min(FanControlPolicy.maximumCurveTemperature,
                          max(FanControlPolicy.minimumCurveTemperature, temperature))
        level = min(FanControlPolicy.maximumCoolingLevel,
                    max(FanControlPolicy.minimumCoolingLevel, level))
        points[index] = FanControlCurvePoint(temperature: temperature, coolingLevel: level)
    }
}

/// Core Animation moves the dot, so SwiftUI does not re-evaluate the graph on every frame.
private struct FanControlCurveMarker: NSViewRepresentable {
    let position: CGPoint
    let temperature: Double
    let line: [CGPoint]
    let animated: Bool

    func makeNSView(context: Context) -> FanControlCurveMarkerView { FanControlCurveMarkerView() }

    func updateNSView(_ view: FanControlCurveMarkerView, context: Context) {
        view.move(to: position, temperature: temperature, along: line, animated: animated)
    }
}

private final class FanControlCurveMarkerView: NSView {
    private let dot = CALayer()
    private var line: [CGPoint] = []
    private var shownTemperature = 0.0

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        dot.bounds = CGRect(x: 0, y: 0, width: 12, height: 12)
        dot.cornerRadius = 6
        dot.backgroundColor = NSColor.systemRed.cgColor
        dot.borderColor = NSColor.white.withAlphaComponent(0.9).cgColor
        dot.borderWidth = 1
        layer?.addSublayer(dot)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func move(to position: CGPoint, temperature: Double, along line: [CGPoint], animated: Bool) {
        if !animated { dot.removeAnimation(forKey: "slide") }
        let lineChanged = line != self.line
        // A steady Mac's reading still wavers by a degree; the dot rests until it really moves.
        guard lineChanged || abs(temperature - shownTemperature) >= FanControlPolicy.curveHysteresis else { return }
        self.line = line
        shownTemperature = temperature
        let start = dot.presentation()?.position ?? dot.position
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dot.position = position
        CATransaction.commit()
        // An edited or resized line moves under the dot, so the dot goes with it at once.
        guard animated, !lineChanged else {
            dot.removeAnimation(forKey: "slide")
            return
        }
        let corners = line.filter { $0.x > min(start.x, position.x) && $0.x < max(start.x, position.x) }
        let path = CGMutablePath()
        path.addLines(between: [start] + (start.x < position.x ? corners : corners.reversed()) + [position])
        let slide = CAKeyframeAnimation(keyPath: "position")
        slide.path = path
        slide.calculationMode = .paced
        slide.timingFunction = CAMediaTimingFunction(name: .easeOut)
        // Slightly longer than the one-second refresh, so a steady climb never stops between readings.
        slide.duration = 1.2
        slide.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        dot.add(slide, forKey: "slide")
    }
}
