// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine

extension PanelSectionID {
    /// The menu bar control a panel tab stands for. Keep Awake has a button of
    /// its own; every other tab gets one that opens that tab alone.
    var menuBarControlID: String {
        self == .keepAwake ? KeepAwakeMenuBarControl.id : "panel.\(rawValue)"
    }
}

/// The panel's tabs as menu bar items, generated from the list of sections.
struct PanelSectionMenuBarControls: MenuBarControlProvider {
    private static let sections = PanelSectionID.allCases.filter { $0 != .keepAwake }

    var controls: [MenuBarControl] {
        Self.sections.compactMap { section in
            guard let feature = section.featureGate.first else { return nil }
            return MenuBarControl(id: section.menuBarControlID, feature: feature, kind: .action,
                                  symbolName: section.symbolName, group: .panelTab,
                                  alternatives: Array(section.featureGate.dropFirst()),
                                  offersInstall: section != .utilities && section != .controls)
        }
    }

    private func section(for control: MenuBarControl) -> PanelSectionID? {
        Self.sections.first { $0.menuBarControlID == control.id }
    }

    func title(of control: MenuBarControl) -> String {
        section(for: control)?.title(L10n.shared.s) ?? ""
    }

    func makeBinding(for control: MenuBarControl) -> MenuBarControlBinding {
        let section = section(for: control)
        return MenuBarControlBinding(
            changes: Empty().eraseToAnyPublisher(),
            state: { MenuBarControlState(value: .none, symbolName: control.symbolName) },
            perform: {
                guard let section else { return }
                (NSApp.delegate as? AppDelegate)?.togglePanel(at: section, from: control.id)
            })
    }
}
