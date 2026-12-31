// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// A tab leaves the panel and the Dynamic Island once none of its gate
/// features is installed, so a row whose feature the gate leaves out is
/// unreachable when that feature is the only one installed. The sections and
/// rows are the production enums, generated from source.
struct MenuPanelSectionGateContract {
    // Render-free hosts for the production island's app panel constructor.
    enum PanelLayout { static let order: [PanelSectionID] = [.keepAwake, .utilities] }
    enum MetricDetailKind {
        case cpu
        var panelSection: PanelSectionID { .system }
    }
    final class MenuPanelView {
        let notchSize: CGSize?
        let navigation: MenuPanelNavigation
        var focusedSection: PanelSectionID?
        var selectedMetric: MetricDetailKind?
        init(notchSize: CGSize? = nil, navigation: MenuPanelNavigation) {
            self.notchSize = notchSize
            self.navigation = navigation
        }
        func isSectionVisible(_ section: PanelSectionID) -> Bool { true }
    }
    let service = Island()
    let pageSize = CGSize(width: 580, height: 480)

    static func run(_ suite: TestSuite) {
        let island = Self()
        let first = island.appPanel
        first.navigation.selectedSection = .utilities
        first.navigation.hostedUtility = .mediaTools
        let reopened = island.appPanel
        suite.expect(reopened.navigation.selectedSection == .utilities && reopened.navigation.hostedUtility == .mediaTools,
                     "recreating the island's app panel restores its tab and inline tool")
        let menuBar = MenuPanelView(navigation: MenuPanelNavigation())
        let metricClick = MenuPanelFocusRequest(target: .metric(.cpu), serial: 1)
        menuBar.applyFocus(metricClick)
        reopened.applyFocus(metricClick)
        suite.expect(menuBar.selectedMetric == .cpu && menuBar.navigation.selectedSection == .system,
                     "a menu bar reading opens the requested detail in its popover")
        suite.expect(reopened.selectedMetric == nil && reopened.navigation.hostedUtility == .mediaTools,
                     "the same menu bar request leaves the island on its inline tool")
        reopened.navigation.selectedSection = .controls
        reopened.navigation.selectedSection = .utilities
        suite.expect(island.appPanel.navigation.hostedUtility == nil,
                     "leaving Utilities and returning opens its list")

        suite.expect(ControlPanelItem.allCases.contains { $0.feature == .smoothScroll },
                     "installed smooth scrolling has a menu bar control")
        suite.expect(PanelSectionID.controls.featureGate.contains(.smoothScroll),
                     "smooth scrolling alone keeps the Controls tab available")
        suite.expect(ControlCategory.category(for: .smoothScroll) == .inputDevices,
                     "smooth scrolling appears in Mouse & keyboard")
        let savedOrder = ControlPanelItem.allCases.filter { $0 != .smoothScroll }.map(\.rawValue)
        let restoredOrder = Defaults.sanitizedPanelItemOrder(savedOrder.joined(separator: ","),
                                                           defaultOrder: ControlPanelItem.allCases.map(\.rawValue))
        suite.expect(restoredOrder == savedOrder + [ControlPanelItem.smoothScroll.rawValue],
                     "existing custom control orders gain smooth scrolling without losing their order")
        func expectGate(_ section: PanelSectionID, keeps features: [AppFeature], _ rows: String) {
            let missing = features.filter { !section.featureGate.contains($0) }.map(\.rawValue)
            suite.expect(missing.isEmpty,
                         "every \(rows) row keeps the \(section.rawValue) tab available, missing \(missing)")
        }
        expectGate(.controls, keeps: ControlPanelItem.allCases.map(\.feature), "control")
        expectGate(.utilities, keeps: UtilityPanelItem.allCases.map(\.feature), "utility")
        expectGate(.toggles, keeps: QuickToggleAction.allCases.map(\.feature), "quick toggle")
        expectGate(.system, keeps: [.connectedDevices], "connected devices")
    }
}
