// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The Energy page: Keep Awake with its live status and options, the
/// displays' brightness and power, extra brightness on XDR panels,
/// Bluetooth on sleep and Low Power Mode. One card per feature, opened by a row that names it,
/// says what it is doing right now and switches it.
struct EnergySettings: View {
    var focus: SettingsSectionAnchor?
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var features = FeatureRuntime.shared
    @ObservedObject private var awake = KeepAwakeManager.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var extraBrightness = ExtraBrightnessService.shared
    @ObservedObject private var brightness = BrightnessService.shared
    @ObservedObject private var lowPower = LowPowerModeService.shared
    @AppStorage(DefaultsKey.brightnessControlEnabled) private var brightnessEnabled = false
    @AppStorage(DefaultsKey.brightnessKeysEnabled) private var brightnessKeysEnabled = false
    @AppStorage(DefaultsKey.brightnessOSDEnabled) private var brightnessOSDEnabled = false
    @AppStorage(DefaultsKey.displayVolumeEnabled) private var displayVolume = false
    @AppStorage(DefaultsKey.displayVolumeKeysEnabled) private var displayVolumeKeys = false
    @AppStorage(DefaultsKey.brightnessKeyStep)
    private var brightnessKeyStep = BrightnessSupport.KeyStep.standard.rawValue
    @AppStorage(DefaultsKey.extraBrightnessEnabled) private var extraBrightnessEnabled = false
    @AppStorage(DefaultsKey.extraBrightnessLevel) private var extraBrightnessLevel = 100
    @AppStorage(DefaultsKey.bluetoothSleepEnabled) private var bluetoothSleepEnabled = false
    @AppStorage(DefaultsKey.bluetoothSleepRestoreOnWake) private var bluetoothSleepRestoreOnWake = true
    @AppStorage(DefaultsKey.lowPowerModeAutoEnable) private var lowPowerAutoEnable = false
    @AppStorage(DefaultsKey.lowPowerModeShortcutEnabled) private var lowPowerShortcutEnabled = false
    @AppStorage(DefaultsKey.lowPowerModeAutoEnableTrigger)
    private var lowPowerTrigger = LowPowerModeSupport.Trigger.both.rawValue
    @AppStorage(DefaultsKey.defaultDuration) private var defaultDuration = 0
    @AppStorage(DefaultsKey.batteryLimit) private var batteryLimit = 10
    @AppStorage(DefaultsKey.keepAwakeAutoStart) private var keepAwakeAutoStart = false
    @AppStorage(DefaultsKey.keepAwakeRightClickToggle) private var keepAwakeRightClickToggle = false
    @AppStorage(DefaultsKey.keepAwakeAllowDisplaySleep) private var keepAwakeAllowDisplaySleep = false
    @AppStorage(DefaultsKey.keepAwakePauseWhenLocked) private var keepAwakePauseWhenLocked = false
    @AppStorage(DefaultsKey.keepAwakeAutomationRequireAll) private var keepAwakeAutomationRequireAll = false
    @AppStorage(DefaultsKey.showCountdown) private var showCountdown = false
    @AppStorage(DefaultsKey.keepAwakeIconTint) private var keepAwakeIconTint = KeepAwakeIconTint.orange.rawValue
    @AppStorage(DefaultsKey.keepAwakeActiveIcon) private var keepAwakeActiveIcon = KeepAwakeActiveIcon.vorssaint.rawValue
    @AppStorage(DefaultsKey.keepAwakeMouseJiggleEnabled) private var keepAwakeMouseJiggle = false
    @AppStorage(DefaultsKey.keepAwakeMouseJiggleInterval) private var keepAwakeMouseJiggleInterval = 5
    @State private var brightnessOptionsExpanded = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(pageTitle).font(.title2.bold())
                    Text(pageDescription)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if (focus == nil || focus == .keepAwake), AppFeature.keepAwake.isAvailable {
                    keepAwakeCard
                        .settingsSectionAnchor(.keepAwake, cornerRadius: 16)
                    keepAwakeOptionsCard
                }
                if (focus == nil || focus == .brightness), AppFeature.brightness.isAvailable {
                    displaysCard
                        .settingsSectionAnchor(.brightness, cornerRadius: 16)
                }
                if (focus == nil || focus == .extraBrightness), AppFeature.extraBrightness.isAvailable {
                    extraBrightnessCard
                        .settingsSectionAnchor(.extraBrightness, cornerRadius: 16)
                }
                if (focus == nil || focus == .bluetoothSleep), AppFeature.bluetoothSleep.isAvailable {
                    bluetoothCard
                        .settingsSectionAnchor(.bluetoothSleep, cornerRadius: 16)
                }
                if (focus == nil || focus == .lowPowerMode), AppFeature.lowPowerMode.isAvailable {
                    lowPowerModeCard
                        .settingsSectionAnchor(.lowPowerMode, cornerRadius: 16)
                }
            }
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            .padding(22)
        }
        // Shared subviews draw plain toggles; outside a Form those would be
        // checkboxes, so the whole page asks for switches.
        .toggleStyle(.switch)
        .onAppear {
            defaultDuration = Defaults.sanitizedDefaultDuration(defaultDuration)
            batteryLimit = Defaults.sanitizedBatteryLimit(batteryLimit)
            keepAwakeIconTint = Defaults.sanitizedKeepAwakeIconTint(keepAwakeIconTint).rawValue
            keepAwakeActiveIcon = Defaults.sanitizedKeepAwakeActiveIcon(keepAwakeActiveIcon).rawValue
            keepAwakeMouseJiggleInterval = Defaults.sanitizedKeepAwakeMouseJiggleInterval(keepAwakeMouseJiggleInterval)
            refreshVisibleServices()
        }
        .onChange(of: focus) { _, _ in refreshVisibleServices() }
    }

    private func refreshVisibleServices() {
        if focus == nil || focus == .keepAwake {
            awake.refreshPasswordlessStatus()
        }
        if focus == nil || focus == .extraBrightness {
            ExtraBrightnessService.shared.syncWithPreferences()
        }
        if focus == nil || focus == .brightness {
            // Displays may have changed since launch (docked, clamshell).
            BrightnessService.shared.refresh()
        }
    }

    private var pageTitle: String {
        switch focus {
        case .keepAwake: return l10n.s.keepAwakeTitle
        case .brightness: return FeatureStrings.brightness(l10n.language).pageTitle
        case .extraBrightness: return l10n.s.extraBrightnessName
        case .bluetoothSleep: return FeatureStrings.bluetoothSleep(l10n.language).pageTitle
        case .lowPowerMode: return FeatureStrings.lowPowerMode(l10n.language).pageTitle
        default: return l10n.s.tabEnergy
        }
    }

    private var pageDescription: String {
        switch focus {
        case .keepAwake: return FeatureStrings.hub(l10n.language).descKeepAwake
        case .brightness: return FeatureStrings.brightness(l10n.language).hubDescription
        case .extraBrightness: return FeatureStrings.hub(l10n.language).descExtraBrightness
        case .bluetoothSleep: return FeatureStrings.bluetoothSleep(l10n.language).hubDescription
        case .lowPowerMode: return FeatureStrings.lowPowerMode(l10n.language).hubDescription
        default: return FeatureStrings.settingsPages(l10n.language).energyDescription
        }
    }

    // MARK: - Keep awake

    /// The feature itself: what it is doing now, the switch, the default
    /// duration and the conditions that start it by themselves.
    private var keepAwakeCard: some View {
        SettingsCard {
            // A running countdown only while there is one to run down; an
            // automatic session names its condition instead, as in the panel.
            if awake.isActive, awake.sessionTrigger != .automation, let end = awake.endDate {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    sessionRow(status: "\(l10n.s.keepAwakeEndsIn) \(KeepAwakeCard.remainingText(until: end))")
                }
            } else {
                sessionRow(status: sessionStatus)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(l10n.s.defaultDurationLabel)
                    .font(.subheadline.weight(.medium))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 6)], spacing: 6) {
                    ForEach(DurationPicker.choices, id: \.self) { minutes in
                        durationChip(minutes)
                    }
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Text(automationStrings.automationSection)
                    .font(.subheadline.weight(.medium))
                Text(automationStrings.caption(requireAll: keepAwakeAutomationRequireAll))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                KeepAwakeAutomationEditor()
            }
            SettingsRow(symbol: "lock.fill", title: automationStrings.pauseWhenLockedToggle,
                        caption: automationStrings.pauseWhenLockedCaption) {
                Toggle(automationStrings.pauseWhenLockedToggle, isOn: $keepAwakePauseWhenLocked)
                    .labelsHidden()
            }
        }
    }

    /// The feature's name, what it is doing right now and its switch.
    private func sessionRow(status: String) -> some View {
        SettingsRow(symbol: "moon.zzz.fill", title: l10n.s.keepAwakeTitle, caption: status) {
            Toggle(l10n.s.keepAwakeTitle, isOn: sessionBinding)
                .labelsHidden()
        }
    }

    private var sessionStatus: String {
        guard awake.isActive else { return l10n.s.keepAwakeNormalRules }
        if awake.sessionTrigger == .automation || awake.waitingForPower {
            return automationStrings.activeStatus(for: awake.activeAutomationConditions,
                                                  waitingForPower: awake.waitingForPower)
        }
        return l10n.s.keepAwakeUntilDisabled
    }

    private var sessionBinding: Binding<Bool> {
        Binding(
            get: { awake.isActive },
            set: { on in
                if on {
                    awake.startLastPick()
                } else if awake.isActive {
                    awake.toggle()
                }
            }
        )
    }

    private func durationChip(_ minutes: Int) -> some View {
        let selected = defaultDuration == minutes
        return Button {
            defaultDuration = minutes
            // A chosen default is the newest pick, so the switch starts it.
            UserDefaults.standard.set(false, forKey: DefaultsKey.keepAwakeSwitchUsesUntil)
        } label: {
            Text(DurationPicker.title(for: minutes, l10n.s))
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(selected ? Color.accentColor : .primary)
                .frame(maxWidth: .infinity)
                .frame(height: 28)
                .background(selected ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(selected ? Color.accentColor.opacity(0.7) : .clear, lineWidth: 1)
                }
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Everything else Keep Awake can do, one row each.
    private var keepAwakeOptionsCard: some View {
        SettingsCard(title: l10n.s.keepAwakeOptions) {
            SettingsRow(symbol: "play.circle", title: l10n.s.keepAwakeAutoStart,
                        caption: l10n.s.keepAwakeAutoStartCaption) {
                Toggle(l10n.s.keepAwakeAutoStart, isOn: $keepAwakeAutoStart).labelsHidden()
            }
            SettingsRow(symbol: "cursorarrow.click.2", title: l10n.s.keepAwakeRightClickToggle,
                        caption: l10n.s.keepAwakeRightClickToggleCaption) {
                Toggle(l10n.s.keepAwakeRightClickToggle, isOn: $keepAwakeRightClickToggle).labelsHidden()
            }
            SettingsRow(symbol: "timer", title: l10n.s.showCountdown) {
                Toggle(l10n.s.showCountdown, isOn: $showCountdown).labelsHidden()
            }
            SettingsRow(symbol: "display", title: displaySleepStrings.allowDisplaySleep,
                        caption: displaySleepStrings.allowDisplaySleepCaption) {
                Toggle(displaySleepStrings.allowDisplaySleep, isOn: $keepAwakeAllowDisplaySleep).labelsHidden()
            }
            SettingsRow(symbol: "cursorarrow.motionlines", title: l10n.s.keepAwakeMouseJiggle,
                        caption: l10n.s.keepAwakeMouseJiggleCaption) {
                Toggle(l10n.s.keepAwakeMouseJiggle, isOn: $keepAwakeMouseJiggle).labelsHidden()
            }
            if keepAwakeMouseJiggle {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(l10n.s.keepAwakeMouseJiggleInterval)
                        Spacer()
                        KeepAwakeMouseJiggleIntervalPicker(selection: $keepAwakeMouseJiggleInterval)
                    }
                    if !permissions.accessibility {
                        PermissionRow(kind: .accessibility)
                    }
                }
                .padding(.leading, settingsRowTextInset)
            }
            Divider()
            KeepAwakeIconPicker(iconValue: $keepAwakeActiveIcon, tintValue: $keepAwakeIconTint)
            if PowerSampler.hasInternalBattery {
                Divider()
                SettingsRow(symbol: "battery.25percent", title: l10n.s.batteryDisableBelow,
                            caption: l10n.s.batteryProtectionCaption) {
                    Picker(l10n.s.batteryDisableBelow, selection: $batteryLimit) {
                        Text(l10n.s.batteryNever).tag(0)
                        Text("5%").tag(5)
                        Text("10%").tag(10)
                        Text("15%").tag(15)
                        Text("20%").tag(20)
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                }
            }
            Divider()
            SettingsRow(symbol: "laptopcomputer", title: l10n.s.clamshellTitle, caption: clamshellCaption) {
                Toggle(l10n.s.clamshellTitle, isOn: $awake.clamshellPreferred)
                    .labelsHidden()
                    .disabled(awake.clamshellSetupInProgress)
            }
            if awake.clamshellSetupFailed {
                Text(l10n.s.sudoersFailed)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.leading, settingsRowTextInset)
            }
            if awake.clamshellPreferred {
                SettingsRow(symbol: "sun.min", title: l10n.s.dimScreenOnLidCloseTitle,
                            caption: l10n.s.dimScreenOnLidCloseCaption) {
                    Toggle(l10n.s.dimScreenOnLidCloseTitle, isOn: $awake.dimScreenOnLidClose)
                        .labelsHidden()
                }
                .padding(.leading, settingsRowTextInset)
            }
        }
    }

    private var clamshellCaption: String {
        awake.clamshellSetupInProgress ? l10n.s.configuring : l10n.s.clamshellExplanation
    }

    // MARK: - Displays

    private var displaysCard: some View {
        let strings = FeatureStrings.brightness(l10n.language)
        return SettingsCard {
            SettingsRow(symbol: "display.2", title: strings.enable, caption: strings.enableCaption) {
                Toggle(strings.enable, isOn: $brightnessEnabled)
                    .labelsHidden()
                    .onChange(of: brightnessEnabled) { _, _ in
                        BrightnessService.shared.syncWithPreferences()
                    }
            }
            if brightnessEnabled {
                Divider()
                if brightness.displays.isEmpty {
                    Text(strings.noDisplays)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(brightness.displays) { display in
                        VStack(alignment: .leading, spacing: 6) {
                            displayRow(display)
                            if display.isActive, let audio = display.audio {
                                MonitorSpeakerVolumeRow(displayName: display.label, audio: audio,
                                                        strings: strings, compact: false)
                                    .padding(.leading, 38)
                            }
                        }
                    }
                }
                if let failure = brightness.displayControlFailure {
                    Text(displayControlFailureText(failure, strings: strings))
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
                DisclosureHeaderRow(isExpanded: $brightnessOptionsExpanded) {
                    Text(FeatureStrings.recorder(l10n.language).moreOptions)
                        .font(.subheadline.weight(.medium))
                    Spacer()
                }
                if brightnessOptionsExpanded {
                    VStack(alignment: .leading, spacing: 13) {
                        SettingsRow(symbol: "cursorarrow.rays", title: strings.keysToggle,
                                    caption: strings.keysCaption) {
                            Toggle(strings.keysToggle, isOn: $brightnessKeysEnabled)
                                .labelsHidden()
                                .onChange(of: brightnessKeysEnabled) { _, isOn in
                                    if isOn { Permissions.shared.requestAccessibility() }
                                    BrightnessService.shared.syncWithPreferences()
                                }
                        }
                        SettingsRow(symbol: "sun.min", title: strings.keyStep, caption: strings.keyStepCaption) {
                            Picker(strings.keyStep, selection: brightnessKeyStepBinding) {
                                Text(strings.keyStepStandard).tag(BrightnessSupport.KeyStep.standard)
                                Text(strings.keyStepHalf).tag(BrightnessSupport.KeyStep.half)
                                Text(strings.keyStepQuarter).tag(BrightnessSupport.KeyStep.quarter)
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                        }
                        DisplayBrightnessShortcutControls(showsSettingsRow: true)
                        if brightness.brightnessOSDSupported {
                            SettingsRow(symbol: "sun.max", title: strings.osdToggle, caption: strings.osdCaption) {
                                Toggle(strings.osdToggle, isOn: $brightnessOSDEnabled)
                                    .labelsHidden()
                                    .onChange(of: brightnessOSDEnabled) { _, isOn in
                                        if isOn { Permissions.shared.requestAccessibility() }
                                        BrightnessService.shared.syncWithPreferences()
                                    }
                            }
                        }
                        SettingsRow(symbol: "speaker.wave.2", title: strings.volumeToggle,
                                    caption: strings.volumeCaption) {
                            Toggle(strings.volumeToggle, isOn: $displayVolume)
                                .labelsHidden()
                                .onChange(of: displayVolume) { _, _ in
                                    BrightnessService.shared.syncWithPreferences()
                                }
                        }
                        if displayVolume {
                            SettingsRow(symbol: "keyboard", title: strings.volumeKeysToggle,
                                        caption: strings.volumeKeysCaption) {
                                Toggle(strings.volumeKeysToggle, isOn: $displayVolumeKeys)
                                    .labelsHidden()
                                    .onChange(of: displayVolumeKeys) { _, isOn in
                                        if isOn { Permissions.shared.requestAccessibility() }
                                        BrightnessService.shared.syncWithPreferences()
                                    }
                            }
                            if displayVolumeKeys {
                                MonitorVolumeKeyControls(strings: strings)
                            }
                        }
                        if brightnessKeysEnabled || brightnessOSDEnabled || (displayVolume && displayVolumeKeys)
                            || BrightnessSupport.KeyStep.sanitized(brightnessKeyStep) != .standard,
                           !permissions.accessibility {
                            PermissionRow(kind: .accessibility)
                        }
                        Text(strings.externalCaption)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    /// A finer step answers the keys in place of the system, which takes the
    /// same permission as the other key options.
    private var brightnessKeyStepBinding: Binding<BrightnessSupport.KeyStep> {
        Binding {
            BrightnessSupport.KeyStep.sanitized(brightnessKeyStep)
        } set: { step in
            brightnessKeyStep = step.rawValue
            if step != .standard { Permissions.shared.requestAccessibility() }
            BrightnessService.shared.syncWithPreferences()
        }
    }

    private func displayRow(_ display: BrightnessDisplay) -> some View {
        HStack(spacing: 12) {
            Image(systemName: display.isBuiltIn ? "laptopcomputer" : "display")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(display.isActive ? Color.accentColor : Color.secondary)
                .frame(width: 26, height: 26)
                .background((display.isActive ? Color.accentColor : Color.secondary).opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            Text(display.label)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(minWidth: 80, alignment: .leading)
            if display.nameKey != nil {
                DisplayRenameButton(display: display, language: l10n.language)
            }
            if display.isActive, display.method != nil {
                Slider(value: Binding(get: { display.brightness },
                                      set: { BrightnessService.shared.setBrightness(
                                          $0, for: display.id, target: display.brightnessTarget,
                                          showOSD: brightnessOSDEnabled) }),
                       in: 0...1)
                    .disabled(brightness.isDisplayPending(display.id))
                    .accessibilityLabel(display.label)
                Text("\(Int((display.brightness * 100).rounded()))%")
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 52, alignment: .trailing)
            } else {
                Spacer()
                if !display.isActive {
                    Text(FeatureStrings.brightness(l10n.language).displayOff)
                        .foregroundStyle(.secondary)
                        .frame(width: 52, alignment: .trailing)
                }
            }
            SoftwareDimmingButton(display: display)
            DisplayPowerButton(display: display)
        }
    }

    // MARK: - Extra brightness

    private var extraBrightnessCard: some View {
        SettingsCard {
            if extraBrightness.supported {
                SettingsRow(symbol: "sun.max.fill", title: l10n.s.extraBrightnessName,
                            caption: l10n.s.extraBrightnessCaption) {
                    Toggle(l10n.s.extraBrightnessName, isOn: $extraBrightnessEnabled)
                        .labelsHidden()
                        .onChange(of: extraBrightnessEnabled) { _, _ in
                            ExtraBrightnessService.shared.syncWithPreferences()
                        }
                }
                if extraBrightnessEnabled {
                    HStack(spacing: 12) {
                        Text(l10n.s.extraBrightnessLevelLabel)
                        Slider(value: extraBrightnessLevelBinding, in: 10...100, step: 5)
                        Text("\(extraBrightnessLevel)%")
                            .font(.system(.body, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 52, alignment: .trailing)
                    }
                    .padding(.leading, settingsRowTextInset)
                }
            } else {
                SettingsRow(symbol: "sun.max.fill", title: l10n.s.extraBrightnessName,
                            caption: l10n.s.extraBrightnessUnsupported) {
                    EmptyView()
                }
            }
        }
    }

    private var extraBrightnessLevelBinding: Binding<Double> {
        Binding(get: { Double(extraBrightnessLevel) },
                set: { newValue in
                    extraBrightnessLevel = Int(newValue)
                    ExtraBrightnessService.shared.levelDidChange()
                })
    }

    // MARK: - Bluetooth on sleep

    private var bluetoothCard: some View {
        let strings = FeatureStrings.bluetoothSleep(l10n.language)
        return SettingsCard {
            if BluetoothSleepService.isSupported {
                SettingsRow(symbol: "dot.radiowaves.left.and.right", title: strings.enable,
                            caption: strings.enableCaption) {
                    Toggle(strings.enable, isOn: $bluetoothSleepEnabled)
                        .labelsHidden()
                        .onChange(of: bluetoothSleepEnabled) { _, _ in
                            BluetoothSleepService.shared.syncWithPreferences()
                        }
                }
                if bluetoothSleepEnabled {
                    SettingsRow(symbol: "arrow.counterclockwise", title: strings.restoreToggle,
                                caption: strings.restoreCaption) {
                        Toggle(strings.restoreToggle, isOn: $bluetoothSleepRestoreOnWake).labelsHidden()
                    }
                }
            } else {
                SettingsRow(symbol: "dot.radiowaves.left.and.right", title: strings.pageTitle,
                            caption: strings.unsupported) {
                    EmptyView()
                }
            }
        }
    }

    // MARK: - Low Power Mode

    private var lowPowerModeCard: some View {
        let strings = FeatureStrings.lowPowerMode(l10n.language)
        return SettingsCard {
            SettingsRow(symbol: lowPower.isEnabled ? "leaf.fill" : "leaf", title: strings.pageTitle,
                        caption: lowPower.isEnabled ? strings.stateCaptionOn : strings.stateCaptionOff) {
                Toggle(strings.pageTitle, isOn: Binding(
                    get: { lowPower.isEnabled },
                    set: { LowPowerModeService.shared.setEnabled($0) }
                ))
                .labelsHidden()
                .disabled(!lowPower.ruleInstalled)
            }
            SettingsRow(symbol: "powerplug", title: strings.autoEnable, caption: strings.autoEnableCaption) {
                Toggle(strings.autoEnable, isOn: $lowPowerAutoEnable)
                    .labelsHidden()
                    .onChange(of: lowPowerAutoEnable) { _, on in lowPowerOptionChanged(on) }
            }
            if lowPowerAutoEnable {
                SettingsRow(symbol: "arrow.left.arrow.right", title: strings.triggerLabel) {
                    Picker(strings.triggerLabel, selection: Binding(
                        get: { LowPowerModeSupport.Trigger.sanitized(lowPowerTrigger) },
                        set: { lowPowerTrigger = $0.rawValue }
                    )) {
                        Text(strings.triggerUnplug).tag(LowPowerModeSupport.Trigger.unplug)
                        Text(strings.triggerPlugIn).tag(LowPowerModeSupport.Trigger.plugIn)
                        Text(strings.triggerBoth).tag(LowPowerModeSupport.Trigger.both)
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
            SettingsRow(symbol: "keyboard", title: l10n.s.quickToolShortcutToggle) {
                Toggle(l10n.s.quickToolShortcutToggle, isOn: $lowPowerShortcutEnabled)
                    .labelsHidden()
                    .onChange(of: lowPowerShortcutEnabled) { _, on in lowPowerOptionChanged(on) }
            }
            if lowPowerShortcutEnabled {
                ShortcutPreferenceRow(role: .lowPowerMode, isEnabled: lowPowerShortcutEnabled) {
                    LowPowerModeService.shared.syncWithPreferences()
                }
                .padding(.leading, settingsRowTextInset)
                if lowPower.shortcutRegistrationFailed {
                    Text(l10n.s.shortcutUnavailable)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .padding(.leading, settingsRowTextInset)
                }
            }
            SettingsRow(symbol: "lock.shield", title: strings.permissionTitle,
                        caption: lowPower.ruleInstalled ? strings.permissionGranted : strings.permissionMissing) {
                Button(lowPower.ruleInstalled ? strings.permissionRemove : strings.permissionAllow) {
                    if lowPower.ruleInstalled {
                        LowPowerModeService.shared.removeRule()
                    } else {
                        LowPowerModeService.shared.installRule()
                    }
                }
                .disabled(lowPower.isAuthorizing)
            }
        }
    }

    /// Turning an option on is the moment to ask for the password, once. A
    /// declined prompt takes the option back off, so a switch never reads
    /// on while it cannot work.
    private func lowPowerOptionChanged(_ on: Bool) {
        LowPowerModeService.shared.syncWithPreferences()
        guard on, !lowPower.ruleInstalled, !lowPower.isAuthorizing else { return }
        LowPowerModeService.shared.installRule { ok in
            guard !ok else { return }
            lowPowerAutoEnable = false
            lowPowerShortcutEnabled = false
            LowPowerModeService.shared.syncWithPreferences()
        }
    }

    private var automationStrings: KeepAwakeAutomationStrings {
        FeatureStrings.keepAwakeAutomation(l10n.language)
    }

    private var displaySleepStrings: KeepAwakeDisplaySleepStrings {
        FeatureStrings.keepAwakeDisplaySleep(l10n.language)
    }
}

private struct DisplayRenameButton: View {
    let display: BrightnessDisplay
    let language: AppLanguage
    @State private var editing = false
    @State private var draft = ""

    var body: some View {
        let rename = MediaImageConverterStrings.localized(language).rename
        let actions = FeatureStrings.clipboard(language)
        Button {
            draft = display.customName ?? ""
            editing = true
        } label: {
            Image(systemName: "pencil")
        }
        .buttonStyle(.borderless)
        .help(rename)
        .accessibilityLabel(language == .nl ? "\(rename): \(display.label)" : "\(rename) — \(display.label)")
        .alert(rename, isPresented: $editing) {
            TextField(display.name, text: $draft)
            Button(actions.cancel, role: .cancel) {}
            Button(actions.save) { BrightnessService.shared.renameDisplay(display, to: draft) }
        } message: {
            Text(display.name)
        }
    }
}
