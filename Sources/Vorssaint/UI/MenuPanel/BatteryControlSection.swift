// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct BatteryControlSection: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = BatteryControlService.shared
    @AppStorage(DefaultsKey.temperatureUnit) private var unit = TemperatureUnit.celsius.rawValue
    let collapsible: Bool

    var body: some View {
        let strings = BatteryControlStrings.forLanguage(l10n.language)
        PanelSection(.batteryControl, title: strings.title, collapsible: collapsible) {
            VStack(alignment: .leading, spacing: 10) {
                if !service.authorized {
                    Button(strings.authorize) { service.authorize() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                } else if let snapshot = service.snapshot {
                    BatteryPanelControls(snapshot: snapshot, language: l10n.language,
                                         unit: TemperatureUnit(rawValue: unit) ?? .celsius,
                                         savedThresholds: service.savedThresholds,
                                         perform: service.perform)
                        .disabled(service.busy)
                } else if !service.failed {
                    ProgressView().controlSize(.small)
                }
                if service.failed {
                    Text(strings.applyFailed).font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .panelCard()
            .task {
                while !Task.isCancelled {
                    service.refresh()
                    try? await Task.sleep(for: .seconds(4))
                }
            }
        }
    }
}

struct BatteryPanelControls: View {
    let snapshot: BatteryControlSnapshot
    let language: AppLanguage
    let unit: TemperatureUnit
    let savedThresholds: BatteryHeatThresholds
    let perform: (BatteryControlRequest) -> Void

    @State private var draftLimit: Int?
    @State private var editingLimit = false
    @State private var dischargeConfirmation: Int?
    @State private var customHeat: BatteryHeatThresholds?

    private var strings: BatteryControlStrings { .forLanguage(language) }
    private var actions: BatteryPanelStrings { .forLanguage(language) }
    private var heat: BatteryHeatStrings { .forLanguage(language) }
    private var discharge: BatteryDischargeStrings { .forLanguage(language) }
    private var thresholds: BatteryHeatThresholds { snapshot.heatEnabled ? snapshot.thresholds : savedThresholds }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let percent = snapshot.percent {
                HStack(spacing: 6) {
                    Image(systemName: "battery.75percent").foregroundStyle(Color.accentColor)
                    Text(percent.formatted(.percent.scale(1)))
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                    Spacer()
                    if let temperature = snapshot.temperature {
                        Label(MetricFormat.temperature(temperature, unit: unit), systemImage: "thermometer.medium")
                            .foregroundStyle(.secondary)
                    }
                }
                .monospacedDigit()
            }
            if let minimum = snapshot.supportedLimits.first, let maximum = snapshot.supportedLimits.last {
                limitControl(minimum: minimum, maximum: maximum)
            }
            if snapshot.topUpActive || snapshot.dischargeActive || !snapshot.supportedLimits.isEmpty {
                modeButtons
            }
            if snapshot.supportsHeatProtection || snapshot.heatEnabled {
                Divider()
                heatControls
            } else if snapshot.supportedLimits.isEmpty {
                Text(strings.unavailable).foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 11, weight: .medium))
        .controlSize(.small)
        .onChange(of: snapshot.supportedLimits) { _, _ in draftLimit = nil }
        .onChange(of: snapshot.dischargeTarget) { _, _ in dischargeConfirmation = nil }
        .onChange(of: snapshot.heatEnabled) { _, _ in customHeat = nil }
    }

    private func limitControl(minimum: Int, maximum: Int) -> some View {
        let choices = snapshot.supportedLimits
        let selected = draftLimit ?? snapshot.limit ?? choices.first(where: { $0 >= 80 }) ?? minimum
        let value = Binding<Double>(
            get: { Double(choices.firstIndex(of: selected) ?? 0) },
            set: { position in
                guard choices.indices.contains(Int(position.rounded())) else { return }
                draftLimit = choices[Int(position.rounded())]
            }
        )
        return VStack(spacing: 4) {
            HStack {
                Text(strings.chargeLimit)
                Spacer()
                if snapshot.limit == nil {
                    Button(strings.apply) { perform(.setLimit(selected)) }
                        .buttonStyle(.link)
                }
                Text(selected.formatted(.percent.scale(1))).monospacedDigit().bold()
            }
            if choices.count > 1 {
                Slider(value: value, in: 0...Double(choices.count - 1), step: 1) { editing in
                    editingLimit = editing
                    if !editing { commitLimit() }
                }
                .onChange(of: draftLimit) { _, _ in
                    // Keyboard and accessibility changes can arrive without a drag.
                    if !editingLimit { commitLimit() }
                }
                .accessibilityLabel(strings.chargeLimit)
                .accessibilityValue(selected.formatted(.percent.scale(1)))
            }
            HStack {
                Text(minimum.formatted(.percent.scale(1)))
                Spacer(minLength: 4)
                if snapshot.limit == nil {
                    Text(strings.systemCharging)
                } else {
                    Button(strings.systemCharging) { perform(.setLimit(nil)) }.buttonStyle(.link)
                }
                Spacer(minLength: 4)
                Text(maximum.formatted(.percent.scale(1)))
            }
            .foregroundStyle(.secondary)
            .font(.system(size: 10.5).monospacedDigit())
        }
        .disabled(snapshot.topUpActive || snapshot.dischargeActive)
    }

    private func commitLimit() {
        guard let limit = draftLimit else { return }
        draftLimit = nil
        if limit != snapshot.limit, snapshot.supportedLimits.contains(limit) { perform(.setLimit(limit)) }
    }

    @ViewBuilder private var modeButtons: some View {
        if let target = dischargeConfirmation {
            Text(String(format: discharge.confirmFormat, target.formatted(.percent.scale(1))))
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(FeatureStrings.screenshot(language).cancel) { dischargeConfirmation = nil }
                Spacer()
                Button(discharge.start) {
                    dischargeConfirmation = nil
                    perform(.startDischarge(target: target))
                }
                .disabled(snapshot.dischargeTarget != target)
            }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { actionsContent }
                VStack(spacing: 6) { actionsContent }
            }
            .buttonStyle(.bordered)
        }
    }

    @ViewBuilder private var actionsContent: some View {
        Button { perform(.setTopUp(!snapshot.topUpActive)) } label: {
            Label(snapshot.topUpActive ? actions.stopTopUp : actions.topUp,
                  systemImage: snapshot.topUpActive ? "stop.fill" : "bolt.fill")
                .fixedSize().frame(maxWidth: .infinity)
        }
        .disabled(!snapshot.topUpActive && !snapshot.canTopUp)
        .help(snapshot.topUpActive ? actions.stopTopUp : "\(actions.topUp) · 100%")
        if snapshot.supportsDischarge || snapshot.dischargeActive {
            Button {
                if snapshot.dischargeActive { perform(.stopDischarge) }
                else { dischargeConfirmation = snapshot.dischargeTarget }
            } label: {
                Label(snapshot.dischargeActive ? discharge.stop : discharge.start,
                      systemImage: snapshot.dischargeActive ? "stop.fill" : "arrow.down")
                    .fixedSize().frame(maxWidth: .infinity)
            }
            .disabled(!snapshot.dischargeActive && snapshot.dischargeTarget == nil)
        }
    }

    private func degrees(_ value: Int) -> String {
        MetricFormat.temperature(Double(value), unit: unit)
    }

    private func temperatureRange(_ pair: BatteryHeatThresholds) -> String {
        "\(degrees(pair.pause)) → \(degrees(pair.resume))"
    }

    private var heatControls: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Label(heat.title, systemImage: "thermometer.medium")
                Spacer()
                Toggle(heat.title, isOn: Binding(get: { snapshot.heatEnabled }, set: { enabled in
                    customHeat = nil
                    perform(enabled ? .configureHeat(thresholds) : .setHeatProtection(false))
                }))
                .labelsHidden().toggleStyle(.switch).controlSize(.mini)
            }
            if snapshot.heatEnabled {
                Menu {
                    ForEach(BatteryHeatThresholds.presets.indices, id: \.self) { index in
                        let pair = BatteryHeatThresholds.presets[index]
                        let name = [actions.strict, actions.balanced, actions.relaxed][index]
                        Button("\(name) · \(temperatureRange(pair))") {
                            customHeat = nil
                            perform(.configureHeat(pair))
                        }
                    }
                    Divider()
                    Button(actions.custom) { customHeat = thresholds }
                } label: {
                    Text(temperatureRange(thresholds)).monospacedDigit()
                }
                .accessibilityLabel(heat.title)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help("\(actions.pause) \(degrees(thresholds.pause)) · \(actions.resume) \(degrees(thresholds.resume))")
                if let draft = customHeat {
                    Stepper("\(actions.pause)  \(degrees(draft.pause))", value: Binding(
                        get: { draft.pause },
                        set: { customHeat = .init(pause: $0, resume: min(draft.resume, $0 - 1)) }
                    ), in: 20...60)
                    Stepper("\(actions.resume)  \(degrees(draft.resume))", value: Binding(
                        get: { draft.resume }, set: { customHeat = .init(pause: draft.pause, resume: $0) }
                    ), in: 10...(draft.pause - 1))
                    HStack {
                        Button(FeatureStrings.screenshot(language).cancel) { customHeat = nil }
                        Spacer()
                        Button(strings.apply) {
                            customHeat = nil
                            perform(.configureHeat(draft))
                        }
                        .disabled(!draft.isValid)
                    }
                }
                if snapshot.heatState == .reserve {
                    Text(heat.lowBattery)
                } else if snapshot.heatState == .holding {
                    Text(heat.paused)
                }
                if snapshot.heatUsesBattery {
                    Text(heat.usesBattery).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
