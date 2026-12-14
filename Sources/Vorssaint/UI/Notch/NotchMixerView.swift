// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// The mixer as a desk: the output and microphone faders on the left, one fader per app
/// running sideways, pinned ones first. Every row action of the panel's list
/// is here: the app's menu pins, moves and routes it, Command-drag reorders,
/// a click on a level types a new one. The island's top row holds the output
/// and opens the options: where sound effects and the microphone go, the
/// switches the panel keeps under Options, and the hidden rows.
struct NotchMixerView: View {
    let size: CGSize
    @ObservedObject private var mixer = AppVolumeMixer.shared
    @ObservedObject private var input = AudioInputDeviceManager.shared
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.mixerAppArrangement) private var arrangementValue = ""
    @AppStorage(DefaultsKey.mixerHideInactiveApps) private var hideInactiveApps = false
    @State private var showingOptions = false
    @State private var editingVolumeID: String?
    @State private var draggingAppID: String?
    @State private var dropTarget: MixerAppDropTarget?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.notchSettingsPreview) private var preview
    private static let masterWidth: CGFloat = 72
    private static let columnWidth: CGFloat = 96
    private var faderHeight: CGFloat { max(NotchLayout.mixerMinimumHeight, size.height) }
    /// A microphone that reports no level has nothing to fade, as in the options.
    private var showsMicrophone: Bool { input.inputVolume != nil }
    private var leadingWidth: CGFloat { showsMicrophone ? Self.masterWidth * 2 + 10 : Self.masterWidth }

    private var arrangement: MixerAppArrangement { MixerAppArrangement(rawValue: arrangementValue) }

    /// The same order and the same hidden rows as the panel's list.
    private var apps: [MixerApp] {
        arrangement.ordered(mixer.apps, identity: { $0.persistenceID }).filter { app in
            MixerRoutingSupport.shouldShowApp(isPlaying: app.isPlaying, volume: app.volume,
                                              selectedOutputDeviceUID: app.selectedOutputDeviceUID,
                                              hideInactiveApps: hideInactiveApps)
        }
    }

    var body: some View {
        Group {
            if showingOptions {
                NotchMixerOptions(editingVolumeID: $editingVolumeID)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(alignment: .top, spacing: 10) {
                    NotchMasterFader(height: faderHeight, editingVolumeID: $editingVolumeID)
                        .frame(width: Self.masterWidth)
                    if showsMicrophone {
                        NotchMicrophoneFader(height: faderHeight, editingVolumeID: $editingVolumeID)
                            .frame(width: Self.masterWidth)
                    }
                    Rectangle().fill(.white.opacity(0.12)).frame(width: 1)
                        .accessibilityHidden(true)
                    desk.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // The output and the options sit in the island's top row, beside the
        // camera where they fit, so the faders take the whole page.
        .notchBand(leading: { NotchOutputDeviceMenu(inBand: true) }, trailing: {
            NotchIconButton(symbol: showingOptions ? "xmark" : "slider.horizontal.3",
                            title: showingOptions ? l10n.s.menuClose : l10n.s.keepAwakeOptions,
                            selected: showingOptions, action: toggleOptions)
        })
        .onAppear { mixer.refreshApps() }
        // Escape closes the options before the island.
        .onChange(of: showingOptions) { _, showing in
            guard !preview else { return }
            NotchService.shared.setPageLayer(.mixer, close: showing ? closeOptions : nil)
        }
        .onDisappear { if !preview { NotchService.shared.setPageLayer(.mixer, close: nil) } }
    }

    private func toggleOptions() {
        editingVolumeID = nil
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { showingOptions.toggle() }
    }

    /// What Escape does: it only ever closes the options.
    private func closeOptions() {
        editingVolumeID = nil
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { showingOptions = false }
    }

    @ViewBuilder private var desk: some View {
        if !AppVolumeMixer.isSupported {
            NotchEmptyView(symbol: NotchModule.mixer.symbol, message: l10n.s.mixerUnavailable)
        } else if mixer.needsPermission {
            permission
        } else if apps.isEmpty {
            NotchEmptyView(symbol: NotchModule.mixer.symbol, message: l10n.s.mixerEmpty)
        } else {
            let apps = apps
            let ids = apps.compactMap(\.persistenceID)
            NotchRail(items: apps, rows: 1, itemWidth: Self.columnWidth,
                      width: size.width - leadingWidth - 21) { app in
                NotchAppFader(app: app, height: faderHeight, editingVolumeID: $editingVolumeID,
                              isPinned: arrangement.isPinned(app.persistenceID),
                              togglePin: { updateArrangement { $0.togglePin(app.persistenceID ?? "") } },
                              moveBack: moveAction(for: app, offset: -1, ids: ids),
                              moveForward: moveAction(for: app, offset: 1, ids: ids))
                    .modifier(MixerAppReorderModifier(
                        id: app.persistenceID,
                        icon: ResponsibleProcess.icon(for: app.ownerPid, pointSize: 32),
                        draggingID: $draggingAppID,
                        target: $dropTarget,
                        dragChanged: { NotchService.shared.fileDragChanged($0, internalDrag: true) },
                        canMove: { source, target in
                            ids.contains(source) && ids.contains(target)
                                && arrangement.isPinned(source) == arrangement.isPinned(target)
                        },
                        move: { source, target, after in
                            updateArrangement { $0.move(source, to: target, after: after, visibleIDs: ids) }
                        },
                        sideways: true))
                    .help(app.name + "\n" + FeatureStrings.mixer(l10n.language).arrange)
            }
        }
    }

    private func updateArrangement(_ change: (inout MixerAppArrangement) -> Void) {
        var updated = arrangement
        change(&updated)
        arrangementValue = updated.rawValue
    }

    private func moveAction(for app: MixerApp, offset: Int, ids: [String]) -> (() -> Void)? {
        guard let id = app.persistenceID,
              arrangement.neighbor(of: id, offset: offset, visibleIDs: ids) != nil else { return nil }
        return { updateArrangement { $0.move(id, offset: offset, visibleIDs: ids) } }
    }

    private var permission: some View {
        HStack(spacing: 14) {
            Image(systemName: "waveform.badge.exclamationmark").font(.system(size: 24, weight: .light))
                .foregroundStyle(.white.opacity(0.65))
                .frame(width: 56, height: 56)
                .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text(l10n.s.mixerPermissionBody).font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(l10n.s.permissionOpenSettings) { Permissions.shared.openAudioCaptureSettings() }
                    .buttonStyle(.bordered).controlSize(.small)
            }
        }
        .padding(.horizontal, 8)
    }
}

/// A level that reads as text and, clicked, takes a typed one: the same
/// editor as the panel's rows, so the two agree on what a "150" means.
private struct NotchEditablePercent: View {
    let percent: Int
    let maximum: Int
    let editorID: String
    @Binding var editingID: String?
    let label: String
    var valueLabel: String?
    var inputVolume: Double?
    var tint: Color = .secondary
    var width: CGFloat = 40
    var height: CGFloat = 18
    let commit: (Double) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        EditableVolumePercent(currentPercent: percent, maximumPercent: maximum, width: width, height: height,
                              editorID: editorID, editingID: $editingID, accessibilityLabel: label,
                              valueLabel: valueLabel, inputVolume: inputVolume) {
            Text(valueLabel ?? "\(percent)%")
                .font(.system(size: height > 18 ? 12 : 10, weight: .medium)).monospacedDigit()
                .foregroundStyle(tint)
                .contentTransition(.numericText())
                .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: percent)
                // A boost's orange fades in and out with the speaker's.
                .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: tint)
                .frame(maxWidth: .infinity, minHeight: height)
        } onCommit: { commit($0) }
        .frame(height: height)
    }
}

/// A fader's speaker: `speaker.wave.3.fill` with each wave faded on its own,
/// so moving between thirds of the fader fades just the wave that changes.
/// Muted, the waves fade out and the struck-out speaker fades in over the
/// same spot: both symbols start their speaker at the same place from the
/// left, and the frame stays the width of all three waves, so nothing moves.
private struct NotchFaderSpeaker: View {
    let waves: Int
    let muted: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .leading) {
            ForEach(1...3, id: \.self) { wave in
                Image(systemName: "speaker.wave.3.fill")
                    .mask { NotchSpeakerWaveZone(wave: wave) }
                    .opacity(muted ? 0 : MixerRoutingSupport.speakerWaveOpacity(wave, third: waves))
            }
            Image(systemName: "speaker.slash.fill")
                .opacity(muted ? 1 : 0)
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: waves)
        .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: muted)
    }
}

/// The part of `speaker.wave.3.fill` that holds one wave, with the speaker
/// going with the first. The waves are arcs around one centre, so rings
/// between them part them cleanly. Measured as fractions of the symbol's
/// width at 12 and 15 points, medium weight, which the mixer uses; the bounds
/// sit in the middle of the gaps between waves at both sizes.
private struct NotchSpeakerWaveZone: Shape {
    static let center = 0.405
    static let firstGap = 0.25
    static let secondGap = 0.40
    let wave: Int

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.minX + rect.width * Self.center, y: rect.midY)
        func circle(_ radius: Double) -> Path {
            let r = rect.width * radius
            return Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
        }
        let everything = Path(rect.insetBy(dx: -rect.width, dy: -rect.height))
        let right = Path(CGRect(x: center.x, y: rect.minY - rect.height,
                                width: rect.maxX - center.x + rect.width, height: rect.height * 3))
        switch wave {
        case 3...: return right.subtracting(circle(Self.secondGap))
        case 2: return right.intersection(circle(Self.secondGap).subtracting(circle(Self.firstGap)))
        default: return everything.subtracting(right.subtracting(circle(Self.firstGap)))
        }
    }
}

/// The system output: its device, level and mute, in the same column shape
/// as the apps beside it.
private struct NotchMasterFader: View {
    let height: CGFloat
    @Binding var editingVolumeID: String?
    @ObservedObject private var mixer = AppVolumeMixer.shared
    @ObservedObject private var l10n = L10n.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var level: Double? { mixer.systemOutputVolume.map { mixer.systemOutputMuted == true ? 0 : $0 } }
    private var muted: Bool { mixer.systemOutputMuted == true }

    /// The fader already shows the level it sets, so the island's top row
    /// stays in view instead of repeating it.
    private func adjustOutput(volume: Double? = nil, muted: Bool? = nil) {
        NotchService.shared.noteOwnLevelAdjustment(.volume)
        mixer.requestOutputAdjustment(volume: volume, muted: muted)
    }

    var body: some View {
        VStack(spacing: 6) {
            Button {
                if let muted = mixer.systemOutputMuted { adjustOutput(muted: !muted) }
            } label: {
                NotchFaderSpeaker(waves: MixerRoutingSupport.speakerWaves(volume: level ?? 0, maximum: 1), muted: muted)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(muted ? Color.red : Color.white)
                    .frame(width: 32, height: 32)
                    .contentShape(Circle())
            }
            .buttonStyle(NotchButtonStyle(cornerRadius: 14))
            .disabled(!mixer.canToggleOutputMute)
            .accessibilityLabel(muted ? l10n.s.actionUnmute : l10n.s.actionMute)
            if let level {
                NotchLevelSlider(value: Binding(get: { level }, set: { adjustOutput(volume: $0) }),
                                 label: l10n.s.mixerSystemOutputTitle, vertical: true, trackThickness: 28)
                    .frame(width: 40, height: NotchMixerFaderLayout.trackHeight(in: height))
                NotchEditablePercent(percent: MixerRoutingSupport.displayPercent(forVolume: level), maximum: 100,
                                     editorID: "notch-system-output", editingID: $editingVolumeID,
                                     label: l10n.s.mixerSystemOutputTitle, height: 28) {
                    adjustOutput(volume: $0)
                }
            } else {
                Text(l10n.s.mixerOutputUnavailable).font(.system(size: 10)).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height, alignment: .top)
    }
}

/// The microphone beside the output: the same column, its mute and level.
private struct NotchMicrophoneFader: View {
    let height: CGFloat
    @Binding var editingVolumeID: String?
    @ObservedObject private var input = AudioInputDeviceManager.shared
    @ObservedObject private var micMute = MicMuteService.shared
    @ObservedObject private var l10n = L10n.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 6) {
            // The mute is its own feature; without it the column keeps the
            // plain icon the options row shows.
            if AppFeature.micMute.isAvailable {
                Button(action: micMute.toggle) {
                    icon(micMute.controlSymbol).foregroundStyle(micMute.isMuted ? Color.red : Color.white)
                }
                .buttonStyle(NotchButtonStyle(cornerRadius: 14))
                .accessibilityLabel(micMute.isMuted ? l10n.s.micUnmuteName : l10n.s.micMuteName)
                .accessibilityValue(micMute.warning?.message ?? "")
                .help(micMute.warning?.message ?? l10n.s.mixerInputTitle)
            } else {
                icon(input.inputVolume == 0 ? "mic.slash.fill" : "mic.fill").foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            if let volume = input.inputVolume {
                let valueLabel = MixerRoutingSupport.inputPercentText(forVolume: volume)
                NotchLevelSlider(value: Binding(get: { volume }, set: { input.setInputVolume($0) }),
                                 label: l10n.s.mixerInputTitle, vertical: true, trackThickness: 28, valueLabel: valueLabel)
                    .frame(width: 40, height: NotchMixerFaderLayout.trackHeight(in: height))
                    .disabled(micMute.isMuted)
                NotchEditablePercent(percent: MixerRoutingSupport.displayPercent(forVolume: volume), maximum: 100,
                                     editorID: "notch-microphone-fader", editingID: $editingVolumeID,
                                     label: l10n.s.mixerInputTitle, valueLabel: valueLabel, inputVolume: volume, height: 28) {
                    input.setInputVolume($0)
                }
                .disabled(micMute.isMuted)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height, alignment: .top)
    }

    private func icon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .medium))
            .contentTransition(.symbolEffect(.replace))
            .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: symbol)
            .frame(width: 32, height: 32)
            .contentShape(Circle())
    }
}

/// Both the output and app columns reserve the same header, gaps and footer.
private enum NotchMixerFaderLayout {
    static func trackHeight(in height: CGFloat) -> CGFloat {
        min(160, max(32, height - 32 - 28 - 6 * 2))
    }
}

private struct NotchOutputDeviceMenu: View {
    var width: CGFloat = 150
    var lines = 1
    /// In the island's top row: one line, as wide as the row leaves it, cut
    /// short beside the camera and whole across a full row.
    var inBand = false
    @ObservedObject private var mixer = AppVolumeMixer.shared
    @ObservedObject private var l10n = L10n.shared
    private var deviceName: String {
        mixer.outputDevices.first(where: { $0.uid == mixer.currentOutputDeviceUID })?.name ?? l10n.s.mixerOutputUnavailable
    }

    private var current: String { mixer.outputSwitchError ?? deviceName }
    private var items: [NotchMenuItem] {
        mixer.outputDevices.filter(\.canBeDefaultOutput).map { device in
            NotchMenuItem(title: device.name, checked: device.uid == mixer.currentOutputDeviceUID) {
                _ = mixer.setUniversalOutputDeviceUID(device.uid)
            }
        }
    }

    var body: some View {
        if inBand {
            NotchMenuButton(title: l10n.s.mixerSystemOutputTitle, items: items, cornerRadius: 9) {
                NotchBandMenuLabel(title: current)
            }
            .help(current)
            .accessibilityValue(current)
        } else {
            NotchDeviceMenu(title: l10n.s.mixerSystemOutputTitle, current: current,
                            width: width, lines: lines, alignment: lines > 1 ? .center : .trailing,
                            items: items)
        }
    }
}

/// Everything the desk leaves out, in one list that scrolls down: where the
/// output, sound effects and the microphone go, the microphone's level, and
/// the panel's options under them.
private struct NotchMixerOptions: View {
    @Binding var editingVolumeID: String?
    @ObservedObject private var mixer = AppVolumeMixer.shared
    @ObservedObject private var input = AudioInputDeviceManager.shared
    @ObservedObject private var audioPriority = AudioPriorityService.shared
    @ObservedObject private var micMute = MicMuteService.shared
    @ObservedObject private var l10n = L10n.shared
    private var outputDevices: [MixerOutputDevice] { mixer.outputDevices.filter(\.canBeDefaultOutput) }
    private var soundEffectsDevices: [MixerOutputDevice] { mixer.outputDevices.filter(\.canBeDefaultSystemOutput) }
    private var soundEffectsName: String {
        mixer.outputDevices.first(where: { $0.uid == mixer.currentSystemSoundOutputDeviceUID })?.name ?? l10n.s.mixerOutputUnavailable
    }
    private var microphoneName: String {
        guard let uid = selectedMicrophoneUID else { return l10n.s.mixerOutputDefault }
        return input.inputDevices.first(where: { $0.uid == uid })?.name ?? l10n.s.mixerInputUnavailable
    }
    private var selectedMicrophoneUID: String? {
        MixerRoutingSupport.selectedInputDeviceUID(
            preferredUID: input.preferredInputDeviceUID,
            currentUID: input.currentInputDeviceUID,
            priorityIsActive: audioPriority.inputPriorityEnabled)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 6) {
                    row(l10n.s.mixerSystemOutputTitle, symbol: "speaker.wave.2") { NotchOutputDeviceMenu(width: 200) }
                    if outputDevices.isEmpty {
                        message(l10n.s.mixerSystemOutputNoDevices, systemImage: "speaker.slash")
                    }
                    if let error = mixer.outputSwitchError {
                        message(String(format: l10n.s.mixerSystemOutputErrorFormat, error),
                                systemImage: "exclamationmark.triangle")
                    }
                    row(l10n.s.mixerSoundEffectsOutputTitle, symbol: "bell") {
                        NotchDeviceMenu(title: l10n.s.mixerSoundEffectsOutputTitle, current: soundEffectsName,
                                        width: 200, lines: 1, alignment: .trailing,
                                        items: soundEffectsDevices.map { device in
                                            NotchMenuItem(title: device.name,
                                                          checked: device.uid == mixer.currentSystemSoundOutputDeviceUID) {
                                                _ = mixer.setSystemSoundOutputDeviceUID(device.uid)
                                            }
                                        })
                    }
                    if soundEffectsDevices.isEmpty {
                        message(l10n.s.mixerSystemOutputNoDevices, systemImage: "bell.slash")
                    }
                    microphone
                }
                Divider().overlay(.white.opacity(0.12))
                MixerOptionsControls()
            }
            .padding(.trailing, 4)
            .padding(.bottom, 4)
        }
        .scrollIndicators(.automatic)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder private var microphone: some View {
        row(l10n.s.mixerInputTitle, symbol: micMute.controlSymbol) {
            NotchDeviceMenu(title: l10n.s.mixerInputTooltip, current: microphoneName, width: 200, lines: 1, alignment: .trailing,
                            items: [NotchMenuItem(title: l10n.s.mixerOutputDefault, checked: selectedMicrophoneUID == nil) {
                                guard !audioPriority.inputPriorityEnabled else { return }
                                input.setPreferredInputDeviceUID(nil)
                            }] + input.inputDevices.map { device in
                                NotchMenuItem(title: device.name, checked: device.uid == selectedMicrophoneUID) {
                                    if audioPriority.inputPriorityEnabled {
                                        input.setCurrentInputDeviceUID(device.uid)
                                    } else {
                                        input.setPreferredInputDeviceUID(device.uid)
                                    }
                                }
                            } + (!audioPriority.inputPriorityEnabled
                                 && input.preferredUnavailable && input.preferredInputDeviceUID != nil
                                 ? [NotchMenuItem(title: l10n.s.mixerInputUnavailable, checked: true)] : []))
        }
        if let volume = input.inputVolume {
            let valueLabel = MixerRoutingSupport.inputPercentText(forVolume: volume)
            HStack(spacing: 8) {
                // The mute is its own feature; without it the row keeps the
                // plain icon the panel's row shows.
                if AppFeature.micMute.isAvailable {
                    Button(action: micMute.toggle) {
                        Image(systemName: micMute.controlSymbol)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(micMute.isMuted ? Color.red : Color.white)
                            .frame(width: 18, height: 18)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(NotchButtonStyle(cornerRadius: 6))
                    .accessibilityLabel(micMute.isMuted ? l10n.s.micUnmuteName : l10n.s.micMuteName)
                } else {
                    Image(systemName: volume == 0 ? "mic.slash.fill" : "mic.fill")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                        .accessibilityHidden(true)
                }
                NotchLevelSlider(value: Binding(get: { volume }, set: { input.setInputVolume($0) }),
                                 label: l10n.s.mixerInputTitle, valueLabel: valueLabel)
                    .frame(height: 22)
                    .disabled(micMute.isMuted)
                NotchEditablePercent(percent: MixerRoutingSupport.displayPercent(forVolume: volume), maximum: 100,
                                     editorID: "notch-microphone-input", editingID: $editingVolumeID,
                                     label: l10n.s.mixerInputTitle, valueLabel: valueLabel, inputVolume: volume) {
                    input.setInputVolume($0)
                }
                .disabled(micMute.isMuted)
            }
            .frame(height: 22)
        }
        if input.inputDevices.isEmpty {
            message(l10n.s.mixerInputNoDevices, systemImage: "mic.slash")
        } else if !audioPriority.inputPriorityEnabled, input.preferredUnavailable {
            message(l10n.s.mixerInputFallback, systemImage: "mic.badge.xmark")
        } else if let lastError = input.lastError {
            message(String(format: l10n.s.mixerInputErrorFormat, lastError), systemImage: "exclamationmark.triangle")
        }
        if let warning = micMute.warning {
            message(warning.message, systemImage: "exclamationmark.triangle")
        }
    }

    private func row<Menu: View>(_ title: String, symbol: String, @ViewBuilder menu: () -> Menu) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).frame(width: 18)
            Text(title).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 4)
            menu()
        }
        .frame(height: 22)
    }

    private func message(_ text: String, systemImage: String) -> some View {
        Label(text, systemImage: systemImage)
            .font(.system(size: 9.5))
            .foregroundStyle(.secondary)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// One app: an icon with actions beside it, a fader and level. The track ticks at unity, and the
/// fader turns amber in the boost range the way the panel's slider does.
/// The panel row's menu, output picker and context menu fold into the
/// column's own menu, with the route shown as a badge on the icon.
private struct NotchAppFader: View {
    let app: MixerApp
    let height: CGFloat
    @Binding var editingVolumeID: String?
    let isPinned: Bool
    let togglePin: () -> Void
    let moveBack: (() -> Void)?
    let moveForward: (() -> Void)?
    @ObservedObject private var mixer = AppVolumeMixer.shared
    @ObservedObject private var l10n = L10n.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var strings: MixerFeatureStrings { FeatureStrings.mixer(l10n.language) }
    private var percent: Int { MixerRoutingSupport.displayPercent(forAppVolume: app.volume) }
    private var canResetVolume: Bool { mixer.canResetVolume(for: app) }
    private var sharingStrings: MixerScreenSharingStrings { .localized(l10n.language) }
    private var boosting: Bool { percent > 100 }
    private var muted: Bool { app.volume <= 0.001 }
    private var routed: Bool { !app.isBypassed && app.selectedOutputDeviceUID != nil }
    private var routeDescription: String {
        if app.outputDeviceUnavailable { return l10n.s.mixerOutputFallback }
        return mixer.outputDevices.first(where: { $0.uid == app.selectedOutputDeviceUID })?.name
            ?? l10n.s.mixerOutputUnavailable
    }

    var body: some View {
        VStack(spacing: 6) {
            icon
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .help(app.supportsVolumeOverride && !app.isBypassed ? sharingStrings.sharingWarning : app.name)
                .overlay(alignment: .trailing) {
                    if app.persistenceID != nil || !app.isBypassed { actionsMenu }
                }
                .overlay(alignment: .leading) {
                    if isPinned {
                        Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(.secondary)
                            .accessibilityLabel(strings.pinFirst)
                    }
                }
            if app.isBypassed {
                Text(app.supportsVolumeOverride ? sharingStrings.protectedCaption : l10n.s.mixerBypassedCaption)
                    .font(.system(size: 9)).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                NotchLevelSlider(value: Binding(get: { app.volume }, set: { mixer.setVolume($0, for: app) }),
                                 label: app.name, range: 0...AppVolumeMixer.maxVolume,
                                 tint: boosting ? .orange : .white, vertical: true, trackThickness: 28, marker: 1,
                                 valueLabel: "\(percent)%")
                    .frame(width: 40, height: NotchMixerFaderLayout.trackHeight(in: height))
                NotchEditablePercent(percent: percent, maximum: Int(AppVolumeMixer.maxVolume * 100),
                                     editorID: "notch-app:\(app.volumeEditorID)", editingID: $editingVolumeID,
                                     label: app.name, inputVolume: app.volume, tint: boosting ? .orange : .secondary,
                                     height: 28) {
                    mixer.setVolume($0, for: app, keepingUnityTap: false)
                }
                .frame(maxWidth: .infinity)
                .overlay(alignment: .leading) {
                    Button { mixer.resetVolume(for: app) } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(boosting ? Color.orange : Color.secondary)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(NotchButtonStyle(cornerRadius: 5))
                    .opacity(canResetVolume ? 1 : 0)
                    .disabled(!canResetVolume)
                    .help(l10n.s.mixerResetTooltip)
                    .accessibilityLabel(l10n.s.mixerResetTooltip)
                }
                .overlay(alignment: .trailing) {
                    Button { mixer.toggleMute(app) } label: {
                        // The speaker matches the boost's orange, as the
                        // percent beside it does, fading into it.
                        NotchFaderSpeaker(waves: MixerRoutingSupport.speakerWaves(volume: app.volume,
                                                                                  maximum: AppVolumeMixer.maxVolume),
                                          muted: muted)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(muted ? Color.red : boosting ? Color.orange : Color.secondary)
                            .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: boosting)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(NotchButtonStyle(cornerRadius: 5))
                    .accessibilityLabel(muted ? l10n.s.actionUnmute : l10n.s.actionMute)
                }
                .frame(height: 28)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height, alignment: .top)
        .contextMenu { actions }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(app.name)
        .accessibilityValue("\(percent)%")
        .accessibilityAction(named: Text(strings.moveLeft)) { moveBack?() }
        .accessibilityAction(named: Text(strings.moveRight)) { moveForward?() }
    }

    private var icon: some View {
        ZStack(alignment: .bottomTrailing) {
            Image(nsImage: ResponsibleProcess.icon(for: app.ownerPid, pointSize: 32))
                .resizable()
                .frame(width: 28, height: 28)
            if app.isPlaying {
                Circle().fill(.green).frame(width: 7, height: 7)
                    .overlay(Circle().stroke(.black, lineWidth: 1.2))
                    .offset(x: 1, y: 1)
                    .accessibilityHidden(true)
            }
        }
        .overlay(alignment: .bottomLeading) {
            // An app sent to its own device wears the route on its icon; the
            // panel's row shows the picker itself, which the column has no
            // room for.
            if routed {
                Image(systemName: app.outputDeviceUnavailable ? "exclamationmark.triangle.fill" : "arrow.triangle.branch")
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(app.outputDeviceUnavailable ? Color.orange : Color.white)
                    .frame(width: 12, height: 12)
                    .background(.black, in: Circle())
                    .offset(x: -2, y: 1)
                    .help(routeDescription)
                    .accessibilityLabel(routeDescription)
            }
        }
    }

    private var actionsMenu: some View {
        Menu { actions } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
                .frame(width: 24, height: 28)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(strings.actions)
        .accessibilityLabel("\(strings.actions): \(app.name)")
    }

    @ViewBuilder private var actions: some View {
        if app.persistenceID != nil {
            Button(action: togglePin) {
                Label(isPinned ? strings.unpin : strings.pinFirst, systemImage: isPinned ? "pin.slash" : "pin")
            }
            Button { moveBack?() } label: { Label(strings.moveLeft, systemImage: "arrow.left") }
                .disabled(moveBack == nil)
            Button { moveForward?() } label: { Label(strings.moveRight, systemImage: "arrow.right") }
                .disabled(moveForward == nil)
        }
        if app.supportsVolumeOverride {
            Divider()
            Toggle(sharingStrings.allowVolumeControl, isOn: Binding(
                get: { !app.isBypassed },
                set: { mixer.setCallAppVolumeControl($0, for: app) }))
                .help(sharingStrings.sharingWarning)
        }
        if !app.isBypassed {
            if app.persistenceID != nil { Divider() }
            Picker(l10n.s.mixerOutputTooltip, selection: outputSelection) {
                Text(l10n.s.mixerOutputDefault).tag(MixerRoutingSupport.systemDefaultSelectionID)
                ForEach(mixer.outputDevices) { device in
                    Text(device.isDefault ? "\(device.name) (\(l10n.s.mixerOutputCurrent))" : device.name).tag(device.uid)
                }
                if let selected = app.selectedOutputDeviceUID,
                   MixerRoutingSupport.needsUnavailableOutputRow(selectedUID: selected,
                                                                 isUnavailable: app.outputDeviceUnavailable,
                                                                 listedUIDs: mixer.outputDevices.map(\.uid)) {
                    Text(l10n.s.mixerOutputUnavailable).tag(selected)
                }
                if mixer.outputDevices.contains(where: { MixerRoutingSupport.isAirPlaySentinel($0.uid) }) {
                    Divider()
                    Text(l10n.s.mixerAirPlayChooseSpeaker).tag(MixerRoutingSupport.airPlaySpeakerChoiceID)
                }
            }
            .pickerStyle(.menu)
            Divider()
            Button(l10n.s.mixerResetTooltip) { mixer.resetVolume(for: app) }
                .disabled(!canResetVolume)
        }
        if app.persistenceID != nil {
            Divider()
            Button(l10n.s.mixerHideFromList) { mixer.hideFromList(app) }
        }
    }

    private var outputSelection: Binding<String> {
        Binding(
            get: { app.selectedOutputDeviceUID ?? MixerRoutingSupport.systemDefaultSelectionID },
            set: { selection in
                mixer.setOutputDeviceUID(selection == MixerRoutingSupport.systemDefaultSelectionID ? nil : selection,
                                         for: app)
            }
        )
    }
}
