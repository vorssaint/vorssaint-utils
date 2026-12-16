// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct FanControlSection: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = FanControlService.shared
    @AppStorage(DefaultsKey.fanControlMode) private var modeRaw = FanControlMode.system.rawValue
    @AppStorage(DefaultsKey.fanControlCoolingLevel) private var coolingLevel =
        FanControlPolicy.defaultCoolingLevel
    @AppStorage(DefaultsKey.fanControlCurves) private var curvesStorage =
        FanControlConfiguration.defaultCurvesStorage
    @AppStorage(DefaultsKey.fanControlResume) private var resume = false
    @AppStorage(DefaultsKey.temperatureUnit) private var temperatureUnit =
        TemperatureUnit.celsius.rawValue
    var collapsible = true
    var fallbackFanSpeeds: [Double] = []

    private var strings: FanControlFeatureStrings {
        FeatureStrings.fanControl(l10n.language)
    }

    var body: some View {
        PanelSection(.fanControl, title: strings.title, collapsible: collapsible) {
            FanControlCardContent(strings: strings,
                                  betaLabel: l10n.s.betaBadge,
                                  snapshot: service.snapshot,
                                  fallbackFanSpeeds: fallbackFanSpeeds,
                                  accessState: service.accessState,
                                  error: service.error,
                                  isWorking: service.isWorking,
                                  systemControlUnconfirmed: service.awaitingSystemControl,
                                  interruption: service.interruption,
                                  mode: modeBinding,
                                  coolingLevel: $coolingLevel,
                                  curves: curvesBinding,
                                  resume: $resume,
                                  temperatureUnit: displayTemperatureUnit,
                                  authorize: service.authorize,
                                  applyConfiguration: service.applyConfiguration,
                                  stopCooling: service.returnToSystem)
                .panelCard()
                .onAppear { service.panelDidAppear() }
                .onDisappear { service.panelDidDisappear() }
                .onChange(of: resume) { _, _ in service.resumePreferenceDidChange() }
        }
    }

    private var modeBinding: Binding<FanControlMode> {
        Binding(
            get: { FanControlMode(rawValue: modeRaw) ?? .system },
            set: { selection in
                modeRaw = selection.rawValue
                if selection == .system { service.forgetResume() }
            }
        )
    }

    private var curvesBinding: Binding<[FanControlCurve]> {
        Binding(
            get: {
                FanControlConfiguration.decodeCurves(curvesStorage)
                    ?? [FanControlConfiguration.defaultCurve]
            },
            set: { curves in
                if let encoded = FanControlConfiguration.encodeCurves(curves) {
                    curvesStorage = encoded
                }
            }
        )
    }

    private var displayTemperatureUnit: TemperatureUnit {
        TemperatureUnit(rawValue: temperatureUnit) ?? .celsius
    }
}

struct FanControlCardContent: View {
    let strings: FanControlFeatureStrings
    let betaLabel: String
    let snapshot: FanControlSnapshot
    let fallbackFanSpeeds: [Double]
    let accessState: FanControlService.AccessState
    let error: FanControlErrorCode?
    let isWorking: Bool
    let systemControlUnconfirmed: Bool
    let interruption: FanControlInterruption?
    @Binding var mode: FanControlMode
    @Binding var coolingLevel: Int
    @Binding var curves: [FanControlCurve]
    @Binding var resume: Bool
    let temperatureUnit: TemperatureUnit
    let authorize: () -> Void
    let applyConfiguration: (FanControlConfiguration) -> Void
    let stopCooling: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            statusHeader

            if showsFallbackSpeeds {
                fallbackFanRows
            } else if !snapshot.fans.isEmpty {
                fanRows
            }

            if error != .helperUnavailable, error != .controlFailed {
                temperatureSummary
            }

            if let message = stateMessage {
                Text(message)
                    .font(.system(size: 10))
                    .foregroundStyle(messageIsError ? Color.red : Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if canConfigure {
                modePicker
                switch mode {
                case .system:
                    EmptyView()
                case .manual:
                    manualControl
                case .curve:
                    FanControlCurveEditor(strings: strings,
                                          curves: $curves,
                                          snapshot: snapshot,
                                          temperatureUnit: temperatureUnit,
                                          disabled: isWorking)
                    if !curveCanRun {
                        Text(strings.curveUnavailable)
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            action

            if canConfigure, mode != .system {
                Toggle(strings.resumeAfterRestart, isOn: $resume)
                    .font(.system(size: 10.5, weight: .medium))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }

            if controlsCanAppear {
                Text(strings.safetyCaption)
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.secondary.opacity(0.84))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var temperatureSummary: some View {
        let readings = snapshot.temperatures ?? []
        let targets: [(FanControlTemperatureSource, String)] = [
            (.hottestSoC, strings.hottestSoC),
            (.hottestCPU, strings.hottestCPU),
            (.hottestGPU, strings.hottestGPU)
        ]

        let formatted: [String] = targets.compactMap { target -> String? in
            let (source, name) = target
            guard let reading = readings.first(where: { $0.source == source }) else {
                return source == .hottestGPU && snapshot.gpuPoweredDown == true ? strings.gpuIdle : nil
            }
            return "\(name) \(MetricFormat.temperature(reading.celsius, unit: temperatureUnit))"
        }

        if !formatted.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                Text(strings.temperature)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)

                Text(formatted.joined(separator: " · "))
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 2)
        }
    }

    private var modePicker: some View {
        Picker(strings.mode, selection: $mode) {
            Text(strings.systemControl).tag(FanControlMode.system)
            Text(strings.manualControl).tag(FanControlMode.manual)
            Text(strings.customCurve).tag(FanControlMode.curve)
        }
        .pickerStyle(.segmented)
        .controlSize(.small)
        .disabled(isWorking)
    }

    private var manualControl: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(strings.coolingIntensity)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(selectedCoolingLevel)%")
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
            }
            Slider(value: coolingLevelBinding,
                   in: Double(FanControlPolicy.minimumCoolingLevel)...Double(FanControlPolicy.maximumCoolingLevel),
                   step: Double(FanControlPolicy.coolingLevelStep))
                .controlSize(.small)
                .disabled(isWorking)
        }
    }

    private var statusHeader: some View {
        let cooling = snapshot.isCooling && !systemControlUnconfirmed
        return HStack(spacing: 8) {
            SpinningIcon(
                systemName: cooling ? "fanblades.fill" : "fanblades",
                color: cooling ? .systemCyan : .secondaryLabelColor,
                revolutionsPerSecond: iconRevolutionsPerSecond
            )
            .frame(width: 24, height: 22)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(strings.title)
                        .font(.system(size: 12, weight: .semibold))
                    Text(betaLabel)
                        .font(.system(size: 7.5, weight: .bold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.accentColor))
                }
                Text(statusText)
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(cooling ? Color.cyan : Color.secondary)
                    .accessibilityIdentifier("fanControl.status")
            }
            Spacer()
            if isWorking { ProgressView().controlSize(.small) }
        }
    }

    /// The fan rows show live speeds read without the helper when it has no
    /// fans to report or the connection to it is lost.
    private var showsFallbackSpeeds: Bool {
        !fallbackFanSpeeds.isEmpty && (snapshot.fans.isEmpty || error == .helperUnavailable)
    }

    /// The icon follows the same reading as the fan rows. A lost helper leaves
    /// its last sample in place; without a live reading the icon stands still
    /// rather than keep the old pace.
    var iconRevolutionsPerSecond: Double {
        if showsFallbackSpeeds {
            return FanControlPolicy.iconRevolutionsPerSecond(fallbackSpeeds: fallbackFanSpeeds,
                                                             maxima: snapshot.fans)
        }
        guard error != .helperUnavailable else { return 0 }
        return FanControlPolicy.iconRevolutionsPerSecond(fans: snapshot.fans)
    }

    private var fanRows: some View {
        VStack(spacing: 5) {
            ForEach(snapshot.fans) { fan in
                HStack(spacing: 6) {
                    Text(String(format: strings.fanNameFormat, fan.index + 1))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(String(format: strings.currentRPMFormat,
                                    Int(fan.actualRPM.rounded())))
                            .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        if fan.isManuallyControlled {
                            Text(String(format: strings.targetRPMFormat,
                                        Int(fan.targetRPM.rounded())))
                                .font(.system(size: 9.5).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 1)
    }

    private var fallbackFanRows: some View {
        VStack(spacing: 5) {
            ForEach(fallbackFanSpeeds.indices, id: \.self) { index in
                HStack(spacing: 6) {
                    Text(String(format: strings.fanNameFormat, index + 1))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: strings.currentRPMFormat,
                                Int(fallbackFanSpeeds[index].rounded())))
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                }
            }
        }
        .padding(.vertical, 1)
    }

    @ViewBuilder
    private var action: some View {
        if error == .noFans || error == .unsupportedHardware || error == .alreadyControlled {
            EmptyView()
        } else if accessState == .notRegistered, !snapshot.fans.isEmpty {
            Button(strings.allowControl, action: authorize)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .frame(maxWidth: .infinity)
        } else if accessState == .requiresApproval, !snapshot.fans.isEmpty {
            Button(strings.openSettings, action: authorize)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .frame(maxWidth: .infinity)
        } else if accessState == .enabled, controlsCanAppear {
            switch mode {
            case .system:
                if snapshot.isCooling {
                    Button(strings.returnToSystem, action: stopCooling)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(isWorking)
                        .frame(maxWidth: .infinity)
                }
            case .manual:
                Button(strings.applyManual) {
                    coolingLevel = selectedCoolingLevel
                    applyConfiguration(.manual(level: selectedCoolingLevel))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(isWorking || systemControlUnconfirmed)
                .frame(maxWidth: .infinity)
            case .curve:
                Button(strings.applyCurve) {
                    applyConfiguration(.curve(curves))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(isWorking || systemControlUnconfirmed || !curveCanRun)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var statusText: String {
        if systemControlUnconfirmed { return strings.controlUnconfirmed }
        guard snapshot.isCooling else { return strings.systemControl }
        let level = snapshot.coolingLevel ?? FanControlPolicy.defaultCoolingLevel
        switch snapshot.configuration?.mode ?? .manual {
        case .system:
            return strings.systemControl
        case .manual:
            return "\(strings.manualControl) · \(level)%"
        case .curve:
            let activeCurves = snapshot.configuration?.curves ?? []
            let temperature = activeCurves.count == 1
                ? snapshot.temperatures?.first { $0.source == activeCurves[0].sensor }?.celsius
                : nil
            if let temperature {
                return "\(strings.customCurve) · \(MetricFormat.temperature(temperature, unit: temperatureUnit)) · \(level)%"
            }
            return "\(strings.customCurve) · \(level)%"
        }
    }

    private var stateMessage: String? {
        if error == .noFans { return strings.noFans }
        if accessState == .unavailable { return strings.unsupported }
        switch error {
        case .alreadyControlled: return strings.alreadyControlled
        case .unsupportedHardware: return strings.unsupported
        case .helperUnavailable: return strings.helperUnavailable
        case .controlFailed where !systemControlUnconfirmed: return strings.failed
        case .authorizationRequired: return strings.approvalCaption
        case .controlFailed, .noFans, .none: break
        }
        if accessState == .notRegistered, !snapshot.fans.isEmpty { return strings.approvalCaption }
        if accessState == .requiresApproval { return strings.approvalCaption }
        if systemControlUnconfirmed { return strings.awaitingSystemControl }
        guard !snapshot.isCooling else { return nil }
        switch interruption {
        case .dismissed: return nil
        case .applyFailed: return strings.applyFailed
        case .resumeFailed: return strings.failed
        case .stopped(nil): return strings.controlStopped
        case .stopped(.temperatureUnavailable): return strings.temperatureUnavailable
        case .stopped: return strings.safetyStopped
        case nil: return snapshot.stopReason == nil ? nil : strings.controlStopped
        }
    }

    private var messageIsError: Bool {
        switch error {
        case .alreadyControlled, .unsupportedHardware, .helperUnavailable, .controlFailed:
            return true
        default:
            break
        }
        switch interruption {
        case .stopped, .applyFailed, .resumeFailed: return !snapshot.isCooling
        case .dismissed, .none: return false
        }
    }

    private var controlsCanAppear: Bool {
        !snapshot.fans.isEmpty
            && (error == nil || error == .controlFailed || snapshot.isCooling)
    }

    private var canConfigure: Bool {
        controlsCanAppear && accessState == .enabled
    }

    private var selectedCoolingLevel: Int {
        let clamped = min(max(coolingLevel, FanControlPolicy.minimumCoolingLevel),
                          FanControlPolicy.maximumCoolingLevel)
        let remainder = clamped % FanControlPolicy.coolingLevelStep
        return remainder == 0 ? clamped : clamped + FanControlPolicy.coolingLevelStep - remainder
    }

    private var coolingLevelBinding: Binding<Double> {
        Binding(
            get: { Double(selectedCoolingLevel) },
            set: { coolingLevel = Int($0.rounded()) }
        )
    }

    private var curveCanRun: Bool {
        guard FanControlPolicy.validCurves(curves) else { return false }
        let available = snapshot.availableTemperatureSources
        return curves.allSatisfy { available.contains($0.sensor) }
    }

    /// The card's fan turns at a pace that follows the fans' measured speed.
    /// Core Animation turns it outside the app's main thread, so a busy panel
    /// does not stall it, and a new pace continues from the current angle.
    private struct SpinningIcon: NSViewRepresentable {
        let systemName: String
        let color: NSColor
        let revolutionsPerSecond: Double
        @SwiftUI.Environment(\.accessibilityReduceMotion) private var reduceMotion

        func makeNSView(context: Context) -> SpinningSymbolView {
            SpinningSymbolView()
        }

        func updateNSView(_ view: SpinningSymbolView, context: Context) {
            view.update(systemName: systemName, color: color,
                        revolutionsPerSecond: reduceMotion ? 0 : revolutionsPerSecond)
        }
    }

    final class SpinningSymbolView: NSView {
        private let symbolLayer = CALayer()
        private var systemName = ""
        private var color = NSColor.secondaryLabelColor
        private var revolutionsPerSecond = 0.0

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            symbolLayer.contentsGravity = .center
            symbolLayer.speed = 0
            layer?.addSublayer(symbolLayer)
        }

        required init?(coder: NSCoder) { nil }

        override var isFlipped: Bool { true }

        func update(systemName: String, color: NSColor, revolutionsPerSecond: Double) {
            if systemName != self.systemName || color != self.color {
                self.systemName = systemName
                self.color = color
                drawSymbol()
            }
            self.revolutionsPerSecond = revolutionsPerSecond
            applySpeed()
        }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            symbolLayer.bounds = bounds
            symbolLayer.position = CGPoint(x: bounds.midX, y: bounds.midY)
            CATransaction.commit()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            drawSymbol()
            applySpeed()
        }

        override func viewDidChangeBackingProperties() {
            super.viewDidChangeBackingProperties()
            drawSymbol()
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            drawSymbol()
        }

        private func drawSymbol() {
            let configuration = NSImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
                .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
            guard let image = NSImage(systemSymbolName: systemName, accessibilityDescription: nil)?
                .withSymbolConfiguration(configuration) else { return }
            let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            effectiveAppearance.performAsCurrentDrawingAppearance {
                symbolLayer.contents = image.layerContents(forContentsScale: scale)
            }
            symbolLayer.contentsScale = scale
            CATransaction.commit()
        }

        private func applySpeed() {
            if symbolLayer.animation(forKey: "spin") == nil {
                let spin = CABasicAnimation(keyPath: "transform.rotation.z")
                spin.fromValue = 0
                spin.toValue = -2 * Double.pi
                spin.duration = 1
                spin.repeatCount = .infinity
                spin.isRemovedOnCompletion = false
                symbolLayer.add(spin, forKey: "spin")
            }
            let speed = Float(max(0, revolutionsPerSecond))
            guard speed != symbolLayer.speed else { return }
            // Keep the layer's local time continuous across the change, so the
            // blades carry on from their current angle at the new pace.
            let parentTime = symbolLayer.superlayer?.convertTime(CACurrentMediaTime(), from: nil)
                ?? CACurrentMediaTime()
            let localTime = symbolLayer.convertTime(parentTime, from: symbolLayer.superlayer)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            symbolLayer.timeOffset = localTime
            symbolLayer.beginTime = parentTime
            symbolLayer.speed = speed
            CATransaction.commit()
        }
    }
}
