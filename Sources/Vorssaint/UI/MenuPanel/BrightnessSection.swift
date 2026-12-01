// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Panel section with one brightness slider per adjustable display. Values
/// refresh whenever the section appears, so changes made with the keyboard,
/// in System Settings or on the monitor itself are picked up.
struct BrightnessSection: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = BrightnessService.shared
    @ObservedObject private var permissions = Permissions.shared
    @AppStorage(DefaultsKey.brightnessOSDEnabled) private var brightnessOSDEnabled = false
    @AppStorage(DefaultsKey.brightnessKeysEnabled) private var brightnessKeysEnabled = false
    @State private var optionsExpanded = false
    var collapsible = true

    private var strings: BrightnessFeatureStrings { FeatureStrings.brightness(l10n.language) }

    var body: some View {
        PanelSection(.brightness, title: strings.pageTitle, collapsible: collapsible) {
            VStack(alignment: .leading, spacing: 10) {
                if service.displays.isEmpty {
                    Text(strings.noDisplays)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(service.displays) { display in
                        row(display)
                    }
                }
                if let failure = service.displayControlFailure {
                    Text(displayControlFailureText(failure, strings: strings))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.red)
                }
                if service.keyboardLightEnabled != nil {
                    Divider()
                    keyboardLightRow
                }
                if service.brightnessOSDSupported {
                    Divider()
                    Toggle(strings.osdToggle, isOn: $brightnessOSDEnabled)
                        .font(.system(size: 10.5, weight: .medium))
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .help(strings.osdCaption)
                        .onChange(of: brightnessOSDEnabled) { _, isOn in
                            if isOn { permissions.requestAccessibility() }
                            service.syncWithPreferences()
                        }
                }
                if AppFeature.extraBrightness.isAvailable {
                    Divider()
                    ExtraBrightnessPanelToggle()
                }
                Divider()
                optionsDisclosure
            }
            .panelCard()
            .onAppear {
                service.refresh()
                service.refreshKeyboardLight()
            }
        }
    }

    private var optionsDisclosure: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                optionsExpanded.toggle()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 12)
                        .rotationEffect(.degrees(optionsExpanded ? 90 : 0))
                    Text(l10n.s.keepAwakeOptions)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if optionsExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle(strings.keysToggle, isOn: $brightnessKeysEnabled)
                        .onChange(of: brightnessKeysEnabled) { _, isOn in
                            if isOn { permissions.requestAccessibility() }
                            service.syncWithPreferences()
                        }
                    Text(strings.keysCaption)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if brightnessKeysEnabled, !permissions.accessibility {
                        Button {
                            permissions.openAccessibilitySettings()
                        } label: {
                            Label(l10n.s.permissionOpenSettings, systemImage: "hand.raised")
                        }
                        .buttonStyle(.link)
                    }
                    DisplayBrightnessShortcutControls()
                }
                .font(.system(size: 11.5, weight: .medium))
                .toggleStyle(.checkbox)
                .controlSize(.small)
                .padding(.leading, 19)
            }
        }
    }

    private func row(_ display: BrightnessDisplay) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: display.isBuiltIn ? "laptopcomputer" : "display")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                Text(display.label)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                if display.isActive, display.method != nil {
                    Text("\(Int((display.brightness * 100).rounded()))%")
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                } else if !display.isActive {
                    Text(strings.displayOff)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                DisplayInputButton(display: display, compact: true)
                DisplayPowerButton(display: display, compact: true)
            }
            if display.isActive, display.method != nil {
                Slider(value: brightnessBinding(display), in: 0...1)
                    .controlSize(.small)
                    .disabled(service.isDisplayPending(display.id))
                    .accessibilityLabel(display.label)
            }
            SoftwareDimmingButton(display: display, compact: true)
            if display.isActive, let audio = display.audio {
                MonitorSpeakerVolumeRow(displayName: display.label, audio: audio, strings: strings, compact: true)
            }
        }
    }

    /// Sits with the display sliders because it is the same control. The
    /// Quick toggles switch stays the place to flip it off and back on, and
    /// the slider reaches 0, so the row carries no switch of its own.
    private var keyboardLightRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "keyboard")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                Text(strings.keyboardLight)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("\(Int(((service.keyboardLightLevel ?? 0) * 100).rounded()))%")
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Slider(value: keyboardLightBinding, in: 0...1,
                   onEditingChanged: service.keyboardLightDragChanged)
                .controlSize(.small)
                .accessibilityLabel(strings.keyboardLight)
        }
    }

    private var keyboardLightBinding: Binding<Double> {
        Binding(get: { Double(service.keyboardLightLevel ?? 0) },
                set: { service.setKeyboardLightLevel(Float($0)) })
    }

    private func brightnessBinding(_ display: BrightnessDisplay) -> Binding<Double> {
        Binding(get: { display.brightness },
                set: { service.setBrightness($0, for: display.id,
                                             showOSD: brightnessOSDEnabled) })
    }
}

struct MonitorSpeakerVolumeRow: View {
    let displayName: String
    let audio: BrightnessDisplay.Audio
    let strings: BrightnessFeatureStrings
    let compact: Bool
    @State private var feedback = SpeakerSliderFeedback { BrightnessService.shared.sliderFeedbackOutput }

    var body: some View {
        HStack(spacing: compact ? 6 : 12) {
            if let muted = audio.muted {
                Button {
                    BrightnessService.shared.requestSpeakers(.set(volume: nil, muted: !muted), target: audio.target)
                } label: {
                    Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: compact ? 10 : 12, weight: .semibold))
                        .foregroundStyle(muted ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                        .frame(width: 16)
                }
                .buttonStyle(.plain)
                .disabled(!audio.canToggleMute)
                .help(muted ? strings.unmute : strings.mute)
                .accessibilityLabel("\(displayName): \(muted ? strings.unmute : strings.mute)")
            } else {
                Image(systemName: "speaker.wave.2.fill")
                    .font(.system(size: compact ? 10 : 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
            }
            Slider(value: Binding(get: { audio.volume }, set: { volume in
                let request = feedback.request()
                BrightnessService.shared.requestSpeakers(.set(volume: volume, muted: nil),
                                                         target: audio.target, sliderFeedback: request)
            }), in: 0...1, onEditingChanged: feedback.editingChanged)
                .controlSize(compact ? .small : .regular)
                .accessibilityLabel("\(displayName) \(strings.volumeLabel)")
            Text("\(Int((audio.volume * 100).rounded()))%")
                .font(compact ? .system(size: 10, weight: .semibold).monospacedDigit() : .body.monospacedDigit())
                .foregroundStyle(.secondary)
                .fixedSize()
                .frame(minWidth: compact ? 30 : 52, alignment: .trailing)
        }
        .onChange(of: audio.target) { _, _ in feedback.cancel() }
        .onDisappear { feedback.cancel() }
    }
}

private struct ExtraBrightnessPanelToggle: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = ExtraBrightnessService.shared
    @AppStorage(DefaultsKey.extraBrightnessEnabled) private var enabled = false

    var body: some View {
        Toggle(l10n.s.extraBrightnessName, isOn: $enabled)
            .font(.system(size: 10.5, weight: .medium))
            .toggleStyle(.switch)
            .controlSize(.mini)
            .disabled(!service.supported && !enabled)
            .help(service.supported ? l10n.s.extraBrightnessCaption : l10n.s.extraBrightnessUnsupported)
            .onChange(of: enabled) { _, _ in service.syncWithPreferences() }
            .onAppear { service.syncWithPreferences() }
    }
}

/// Shared routing choice, on every surface that shows the display rows: the
/// slider is just as dead on the Energy page as in the panel, so the way out
/// has to be there too.
///
/// On readable DDC displays, the choice extends the slider below the panel's
/// hardware minimum and is offered in Settings. On write-only DDC paths, it
/// keeps the existing fallback to software control on both surfaces (issue
/// #1589). Either choice stays visible until cleared.
///
/// A readable DDC display can also be moved to software control by hand in
/// Settings. Some monitors answer reads but black out on brightness writes,
/// and the only way to stop sending them is to leave DDC (issue #3621).
struct SoftwareDimmingButton: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = BrightnessService.shared
    let display: BrightnessDisplay
    var compact = false

    private var strings: BrightnessFeatureStrings { FeatureStrings.brightness(l10n.language) }
    private var extendedChosen: Bool { service.extendedDimmingPreferred.contains(display.id) }
    private var softwareChosen: Bool { service.softwareDimmingPreferred.contains(display.id) }
    private var chosen: Bool { extendedChosen || softwareChosen }
    private var usesExtendedDimming: Bool {
        !softwareChosen && (extendedChosen || (display.method == .ddc && display.readable))
    }

    private var offered: Bool {
        guard display.isActive, !display.isBuiltIn, display.canChooseDimming else { return false }
        if chosen { return true }
        guard display.method == .ddc else { return false }
        // The panel keeps only the write-only way out; extra dimming is
        // offered in Settings and joins the panel once it is on.
        return !(compact && display.readable)
    }

    /// The opt-out from DDC for a readable monitor. Settings only, and only
    /// while no other choice is on: once chosen, the main button carries it.
    private var pictureDimmingOffered: Bool {
        guard !compact, !chosen, display.isActive, !display.isBuiltIn,
              display.canChooseDimming else { return false }
        return display.method == .ddc && display.readable
    }

    var body: some View {
        if offered {
            choice(usesExtendedDimming ? strings.extendedDimming : strings.softwareDimming,
                   chosen: chosen) {
                if usesExtendedDimming {
                    service.setExtendedDimmingPreferred(!extendedChosen, for: display.id)
                } else {
                    service.setSoftwareDimmingPreferred(!softwareChosen, for: display.id)
                }
            }
        }
        if pictureDimmingOffered {
            choice(strings.softwareDimming, chosen: false) {
                service.setSoftwareDimmingPreferred(true, for: display.id)
            }
        }
    }

    private func choice(_ title: String, chosen: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: compact ? 4 : 5) {
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle.lefthalf.filled")
                    .font(.system(size: compact ? 9.5 : 11, weight: .semibold))
                Text(title)
                    .font(.system(size: compact ? 10 : 12, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(chosen ? Color.accentColor : Color.secondary)
        }
        .buttonStyle(.plain)
        .disabled(service.isDisplayPending(display.id))
        .accessibilityLabel("\(display.label): \(title)")
    }
}

/// Input source menu for a DDC monitor, beside the power button on every
/// surface that shows the display rows. The monitor's inputs are read the
/// first time the button shows, not on every panel opening (issue #885);
/// opening the menu reads only the input it shows now.
struct DisplayInputButton: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = BrightnessService.shared
    let display: BrightnessDisplay
    var compact = false

    private var strings: DisplayInputStrings { DisplayInputStrings.localized(l10n.language) }
    private var state: DisplayInputState? { service.inputStates[display.id] }
    private var switchable: Bool { display.isActive && !display.isBuiltIn && display.canSwitchInput }

    var body: some View {
        if switchable {
            Menu {
                if let state {
                    Section(strings.title) {
                        ForEach(state.inputs) { input in
                            Button {
                                service.switchInput(input, for: display.id)
                            } label: {
                                if input == state.current {
                                    Label(DisplayInputSupport.label(of: input), systemImage: "checkmark")
                                } else {
                                    Text(DisplayInputSupport.label(of: input))
                                }
                            }
                        }
                    }
                    // Menu content appears each time the menu opens.
                    .onAppear { service.refreshCurrentInput(for: display.id) }
                    if !state.detected {
                        Text(strings.commonCaption)
                    }
                } else {
                    Text(strings.title)
                }
            } label: {
                Image(systemName: "arrow.right.square")
                    .font(.system(size: compact ? 10.5 : 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: compact ? 16 : 20, height: 18)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .disabled(state == nil || service.inputSwitchPending.contains(display.id)
                      || service.isDisplayPending(display.id))
            .help(strings.title)
            .accessibilityLabel("\(display.label): \(strings.title)")
            .onAppear { service.detectInputSources(for: display.id) }
        }
    }
}

/// Shared power affordance used by Settings and the menu bar panel. It stays
/// icon-only in the row, with a localized tooltip and accessibility label.
struct DisplayPowerButton: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = BrightnessService.shared
    let display: BrightnessDisplay
    var compact = false

    private var strings: BrightnessFeatureStrings { FeatureStrings.brightness(l10n.language) }
    private var pending: Bool { service.isDisplayPending(display.id) }
    private var enabled: Bool { service.canToggleDisplay(display) }

    private var label: String {
        if !service.displaySwitchingAvailable { return strings.switchUnavailable }
        if display.isActive, !enabled { return strings.lastDisplayCaption }
        return display.isActive ? strings.turnOffDisplay : strings.turnOnDisplay
    }

    var body: some View {
        Group {
            if pending {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: compact ? 16 : 20, height: 18)
                    .accessibilityLabel(label)
            } else {
                Button {
                    service.toggleDisplay(display)
                } label: {
                    Image(systemName: display.isActive ? "power" : "power.circle.fill")
                        .font(.system(size: compact ? 10.5 : 12, weight: .semibold))
                        .foregroundStyle(display.isActive ? AnyShapeStyle(.secondary)
                                                         : AnyShapeStyle(.green))
                        .frame(width: compact ? 16 : 20, height: 18)
                }
                .buttonStyle(.plain)
                .disabled(!enabled)
                .help(label)
                .accessibilityLabel(label)
            }
        }
    }
}

func displayControlFailureText(_ failure: BrightnessService.DisplayControlFailure,
                               strings: BrightnessFeatureStrings) -> String {
    switch failure {
    case .unavailable: return strings.switchUnavailable
    case .lastActive: return strings.lastDisplayCaption
    case .failed: return strings.switchFailed
    case .closedLid: return strings.openLidToEnable
    }
}
