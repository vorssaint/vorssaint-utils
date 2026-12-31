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
    @AppStorage(DefaultsKey.fanControlActivationEnabled) private var activationEnabled = false
    @AppStorage(DefaultsKey.fanControlActivationTemperature) private var activationTemperature =
        FanControlPolicy.defaultActivationTemperature
    @AppStorage(DefaultsKey.fanControlHandoffDelta) private var handoffDelta = FanControlPolicy.defaultHandoffDelta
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
                                  activationEnabled: $activationEnabled,
                                  activationTemperature: $activationTemperature,
                                  handoffDelta: $handoffDelta,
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
    @Binding var activationEnabled: Bool
    @Binding var activationTemperature: Int
    @Binding var handoffDelta: Int
    @Binding var resume: Bool
    let temperatureUnit: TemperatureUnit
    let authorize: () -> Void
    let applyConfiguration: (FanControlConfiguration) -> Void
    let stopCooling: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            statusHeader

            if !fallbackFanSpeeds.isEmpty,
               snapshot.fans.isEmpty || error == .helperUnavailable {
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
                    curveActivationControl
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
        let cooling = snapshot.isCooling && !snapshot.isWaitingForCurveActivation && !systemControlUnconfirmed
        return HStack(spacing: 8) {
            Image(systemName: cooling ? "fanblades.fill" : "fanblades")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(cooling ? AnyShapeStyle(Color.cyan) : AnyShapeStyle(Color.secondary))
                .symbolEffect(.variableColor.iterative, options: .repeating,
                              isActive: cooling)
                .frame(width: 24)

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
                    applyConfiguration(.curve(
                        curves,
                        activationTemperature: activationEnabled ? activationTemperatureBinding.wrappedValue : nil,
                        handoffDelta: activationEnabled ? handoffDeltaBinding.wrappedValue : nil
                    ))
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
        if snapshot.isWaitingForCurveActivation { return strings.curveWaitingForActivation }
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

    private var activationTemperatureBinding: Binding<Int> {
        let range = FanControlPolicy.activationTemperatureRange
        return Binding(
            get: { min(max(activationTemperature, range.lowerBound), range.upperBound) },
            set: { activationTemperature = $0 }
        )
    }

    private var handoffDeltaBinding: Binding<Int> {
        let range = FanControlPolicy.handoffDeltaRange
        return Binding(
            get: { min(max(handoffDelta, range.lowerBound), range.upperBound) },
            set: { handoffDelta = $0 }
        )
    }

    @ViewBuilder
    private var curveActivationControl: some View {
        Toggle(strings.curveSystemControlWhenCool, isOn: $activationEnabled)
            .font(.system(size: 10.5, weight: .medium))
            .toggleStyle(.switch)
            .controlSize(.mini)
            .disabled(isWorking)
        if activationEnabled {
            let temperature = activationTemperatureBinding.wrappedValue
            let delta = handoffDeltaBinding.wrappedValue
            let start = MetricFormat.temperature(Double(temperature), unit: temperatureUnit)
            let release = MetricFormat.temperature(Double(temperature - delta),
                                                   unit: temperatureUnit)
            Stepper(value: activationTemperatureBinding, in: FanControlPolicy.activationTemperatureRange) {
                Text(String(format: strings.curveActivationTemperaturesFormat, start, release))
                    .font(.system(size: 10))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .controlSize(.mini)
            .accessibilityValue(start)
            .disabled(isWorking)

            let difference = MetricFormat.temperatureDifference(Double(delta), unit: temperatureUnit)
            Stepper(value: handoffDeltaBinding, in: FanControlPolicy.handoffDeltaRange) {
                Text(String(format: strings.curveHandoffDeltaFormat, difference))
                    .font(.system(size: 10))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .controlSize(.mini)
            .disabled(isWorking)
        }
    }

    private var curveCanRun: Bool {
        guard FanControlPolicy.validCurves(curves) else { return false }
        let available = snapshot.availableTemperatureSources
        return (!activationEnabled || available.contains(.hottestSoC))
            && curves.allSatisfy { available.contains($0.sensor) }
    }
}
