// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

struct NotchControlsView: View {
    @ObservedObject var service: NotchService
    let size: CGSize
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.brightnessControlEnabled) private var brightnessEnabled = false
    @Environment(\.notchBand) private var band

    var body: some View {
        let items = NotchSupport.controls()
        let levels = items.filter(\.isLevel)
        // The levels go to the island's top row with no readout: the slider
        // there already shows the level. Beside a camera that cannot split
        // them evenly they share one row below it.
        let inBand = NotchLayout.bandLevelCount(levels.count, band: band)
        let bandLevels = Array(levels.prefix(inBand))
        let belowLevels = Array(levels.dropFirst(inBand))
        let shortcuts = items.filter { !$0.isLevel && $0 != .music }
        let layout = NotchLayout.controls(hasCards: items.contains(.music), levelRow: !belowLevels.isEmpty,
                                          shortcutCount: shortcuts.count, width: size.width, height: size.height)
        if items.isEmpty {
            NotchEmptyView(symbol: "slider.horizontal.3", message: FeatureStrings.notch(l10n.language).empty)
        } else {
            VStack(spacing: NotchLayout.rowSpacing) {
                if layout.levelRow > 0 {
                    NotchLevelRow(levels: belowLevels) { level($0) }
                }
                if layout.cardRow > 0 {
                    NotchMusicControlsView(notch: service, height: layout.cardRow).frame(height: layout.cardRow)
                }
                if layout.shortcutRows > 0 {
                    NotchRail(items: shortcuts, rows: layout.shortcutRows, itemWidth: NotchLayout.shortcutWidth,
                              width: size.width, spacing: NotchLayout.shortcutSpacing,
                              leastSpacing: NotchLayout.shortcutLeastSpacing, rowSpacing: layout.shortcutRowSpacing) { item in
                        shortcut(item)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .notchBand(leading: {
                NotchBandLevels(band: band, levels: bandLevels, side: .leading) { level($0) }
            }, trailing: {
                NotchBandLevels(band: band, levels: bandLevels, side: .trailing) { level($0) }
            })
        }
    }

    @ViewBuilder private func level(_ item: NotchControlItem) -> some View {
        if item == .volume {
            NotchAudioControls(notch: service)
        } else if item == .keyboardLight {
            NotchKeyboardLightControls()
        } else if brightnessEnabled {
            NotchBrightnessControls()
        } else {
            brightnessSetup
        }
    }

    /// A narrow level keeps the sun and the way to set brightness up; a
    /// wider one has room to name it.
    private var brightnessSetup: some View {
        let settings = Button(l10n.s.menuSettings) {
            service.perform {
                SettingsRouter.shared.request(AppFeature.brightness.settingsDestination)
                (NSApp.delegate as? AppDelegate)?.openSettingsWindow()
            }
        }.buttonStyle(.plain).foregroundStyle(.secondary).font(.system(size: 11))
        let sun = Image(systemName: "sun.max.fill").font(.system(size: 12, weight: .medium)).frame(width: 18)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                sun
                Text(FeatureStrings.notch(l10n.language).brightness).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 4)
                settings
            }
            HStack(spacing: 6) {
                sun
                settings.lineLimit(1)
                Spacer(minLength: 0)
            }
            .help(FeatureStrings.notch(l10n.language).brightness)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(FeatureStrings.notch(l10n.language).brightness)
        }
        .frame(height: 28)
    }

    @ViewBuilder private func shortcut(_ item: NotchControlItem) -> some View {
        switch item {
        case .keepAwake: NotchAwakeButton()
        case .microphone: NotchMicButton()
        case .screenshot:
            NotchActionTile(symbol: item.symbol, title: item.title(l10n)) {
                service.perform { ScreenshotService.shared.capture() }
            }
        case .recording: NotchRecorderButton(service: service)
        case .speedTest:
            NotchActionTile(symbol: item.symbol, title: item.title(l10n)) { service.showMetric(.network) }
        case .panel:
            NotchActionTile(symbol: item.symbol, title: item.title(l10n)) { service.openAppPanel() }
        case .mixer:
            NotchActionTile(symbol: item.symbol, title: item.title(l10n)) { service.select(.mixer) }
        case .commandBar:
            NotchActionTile(symbol: item.symbol, title: item.title(l10n)) { service.perform { CommandBarService.shared.show() } }
        case .scratchpad:
            NotchActionTile(symbol: item.symbol, title: item.title(l10n), action: service.openScratchpad)
        case .timer: NotchTimerTile(service: service)
        case .calendar: NotchCalendarTile(service: service)
        case .volume, .brightness, .keyboardLight, .music: EmptyView()
        }
    }
}

extension NotchControlItem {
    func title(_ l10n: L10n) -> String {
        switch self {
        case .volume: return FeatureStrings.notch(l10n.language).volume
        case .brightness: return FeatureStrings.notch(l10n.language).brightness
        case .keyboardLight: return FeatureStrings.brightness(l10n.language).keyboardLight
        case .keepAwake: return l10n.s.keepAwakeTitle
        case .microphone: return l10n.s.micMuteName
        case .screenshot: return FeatureStrings.recentCaptures(l10n.language).screenshot
        case .recording: return FeatureStrings.recorder(l10n.language).pageTitle
        case .speedTest: return l10n.s.speedTestRun
        case .panel: return FeatureStrings.notch(l10n.language).panel
        case .mixer: return l10n.s.mixerSection
        case .commandBar: return FeatureStrings.commandBar(l10n.language).pageTitle
        case .scratchpad: return FeatureStrings.scratchpad(l10n.language).pageTitle
        case .music: return NotchModule.music.title(l10n.language)
        case .timer: return NotchModule.timer.title(l10n.language)
        case .calendar: return NotchModule.calendar.title(l10n.language)
        }
    }
}

struct NotchAudioControls: View {
    @ObservedObject var notch: NotchService = .shared
    @ObservedObject private var mixer = AppVolumeMixer.shared
    @ObservedObject private var l10n = L10n.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var level: Double? { mixer.systemOutputVolume.map { mixer.systemOutputMuted == true ? 0 : $0 } }
    private var deviceName: String {
        mixer.outputDevices.first(where: { $0.uid == mixer.currentOutputDeviceUID })?.name ?? l10n.s.mixerSystemOutputTitle
    }

    var body: some View {
        HStack(spacing: 6) {
            mute
            slider
            NotchLevelChooser(title: l10n.s.mixerSystemOutputTitle, items: outputItems)
                .accessibilityValue(deviceName)
        }
        .frame(height: 28)
        .help(mixer.outputSwitchError ?? deviceName)
    }

    /// The level this control sets is already on screen, so the island's top
    /// row stays in view instead of repeating it.
    private func adjustOutput(volume: Double? = nil, muted: Bool? = nil) {
        notch.noteOwnLevelAdjustment(.volume)
        mixer.requestOutputAdjustment(volume: volume, muted: muted)
    }

    private var mute: some View {
        Button {
            if let muted = mixer.systemOutputMuted { adjustOutput(muted: !muted) }
        } label: {
            Image(systemName: mixer.systemOutputMuted == true ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(mixer.systemOutputMuted == true ? Color.red : Color.white)
                .contentTransition(.symbolEffect(.replace))
                .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: mixer.systemOutputMuted)
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(NotchButtonStyle(cornerRadius: 6))
        .disabled(!mixer.canToggleOutputMute)
        .accessibilityLabel(mixer.systemOutputMuted == true ? l10n.s.actionUnmute : l10n.s.actionMute)
    }

    @ViewBuilder private var slider: some View {
        if let level {
            // In the island's top row the volume draws as slim as the song's
            // position bar, keeping the full height to grab it by.
            NotchLevelSlider(value: Binding(get: { level }, set: { adjustOutput(volume: $0) }),
                             label: FeatureStrings.notch(l10n.language).volume, trackThickness: 8, easesChanges: true)
                .frame(height: 24)
        } else {
            Text(l10n.s.mixerOutputUnavailable).font(.system(size: 10)).foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
        }
    }

    private var outputItems: [NotchMenuItem] { Self.outputItems(mixer: mixer, notch: notch, l10n: l10n) }

    /// The outputs to choose from, and the mixer where the island has its
    /// page; the player's output button lists the same.
    static func outputItems(mixer: AppVolumeMixer, notch: NotchService, l10n: L10n) -> [NotchMenuItem] {
        var items = mixer.outputDevices.filter(\.canBeDefaultOutput).map { device in
            NotchMenuItem(title: device.name, checked: device.uid == mixer.currentOutputDeviceUID) {
                _ = mixer.setUniversalOutputDeviceUID(device.uid)
            }
        }
        if notch.modules.contains(.mixer) {
            items.append(.separator)
            items.append(NotchMenuItem(title: l10n.s.mixerSection, symbol: NotchModule.mixer.symbol) { notch.select(.mixer) })
        }
        return items
    }
}

/// A level's chooser in the island's top row: the menu's chevron alone,
/// since the slider beside it already shows the level.
private struct NotchLevelChooser: View {
    let title: String
    let items: [NotchMenuItem]

    var body: some View {
        NotchMenuButton(title: title, items: items) {
            Image(systemName: "chevron.down")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 16, height: 24)
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }
}

/// The home page's levels in the island's top row, laid out the same on the
/// island and in its Settings preview. Across a full row they share the
/// leading side evenly, after what the island adds there, and leave the
/// trailing side to the island's marks, which give way before a level
/// narrows past its narrowest. Beside a camera the first takes the leading
/// side and the second the trailing one at its full width, so the marks
/// there give way first.
struct NotchBandLevels<Level: View>: View {
    let band: NotchBand
    /// The levels the row holds, in order.
    let levels: [NotchControlItem]
    let side: HorizontalEdge
    @ViewBuilder let level: (NotchControlItem) -> Level

    var body: some View {
        if side == .leading {
            if band.besideCamera {
                if let first = levels.first { level(first).frame(maxWidth: .infinity) }
            } else {
                HStack(spacing: NotchLayout.bandLevelSpacing) {
                    ForEach(levels) { level($0).frame(minWidth: NotchLayout.bandLevelMinimumWidth, maxWidth: .infinity) }
                }
            }
        } else if band.besideCamera, levels.count > 1 {
            level(levels[1]).frame(width: band.side)
        }
    }
}

/// The levels a camera's row cannot split evenly, together in one row
/// across the island below it, each as wide as the next.
struct NotchLevelRow<Level: View>: View {
    let levels: [NotchControlItem]
    @ViewBuilder let level: (NotchControlItem) -> Level

    var body: some View {
        HStack(spacing: NotchLayout.bandLevelSpacing) {
            ForEach(levels) { level($0).frame(maxWidth: .infinity) }
        }
        .frame(height: NotchLayout.levelRowHeight)
    }
}

private struct NotchBrightnessControls: View {
    @ObservedObject private var service = BrightnessService.shared
    @ObservedObject private var confirmation = DisplayModeConfirmation.shared
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.brightnessShowAllDisplayModes) private var showAllDisplayModes = false
    private var displays: [BrightnessDisplay] { service.displays.filter { $0.isActive && $0.method != nil } }
    /// The display the brightness keys last moved, or the one picked here,
    /// so a key press moves this slider.
    private var display: BrightnessDisplay? {
        displays.first(where: { $0.id == service.focusedDisplayID }) ?? displays.first(where: \.isBuiltIn) ?? displays.first
    }

    var body: some View {
        let items = display.map(displayItems(current:)) ?? []
        HStack(spacing: 6) {
            glyph
            slider
            // Offer the chooser whenever display or resolution items exist.
            if let display, !items.isEmpty {
                NotchLevelChooser(title: FeatureStrings.notch(l10n.language).brightness,
                                  items: items)
                    .accessibilityValue(display.label)
            }
        }
        .frame(height: 28)
        .help(display?.label ?? FeatureStrings.brightness(l10n.language).noDisplays)
        .onAppear { service.refresh() }
    }

    /// Volume leads with its mute button; the sun keeps that button's width
    /// so both sliders start on the same line.
    private var glyph: some View {
        Image(systemName: "sun.max.fill").font(.system(size: 12, weight: .medium)).frame(width: 18)
    }

    private func displayItems(current: BrightnessDisplay) -> [NotchMenuItem] {
        var items: [NotchMenuItem] = []
        if displays.count > 1 {
            items.append(contentsOf: displays.map { item in
                NotchMenuItem(title: item.label, checked: item.id == current.id) {
                    service.focusedDisplayID = item.id
                }
            })
        }
        let offeredModes = BrightnessSupport.curatedDisplayModes(
            from: current.modes,
            currentModeID: current.selectedModeID,
            showAll: showAllDisplayModes
        )
        if offeredModes.count > 1 {
            if !items.isEmpty { items.append(.separator) }
            let strings = FeatureStrings.brightness(l10n.language)
            let includeRefreshRate = BrightnessSupport.showsRefreshRate(in: offeredModes)
            let selectedID = current.selectedModeID ?? offeredModes.first?.id
            for mode in offeredModes {
                let label = BrightnessSupport.formattedDisplayMode(
                    mode,
                    hiDPILabel: strings.hiDPIBadge,
                    hertzUnit: strings.hertzUnit,
                    includeRefreshRate: includeRefreshRate
                )
                items.append(NotchMenuItem(title: label, checked: mode.id == selectedID,
                                           enabled: !confirmation.isPending && !service.isDisplayPending(current.id)) {
                    service.setDisplayMode(mode.id, for: current.id)
                })
            }
        }
        if NotchService.shared.modules.contains(.displays) {
            if !items.isEmpty { items.append(.separator) }
            items.append(NotchMenuItem(
                title: FeatureStrings.brightness(l10n.language).pageTitle,
                symbol: NotchModule.displays.symbol
            ) {
                NotchService.shared.select(.displays)
            })
        }
        return items
    }

    @ViewBuilder private var slider: some View {
        if let display {
            NotchLevelSlider(value: Binding(get: { display.brightness }, set: {
                // The slider shows the level it sets, so neither a reading in
                // the row nor the system's indicator repeats it.
                service.setBrightness($0, for: display.id, target: display.brightnessTarget, announces: false)
            }), label: FeatureStrings.notch(l10n.language).brightness, trackThickness: 8, easesChanges: true)
                .frame(height: 24)
        } else {
            Text(FeatureStrings.brightness(l10n.language).noDisplays)
                .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(2)
                .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
        }
    }
}

/// Dedicated Dynamic Island section for displays: brightness sliders,
/// resolution/HiDPI/refresh-rate pickers, dimming choices, and power toggles.
struct NotchDisplaysView: View {
    let size: CGSize
    @ObservedObject private var service = BrightnessService.shared
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.brightnessControlEnabled) private var brightnessEnabled = false
    @Environment(\.notchSettingsPreview) private var preview

    private var strings: BrightnessFeatureStrings { FeatureStrings.brightness(l10n.language) }

    var body: some View {
        Group {
            if !brightnessEnabled {
                NotchEmptyView(symbol: NotchModule.displays.symbol, message: strings.enableCaption) {
                    NotchPillButton(title: strings.enable, prominent: true) {
                        guard !preview else { return }
                        brightnessEnabled = true
                        service.syncWithPreferences()
                    }
                }
            } else if service.displays.isEmpty {
                NotchEmptyView(symbol: NotchModule.displays.symbol, message: strings.noDisplays)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(service.displays) { display in
                            displayCard(display)
                        }
                        if let failure = service.displayControlFailure {
                            Text(displayControlFailureText(failure, strings: strings))
                                .font(.system(size: 11))
                                .foregroundStyle(.red)
                        }
                        if service.keyboardLightEnabled != nil {
                            keyboardLightCard
                        }
                    }
                    .padding(.vertical, 2)
                }
                .notchScrollEdgeFade()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .notchBand(trailing: {
            NotchIconButton(symbol: "slider.horizontal.3", title: l10n.s.menuSettings) {
                guard !preview else { return }
                NotchService.shared.perform {
                    SettingsRouter.shared.request(AppFeature.brightness.settingsDestination)
                    (NSApp.delegate as? AppDelegate)?.openSettingsWindow()
                }
            }
        })
        .onAppear {
            guard !preview else { return }
            service.refresh()
            service.refreshKeyboardLight()
        }
    }

    private func displayCard(_ display: BrightnessDisplay) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: display.isBuiltIn ? "laptopcomputer" : "display")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 18)
                Text(display.name)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 6)
                if display.isActive, display.method != nil {
                    Text("\(Int((display.brightness * 100).rounded()))%")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                } else if !display.isActive {
                    Text(strings.displayOff)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                DisplayPowerButton(display: display, compact: true)
            }
            if display.isActive, display.method != nil {
                NotchLevelSlider(
                    value: Binding(
                        get: { display.brightness },
                        set: {
                            guard !preview else { return }
                            service.setBrightness($0, for: display.id, announces: false)
                        }
                    ),
                    label: display.name,
                    trackThickness: 8,
                    easesChanges: true
                )
                .frame(height: 22)
                .disabled(service.isDisplayPending(display.id))
            }
            if display.isActive {
                NotchDisplayResolutionBar(display: display, preview: preview)
                SoftwareDimmingButton(display: display, compact: false)
            }
        }
        .padding(10)
        .modifier(NotchControlSurface(cornerRadius: 14, interactive: false))
    }

    private var keyboardLightCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "keyboard")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 18)
                Text(strings.keyboardLight)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 6)
                Text("\(Int(((service.keyboardLightLevel ?? 0) * 100).rounded()))%")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            NotchLevelSlider(
                value: Binding(
                    get: { Double(service.keyboardLightLevel ?? 0) },
                    set: {
                        guard !preview else { return }
                        NotchService.shared.noteOwnLevelAdjustment(.keyboardLight)
                        service.setKeyboardLightLevel(Float($0))
                    }
                ),
                label: strings.keyboardLight,
                trackThickness: 8,
                easesChanges: true
            )
            .frame(height: 22)
        }
        .padding(10)
        .modifier(NotchControlSurface(cornerRadius: 14, interactive: false))
    }
}

/// Resolution bar inside Dynamic Island's Displays section: slides smoothly
/// across 10% curated resolution steps and commits on release.
private struct NotchDisplayResolutionBar: View {
    let display: BrightnessDisplay
    let preview: Bool
    @ObservedObject private var service = BrightnessService.shared
    @ObservedObject private var confirmation = DisplayModeConfirmation.shared
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.brightnessShowAllDisplayModes) private var showAllDisplayModes = false
    @State private var previewFraction: Double?

    private var strings: BrightnessFeatureStrings { FeatureStrings.brightness(l10n.language) }

    private var sliderSteps: [BrightnessSupport.DisplayModeOption] {
        BrightnessSupport.sliderDisplayModes(from: display.modes, currentModeID: display.selectedModeID)
    }

    var body: some View {
        let steps = sliderSteps
        // One size at several refresh rates has no steps, only the menu.
        if steps.count > 1 || (showAllDisplayModes && display.modes.count > 1) {
            let committedFraction = BrightnessSupport.sliderFraction(
                for: display.selectedModeID,
                in: steps
            )
            let activeFraction = previewFraction ?? committedFraction
            let activeMode = BrightnessSupport.sliderMode(for: activeFraction, in: steps)
                ?? display.modes.first(where: { $0.id == display.selectedModeID })
                ?? steps.last
            let scalePercent = activeMode.flatMap {
                BrightnessSupport.displayModeScalePercent($0, in: display.modes)
            }
            let modeLabel = activeMode.map {
                BrightnessSupport.formattedDisplayMode(
                    $0,
                    hiDPILabel: strings.hiDPIBadge,
                    hertzUnit: strings.hertzUnit,
                    includeRefreshRate: BrightnessSupport.showsRefreshRate(in: steps)
                )
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: "aspectratio")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(width: 18)
                    Text(strings.resolutionLabel)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if let scalePercent {
                        Text("\(scalePercent)%")
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    DisplayModePicker(display: display, compact: true, showsLabel: false)
                }
                if steps.count > 1 {
                    NotchLevelSlider(
                        value: Binding(
                            get: { activeFraction },
                            set: { newValue in
                                guard !preview else { return }
                                previewFraction = newValue
                            }
                        ),
                        label: "\(display.name): \(strings.resolutionLabel)",
                        trackThickness: 8,
                        valueLabel: modeLabel,
                        easesChanges: true,
                        // Scrolling moves the page: each step here is a
                        // resolution change.
                        scrollable: false,
                        onEditingChanged: { editing in
                            guard !preview, !editing, let fraction = previewFraction else { return }
                            previewFraction = nil
                            if let target = BrightnessSupport.sliderMode(for: fraction, in: steps) {
                                service.setDisplayMode(target.id, for: display.id)
                            }
                        }
                    )
                    .frame(height: 22)
                    .disabled(service.isDisplayPending(display.id) || confirmation.isPending)
                    .onChange(of: display.selectedModeID) { _, _ in previewFraction = nil }
                }
            }
        }
    }
}

/// The keyboard light as a level beside volume and brightness. It has no
/// device to choose, so it ends on the slider.
private struct NotchKeyboardLightControls: View {
    @ObservedObject private var service = BrightnessService.shared
    @ObservedObject private var l10n = L10n.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var title: String { FeatureStrings.brightness(l10n.language).keyboardLight }

    var body: some View {
        HStack(spacing: 6) {
            glyph
            slider
        }
        .frame(height: 28)
        .help(title)
        .onAppear { service.refreshKeyboardLight() }
    }

    /// The switch the panel has, where volume keeps its mute button: off,
    /// or back on at the level the light last had.
    private var glyph: some View {
        Button {
            guard let enabled = service.keyboardLightEnabled else { return }
            NotchService.shared.noteOwnLevelAdjustment(.keyboardLight)
            service.setKeyboardLightEnabled(!enabled)
        } label: {
            Image(systemName: service.keyboardLightEnabled == false ? "light.min" : "light.max")
                .font(.system(size: 12, weight: .medium))
                .contentTransition(.symbolEffect(.replace))
                .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: service.keyboardLightEnabled)
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(NotchButtonStyle(cornerRadius: 6))
        .disabled(service.keyboardLightEnabled == nil)
        .accessibilityLabel(title)
    }

    @ViewBuilder private var slider: some View {
        if let level = service.keyboardLightLevel {
            NotchLevelSlider(value: Binding(get: { Double(level) }, set: {
                NotchService.shared.noteOwnLevelAdjustment(.keyboardLight)
                service.setKeyboardLightLevel(Float($0))
            }), label: title, trackThickness: 8, easesChanges: true, onEditingChanged: service.keyboardLightDragChanged)
                .frame(height: 24)
        } else {
            Text(FeatureStrings.notchEditor(l10n.language).keyboardLightUnavailable)
                .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(2)
                .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
        }
    }
}

/// How an active tile reads. Recording and a muted microphone are states the
/// person has to notice, so they carry their own colour instead of the neutral
/// selection fill. A timer keeps the orange it has across the island.
enum NotchTileAccent {
    case selection, alert, awake, timer

    var fill: Color {
        switch self {
        case .selection: return .white
        case .alert: return .red
        case .awake: return .yellow
        case .timer: return .orange
        }
    }

    var glyph: Color {
        switch self {
        case .selection, .awake, .timer: return .black
        case .alert: return .white
        }
    }
}

/// A glyph in its own circle over a two-line label, the shape every shortcut
/// rail in the island shares. A live reading, such as a running timer's
/// clock, takes the first line and leaves the title one line below it.
struct NotchActionTile: View {
    let symbol: String
    let title: String
    var reading: String?
    /// A timer's reading rolls down toward zero; a stopwatch's rolls up.
    var readingCountsDown = false
    /// A preferred break for the regular face when the language groups words.
    var titleLines: (Substring, Substring)?
    /// A shorter title for a narrow tile or the line under a reading.
    /// Help and VoiceOver keep the full title.
    var compactTitle: String?
    var active = false
    var accent: NotchTileAccent = .selection
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Button(action: action) {
            // The highlight follows the title's actual height. Keep the circles
            // level across the row and leave room for a reading above the title.
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 17, weight: .medium))
                    .foregroundStyle(active ? accent.glyph : .white.opacity(0.85))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 40, height: 40)
                    .background(active ? accent.fill : Color.white.opacity(0.075), in: Circle())
                    .animation(reduceMotion ? nil : .smooth(duration: 0.26), value: symbol)
                label
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .frame(maxWidth: .infinity, alignment: .top)
            .animation(reduceMotion ? nil : .smooth(duration: 0.26), value: active)
        }
        .buttonStyle(NotchButtonStyle(cornerRadius: 14, hitHeight: NotchLayout.shortcutHeight))
        .accessibilityLabel(title)
        .accessibilityValue(reading ?? "")
        .accessibilityAddTraits(active ? .isSelected : [])
        .help(title)
    }

    @ViewBuilder private var label: some View {
        if let reading {
            VStack(spacing: 1) {
                // A later day's start with a 12-hour clock, such as Spanish
                // "dom, 10:45 p. m.", needs up to 91 pt on a 68 pt line. The
                // smaller optical size spaces its letters wider, so scaling
                // alone would still cut it off.
                Text(reading).font(.system(size: 11, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(.white)
                    .allowsTightening(true)
                    .minimumScaleFactor(0.7)
                    .modifier(NotchRollingDigits(value: reading, countsDown: readingCountsDown))
                ViewThatFits(in: .horizontal) {
                    readingTitle(title)
                    if let compactTitle { readingTitle(compactTitle) }
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.85)
        } else {
            let text = Text(title).font(.system(size: 11, weight: .medium))
            ZStack(alignment: .top) {
                // Keep the original hover height when a long word fits on one line.
                text.hidden()
                ViewThatFits(in: .horizontal) {
                    text.frame(idealWidth: titleWidth(.standard))
                    // Let the narrower faces tighten the last phrase before
                    // falling back to a shorter name at a fractional width.
                    text.fontWidth(.condensed).allowsTightening(compactTitle != nil || titleLines != nil)
                        .frame(idealWidth: titleWidth(.condensed))
                    text.fontWidth(.compressed).allowsTightening(titleLines != nil)
                        .frame(idealWidth: titleWidth(.compressed))
                    wrappedTitle(text)
                }
                // The capture row shares its width evenly across the tools.
                .frame(minWidth: 0, maxWidth: .infinity)
            }
            .foregroundStyle(.white)
            .lineLimit(2).multilineTextAlignment(.center)
            .minimumScaleFactor(0.85)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func wrappedTitle(_ text: Text) -> some View {
        if let compactTitle {
            ViewThatFits(in: .vertical) {
                // A translation with an explicit break already spells out the
                // whole compound. Otherwise try natural wrapping at the scale
                // floor before shortening a title, even one without spaces.
                if !compactTitle.contains("\n") {
                    Text(title).font(.system(size: 11 * 0.85, weight: .medium))
                        .lineLimit(nil)
                        .frame(maxWidth: .infinity)
                        .hidden()
                        .overlay(alignment: .top) { text.fixedSize(horizontal: false, vertical: true) }
                }
                Text(compactTitle).font(.system(size: 11, weight: .medium)).fontWidth(.compressed)
            }
            .frame(height: 28, alignment: .top)
        } else {
            text
        }
    }

    // Prefer the regular face. Condense only if it keeps whole words on
    // two lines at the smallest permitted size, including a single long word.
    private func titleWidth(_ width: NSFont.Width) -> CGFloat {
        let font = NSFont.systemFont(ofSize: 11 * 0.85, weight: .medium, width: width)
        func measure(_ text: Substring) -> CGFloat {
            (String(text) as NSString).size(withAttributes: [.font: font]).width
        }
        if width == .standard, let titleLines { return max(measure(titleLines.0), measure(titleLines.1)) }
        return title.indices.filter { title[$0] == " " }.map { space in
            max(measure(title[..<space]), measure(title[title.index(after: space)...]))
        }.min() ?? measure(title[...])
    }

    private func readingTitle(_ text: String) -> some View {
        Text(text).font(.system(size: 11, weight: .medium))
            .foregroundStyle(.white.opacity(0.7))
    }
}

/// A running timer, focus cycle or stopwatch keeps its clock on the tile:
/// opening the island covers the reading the closed island showed, and a
/// countdown hidden from the closed island can still be read here.
private struct NotchTimerTile: View {
    let service: NotchService
    @ObservedObject private var timer = NotchTimerService.shared
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        if timer.session.isRunning {
            TimelineView(.periodic(from: Date(timeIntervalSinceNow: NotchTimerSupport.tickScheduleOffset(
                for: timer.session, at: timer.now)), by: 1)) { _ in tile }
        } else {
            tile
        }
    }

    private var tile: some View {
        let session = timer.session
        let active = session.hasSession
        return NotchActionTile(
            symbol: active ? symbol(session) : NotchControlItem.timer.symbol,
            title: active ? FeatureStrings.notchActivities(l10n.language).phase(session.phase)
                : NotchControlItem.timer.title(l10n),
            reading: active ? NotchTimerSupport.clockText(for: session, at: timer.now) : nil,
            readingCountsDown: !session.countsUp,
            // A long phase name, such as a Russian short break, would be cut
            // off on a narrow tile; the module's own title stands in.
            compactTitle: active ? NotchControlItem.timer.title(l10n) : nil,
            active: active, accent: .timer) { service.select(.timer) }
    }

    /// The compact strip's marks, without the circle the tile already draws.
    private func symbol(_ session: NotchTimerSession) -> String {
        if session.completed { return "checkmark" }
        if session.isPaused { return "pause.fill" }
        return session.countsUp ? "stopwatch" : "timer"
    }
}

/// The next appointment's start and title, so the week's agenda is a click
/// away rather than the only way to see what comes next.
private struct NotchCalendarTile: View {
    let service: NotchService
    @ObservedObject private var calendar = NotchCalendarService.shared
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        TimelineView(.everyMinute) { context in tile(now: context.date) }
    }

    private func tile(now: Date) -> some View {
        let event = NotchCalendarSupport.tileEvent(calendar.events, now: now)
        let title = event?.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return NotchActionTile(
            symbol: NotchControlItem.calendar.symbol,
            title: title.map { $0.isEmpty ? FeatureStrings.notchCalendar(l10n.language).untitled : $0 }
                ?? NotchControlItem.calendar.title(l10n),
            reading: event.map {
                NotchCalendarSupport.tileStartText($0.start, now: now, locale: l10n.language.formattingLocale())
            }) { service.select(.calendar) }
    }
}

private struct NotchAwakeButton: View {
    @ObservedObject private var service = KeepAwakeManager.shared
    @ObservedObject private var l10n = L10n.shared
    var body: some View {
        NotchActionTile(symbol: service.isActive ? "cup.and.saucer.fill" : "cup.and.saucer",
                        title: l10n.s.keepAwakeTitle, active: service.isActive,
                        accent: .awake, action: service.toggle)
    }
}

private struct NotchMicButton: View {
    @ObservedObject private var service = MicMuteService.shared
    @ObservedObject private var l10n = L10n.shared
    var body: some View {
        NotchActionTile(symbol: service.controlSymbol,
                        title: service.isMuted ? l10n.s.micUnmuteName : l10n.s.micMuteName,
                        active: service.isMuted, accent: .alert, action: service.toggle)
            .accessibilityValue(service.warning?.message ?? "")
    }
}

private struct NotchRecorderButton: View {
    let service: NotchService
    @ObservedObject private var recorder = ScreenRecorderService.shared
    @ObservedObject private var l10n = L10n.shared
    var body: some View {
        NotchActionTile(symbol: recorder.isRecording ? "stop.circle.fill" : "record.circle",
                        title: FeatureStrings.recorder(l10n.language).pageTitle,
                        active: recorder.isRecording, accent: .alert) {
            service.perform { recorder.toggle() }
        }
    }
}
