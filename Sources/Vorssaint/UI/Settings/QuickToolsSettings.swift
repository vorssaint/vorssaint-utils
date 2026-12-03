// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct QuickToolsSettings: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var features = FeatureRuntime.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var micMute = MicMuteService.shared
    @ObservedObject private var quickToggles = QuickTogglesService.shared
    @ObservedObject private var launcher = QuickLauncherService.shared
    @ObservedObject private var cameraPreview = CameraPreviewService.shared
    @ObservedObject private var scratchpad = ScratchpadService.shared
    @ObservedObject private var brightness = BrightnessService.shared
    @AppStorage(DefaultsKey.quickLauncherShortcutEnabled) private var launcherShortcutEnabled = true
    @AppStorage(DefaultsKey.micMuteShortcutEnabled) private var micShortcutEnabled = false
    @AppStorage(DefaultsKey.micMuteFollowCallApps) private var micFollowCallApps = false
    @AppStorage(DefaultsKey.quitAppsShortcutEnabled) private var quitAllShortcutEnabled = false
    @AppStorage(DefaultsKey.quitAppsExceptFrontShortcutEnabled) private var quitOthersShortcutEnabled = false
    @AppStorage(DefaultsKey.cameraPreviewShortcutEnabled) private var cameraShortcutEnabled = false
    @AppStorage(DefaultsKey.scratchpadShortcutEnabled) private var scratchpadShortcutEnabled = false
    @AppStorage(DefaultsKey.scratchpadRetention) private var scratchpadRetention = ScratchpadRetention.never.rawValue
    @AppStorage(DefaultsKey.scratchpadCloseOnClickOutside) private var scratchpadCloseOnClickOutside = true
    @AppStorage(DefaultsKey.scratchpadBackgroundOpacity) private var scratchpadBackgroundOpacity = 0.0
    @AppStorage(DefaultsKey.scratchpadTextSize) private var scratchpadTextSize = ScratchpadSupport.defaultTextSize
    @AppStorage(DefaultsKey.micMuteMenuBarIndicator) private var micMenuBarIndicator = false
    @AppStorage(DefaultsKey.cleaningModeKeepScreenVisible) private var cleaningModeKeepScreenVisible = false

    var body: some View {
        Form {
            if AppFeature.quickLauncher.isAvailable {
                Section {
                    Button {
                        QuickLauncherService.shared.show()
                    } label: {
                        Label(l10n.s.launcherOpenNow, systemImage: "square.grid.2x2")
                    }
                    Text(l10n.s.launcherCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(l10n.s.launcherEditHint)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    Toggle(l10n.s.quickToolShortcutToggle, isOn: $launcherShortcutEnabled)
                        .onChange(of: launcherShortcutEnabled) { _, _ in
                            QuickLauncherService.shared.syncWithPreferences()
                        }
                    ShortcutPreferenceRow(role: .quickLauncher,
                                          isEnabled: launcherShortcutEnabled) {
                        QuickLauncherService.shared.syncWithPreferences()
                    }
                    if launcherShortcutEnabled, launcher.shortcutRegistrationFailed {
                        Text(l10n.s.shortcutUnavailable)
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                } header: {
                    Text(l10n.s.launcherName)
                }
                .settingsFormSectionAnchor(.quickLauncher)
            }

            if AppFeature.quickToggles.isAvailable {
                Section {
                    Button {
                        QuickTogglesService.shared.toggleDarkMode()
                    } label: {
                        Label(colorScheme == .dark
                                ? FeatureStrings.quickToggles(l10n.language).darkModeToLight
                                : FeatureStrings.quickToggles(l10n.language).darkModeToDark,
                              systemImage: colorScheme == .dark ? "sun.max.fill" : "moon.fill")
                    }
                    if brightness.keyboardLightEnabled != nil {
                        Toggle(isOn: Binding(
                            get: { brightness.keyboardLightEnabled ?? false },
                            set: { brightness.setKeyboardLightEnabled($0) }
                        )) {
                            Label(FeatureStrings.brightness(l10n.language).keyboardLight,
                                  systemImage: "keyboard")
                        }
                        HStack(spacing: 8) {
                            Slider(value: Binding(
                                get: { Double(brightness.keyboardLightLevel ?? 0) },
                                set: { brightness.setKeyboardLightLevel(Float($0)) }
                            ), in: 0...1, onEditingChanged: brightness.keyboardLightDragChanged)
                            .accessibilityLabel(
                                FeatureStrings.brightness(l10n.language).keyboardLight)
                            Text("\(Int(((brightness.keyboardLightLevel ?? 0) * 100).rounded()))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 34, alignment: .trailing)
                        }
                    }
                    DiskExclusionsList()
                    Text(FeatureStrings.quickToggles(l10n.language).panelCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } header: {
                    Text(FeatureStrings.quickToggles(l10n.language).pageTitle)
                }
                .settingsFormSectionAnchor(.quickToggles)
                .onAppear { brightness.refreshKeyboardLight() }
            }

            if AppFeature.quitApps.isAvailable {
                Section {
                    Button {
                        QuickTogglesService.shared.showQuitApps()
                    } label: {
                        Label(FeatureStrings.quickToggles(l10n.language).quitAllTitle,
                              systemImage: "xmark.app")
                    }
                    QuitAllExceptionsList()
                    Toggle("\(l10n.s.quickToolShortcutToggle): \(FeatureStrings.quickToggles(l10n.language).quitAllTitle)",
                           isOn: $quitAllShortcutEnabled)
                        .onChange(of: quitAllShortcutEnabled) { _, _ in
                            QuickTogglesService.shared.syncWithPreferences()
                        }
                    ShortcutPreferenceRow(role: .quitAll,
                                          isEnabled: quitAllShortcutEnabled) {
                        QuickTogglesService.shared.syncWithPreferences()
                    }
                    if quitAllShortcutEnabled, quickToggles.shortcutRegistrationFailed {
                        Text(l10n.s.shortcutUnavailable)
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    Toggle("\(l10n.s.quickToolShortcutToggle): \(FeatureStrings.quickToggles(l10n.language).quitOthersTitle)",
                           isOn: $quitOthersShortcutEnabled)
                        .onChange(of: quitOthersShortcutEnabled) { _, _ in
                            QuickTogglesService.shared.syncWithPreferences()
                        }
                    ShortcutPreferenceRow(role: .quitAllExceptFront,
                                          isEnabled: quitOthersShortcutEnabled) {
                        QuickTogglesService.shared.syncWithPreferences()
                    }
                    if quitOthersShortcutEnabled, quickToggles.othersShortcutRegistrationFailed {
                        Text(l10n.s.shortcutUnavailable)
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    Text(l10n.s.quitAppsCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } header: {
                    Text(l10n.s.quitAppsName)
                }
                .settingsFormSectionAnchor(.quitApps)
            }

            if AppFeature.micMute.isAvailable {
                Section {
                    Button {
                        MicMuteService.shared.toggle()
                    } label: {
                        Label(micMute.isMuted ? l10n.s.micUnmuteName : l10n.s.micMuteName,
                              systemImage: micMute.controlSymbol)
                    }
                    microphoneStatus
                    Text(l10n.s.micMuteCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Toggle(l10n.s.micMuteFollowCallAppsToggle, isOn: $micFollowCallApps)
                        .onChange(of: micFollowCallApps) { _, _ in
                            micMute.syncWithPreferences()
                        }
                    Text(l10n.s.micMuteFollowCallAppsCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Toggle(l10n.s.micMuteMenuBarToggle, isOn: $micMenuBarIndicator)
                    Text(l10n.s.micMuteMenuBarCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Toggle(l10n.s.quickToolShortcutToggle, isOn: $micShortcutEnabled)
                        .onChange(of: micShortcutEnabled) { _, _ in
                            MicMuteService.shared.syncWithPreferences()
                        }
                    ShortcutPreferenceRow(role: .micMute,
                                          isEnabled: micShortcutEnabled) {
                        MicMuteService.shared.syncWithPreferences()
                    }
                    if micShortcutEnabled, micMute.shortcutRegistrationFailed {
                        Text(l10n.s.shortcutUnavailable)
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                } header: {
                    Text(l10n.s.micMuteName)
                }
                .settingsFormSectionAnchor(.micMute)
            } else if micMute.warning != nil {
                Section(l10n.s.micMuteName) { microphoneStatus }
                    .settingsFormSectionAnchor(.micMute)
            }

            if AppFeature.cameraPreview.isAvailable {
                Section {
                    Button {
                        CameraPreviewService.shared.show()
                    } label: {
                        Label(FeatureStrings.cameraPreview(l10n.language).openButton,
                              systemImage: "web.camera")
                    }
                    Text(FeatureStrings.cameraPreview(l10n.language).panelCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Toggle(l10n.s.quickToolShortcutToggle, isOn: $cameraShortcutEnabled)
                        .onChange(of: cameraShortcutEnabled) { _, _ in
                            CameraPreviewService.shared.syncWithPreferences()
                        }
                    ShortcutPreferenceRow(role: .cameraPreview,
                                          isEnabled: cameraShortcutEnabled) {
                        CameraPreviewService.shared.syncWithPreferences()
                    }
                    if cameraShortcutEnabled, cameraPreview.shortcutRegistrationFailed {
                        Text(l10n.s.shortcutUnavailable)
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    if permissions.camera == .denied {
                        CameraPermissionRow()
                    }
                } header: {
                    Text(FeatureStrings.cameraPreview(l10n.language).pageTitle)
                }
                .settingsFormSectionAnchor(.cameraPreview)
            }

            if AppFeature.wallpaper.isAvailable {
                Section {
                    Toggle(FeatureStrings.wallpaper(l10n.language).applyAllDisplays,
                           isOn: Binding(
                            get: { WallpaperService.shared.applyAllDisplays },
                            set: { WallpaperService.shared.applyAllDisplays = $0 }
                           ))
                    Button {
                        WallpaperService.shared.openSystemWallpaperSettings()
                    } label: {
                        Label(FeatureStrings.wallpaper(l10n.language).openSystemSettings,
                              systemImage: "gearshape")
                    }
                } header: {
                    Text(FeatureStrings.wallpaper(l10n.language).pageTitle)
                }
                .settingsFormSectionAnchor(.wallpaper)
            }

            if AppFeature.scratchpad.isAvailable {
                Section {
                    Button {
                        ScratchpadService.shared.show()
                    } label: {
                        Label(FeatureStrings.scratchpad(l10n.language).openButton,
                              systemImage: "note.text")
                    }
                    Text(FeatureStrings.scratchpad(l10n.language).panelCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Picker(FeatureStrings.scratchpad(l10n.language).retentionTitle,
                           selection: $scratchpadRetention) {
                        Text(FeatureStrings.scratchpad(l10n.language).retentionNever)
                            .tag(ScratchpadRetention.never.rawValue)
                        Text(FeatureStrings.scratchpad(l10n.language).retentionDay)
                            .tag(ScratchpadRetention.day.rawValue)
                        Text(FeatureStrings.scratchpad(l10n.language).retentionWeek)
                            .tag(ScratchpadRetention.week.rawValue)
                        Text(FeatureStrings.scratchpad(l10n.language).retentionMonth)
                            .tag(ScratchpadRetention.month.rawValue)
                    }
                    Text(FeatureStrings.scratchpad(l10n.language).retentionCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Toggle(FeatureStrings.scratchpad(l10n.language).closeOnClickOutside,
                           isOn: $scratchpadCloseOnClickOutside)
                        .onChange(of: scratchpadCloseOnClickOutside) { _, _ in
                            ScratchpadService.shared.outsideClickPreferenceDidChange()
                        }
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(FeatureStrings.scratchpad(l10n.language).textSize)
                            Spacer()
                            Text("\(Int(ScratchpadSupport.sanitizedTextSize(scratchpadTextSize)))")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: scratchpadTextSizeBinding,
                               in: ScratchpadSupport.textSizeRange,
                               step: 1)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(FeatureStrings.scratchpad(l10n.language).backgroundOpacity)
                        Slider(value: scratchpadBackgroundOpacityBinding,
                               in: ScratchpadSupport.backgroundOpacityRange,
                               step: 0.05)
                        HStack {
                            Text(FeatureStrings.scratchpad(l10n.language).backgroundTranslucent)
                            Spacer()
                            Text(FeatureStrings.scratchpad(l10n.language).backgroundOpaque)
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    Toggle(l10n.s.quickToolShortcutToggle, isOn: $scratchpadShortcutEnabled)
                        .onChange(of: scratchpadShortcutEnabled) { _, _ in
                            ScratchpadService.shared.syncWithPreferences()
                        }
                    ShortcutPreferenceRow(role: .scratchpad,
                                          isEnabled: scratchpadShortcutEnabled) {
                        ScratchpadService.shared.syncWithPreferences()
                    }
                    if scratchpadShortcutEnabled, scratchpad.shortcutRegistrationFailed {
                        Text(l10n.s.shortcutUnavailable)
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                } header: {
                    Text(FeatureStrings.scratchpad(l10n.language).pageTitle)
                }
                .settingsFormSectionAnchor(.scratchpad)
            }

            if AppFeature.cleaningMode.isAvailable {
                Section {
                    Button {
                        CleaningModeManager.shared.activate()
                    } label: {
                        Label(l10n.s.cleaningStartNow, systemImage: "bubbles.and.sparkles")
                    }
                    Text(l10n.s.cleaningPanelCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Toggle(l10n.s.cleaningKeepScreenVisibleToggle, isOn: $cleaningModeKeepScreenVisible)
                    Text(l10n.s.cleaningKeepScreenVisibleCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } header: {
                    Text(l10n.s.cleaningMenuItem)
                }
                .settingsFormSectionAnchor(.cleaningMode)
            }

            if AppFeature.mailBlock.isAvailable {
                MailLinkSection()
                    .settingsFormSectionAnchor(.mailBlocking)
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private var microphoneStatus: some View {
        if micMute.isMuted || micMute.warning != nil {
            Label(micMute.warning?.message ?? l10n.s.micMutedHUD,
                  systemImage: micMute.controlSymbol)
                .font(.caption)
                .foregroundStyle(.orange)
        }
        if micMute.warning == .manualRestore {
            Button(l10n.s.micManualRestoreChecked) { micMute.acknowledgeManualRestore() }
        }
    }

    private var scratchpadBackgroundOpacityBinding: Binding<Double> {
        Binding(
            get: { ScratchpadSupport.sanitizedBackgroundOpacity(scratchpadBackgroundOpacity) },
            set: { scratchpadBackgroundOpacity = ScratchpadSupport.sanitizedBackgroundOpacity($0) }
        )
    }

    private var scratchpadTextSizeBinding: Binding<Double> {
        Binding(
            get: { ScratchpadSupport.sanitizedTextSize(scratchpadTextSize) },
            set: { scratchpadTextSize = ScratchpadSupport.sanitizedTextSize($0) }
        )
    }
}

/// The camera state has no re-prompt once denied, so the row goes straight
/// to System Settings instead of offering a dead request button.
private struct CameraPermissionRow: View {
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.orange)
                Text(FeatureStrings.cameraPreview(l10n.language).permName)
                Spacer()
                Text(l10n.s.permissionMissing)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            Button(l10n.s.permissionOpenSettings) {
                Permissions.shared.openCameraSettings()
            }
            .controlSize(.small)
        }
    }
}

private struct MailLinkSection: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var mailBlocker = MailLinkBlocker.shared
    @State private var appProblem: MailLinkSupport.DestinationProblem?
    @AppStorage(DefaultsKey.mailBlockEnabled) private var enabled = false
    @AppStorage(DefaultsKey.mailBlockAction) private var action = MailLinkSupport.Action.ignore.rawValue
    @AppStorage(DefaultsKey.mailBlockAppPath) private var appPath = ""

    private var text: MailBlockStrings { FeatureStrings.mailBlock(l10n.language) }

    var body: some View {
        Section {
            Toggle(text.title, isOn: $enabled)
                .onChange(of: enabled) { _, _ in
                    mailBlocker.optionChanged()
                }
            Text(text.caption)
                .font(.caption)
                .foregroundStyle(.secondary)
            if enabled {
                if !mailBlocker.isHandlingLinks {
                    Text(text.unavailable)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Picker(text.actionLabel, selection: $action) {
                    Text(text.actionIgnore).tag(MailLinkSupport.Action.ignore.rawValue)
                    Text(text.actionOpenApp).tag(MailLinkSupport.Action.openApp.rawValue)
                    Text(text.actionCopy).tag(MailLinkSupport.Action.copyAddress.rawValue)
                }
                if MailLinkSupport.Action.sanitized(action) == .openApp {
                    HStack(spacing: 8) {
                        Text(text.appLabel)
                        Spacer()
                        Text(appName)
                            .foregroundStyle(.secondary)
                        Button(text.chooseApp) { chooseApp() }
                        if !appPath.isEmpty {
                            Button {
                                appPath = ""
                                appProblem = nil
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                        }
                    }
                    if appProblem == nil && !hasUsableApp {
                        Text(text.appMissing)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let appProblem {
                        Text(appProblem == .blocked ? text.appRejected : text.appNotMailApp)
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
            }
        } header: {
            Text(text.section)
        }
    }

    /// Whether the saved app is still there and can open email links, the
    /// same check links pass before they are sent to it.
    private var hasUsableApp: Bool {
        guard !appPath.isEmpty, FileManager.default.fileExists(atPath: appPath) else { return false }
        return MailLinkSupport.destinationProblem(
            bundleID: Bundle(path: appPath)?.bundleIdentifier,
            ownBundleID: Bundle.main.bundleIdentifier,
            registeredBundleIDs: MailLinkBlocker.registeredMailAppIDs()) == nil
    }

    private var appName: String {
        guard hasUsableApp else { return text.appNone }
        let name = FileManager.default.displayName(atPath: appPath)
        return (name as NSString).deletingPathExtension
    }

    private func chooseApp() {
        appProblem = nil
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // Mail would reopen the links being kept from it, and this app or
        // one not registered for email links would bring each link back.
        if let problem = MailLinkSupport.destinationProblem(
            bundleID: Bundle(url: url)?.bundleIdentifier,
            ownBundleID: Bundle.main.bundleIdentifier,
            registeredBundleIDs: MailLinkBlocker.registeredMailAppIDs()) {
            appProblem = problem
            return
        }
        appPath = url.path
    }
}
