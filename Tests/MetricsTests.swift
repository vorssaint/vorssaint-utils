// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

// The runner lists every independently selectable suite. A filtered run says
// exactly which suites ran; an unknown or empty selection is an error.
@main
struct MetricsTests {
    static func main() {
        let suite = TestSuite()
        if Array(CommandLine.arguments.dropFirst()) == ["--finder-run-loop-test"] {
            FinderNewFileTests.checkMainRunLoopWakeup(suite)
            suite.finish()
        }
        let groups: [(String, () -> Void)] = [
            ("harness", {
                suite.mark("TestHarnessTests"); TestHarnessTests.run(suite)
                suite.mark("PreferenceNamespaceTests"); PreferenceNamespaceTests.run(suite)
            }),
            ("battery-care", { BatteryControlTests.run(suite); BatteryControlHardwareTests.run(suite); BatterySettingsApplyTests.run(suite) }),
            ("metrics", {
                suite.mark("MetricsFeatureTests"); MetricsFeatureTests.run(suite)
                suite.mark("DiskCapacityTests"); DiskCapacityTests.run(suite)
                suite.mark("MenuBarBatteryWarningTests"); MenuBarBatteryWarningTests.run(suite)
                ProcessNameContract.run(suite)
                suite.mark("SystemMonitorCPUTests"); SystemMonitorCPUTests.run(suite)
                suite.mark("SystemMonitorPlanTests"); SystemMonitorPlanTests.run(suite)
                suite.mark("SystemSectionBreakdownTests"); SystemSectionBreakdownTests.run(suite)
            }),
            ("clipboard", {
                suite.mark("ClipboardFeatureTests"); ClipboardFeatureTests.run(suite)
                suite.mark("PastePlainTests"); PastePlainTests.run(suite)
                suite.mark("ThumbnailCacheTests"); ThumbnailCacheTests.run(suite)
            }),
            ("pointer-input", {
                PointerOnDisplayContract.run(suite)
                suite.mark("PointerInputFeatureTests"); PointerInputFeatureTests.run(suite)
                suite.mark("EventTapLifetimeTests"); EventTapLifetimeTests.run(suite)
                suite.mark("EventTapInstallationTests"); EventTapInstallationTests.run(suite)
                MouseNavigationTapTransitionContract.MouseNavigationService.transitionChecks(suite)
                suite.mark("MouseSpacesGestureTapTests"); MouseSpacesGestureTapTests.run(suite)
                suite.mark("SmoothScrollRoutingTests"); SmoothScrollRoutingTests.run(suite)
                suite.mark("KeyboardDebounceTapTests"); KeyboardDebounceTapTests.run(suite)
                suite.mark("TrackpadEdgeSliderTests"); TrackpadEdgeSliderTests.run(suite)
                PointerDisplayLookupContract.run(suite)
                SuperKeyTapContract.run(suite)
                PointerScreenContract.run(suite)
            }),
            ("scroll-modifier", {
                suite.mark("ScrollHorizontalModifierTests"); ScrollHorizontalModifierTests.run(suite)
                suite.mark("ScrollZoomFocusTests"); ScrollZoomFocusTests.run(suite)
                suite.mark("DragSelectionWheelTests"); DragSelectionWheelTests.run(suite)
            }),
            ("scroll-speed", { ScrollSpeedTests.run(suite) }),
            ("linear-scroll", { LinearScrollTapTests.run(suite) }),
            ("menu-bar-hider", {
                suite.mark("MenuBarHiderTests"); MenuBarHiderTests.run(suite)
                suite.mark("MenuBarHiderRuntimeTests"); MenuBarHiderRuntimeTests.run(suite)
            }),
            ("preferences", { PreferencesFeatureTests.run(suite) }),
            ("app-management", {
                suite.mark("AppManagementFeatureTests"); AppManagementFeatureTests.run(suite)
                suite.mark("DiskImageHomebrewTests"); DiskImageHomebrewTests.run(suite)
                suite.mark("AppUsageMeasurementTests"); AppUsageMeasurementTests.run(suite)
                suite.mark("LargeFileSupportTests"); LargeFileSupportTests.run(suite)
                suite.mark("DuplicateFileSupportTests"); DuplicateFileSupportTests.run(suite)
                suite.mark("StartupItemSupportTests"); StartupItemSupportTests.run(suite)
            }),
            ("window-layout", { WindowLayoutFeatureTests.run(suite) }),
            ("media", { MediaFeatureTests.run(suite) }),
            ("media-layout", { MediaWorkspaceLayoutTests.run(suite) }),
            ("mixer", {
                suite.mark("MixerRenderContinuityTests"); MixerRenderContinuityTests.run(suite)
                suite.mark("MixerNativeDragTests"); MixerNativeDragTests.run(suite)
                MixerOutputAdjustmentContract.run(suite)
                MixerHeadphonesDisconnectContract.run(suite)
                MixerLevelCompensationContract.run(suite)
                suite.mark("MixerTapConfigurationTests"); MixerTapConfigurationTests.run(suite)
                MixerGainRampContract.run(suite)
                SoundOutputSwitchContract.run(suite)
                MixerUniversalRoutingContract.run(suite)
                AirPlayRingBufferContract.run(suite)
                AirPlayRouteContract.run(suite)
                AirPlayMixLimiterContract.run(suite)
                AirPlayStreamRegistryContract.run(suite)
                AirPlayFeedDriverContract.run(suite)
                AirPlayRateChangeContract.run(suite)
                AirPlayPrivateAPIContract.run(suite)
                AirPlayAvailabilityContract.run(suite)
                AirPlayConcurrentLanesContract.run(suite)
                AirPlayBacklogContract.run(suite)
                AirPlayIdleContract.run(suite)
                MixerInputVolumeContract.run(suite)
                suite.mark("MixerPercentKeyTests"); MixerPercentKeyTests.run(suite)
                suite.mark("MixerFeatureTests"); MixerFeatureTests.run(suite)
            }),
            ("audio-priority", { AudioPriorityTests.run(suite) }),
            ("shelf", { ShelfFeatureTests.run(suite) }),
            ("overlays", { OverlayPanelTests.run(suite) }),
            ("updates", {
                suite.mark("UpdateFeatureTests"); UpdateFeatureTests.run(suite)
                suite.mark("LaunchAtLoginSettingsTests"); LaunchAtLoginSettingsTests.run(suite)
                suite.mark("PostUpdateStatusItemRecoveryTests"); PostUpdateStatusItemRecoveryTests.run(suite)
                UpdateAdminInstallContract.run(suite)
                suite.mark("UpdateHighlightsTests"); UpdateHighlightsTests.run(suite)
                suite.mark("UpdateIntroFlowTests"); UpdateIntroFlowTests.run(suite)
                suite.mark("ReleaseDigestTests"); ReleaseDigestTests.run(suite)
            }),
            ("repository", { RepositoryFeatureTests.run(suite) }),
            ("screenshots", {
                suite.mark("ScreenshotClipboardTests"); ScreenshotClipboardTests.run(suite)
                suite.mark("ScreenshotAutoCopyTests"); ScreenshotAutoCopyTests.run(suite)
                suite.mark("ScreenshotCanvasSupportTests"); ScreenshotCanvasSupportTests.run(suite)
                suite.mark("ScreenshotImageLayerTests"); ScreenshotImageLayerTests.run(suite)
                suite.mark("ScreenshotImageImportTests"); ScreenshotImageImportTests.run(suite)
                suite.mark("ScreenshotImageFileTests"); ScreenshotImageFileTests.run(suite)
                suite.mark("ScreenshotCanvasModelTests"); ScreenshotCanvasModelTests.run(suite)
                suite.mark("ScreenTextCompletionTests"); ScreenTextCompletionTests.run(suite)
                suite.mark("ScreenshotOCRControlTests"); ScreenshotOCRControlTests.run(suite)
                suite.mark("ScreenshotPreviewHoverTests"); ScreenshotPreviewHoverTests.run(suite)
                suite.mark("ScreenshotWatermarkTests"); ScreenshotWatermarkTests.run(suite)
                suite.mark("ScreenshotFeatureTests"); ScreenshotFeatureTests.run(suite)
                suite.mark("RecentCapturePanelTests"); RecentCapturePanelTests.run(suite)
                suite.mark("ScreenshotSpotlightEditingTests"); ScreenshotSpotlightEditingTests.run(suite)
                suite.mark("ScreenshotShareCompletionTests"); ScreenshotShareCompletionTests.run(suite)
                suite.mark("ScreenshotAutoShelfTests"); ScreenshotAutoShelfTests.run(suite)
                suite.mark("ScreenshotScrollingCaptureTests"); ScreenshotScrollingCaptureTests.run(suite)
                suite.mark("ScreenshotAttachedCaptureTests"); ScreenshotAttachedCaptureTests.run(suite)
                suite.mark("ScreenCaptureToolPickerTests"); ScreenCaptureToolPickerTests.run(suite)
            }),
            ("recorder", {
                suite.mark("RecorderGIFWriterTests"); RecorderGIFWriterTests.run(suite)
                suite.mark("RecorderFastGIFWriterTests"); RecorderFastGIFWriterTests.run(suite)
                suite.mark("RecorderFeatureTests"); RecorderFeatureTests.run(suite)
                suite.mark("RecorderZoomAimingTests"); RecorderZoomAimingTests.run(suite)
                suite.mark("RecorderExportSpeedTests"); RecorderExportSpeedTests.run(suite)
                suite.mark("RecorderExportControlsTests"); RecorderExportControlsTests.run(suite)
                suite.mark("RecorderExportRenderingTests"); RecorderExportRenderingTests.run(suite)
                suite.mark("RecorderFastGIFExportTests"); RecorderFastGIFExportTests.run(suite)
            }),
            ("command-bar", {
                suite.mark("CommandBarFeatureTests"); CommandBarFeatureTests.run(suite)
                suite.mark("CommandBarSelectionTests"); CommandBarSelectionTests.run(suite)
            }),
            ("home-assistant", { HomeAssistantTests.run(suite) }),
            ("dictation", { DictationTests.run { passed, message in suite.expect(passed, message) } }),
            ("transient-paste", { TransientPasteTests.run(suite) }),
            ("notch-music", { NotchMusicExtrasTests.run(suite) }),
            ("notch", {
                suite.mark("NotchTests"); NotchTests.run(suite)
                suite.mark("NotchCompactTests"); NotchCompactTests.run(suite)
                suite.mark("NotchCapsuleTests"); NotchCapsuleTests.run(suite)
                suite.mark("PlainTextLineMoverTests"); PlainTextLineMoverTests.run(suite)
                suite.mark("NotchVolumeKeyTests"); NotchVolumeKeyTests.run(suite)
                suite.mark("NotchSettingsTabRowTests"); NotchSettingsTabRowTests.run(suite)
                suite.mark("NotchPresentationProbeArgumentTests"); NotchPresentationProbeArgumentTests.run(suite)
                suite.mark("NotchLightsTests"); NotchLightsTests.run(suite)
                suite.mark("NotchInputFeedbackTests"); NotchInputFeedbackTests.run(suite)
            }),
            ("switcher-model", { SwitcherModelFeatureTests.run(suite) }),
            ("notch-level", { NotchSliderEditingTests.run(suite) }),
            ("agents", { NotchAgentTests.run(suite) }),
            ("claude-approvals", { ClaudeApprovalTests.run(suite) }),
            ("features", {
                suite.mark("FeatureCatalogTests"); FeatureCatalogTests.run(suite)
                MenuPanelSectionGateContract.run(suite)
                suite.mark("StartupGatingTests"); StartupGatingTests.run(suite)
            }),
            ("shortcut-clearing", { ShortcutClearingTests.run(suite) }),
            ("utilities", {
                suite.mark("UtilitiesFeatureTests"); UtilitiesFeatureTests.run(suite)
                suite.mark("TextSnippetExpansionTests"); TextSnippetExpansionTests.run(suite)
                suite.mark("QuickTogglesAlertTests"); QuickTogglesAlertTests.run(suite)
                suite.mark("QuickTogglesQuitAllTests"); QuickTogglesQuitAllTests.run(suite)
                suite.mark("QuitAppsRuntimeTests"); QuitAppsRuntimeTests.run(suite)
                suite.mark("PortManagerRefreshTests"); PortManagerRefreshTests.run(suite)
            }),
            ("settings", {
                suite.mark("SettingsFeatureTests"); SettingsFeatureTests.run(suite)
                suite.mark("SettingsSearchCoverageTests"); SettingsSearchCoverageTests.run(suite)
                suite.mark("RadialFilePickerTests"); RadialFilePickerTests.run(suite)
                SettingsWindowTests.run { suite.expect($0, $1) }
                suite.mark("NotchSettingsChoiceTests"); NotchSettingsChoiceTests.run(suite)
                suite.mark("MonitorTokenTests"); MonitorTokenTests.run(suite)
            }),
            ("feature-hub-layout", { FeatureHubLayoutTests.run(suite) }),
            ("display-restoration", {
                suite.mark("DisplayRestorationTests"); DisplayRestorationTests.run(suite)
                suite.mark("BrightnessStepTests"); BrightnessStepTests.run(suite)
                suite.mark("BrightnessKeyRoutingTests"); BrightnessKeyRoutingTests.run(suite)
            }),
            ("speaker-volume", {
                suite.mark("DisplaySpeakerVolumeTests"); DisplaySpeakerVolumeTests.run(suite)
                suite.mark("MonitorVolumeKeySettingsTests"); MonitorVolumeKeySettingsTests.run(suite)
            }),
            ("software-dimming", { SoftwareDimmingRouteTests.run { suite.expect($0, $1) } }),
            ("capture", {
                ScreenshotSelectionRefreshContract.run(suite)
                suite.mark("ScreenshotCountdownTests"); ScreenshotCountdownTests.run(suite)
            }),
            ("keyboard", {
                suite.mark("KeyboardFeatureTests"); KeyboardFeatureTests.run(suite)
                suite.mark("AssistiveKeyboardTests"); AssistiveKeyboardTests.run(suite)
                suite.mark("ScreenshotToolShortcutTests"); ScreenshotToolShortcutTests.run(suite)
            }),
            ("storage", {
                suite.mark("RecentCaptureStoreTests"); RecentCaptureStoreTests.run(suite)
                suite.mark("RecorderPresetImageStoreTests"); RecorderPresetImageStoreTests.run(suite)
                suite.mark("StorageFeatureTests"); StorageFeatureTests.run(suite)
                suite.mark("ScratchpadStoreContractTests"); ScratchpadStoreContractTests.run(suite)
            }),
            ("quit-protection", {
                QuitProtectionHUD.progressChecks(suite)
                QuitProtectionRoutingContract.QuitProtectionService.routingChecks(suite)
                QuitProtectionRoutingContract.QuitProtectionService.tapRecoveryChecks(suite)
            }),
            ("scratchpad", { ScratchpadMarkTests.run { suite.expect($0, $1) } }),
            ("recording", {
                suite.mark("RecorderPreparationTests"); RecorderPreparationTests.run(suite)
                suite.mark("RecorderSampleTimingTests"); RecorderSampleTimingTests.run(suite)
                suite.mark("RecorderWriterTests"); RecorderWriterTests.run(suite)
                RecorderExportChipTests.run { suite.expect($0, $1) }
            }),
            ("network", {
                suite.mark("NetworkFeatureTests"); NetworkFeatureTests.run(suite)
                suite.mark("NetworkUsageTests"); NetworkUsageTests.run(suite)
                suite.mark("SpeedTestTests"); SpeedTestTests.run(suite)
                NetworkAddressTests.run { suite.expect($0, $1) }
            }),
            ("app-updates", {
                suite.mark("AppUpdateHandoffTests"); AppUpdateHandoffTests.run(suite)
                AppUpdatesContract.run(suite)
                AppUpdateRulesContract.run(suite)
            }),
            ("localization", {
                suite.mark("LocalizationTests"); LocalizationTests.run(suite)
                suite.mark("LocalizationFeatureContractTests"); LocalizationFeatureContractTests.run(suite)
            }),
            ("cleaner", {
                suite.mark("CleanerEligibilityTests"); CleanerEligibilityTests.run(suite)
                CleanerLastRunContract.run(suite)
                suite.mark("CleanerScanFlowTests"); CleanerScanFlowTests.run(suite)
                suite.mark("CleanerLayoutTests"); CleanerLayoutTests.run(suite)
            }),
            ("homebrew-filter", { PanelHomebrewFilterPickerTests.run(suite) }),
            ("uninstaller", {
                suite.mark("HomebrewOwnershipTests"); HomebrewOwnershipTests.run(suite)
                suite.mark("HomebrewOperationLogRetentionTests"); HomebrewOperationLogRetentionTests.run(suite)
                suite.mark("UninstallerFlowTests"); UninstallerFlowTests.run(suite)
                suite.mark("UninstallerTrashTests"); UninstallerTrashTests.run(suite)
                suite.mark("UninstallerBulkSelectionTests"); UninstallerBulkSelectionTests.run(suite)
                suite.mark("MixedStateCheckboxTests"); MixedStateCheckboxTests.run(suite)
                suite.mark("UninstallerCommandBarCleanupTests"); UninstallerCommandBarCleanupTests.run(suite)
                SelfUninstallContract.run(suite)
            }),
            ("force-quit", { ProcessForceQuitTests.run(suite) }),
            ("launcher", { QuickLauncherContract.run(suite) }),
            ("dock-autohide", {
                suite.mark("DockPreviewPositionTests"); DockPreviewPositionTests.run(suite)
                suite.mark("DockPreviewScrollTests"); DockPreviewScrollTests.run(suite)
                suite.mark("DockAutohideHoldTests"); DockAutohideHoldTests.run(suite)
                suite.mark("DockPreviewFrameRestorationTests"); DockPreviewFrameRestorationTests.run(suite)
            }),
            ("spaces-order", { SpacesOrderTests.run(suite) }),
            ("switcher", {
                suite.mark("SwitcherHoverSelectionTests"); SwitcherHoverSelectionTests.run(suite)
                suite.mark("SwitcherAllWindowsTests"); SwitcherAllWindowsTests.run(suite)
                suite.mark("AXWindowResolverTests"); AXWindowResolverTests.run(suite)
                suite.mark("SwitcherSearchLayoutTests"); SwitcherSearchLayoutTests.run(suite)
                SwitcherScrollContract.run(suite)
                suite.mark("SwitcherActivationTests"); SwitcherActivationTests.run(suite)
                suite.mark("AXHiddenSpaceLookupTests"); AXHiddenSpaceLookupTests.run(suite)
                suite.mark("SwitcherWindowCloseTests"); SwitcherWindowCloseTests.run(suite)
                WindowServerCaptureContract.run(suite)
            }),
            ("keep-awake", {
                KeepAwakeCatalogContract.run(suite)
                MenuPanelToggleLabelContract.run(suite)
                KeepAwakeLidSleepTests.run { suite.expect($0, $1) }
                KeepAwakeTimerHandoffTests.run { suite.expect($0, $1) }
            }),
            ("wallpaper", {
                WallpaperContract.run(suite)
                suite.mark("WallpaperThumbnailTests"); WallpaperThumbnailTests.run(suite)
            }),
            ("weather", { WeatherTests.run(suite) }),
            ("agent-input", { AgentInputContract.run(suite) }),
            ("emoji", { CommandBarEmojiContract.run(suite) }),
        ]
        var selected = Set<String>()
        var listOnly = false
        for argument in CommandLine.arguments.dropFirst() {
            if argument == "--list" {
                listOnly = true
                continue
            }
            guard argument.hasPrefix("--suite="),
                  groups.contains(where: { $0.0 == String(argument.dropFirst(8)) }) else {
                fputs("Unknown test selection: \(argument)\n", stderr)
                exit(2)
            }
            selected.insert(String(argument.dropFirst(8)))
        }
        if listOnly {
            groups.forEach { print($0.0) }
            exit(0)
        }
        // Focused notch subsets already run within notch. Do not repeat their
        // stateful native controls and adapter fixtures in an unfiltered pass.
        for (name, body) in groups where (selected.isEmpty && !["notch-music", "notch-level"].contains(name)) || selected.contains(name) {
            suite.run(name, body)
        }
        suite.finish()
    }
}
