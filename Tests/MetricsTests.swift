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
                TestHarnessTests.run(suite)
                PreferenceNamespaceTests.run(suite)
            }),
            ("metrics", {
                MetricsFeatureTests.run(suite)
                DiskCapacityTests.run(suite)
                MenuBarBatteryWarningTests.run(suite)
                ProcessNameContract.run(suite)
                SystemMonitorCPUTests.run(suite)
                SystemMonitorPlanTests.run(suite)
                SystemSectionBreakdownTests.run(suite)
            }),
            ("clipboard", {
                ClipboardFeatureTests.run(suite)
                PastePlainTests.run(suite)
                ThumbnailCacheTests.run(suite)
            }),
            ("pointer-input", {
                PointerOnDisplayContract.run(suite)
                PointerInputFeatureTests.run(suite)
                EventTapLifetimeTests.run(suite)
                EventTapInstallationTests.run(suite)
                MainThreadGateTests.run(suite)
                MainHandledTapTests.run(suite)
                MouseNavigationTapTransitionContract.MouseNavigationService.transitionChecks(suite)
                MouseSpacesGestureTapTests.run(suite)
                SmoothScrollRoutingTests.run(suite)
                KeyboardDebounceTapTests.run(suite)
                PointerDisplayLookupContract.run(suite)
                SuperKeyTapContract.run(suite)
                PointerScreenContract.run(suite)
            }),
            ("scroll-modifier", {
                ScrollHorizontalModifierTests.run(suite)
                ScrollZoomFocusTests.run(suite)
                DragSelectionWheelTests.run(suite)
            }),
            ("scroll-speed", { ScrollSpeedTests.run(suite) }),
            ("linear-scroll", { LinearScrollTapTests.run(suite) }),
            ("preferences", {
                PreferencesFeatureTests.run(suite)
                DefaultsChangeObserverTests.run(suite)
            }),
            ("app-management", {
                AppManagementFeatureTests.run(suite)
                DiskImageHomebrewTests.run(suite)
                AppUsageMeasurementTests.run(suite)
            }),
            ("window-layout", { WindowLayoutFeatureTests.run(suite) }),
            ("media", { MediaFeatureTests.run(suite) }),
            ("media-layout", { MediaWorkspaceLayoutTests.run(suite) }),
            ("mixer", {
                MixerRenderContinuityTests.run(suite)
                MixerNativeDragTests.run(suite)
                MixerOutputAdjustmentContract.run(suite)
                MixerHeadphonesDisconnectContract.run(suite)
                MixerLevelCompensationContract.run(suite)
                MixerTapConfigurationTests.run(suite)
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
                MixerPercentKeyTests.run(suite)
                MixerLimiterIdleTests.run(suite)
                MixerFeatureTests.run(suite)
            }),
            ("audio-priority", { AudioPriorityTests.run(suite) }),
            ("shelf", { ShelfFeatureTests.run(suite) }),
            ("overlays", { OverlayPanelTests.run(suite) }),
            ("updates", {
                UpdateFeatureTests.run(suite)
                LaunchAtLoginSettingsTests.run(suite)
                PostUpdateStatusItemRecoveryTests.run(suite)
                UpdateAdminInstallContract.run(suite)
                UpdateHighlightsTests.run(suite)
                UpdateIntroFlowTests.run(suite)
                ReleaseDigestTests.run(suite)
            }),
            ("repository", { RepositoryFeatureTests.run(suite) }),
            ("screenshots", {
                ScreenshotClipboardTests.run(suite)
                ScreenshotAutoCopyTests.run(suite)
                ScreenshotCanvasSupportTests.run(suite)
                ScreenshotImageLayerTests.run(suite)
                ScreenshotImageImportTests.run(suite)
                ScreenshotImageFileTests.run(suite)
                ScreenshotCanvasModelTests.run(suite)
                ScreenTextCompletionTests.run(suite)
                ScreenshotOCRControlTests.run(suite)
                ScreenshotPreviewHoverTests.run(suite)
                ScreenshotWatermarkTests.run(suite)
                ScreenshotFeatureTests.run(suite)
                RecentCapturePanelTests.run(suite)
                ScreenshotSpotlightEditingTests.run(suite)
                ScreenshotShareCompletionTests.run(suite)
                ScreenshotAutoShelfTests.run(suite)
                ScreenshotScrollingCaptureTests.run(suite)
                ScreenshotAttachedCaptureTests.run(suite)
                ScreenCaptureToolPickerTests.run(suite)
            }),
            ("recorder", {
                RecorderGIFWriterTests.run(suite)
                RecorderFastGIFWriterTests.run(suite)
                RecorderFeatureTests.run(suite)
                RecorderZoomAimingTests.run(suite)
                RecorderExportSpeedTests.run(suite)
                RecorderExportEncoderTests.run(suite)
                RecorderExportPresetTests.run(suite)
                RecorderCaptureRateTests.run(suite)
                RecorderExportEndingTests.run(suite)
                RecorderExportControlsTests.run(suite)
                RecorderExportRenderingTests.run(suite)
                RecorderFastGIFExportTests.run(suite)
            }),
            ("command-bar", {
                CommandBarFeatureTests.run(suite)
                CommandBarSelectionTests.run(suite)
            }),
            ("transient-paste", { TransientPasteTests.run(suite) }),
            ("notch-music", { NotchMusicExtrasTests.run(suite) }),
            ("notch", {
                NotchTests.run(suite)
                NotchCompactTests.run(suite)
                NotchCapsuleTests.run(suite)
                PlainTextLineMoverTests.run(suite)
                NotchVolumeKeyTests.run(suite)
                NotchSettingsTabRowTests.run(suite)
                NotchPresentationProbeArgumentTests.run(suite)
            }),
            ("switcher-model", { SwitcherModelFeatureTests.run(suite) }),
            ("notch-level", { NotchSliderEditingTests.run(suite) }),
            ("agents", { NotchAgentTests.run(suite) }),
            ("agent-interaction", {
                AgentInteractionTests.run(suite)
                AgentSessionMonitorTests.run(suite)
                AgentSessionEventDecoderTests.run(suite)
                AgentInteractionRoutingTests.run(suite)
                AgentProviderInteractionTests.run(suite)
                AgentOpenCodeInteractionTests.run(suite)
                CodexInteractionTests.run(suite)
                NotchSessionAttentionTests.run(suite)
            }),
            ("agent-sounds", { AgentAlertSoundTests.run(suite) }),
            ("features", {
                FeatureCatalogTests.run(suite)
                PermissionScopeTests.run(suite)
                MenuPanelSectionGateContract.run(suite)
                StartupGatingTests.run(suite)
            }),
            ("shortcut-clearing", { ShortcutClearingTests.run(suite) }),
            ("utilities", {
                UtilitiesFeatureTests.run(suite)
                TextSnippetExpansionTests.run(suite)
                QuickTogglesAlertTests.run(suite)
                MenuPanelHoldContract.run(suite)
                QuickTogglesQuitAllTests.run(suite)
                QuitAppsRuntimeTests.run(suite)
                PortManagerRefreshTests.run(suite)
            }),
            ("settings", {
                SettingsFeatureTests.run(suite)
                SettingsSearchCoverageTests.run(suite)
                RadialFilePickerTests.run(suite)
                SettingsWindowTests.run { suite.expect($0, $1) }
                NotchSettingsChoiceTests.run(suite)
                MonitorTokenTests.run(suite)
            }),
            ("feature-hub-layout", { FeatureHubLayoutTests.run(suite) }),
            ("display-restoration", {
                DisplayRestorationTests.run(suite)
                BrightnessStepTests.run(suite)
                BrightnessKeyRoutingTests.run(suite)
            }),
            ("speaker-volume", {
                DisplaySpeakerVolumeTests.run(suite)
                MonitorVolumeKeySettingsTests.run(suite)
            }),
            ("software-dimming", { SoftwareDimmingRouteTests.run { suite.expect($0, $1) } }),
            ("capture", {
                ScreenshotSelectionRefreshContract.run(suite)
                ScreenshotCountdownTests.run(suite)
            }),
            ("keyboard", {
                KeyboardFeatureTests.run(suite)
                AssistiveKeyboardTests.run(suite)
                ScreenshotToolShortcutTests.run(suite)
            }),
            ("storage", {
                RecentCaptureStoreTests.run(suite)
                RecorderDiskSpaceTests.run(suite)
                RecorderPresetImageStoreTests.run(suite)
                StorageFeatureTests.run(suite)
                ScratchpadStoreContractTests.run(suite)
            }),
            ("quit-protection", {
                QuitProtectionHUD.progressChecks(suite)
                QuitProtectionRoutingContract.QuitProtectionService.routingChecks(suite)
                QuitProtectionRoutingContract.QuitProtectionService.tapRecoveryChecks(suite)
            }),
            ("scratchpad", { ScratchpadMarkTests.run { suite.expect($0, $1) } }),
            ("recording", {
                RecorderPreparationTests.run(suite)
                RecorderSampleTimingTests.run(suite)
                RecorderWriterTests.run(suite)
                RecorderExportChipTests.run { suite.expect($0, $1) }
            }),
            ("network", {
                NetworkFeatureTests.run(suite)
                SpeedTestTests.run(suite)
                NetworkAddressTests.run { suite.expect($0, $1) }
            }),
            ("app-updates", {
                AppUpdateHandoffTests.run(suite)
                AppUpdatesContract.run(suite)
                AppUpdateRulesContract.run(suite)
            }),
            ("localization", {
                LocalizationTests.run(suite)
                LocalizationFeatureContractTests.run(suite)
            }),
            ("cleaner", {
                CleanerEligibilityTests.run(suite)
                CleanerLastRunContract.run(suite)
                CleanerScanFlowTests.run(suite)
                CleanerLayoutTests.run(suite)
                CleanerRowPagingTests.run(suite)
            }),
            ("homebrew-filter", { PanelHomebrewFilterPickerTests.run(suite) }),
            ("uninstaller", {
                HomebrewOwnershipTests.run(suite)
                HomebrewOperationLogRetentionTests.run(suite)
                UninstallerFlowTests.run(suite)
                UninstallerTrashTests.run(suite)
                UninstallerBulkSelectionTests.run(suite)
                MixedStateCheckboxTests.run(suite)
                UninstallerCommandBarCleanupTests.run(suite)
                SelfUninstallContract.run(suite)
            }),
            ("force-quit", { ProcessForceQuitTests.run(suite) }),
            ("launcher", { QuickLauncherContract.run(suite) }),
            ("dock-autohide", {
                DockPreviewPositionTests.run(suite)
                DockPreviewScrollTests.run(suite)
                DockAutohideHoldTests.run(suite)
                DockPreviewFrameRestorationTests.run(suite)
            }),
            ("spaces-order", { SpacesOrderTests.run(suite) }),
            ("switcher", {
                SwitcherHoverSelectionTests.run(suite)
                SwitcherAllWindowsTests.run(suite)
                AXWindowResolverTests.run(suite)
                SwitcherSearchLayoutTests.run(suite)
                SwitcherScrollContract.run(suite)
                SwitcherActivationTests.run(suite)
                AXHiddenSpaceLookupTests.run(suite)
                SwitcherWindowCloseTests.run(suite)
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
                WallpaperThumbnailTests.run(suite)
            }),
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
