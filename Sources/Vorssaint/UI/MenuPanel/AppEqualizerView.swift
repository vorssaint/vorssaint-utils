// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Opens one app's equalizer from its mixer row, tinted while a curve applies.
struct AppEqualizerButton: View {
    @ObservedObject private var l10n = L10n.shared
    let app: MixerApp
    @State private var isPresented = false

    var body: some View {
        let title = EqualizerStrings.localized(l10n.language).title
        Button { isPresented.toggle() } label: {
            Image(systemName: "slider.vertical.3")
                .font(.system(size: 11))
                .foregroundStyle(app.needsEqualizer ? Color.accentColor : Color.secondary)
                .frame(width: 16, height: 16)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel("\(title): \(app.name)")
        .accessibilityAddTraits(app.needsEqualizer ? .isSelected : [])
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            AppEqualizerEditor(rowID: app.id)
        }
    }
}

/// The curve for all audio, above the apps it reaches.
struct GeneralEqualizerRow: View {
    @ObservedObject private var mixer = AppVolumeMixer.shared
    @ObservedObject private var l10n = L10n.shared
    @State private var isPresented = false

    var body: some View {
        let strings = EqualizerStrings.localized(l10n.language)
        let settings = mixer.generalEqualizer
        HStack(spacing: 8) {
            Button { isPresented.toggle() } label: {
                HStack(spacing: 7) {
                    Image(systemName: "slider.vertical.3")
                        .font(.system(size: 11))
                        .foregroundStyle(settings.isActive ? Color.accentColor : Color.secondary)
                        .frame(width: 16)
                    Text(strings.generalTitle).font(.system(size: 11.5, weight: .medium))
                    Spacer(minLength: 4)
                    Text(EqualizerPreset.matching(settings).map(strings.name(of:)) ?? strings.custom)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .popover(isPresented: $isPresented, arrowEdge: .bottom) {
                GeneralEqualizerEditor()
            }
            Toggle(strings.generalTitle, isOn: Binding(
                get: { mixer.generalEqualizer.isEnabled },
                set: { isOn in
                    var changed = mixer.generalEqualizer
                    changed.isEnabled = isOn
                    mixer.setGeneralEqualizer(changed)
                }))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
        }
        .help(strings.generalCaption)
    }
}

private struct GeneralEqualizerEditor: View {
    @ObservedObject private var mixer = AppVolumeMixer.shared
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        let strings = EqualizerStrings.localized(l10n.language)
        EqualizerEditor(title: strings.generalTitle, subtitle: strings.generalCaption,
                        settings: mixer.generalEqualizer, note: nil) { mixer.setGeneralEqualizer($0) }
    }
}

/// Reads the row live, so the popover follows the app through refreshes.
private struct AppEqualizerEditor: View {
    @ObservedObject private var mixer = AppVolumeMixer.shared
    @ObservedObject private var l10n = L10n.shared
    let rowID: String

    var body: some View {
        if let app = mixer.apps.first(where: { $0.id == rowID && !$0.isBypassed }) {
            let strings = EqualizerStrings.localized(l10n.language)
            EqualizerEditor(title: strings.title, subtitle: app.name, settings: app.equalizer,
                            note: note(app, strings)) { mixer.setEqualizer($0, for: app) }
        }
    }

    private func note(_ app: MixerApp, _ strings: EqualizerStrings) -> String? {
        if app.effectiveOutputDeviceUID.map(MixerRoutingSupport.isAirPlaySentinel) == true { return strings.airPlayNote }
        return !app.equalizer.isEnabled && app.generalEqualizer.isActive ? strings.generalNote : nil
    }
}

private struct EqualizerEditor: View {
    @ObservedObject private var l10n = L10n.shared
    let title: String
    let subtitle: String
    let settings: EqualizerSettings
    let note: String?
    let onChange: (EqualizerSettings) -> Void

    private static let customID = "custom"
    private var strings: EqualizerStrings { .localized(l10n.language) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 12, weight: .semibold))
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Toggle(title, isOn: Binding(
                    get: { settings.isEnabled },
                    set: { isOn in change { $0.isEnabled = isOn } }))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
            }

            HStack(spacing: 8) {
                Picker(strings.preset, selection: presetSelection) {
                    ForEach(EqualizerPreset.allCases) { preset in
                        Text(strings.name(of: preset)).tag(preset.rawValue)
                    }
                    if EqualizerPreset.matching(settings) == nil {
                        Divider()
                        Text(strings.custom).tag(Self.customID)
                    }
                }
                .pickerStyle(.menu)
                .controlSize(.small)
                .font(.system(size: 11))
                Button(strings.reset) { onChange(.flat) }
                    .controlSize(.small)
                    .disabled(settings.isDefault)
            }

            HStack(alignment: .top, spacing: 0) {
                EqualizerBandSlider(title: strings.preamp, label: "Pre", value: settings.preamp) { value in
                    change(enabling: true) { $0.preamp = value }
                }
                Divider().frame(height: 128).padding(.horizontal, 4)
                ForEach(0..<EqualizerSettings.bandCount, id: \.self) { band in
                    let frequency = EqualizerSettings.frequencies[band]
                    EqualizerBandSlider(title: frequency < 1000 ? "\(Int(frequency)) Hz" : "\(Int(frequency / 1000)) kHz",
                                        label: frequency < 1000 ? "\(Int(frequency))" : "\(Int(frequency / 1000))k",
                                        value: settings.gains[band]) { value in
                        change(enabling: true) { $0.gains[band] = value }
                    }
                }
            }
            .opacity(settings.isEnabled ? 1 : 0.55)

            if let note {
                Label(note, systemImage: "info.circle")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(width: 370)
    }

    private var presetSelection: Binding<String> {
        Binding(
            get: { EqualizerPreset.matching(settings)?.rawValue ?? Self.customID },
            set: { id in
                guard let preset = EqualizerPreset(rawValue: id) else { return }
                change(enabling: true) {
                    $0.preamp = preset.preamp
                    $0.gains = preset.gains
                }
            })
    }

    /// Touching a control means wanting to hear it, so that switches it on.
    private func change(enabling: Bool = false, _ edit: (inout EqualizerSettings) -> Void) {
        var changed = settings
        edit(&changed)
        if enabling { changed.isEnabled = true }
        onChange(changed)
    }
}

/// A vertical fader around 0 dB in half-decibel steps. SwiftUI's own slider
/// is horizontal only. A double click puts it back to zero.
private struct EqualizerBandSlider: View {
    let title: String
    let label: String
    let value: Double
    let onChange: (Double) -> Void

    private static let height: CGFloat = 112
    private static let knob: CGFloat = 12
    private static let step = 0.5
    private var travel: CGFloat { Self.height - Self.knob }
    /// Distance of the knob above the middle.
    private var offset: CGFloat { CGFloat(value / EqualizerSettings.range.upperBound) * travel / 2 }
    private var valueText: String {
        value == 0 ? "0" : value.formatted(.number.precision(.fractionLength(0...1)).sign(strategy: .always()))
    }

    var body: some View {
        VStack(spacing: 4) {
            Text(valueText)
                .font(.system(size: 9))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            ZStack {
                Capsule().fill(Color.primary.opacity(0.12)).frame(width: 3)
                Rectangle().fill(Color.primary.opacity(0.25)).frame(width: 9, height: 1)
                Capsule().fill(Color.accentColor)
                    .frame(width: 3, height: abs(offset))
                    .offset(y: -offset / 2)
                Circle().fill(.white)
                    .overlay(Circle().stroke(Color.black.opacity(0.2), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
                    .frame(width: Self.knob, height: Self.knob)
                    .offset(y: -offset)
            }
            .frame(maxWidth: .infinity)
            .frame(height: Self.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 1).onChanged { drag in
                let raised = Double((Self.height / 2 - drag.location.y) / (travel / 2))
                set(raised * EqualizerSettings.range.upperBound)
            })
            .onTapGesture(count: 2) { set(0) }
            Text(label)
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .help(title)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(valueText) dB")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: set(value + 1)
            case .decrement: set(value - 1)
            @unknown default: break
            }
        }
    }

    private func set(_ target: Double) {
        let rounded = EqualizerSettings.clamped((target / Self.step).rounded() * Self.step)
        if rounded != value { onChange(rounded) }
    }
}
