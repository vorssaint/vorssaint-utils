// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Carbon.HIToolbox

/// Runs the hosts' close actions and the popover dismissal policy with the
/// existing isolated scan models. No cleanup or removal touches the filesystem.
enum HostedUtilityCloseTests {
    typealias JunkCleaner = CleanerScanFlowTests.Scanner
    typealias AppUninstaller = UninstallerFlowTests.Uninstaller
    typealias HomebrewManager = UninstallerFlowTests.Brew
    enum AirPlayRouteManager { static let isPresentingPicker = false }

    final class MenuPanel {
        typealias PanelInteractionState = HostedUtilityCloseTests.PanelInteractionState
        let scanHost = UUID()
        var hostedUtility: AppFeature?
    }

    static func run(_ suite: TestSuite) {
        let panel = MenuPanel()
        let launcher = QuickLauncherContract.Launcher()
        let escape = QuickLauncherContract.NSEvent(keyCode: UInt16(kVK_Escape))
        typealias Item = QuickLauncherContract.QuickLauncherItem
        let exits: [(String, (Item) -> Bool)] = [
            ("Utilities", { item in
                panel.hostedUtility = item.feature
                PanelInteractionState.shared.viewKeepsPopoverOpen = true
                panel.closeHostedUtility()
                return panel.hostedUtility == nil
            }),
            ("launcher Back", { item in
                launcher.activeUtility = item
                launcher.closeUtility()
                return launcher.activeUtility == nil
            }),
            ("launcher close", { item in
                launcher.activeUtility = item
                launcher.hide()
                return launcher.activeUtility == nil
            }),
            ("feature removal", { item in
                launcher.activeUtility = item
                let defaults = QuickLauncherContract.ReviewDefaults.current!
                defaults.set(false, forKey: item.feature.availabilityKey)
                launcher.refreshAvailability()
                defaults.set(true, forKey: item.feature.availabilityKey)
                return launcher.activeUtility == nil
            }),
            ("launcher Escape", { item in
                launcher.activeUtility = item
                return launcher.handlePanelKey(escape) == nil && launcher.activeUtility == nil
            })
        ]
        let cleaner = JunkCleaner.shared
        let uninstaller = AppUninstaller.shared
        defer {
            cleaner.reset()
            uninstaller.phase = .empty
            uninstaller.reset()
        }
        for (name, close) in exits {
            let cleanerScan = CleanerSupport.ScanCancellation()
            let uninstallScan = UninstallerSupport.ScanCancellation()
            cleaner.phase = .scanning
            cleaner.scanCancellation = cleanerScan
            uninstaller.phase = .scanning
            uninstaller.scanCancellation = uninstallScan

            let host = name == "Utilities" ? panel.scanHost : launcher.scanHost
            cleaner.scanHost = nil
            uninstaller.scanHost = UUID()
            suite.expect(close(.cleaner) && close(.uninstaller) && !cleanerScan.isCancelled && !uninstallScan.isCancelled,
                         "\(name) preserves an unattended scan or a scan from another host")
            cleaner.scanHost = host
            uninstaller.scanHost = host
            suite.expect(close(.homebrew) && !cleanerScan.isCancelled && !uninstallScan.isCancelled,
                         "\(name) leaves scans alone when closing another tool")
            suite.expect(close(.cleaner) && cleanerScan.isCancelled && cleaner.phase == .idle
                         && !uninstallScan.isCancelled && PanelInteractionState.shared.preventsPopoverDismissal,
                         "\(name) cancels only the Cleaner scan")
            suite.expect(close(.uninstaller) && uninstallScan.isCancelled && uninstaller.phase == .empty
                         && !PanelInteractionState.shared.preventsPopoverDismissal,
                         "\(name) cancels Uninstaller discovery and releases the popover")

            cleaner.phase = .cleaning
            uninstaller.phase = .removing
            suite.expect(close(.cleaner) && close(.uninstaller) && cleaner.phase == .cleaning
                         && uninstaller.phase == .removing && PanelInteractionState.shared.preventsPopoverDismissal,
                         "\(name) preserves a confirmed cleanup or removal")

            cleaner.phase = .results
            uninstaller.phase = .results
            suite.expect(close(.cleaner) && close(.uninstaller) && cleaner.phase == .results
                         && uninstaller.phase == .results && !PanelInteractionState.shared.preventsPopoverDismissal,
                         "\(name) preserves completed scan results for review")
        }
    }
}
