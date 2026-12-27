// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// One Settings destination for every tool that starts from the screen. The
/// tool picker at the top changes the feature-specific options shown
/// below it, and the top section also carries the selected tool's own
/// shortcut where the old shared shortcut lived.
struct ScreenCaptureSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var router = SettingsRouter.shared
    @ObservedObject private var features = FeatureRuntime.shared
    @State private var selectedTool = ScreenCaptureTool.screenshot

    private var strings: ScreenshotFeatureStrings {
        FeatureStrings.screenshot(l10n.language)
    }

    private var availableTools: [ScreenCaptureTool] {
        ScreenCaptureTool.available()
    }

    private var currentTool: ScreenCaptureTool {
        availableTools.contains(selectedTool) ? selectedTool : availableTools.first ?? .screenshot
    }

    /// One destination serves screenshots and recordings, so the section
    /// follows whichever is selected; the kind picks which copy choice it shows.
    private var uploadKind: CaptureUploadSupport.Kind? {
        guard !availableTools.isEmpty else { return nil }
        switch currentTool {
        // A scrolling capture is routed like any other screenshot.
        case .screenshot, .scrolling: return .screenshot
        case .recording: return .recording
        case .text, .qr, .color: return nil
        }
    }

    var body: some View {
        Form {
            if !availableTools.isEmpty {
                Section {
                    if availableTools.count > 1 {
                        ScreenCaptureToolPicker(tools: availableTools,
                                                strings: l10n.s,
                                                language: l10n.language,
                                                selection: toolSelection)
                    }
                    ToolShortcutRows(tool: currentTool, keys: currentTool.dedicatedShortcut)
                        .id(currentTool)
                    if AppFeature.screenshot.isAvailable || AppFeature.screenRecorder.isAvailable {
                        RecentCapturesShortcutRows()
                    }
                } header: {
                    Text(strings.screenCaptureTitle)
                }
            }

            selectedSettings
            if let uploadKind {
                CaptureUploadSettings(kind: uploadKind)
                    .id(uploadKind)
            }
        }
        .formStyle(.grouped)
        .onAppear { reconcileSelection(withDestination: true) }
        .onChange(of: features.revision) { _, _ in
            reconcileSelection(withDestination: false)
        }
        .onChange(of: router.requestID) { _, _ in
            reconcileSelection(withDestination: true)
        }
    }

    private var toolSelection: Binding<ScreenCaptureTool> {
        Binding(get: { currentTool }, set: { tool in
            guard availableTools.contains(tool), tool != currentTool else { return }
            selectedTool = tool
            router.request(tool.settingsDestination, sidebarFeature: tool.feature)
        })
    }

    @ViewBuilder
    private var selectedSettings: some View {
        if availableTools.isEmpty {
            EmptyView()
        } else {
            switch currentTool {
            case .screenshot, .scrolling:
                ScreenshotCaptureSettings(tool: currentTool)
            case .recording:
                ScreenRecordingCaptureSettings()
            case .text:
                ScreenTextCaptureSettings()
            case .qr:
                ScreenQRCaptureSettings()
            case .color:
                ColorCaptureSettings()
            }
        }
    }

    private func reconcileSelection(withDestination: Bool) {
        if withDestination {
            if let anchor = router.destination.sectionAnchor,
               let requestedTool = anchor.screenCaptureTool,
               availableTools.contains(requestedTool) {
                selectedTool = requestedTool
            } else if router.destination.sectionAnchor == nil,
                      let first = availableTools.first {
                selectedTool = first
            }
            return
        }
        if !availableTools.contains(selectedTool), let first = availableTools.first {
            selectedTool = first
        }
    }
}

/// Capture history belongs to screenshots and recordings together, so its
/// shortcut stays visible whichever of those tools is selected.
private struct RecentCapturesShortcutRows: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = RecentCaptureService.shared
    @AppStorage(DefaultsKey.recentCapturesShortcutEnabled) private var enabled = false

    var body: some View {
        let role = GlobalShortcutRole.recentCaptures
        Toggle(role.title(l10n.s), isOn: $enabled)
            .onChange(of: enabled) { _, _ in
                service.syncWithPreferences()
            }
        ShortcutPreferenceRow(role: role, isEnabled: enabled) {
            service.syncWithPreferences()
        }
        if enabled, service.shortcutRegistrationFailed {
            Text(l10n.s.shortcutUnavailable)
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }
}

private extension SettingsSectionAnchor {
    var screenCaptureTool: ScreenCaptureTool? {
        switch self {
        case .screenshot: return .screenshot
        case .screenshotScrolling: return .scrolling
        case .screenRecorder: return .recording
        case .screenOCR: return .text
        case .screenQR: return .qr
        case .colorPicker: return .color
        default: return nil
        }
    }
}

/// The shortcut that opens the chooser straight on one tool, shown in the
/// page's top section under the tool's own name while that tool is selected.
private struct ToolShortcutRows: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = ScreenCaptureService.shared
    @AppStorage private var enabled: Bool
    @AppStorage private var showsCaptureMenu: Bool

    private let tool: ScreenCaptureTool
    private let keys: ScreenCaptureTool.DedicatedShortcut

    init(tool: ScreenCaptureTool, keys: ScreenCaptureTool.DedicatedShortcut) {
        self.tool = tool
        self.keys = keys
        _enabled = AppStorage(wrappedValue: false, keys.enabledKey)
        _showsCaptureMenu = AppStorage(wrappedValue: true, tool.showCaptureMenuOnShortcutKey)
    }

    var body: some View {
        Toggle(keys.role.title(l10n.s), isOn: $enabled)
            .onChange(of: enabled) { _, _ in
                service.syncWithPreferences()
            }
        ShortcutPreferenceRow(role: keys.role, isEnabled: enabled) {
            service.syncWithPreferences()
        }
        Toggle(FeatureStrings.screenshot(l10n.language).showCaptureMenuOnShortcut,
               isOn: $showsCaptureMenu)
            .disabled(!enabled)
        if enabled, service.toolShortcutRegistrationFailures.contains(tool) {
            Text(l10n.s.shortcutUnavailable)
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }
}

private struct ScreenTextCaptureSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var permissions = Permissions.shared
    @AppStorage(DefaultsKey.screenOCRRemoveLineBreaks) private var removesLineBreaks = false
    @AppStorage(DefaultsKey.screenOCRShowCopyConfirmation) private var showsCopyConfirmation = true
    @AppStorage(DefaultsKey.screenOCRDetectQRCodes) private var detectsQRCodes = true

    var body: some View {
        Section {
            Button {
                ScreenTextService.shared.capture()
            } label: {
                Label(l10n.s.ocrName, systemImage: "text.viewfinder")
            }
            Text(l10n.s.ocrCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
            Toggle(l10n.s.ocrRemoveLineBreaksToggle, isOn: $removesLineBreaks)
            Text(l10n.s.ocrRemoveLineBreaksCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
            Toggle(l10n.s.ocrShowCopyConfirmationToggle, isOn: $showsCopyConfirmation)
            Toggle(l10n.s.ocrQRToggle, isOn: $detectsQRCodes)
            Text(l10n.s.ocrQRCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
            if !permissions.screenRecording {
                PermissionRow(kind: .screenRecording)
            }
        } header: {
            Text(l10n.s.ocrName)
        }
        .settingsFormSectionAnchor(.screenOCR)
    }
}

private struct ScreenQRCaptureSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var permissions = Permissions.shared

    var body: some View {
        Section {
            Button {
                ScreenTextService.shared.captureQR()
            } label: {
                Label(l10n.s.qrScanName, systemImage: "qrcode")
            }
            Text(l10n.s.qrScanCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
            if !permissions.screenRecording {
                PermissionRow(kind: .screenRecording)
            }
        } header: {
            Text(l10n.s.qrScanName)
        }
        .settingsFormSectionAnchor(.screenQR)
    }
}

private struct ColorCaptureSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.colorPickerFormat) private var format = "hex"
    @AppStorage(DefaultsKey.colorPickerBareHex) private var usesBareHex = false

    var body: some View {
        Section {
            Button {
                ColorSamplerService.shared.pick()
            } label: {
                Label(l10n.s.colorPickerPickNow, systemImage: "eyedropper")
            }
            Text(l10n.s.colorPickerCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
            Picker(l10n.s.colorPickerFormatLabel, selection: $format) {
                ForEach(ColorCopyFormat.allCases) { format in
                    Text(format.label).tag(format.rawValue)
                }
            }
            .pickerStyle(.segmented)
            if format == ColorCopyFormat.hex.rawValue {
                Toggle(l10n.s.colorPickerBareHexToggle, isOn: $usesBareHex)
            }
        } header: {
            Text(l10n.s.colorPickerName)
        }
        .settingsFormSectionAnchor(.colorPicker)
    }
}
